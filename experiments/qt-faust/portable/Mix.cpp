// SPDX-License-Identifier: GPL-3.0-or-later
// Portable console of a SCMixer model: the window, the surface built from the graph and the --test checks run by
// the build on Windows.
#include "PortableWindow.h"
#include "Model.h"
#include "DevicePanel.h"
#include "Timox.h"
#include "TestPublish.h"
#include <QtWidgets>
#include <QCryptographicHash>
#include <QWinEventNotifier>
#include <QSysInfo>
#include <cstdio>
#include <limits>
#include <numeric>
#include "ScDesk.h"
#include "FaustControls.h"
#include <tlhelp32.h>

static QJsonDocument hexJson(const char *hex)
{
    return QJsonDocument::fromJson(QByteArray::fromHex(hex));
}
static int valueIndex(const QString &key)
{
    static const QHash<QString, int> index = [] {
        QHash<QString, int> map;
        for (int i = 0; i < graph::valueCount; ++i)
            map.insert(QString::fromUtf8(graph::valueKeys[i]), i);
        return map;
    }();
    return index.value(key, -1);
}
// Name of each physical port: its lane, numbered when the lane has several ports.
static QStringList portNames()
{
    QStringList names;
    for (int i = 0; i < graph::portCount; ++i) {
        const auto &port = graph::ports[i];
        int same = 0, rank = 0;
        for (int j = 0; j < graph::portCount; ++j)
            if (graph::ports[j].lane == port.lane && graph::ports[j].input == port.input) {
                rank += j < i;
                ++same;
            }
        auto name = QString::fromUtf8(graph::lanes[port.lane].name);
        names.append(same > 1 ? QString("%1 · %2").arg(name).arg(rank + 1) : name);
    }
    return names;
}
static float sendGain(const Data &data, const graph::Send &send)
{
    return data.values[send.mute] ? 0.f : data.values[send.gain];
}
// Volume of a lane at its Mix (volume × (1 − muet)), 1 without Mix.
static float laneGain(const Data &data, int lane)
{
    for (int i = graph::lanes[lane].ops; i < graph::lanes[lane].ops + graph::lanes[lane].opCount; ++i)
        if (graph::ops[i].kind == graph::Mix)
            return data.values[graph::ops[i].a] * (1 - data.values[graph::ops[i].b]);
    return 1.f;
}
// Level of an output lane: its fader (mixVolume of the output Mix), zero when muted.
static float outputGain(const Data &data, int lane)
{
    if (data.values[graph::lanes[lane].mute])
        return 0.f;
    for (int i = graph::lanes[lane].ops; i < graph::lanes[lane].ops + graph::lanes[lane].opCount; ++i)
        if (const int k = graph::Values::find(i, "mixVolume"); k >= 0)
            return data.values[k];
    return 1.f;
}
// Gain from a lane to an output lane, through the buses of the graph (sum of the paths).
static float pathGain(const Data &data, int from, int to, int depth = 0)
{
    if (from == to)
        return 1.f;
    if (depth > graph::laneCount)
        return 0.f;
    float total = 0;
    const auto &lane = graph::lanes[from];
    if (data.values[lane.mute])
        return 0.f;
    for (int s = lane.sends; s < lane.sends + lane.sendCount; ++s)
        if (graph::sends[s].lane >= 0)
            total += sendGain(data, graph::sends[s]) * pathGain(data, graph::sends[s].lane, to, depth + 1);
    return total;
}
static void modelPorts(const Data &data, const Routing &routing, QJsonArray &sources, QJsonArray &outputs,
                       QJsonArray &routes)
{
    const auto names = portNames();
    auto channels = [&](int port) {
        QJsonArray list;
        for (int c = 0; c < routing.width(port); ++c)
            list.append(routing.channel(port) + c);
        return list;
    };
    for (int i = 0; i < routing.size(); ++i) {
        if (!routing.channel(i))
            continue;
        const int lane = graph::ports[i].lane;
        const auto id = QString("port-%1").arg(i + 1);
        if (routing.input(i)) {
            sources.append(QJsonObject{{"id", id},
                                       {"name", names[i]},
                                       {"inputChannels", channels(i)},
                                       {"gain", double(laneGain(data, lane))},
                                       {"mute", data.values[graph::lanes[lane].mute] != 0}});
            for (int o = 0; o < routing.size(); ++o)
                if (!routing.input(o) && routing.channel(o)) {
                    const float gain = pathGain(data, lane, graph::ports[o].lane);
                    if (gain > 0)
                        routes.append(QJsonObject{
                            {"sourceId", id}, {"outputId", QString("port-%1").arg(o + 1)}, {"gain", double(gain)}});
                }
        } else
            outputs.append(QJsonObject{{"id", id},
                                       {"name", names[i]},
                                       {"outputChannels", channels(i)},
                                       {"gain", double(outputGain(data, lane))}});
    }
}

// Server started by the language: Windows gives the process of the command line that launched it.
static int serverOf(qint64 language)
{
    const auto snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snapshot == INVALID_HANDLE_VALUE)
        return 0;
    QHash<quint32, quint32> parents;
    QList<quint32> servers;
    PROCESSENTRY32W entry{};
    entry.dwSize = sizeof entry;
    for (bool more = Process32FirstW(snapshot, &entry); more; more = Process32NextW(snapshot, &entry)) {
        parents.insert(entry.th32ProcessID, entry.th32ParentProcessID);
        if (QString::fromWCharArray(entry.szExeFile).compare("scsynth.exe", Qt::CaseInsensitive) == 0)
            servers << entry.th32ProcessID;
    }
    CloseHandle(snapshot);
    for (const auto server : std::as_const(servers)) {
        auto from = server;
        for (int depth = 0; depth < 4 && parents.contains(from); ++depth)
            if ((from = parents[from]) == quint32(language))
                return int(server);
    }
    return 0;
}

struct Window : PortableWindow
{
    Mixer::Surface *surface;
    // The file-reader path is independent of controller I/O.
    std::unique_ptr<Mixer::FaustControls> nativeControls;
    std::unique_ptr<ScEngine> sc;
    std::unique_ptr<Mixer::ScDesk> desk;
    // Closed with the console, even by a crash: SuperCollider goes with it and gives the driver back.
    HANDLE job = nullptr;
    static QString folder() { return QCoreApplication::applicationDirPath() + "/supercollider"; }
    // One file per model: its name and its steps, which stay the same when a value changes.
    static QString choices(const QString &kind = "controleurs")
    {
        QCryptographicHash model(QCryptographicHash::Sha256);
        model.addData(QByteArray::fromHex(displayNameHex));
        for (const QJsonValue lane : hexJson(graphJsonHex)["lanes"].toArray()) {
            model.addData(lane["id"].toString().toUtf8());
            for (const QJsonValue op : lane["ops"].toArray())
                model.addData(op["id"].toString().toUtf8());
        }
        return QFileInfo(journalPath()).absolutePath() + "/" + kind + "-" + model.result().toHex().left(12) + ".json";
    }
    // Engines of the maquette; ports and map of this computer when they were changed here for the same model.
    static QJsonObject controllers(const QJsonObject &saved)
    {
        QFile file(choices());
        const auto kept = file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
        const bool mine = !syntheticTest && kept["layout"] == saved;
        auto control = mine ? kept["control"].toObject() : saved;
        control["engines"] = saved["engines"];
        // The maquette offers the MIDI device; this computer may do without.
        control["offered"] = saved["device"].toBool();
        if (!saved["device"].toBool())
            control.remove("device");
        return control;
    }
    void play(bool start)
    {
        if (!start)
            return sc->stop();
        QSettings driver_("HKEY_LOCAL_MACHINE\\SOFTWARE\\ASIO\\" + devices->currentText(), QSettings::NativeFormat);
        ScEngine::Setup setup;
        setup.language = folder() + "/sclang.exe";
        setup.script = folder() + "/portable";
        setup.classes = folder() + "/SCClassLibrary";
        setup.state = QFileInfo(journalPath()).absolutePath();
        setup.device = "ASIO : " + driver_.value("Description", devices->currentText()).toString();
        setup.buffer = panel->bufferSize->value();
        for (int input = 1; input >= 0; --input)
            for (int c = 0; c < (input ? graph::inputCount : graph::outputCount); ++c)
                (input ? setup.inputs : setup.outputs) << driver.routing.physical(input != 0, c);
        sc->start(setup);
        if (const auto process = OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, FALSE, DWORD(sc->pid()))) {
            AssignProcessToJobObject(job, process);
            CloseHandle(process);
        }
    }
    static QString helper() { return QCoreApplication::applicationDirPath() + "/midi/midi-device.exe"; }
    void link(const QJsonObject &saved)
    {
        // Older programs show at most 31 characters of a port.
        const auto name = QString::fromUtf8(QByteArray::fromHex(displayNameHex)).simplified().left(31);
        job = CreateJobObjectW(nullptr, nullptr);
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits);
        sc = std::make_unique<ScEngine>();
        auto initial = [] {
            std::vector<float> values;
            for (int i = 0; i < graph::valueCount; ++i)
                values.push_back(graph::values[i].initial);
            return values;
        };
        desk = std::make_unique<Mixer::ScDesk>(
            *sc, *surface, initial(), valueIndex, [this](int i) { return driver.data.values[i]; },
            [this](int i, float value) { driver.data.values.at(i) = value; });
        const auto moved = sc->changed;
        sc->changed = [this, moved](int index, float value) {
            moved(index, value);
            timox.edited();
        };
        sc->log = [](const QString &line) { journal("SuperCollider · " + line); };
        sc->ready = [this, initial](int) {
            desk->started(initial());
            timox.follow(serverOf(sc->pid()), "scsynth.exe");
            settled({}, true, "SuperCollider joue · 48 kHz · " + devices->currentText());
        };
        sc->ended = [this](const QString &error) {
            desk->stopped();
            settled(error, false, {});
        };
        sc->measured = [this](int rank, const std::vector<double> &values) {
            StereoProbe::Frame frame;
            static_assert(sizeof frame == 40 * sizeof(double));
            if (values.size() < 40 || rank < 0 || rank >= graph::laneCount + graph::pointCount)
                return;
            std::memcpy(&frame, values.data(), sizeof frame);
            rank < graph::laneCount ? surface->feed(rank, frame) : surface->feedPoint(rank - graph::laneCount, frame);
        };
        surface->controlPanel()->changed = [this, saved, name](const QJsonObject &control) {
            QSaveFile file(choices());
            const auto bytes = QJsonDocument(QJsonObject{{"layout", saved}, {"control", control}}).toJson();
            if (!file.open(QIODevice::WriteOnly) || file.write(bytes) < 0 || !file.commit())
                surface->controlPanel()->notice("Contrôleurs non enregistrés · " + file.errorString());
            desk->configured();
            desk->present(helper(), name);
        };
        desk->midiDevice().log = [](const QString &line) { journal("Périphérique MIDI · " + line); };
        // The checks run it themselves (testDevice).
        if (!syntheticTest)
            desk->present(helper(), name);
        // Files and loops chosen on this computer, by lane.
        const auto kept = [] {
            QFile file(choices("fichiers"));
            return !syntheticTest && file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object()
                                                                    : QJsonObject();
        }();
        for (auto one = surface->files.cbegin(); one != surface->files.cend(); ++one) {
            const auto saved = kept[QString::fromUtf8(graph::lanes[one.key()].id)].toObject();
            if (saved.isEmpty())
                continue;
            one.value()->setLoop(saved["loop"].toBool());
            one.value()->setFile(saved["path"].toString());
        }
        desk->filed = [this] {
            QJsonObject all;
            for (auto one = surface->files.cbegin(); one != surface->files.cend(); ++one)
                all[QString::fromUtf8(graph::lanes[one.key()].id)]
                    = QJsonObject{{"path", one.value()->file()}, {"loop", one.value()->loops()}};
            QSaveFile file(choices("fichiers"));
            if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(all).toJson()) < 0 || !file.commit())
                journal("Fichiers non enregistrés · " + file.errorString());
        };
        panel->inputless = !surface->files.isEmpty();
        external = [this](bool start) { play(start); };
        // The server opens ASIO itself; the WASAPI path belongs to the compiled engine.
        devices->removeItem(devices->findData(QStringLiteral("wasapi")));
    }
    ~Window() override
    {
        external = {};
        desk.reset();
        sc.reset();
        if (job)
            CloseHandle(job);
    }
    void resetMeters() override { surface->resetMeters(); }
    Window(Factory make, const QString &variant)
        : PortableWindow(make, variant, modelName, portNames(), modelPorts)
    {
        setWindowTitle(QString::fromUtf8(modelName) + "  |  SCMixer");
        resize(Mixer::portableWindow);
        setStyleSheet(Mixer::style());
        Mixer::Options options;
        options.layout = hexJson(layoutJsonHex).object();
        options.graph = hexJson(graphJsonHex).object();
        options.modelName = QString::fromUtf8(QByteArray::fromHex(displayNameHex));
        options.sourceVersion = QString::fromUtf8(sourceScmixerVersion);
        options.eqContract = hexJson(eqContractJsonHex).object();
        options.bind = [this](const QString &key) -> std::atomic<float> * {
            const int i = valueIndex(key);
            return i < 0 ? nullptr : &driver.data.values.at(i);
        };
        options.device = panel;
        const auto base = options.layout.value("interface")["control"].toObject();
        const bool controlled = !base["engines"].toArray().isEmpty();
        const auto laneList = options.graph["lanes"].toArray();
        // SuperCollider reads the audio files, as in SCMixer.
        const bool reads = std::any_of(laneList.begin(), laneList.end(),
                                       [](const QJsonValue &lane) { return lane.toObject().contains("file"); });
        if (controlled || reads) {
            auto ui = options.layout["interface"].toObject();
            ui["control"] = controllers(base);
            options.layout["interface"] = ui;
            options.control = [](const QJsonObject &) { };
        }
        surface = new Mixer::Surface(
            [this] {
                timox.edited();
                if (desk)
                    desk->sync();
            },
            options);
        if (reads)
            link(base);
        else if (controlled) {
            nativeControls = std::make_unique<Mixer::FaustControls>(*surface->controlPanel(), options.bind, helper(),
                options.modelName.simplified().left(31));
            surface->valuesEdited = [this](const QStringList &keys) { nativeControls->edited(keys); };
            surface->controlPanel()->changed = [this, base](const QJsonObject &control) {
                QSaveFile file(choices());
                const auto bytes = QJsonDocument(QJsonObject{{"layout", base}, {"control", control}}).toJson();
                if (!file.open(QIODevice::WriteOnly) || file.write(bytes) < 0 || !file.commit())
                    surface->controlPanel()->notice(file.errorString());
                nativeControls->configure();
            };
            if (!syntheticTest) nativeControls->configure();
        }
        // Nothing plays before the driver is chosen: the portable opens on its settings.
        surface->tabWidget()->setCurrentIndex(surface->configurationTab());
        for (int i = 0; i < driver.routing.size(); i++) {
            auto title = [this, i] {
                // A lane shows the channels of its first port.
                const int lane = graph::ports[i].lane;
                for (int j = 0; j < i; ++j)
                    if (graph::ports[j].lane == lane)
                        return;
                surface->pair(lane, panel->pairs[i]->currentText());
            };
            title();
            connect(panel->pairs[i], &QComboBox::currentIndexChanged, surface, title);
        }
        root->insertWidget(root->indexOf(state), surface);
    }
    void refreshControllers() override
    {
        if (nativeControls) nativeControls->refreshMidi();
    }
    void updateMeters() override
    {
        for (int i = 0; i < graph::laneCount; i++)
            surface->feed(i, driver.data.frame[i]);
        for (int i = 0; i < graph::pointCount; i++)
            surface->feedPoint(i, driver.data.point[i]);
    }
};

// Logical output channels written by the output lanes: the smoke test reads all of them, since a model may route
// its sources to Cue only.
static std::vector<int> routedOutputs()
{
    std::vector<int> outputs;
    for (int l = 0; l < graph::laneCount; ++l)
        if (graph::lanes[l].kind == graph::Output)
            for (int s = graph::lanes[l].sends; s < graph::lanes[l].sends + graph::lanes[l].sendCount; ++s)
                for (int c = 0; graph::sends[s].physical >= 0 && c < graph::sends[s].width; ++c)
                    outputs.push_back(graph::sends[s].physical + c);
    return outputs;
}
// First source that reaches an output by its direct stereo send: its fader acts on that output (a send to a bus is
// taken before the Mix volume, as in SCMixer). Returns the source lane and the logical output, or -1.
static std::pair<int, int> faderRoute()
{
    for (int l = 0; l < graph::laneCount; ++l) {
        // An audio file is silent here: SuperCollider alone reads it.
        if (graph::lanes[l].kind != graph::Source || graph::inputChannels[graph::lanes[l].inputs] < 0)
            continue;
        for (int s = graph::lanes[l].sends; s < graph::lanes[l].sends + graph::lanes[l].sendCount; ++s) {
            const auto &send = graph::sends[s];
            if (send.lane < 0 || send.map >= 0 || graph::lanes[send.lane].kind != graph::Output)
                continue;
            const auto &target = graph::lanes[send.lane];
            for (int t = target.sends; t < target.sends + target.sendCount; ++t)
                if (graph::sends[t].physical >= 0)
                    return {l, graph::sends[t].physical};
        }
    }
    return {-1, -1};
}
// Audible state for the synthetic checks, whatever the saved model: lanes, sends, Mix and output faders open.
static void audible(Data &data)
{
    for (int l = 0; l < graph::laneCount; ++l) {
        data.values.at(graph::lanes[l].mute) = 0;
        for (int s = graph::lanes[l].sends; s < graph::lanes[l].sends + graph::lanes[l].sendCount; ++s) {
            data.values.at(graph::sends[s].mute) = 0;
            data.values.at(graph::sends[s].gain) = 1;
        }
    }
    for (int i = 0; i < graph::opCount; ++i)
        for (const char *name : {"volume", "mixVolume"})
            if (const int k = graph::Values::find(i, name); k >= 0)
                data.values.at(k) = 1;
    for (int i = 0; i < graph::opCount; ++i)
        if (graph::ops[i].kind == graph::Mix)
            data.values.at(graph::ops[i].b) = 0;
}
// Exercise the real DSP, the first fader and every probe in the Windows executable.
static bool testAudio(Window &w, Audio &audio, bool benchmark, const QString &variant)
{
    auto &data = w.driver.data;
    // The bricks have no moc: they are found by object name.
    QList<Mixer::ValueControl *> faders;
    for (auto *widget : w.surface->findChildren<QWidget *>("brick-fader"))
        faders.append(static_cast<Mixer::ValueControl *>(widget));
    const auto [source, routed] = faderRoute();
    const auto level = std::find_if(faders.cbegin(), faders.cend(), [source](const auto *fader) {
        return fader->property("mixerStrip").toInt() == source
            && fader->property("mixerKey").toString().endsWith(":volume");
    });
    // Without a direct route from a source to an output, only the probes and the output signal are qualified.
    const bool route = source >= 0 && level != faders.cend();
    // With the fader's route, its output; otherwise every routed output.
    const auto measured = route ? std::vector<int>{routed} : routedOutputs();
    if (measured.empty())
        return false;
    const double initialLevel = route ? (*level)->value() : 0;
    static float source_[graph::inputCount ? graph::inputCount : 1][64],
        in[graph::inputCount ? graph::inputCount : 1][64], output[graph::outputCount ? graph::outputCount : 1][64];
    for (int c = 0; c < graph::inputCount; ++c)
        for (int n = 0; n < 64; ++n)
            source_[c][n] = .08f * std::sin(2 * M_PI * (c % 8 + 1) * n / 64.);
    // Measure the actual packaged Audio implementation, including its probes. This is not a device callback.
    const int warmup = benchmark ? 750 : 100;
    constexpr int measuredBlocks = 4500;
    constexpr double deadlineNs = 64.0 * 1000000000.0 / 48000.0;
    QJsonArray measurements;
    struct Result { double energy; bool published; };
    auto render = [&](const char *scenario, bool moving = false) {
        data.pending = false;
        std::vector<qint64> times;
        if (benchmark)
            times.reserve(measuredBlocks);
        bool published = false;
        QElapsedTimer clock;
        const int blocks = warmup + (benchmark ? measuredBlocks : 0);
        for (int block = 0; block < blocks; ++block) {
            std::memcpy(in, source_, sizeof in);
            if (moving) {
                const int phase = block % 128;
                const double position = (phase <= 64 ? phase : 128 - phase) / 64.0;
                (*level)->setValueNotify((*level)->range().fromUnit(position));
            }
            if (benchmark && block >= warmup)
                clock.start();
            audio.process(in, output, 0, 64);
            if (benchmark && block >= warmup)
                times.push_back(clock.nsecsElapsed());
            if (benchmark && data.pending) {
                // Simulate the existing event consumer between blocks, outside the measured interval.
                published = true;
                w.updateMeters();
                data.pending = false;
            }
        }
        if (benchmark) {
            // Preserve acquisition order before sorting the timings for statistics.
            QJsonArray blockTimes;
            for (const qint64 ns : times)
                blockTimes.append(double(ns));
            std::sort(times.begin(), times.end());
            auto percentile = [&](double proportion) {
                return double(times[size_t(std::ceil(times.size() * proportion)) - 1]);
            };
            const double total = std::accumulate(times.begin(), times.end(), 0.0);
            measurements.append(QJsonObject{
                {"scenario", QString::fromLatin1(scenario)}, {"blocks", measuredBlocks},
                {"blockTimesNs", blockTimes},
                {"meanNs", total / measuredBlocks}, {"p50Ns", percentile(.5)}, {"p99Ns", percentile(.99)},
                {"p999Ns", percentile(.999)}, {"maxNs", double(times.back())},
                {"overBudget", int(std::count_if(times.begin(), times.end(), [](qint64 ns) { return ns > deadlineNs; }))}});
        }
        double energy = 0;
        for (const int out : measured)
            for (float sample : output[out])
                energy += sample * sample;
        return Result{energy, benchmark ? published : data.pending.load()};
    };
    if (benchmark)
        render("saved");
    audible(data);
    if (route)
        (*level)->setValueNotify((*level)->range().max);
    const auto fullResult = render("open");
    const double full = fullResult.energy;
    const bool received = fullResult.published && std::all_of(std::begin(data.frame), std::end(data.frame), [](const auto &f) {
                              return std::isfinite(f.left) && std::isfinite(f.right);
                          });
    w.updateMeters();
    double reduced = full;
    if (route) {
        (*level)->setValueNotify((*level)->range().min);
        reduced = render("fader-min").energy;
        if (benchmark)
            render("fader-motion", true);
        (*level)->setValueNotify(initialLevel);
    }
    // Without any physical input, the sources are audio files, silent here: SuperCollider reads them (testEngine).
    const bool linked = route ? std::abs(full - reduced) > 1e-8 : full > 0 || !graph::inputCount;
    data.values.reset();
    data.pending = false;
    QFile report("audio-test.txt");
    if (!report.open(QIODevice::WriteOnly | QIODevice::Text))
        return false;
    QTextStream log(&report);
    log << "Lane probes published: " << (received ? graph::laneCount : 0) << '\n';
    if (route)
        log << "Output energy with the fader of " << graph::lanes[source].name << " at maximum: " << full << '\n'
            << "Output energy with that fader at minimum: " << reduced << '\n';
    else
        log << "No direct route from a source to an output: fader not qualified. Output energy: " << full << '\n';
    if (benchmark) {
        auto digest = [](const QString &name) {
            QFile file(QCoreApplication::applicationDirPath() + "/" + name);
            QCryptographicHash hash(QCryptographicHash::Sha256);
            return file.open(QIODevice::ReadOnly) && hash.addData(&file) ? QString::fromLatin1(hash.result().toHex()) : QString();
        };
        const auto modelDigest = digest("model.json");
        const auto optionsDigest = digest("compile-options.json");
        const auto audioDigest = digest("mix-" + variant.toLower() + ".dll");
        if (modelDigest.isEmpty() || optionsDigest.isEmpty() || audioDigest.isEmpty()) {
            std::fputs("Audio benchmark: artefact ou manifeste de compilation absent.\n", stderr);
            return false;
        }
        QFile result("benchmark-audio.json");
        if (!result.open(QIODevice::WriteOnly | QIODevice::Text))
            return false;
        const QJsonObject payload{
            {"format", "scmixer.benchmark.audio.v1"},
            {"modelSha256", modelDigest}, {"compileOptionsSha256", optionsDigest}, {"audioSha256", audioDigest},
            {"hostOs", QSysInfo::prettyProductName()}, {"hostArchitecture", QSysInfo::currentCpuArchitecture()},
            {"hostCpu", QString::fromLocal8Bit(qgetenv("PROCESSOR_IDENTIFIER"))},
            {"engine", "Faust"}, {"cpuProfile", variant}, {"sampleRate", 48000}, {"blockFrames", 64},
            {"warmupBlocks", warmup}, {"blockBudgetNs", deadlineNs}, {"scope", "synthetic-audio-process"},
            {"scenarios", measurements}};
        const auto bytes = QJsonDocument(payload).toJson();
        if (result.write(bytes) != bytes.size() || !result.flush())
            return false;
    }
    return received && linked;
}

// The embedded SuperCollider without a driver: the class library compiles, the player is read and tells the console
// that the device is missing. A machine with a default device plays instead.
static bool testEngine(Window &w)
{
    QString failure;
    bool played = false, over = false;
    const auto ready = w.sc->ready;
    const auto ended = w.sc->ended;
    w.sc->ready = [&](int buffer) {
        played = true;
        ready(buffer);
        QTimer::singleShot(2000, &w, [&] { w.sc->stop(); });
    };
    w.sc->ended = [&](const QString &error) {
        failure = error;
        over = true;
        ended(error);
    };
    w.play(true);
    QElapsedTimer clock;
    clock.start();
    while (!over && clock.elapsed() < 70000)
        QCoreApplication::processEvents(QEventLoop::WaitForMoreEvents, 100);
    w.sc->ready = ready;
    w.sc->ended = ended;
    QFile report("engine-test.txt");
    if (report.open(QIODevice::WriteOnly | QIODevice::Text))
        report.write(QString("SuperCollider: %1 in %2 ms · %3\n").arg(played ? "played" : "no device")
                         .arg(clock.elapsed()).arg(failure).toUtf8());
    return over && (played ? failure.isEmpty() : failure.contains("ériphérique audio") && clock.elapsed() < 40000);
}
// The program of the MIDI device answers: there, or absent with its reason. It never blocks the console.
static bool testDevice()
{
    if (!QFileInfo::exists(Window::helper()))
        return false;
    MidiDevice device;
    QString answer;
    bool there = false;
    QStringList lines;
    device.log = [&](const QString &line) { lines << line; };
    device.state = [&](const QString &text, bool present) {
        answer = text;
        there = present;
    };
    device.start(Window::helper(), "SCMixer essai");
    QElapsedTimer clock;
    clock.start();
    while (clock.elapsed() < 25000 && !there && !answer.startsWith("Pas de"))
        QCoreApplication::processEvents(QEventLoop::WaitForMoreEvents, 100);
    QFile report("device-test.txt");
    if (report.open(QIODevice::WriteOnly | QIODevice::Text))
        report.write(QString("MIDI device: %1 · %2 ms · %3\n").arg(answer).arg(clock.elapsed()).arg(lines.join(" | ")).toUtf8());
    // The program itself must have answered.
    return lines.size() >= 2 && lines[0].startsWith("port ") && (there || lines[1].startsWith("absent "));
}
int test(Window &w, bool verifyAudio, bool benchmark, const QString &variant)
{
    if (benchmark && (w.sc || QCoreApplication::arguments().contains("--engine")
                      || QCoreApplication::arguments().contains("--midi-device"))) {
        std::fputs("Audio benchmark: ce modèle doit utiliser exclusivement Faust.\n", stderr);
        return 37;
    }
    if (QCoreApplication::arguments().contains("--midi-device"))
        return testDevice() ? 0 : 35;
    if (w.sc && QCoreApplication::arguments().contains("--engine"))
        return testEngine(w) ? 0 : 34;
    QApplication::processEvents();
    if (QCoreApplication::arguments().contains("--test-controllers")
        && !Mixer::FaustControls::testControllers(*w.surface, [&w](const QString &key) -> std::atomic<float> * {
            const int i = valueIndex(key);
            return i < 0 ? nullptr : &w.driver.data.values.at(i);
        })) {
        std::fputs("MIDI/OSC: contrat des commandes Faust non validé\n", stderr);
        return 39;
    }
    if (w.nativeControls && !w.nativeControls->testOsc()) {
        std::fputs("OSC: commande Faust non appliquée\n", stderr);
        return 38;
    }
    if (!w.surface->coversControls() || w.surface->window() != &w || !w.rect().contains(w.surface->geometry())) {
        std::fputs("Mixer: command coverage or window layout incorrect\n", stderr);
        return 29;
    }
    auto &d = w.driver;
    auto &t = w.timox;
    if (!w.panel->apply(d.routing).isEmpty())
        return 21;
    d.routing = defaultRouting();
    if (d.prepare() != d.routing.count(true) + d.routing.count())
        return 30;
    {
        auto audio = w.factory(&d.data);
        if (!audio)
            return 2;
        static float inputs[Driver::ins][64]{}, outputs[Driver::outs ? Driver::outs : 1][64]{};
        inputs[0][0] = 0.1f;
        audio->process(inputs, outputs, 0, 64);
        const bool signal = !(verifyAudio || benchmark) || testAudio(w, *audio, benchmark, variant);
        audio->destroy();
        if (!signal) {
            std::fputs("Audio: fader binding or lane probe validation failed\n", stderr);
            return 32;
        }
        for (auto &channel : outputs)
            for (float sample : channel)
                if (!std::isfinite(sample))
                    return 31;
    }
    t.active = true;
    QJsonObject state{
        {"engine",
         QJsonObject{{"physicalDriverId", "test"}, {"sampleRate", 48000}, {"bufferFrames", 256}, {"state", "running"}}},
        {"physicalDrivers", QJsonArray{QJsonObject{{"id", "test"}, {"name", "SSL test"}}}}};
    if (t.inspect(state, false).isEmpty() || !t.description.contains("SSL test"))
        return 14;
    QJsonArray inputs, outputs;
    for (int i = 0; i < d.routing.size(); i++)
        for (int j = 0; j < d.routing.width(i); j++)
            (d.routing.input(i) ? inputs : outputs).append(d.routing.channel(i) + j);
    auto attached = [&] {
        QJsonObject client{
            {"pid", t.pid}, {"processStart", "1234"}, {"inputChannels", inputs}, {"outputChannels", outputs}};
        state["virtualDrivers"] = QJsonArray{QJsonObject{{"id", "TimoxVasio"}, {"clients", QJsonArray{client}}}};
    };
    attached();
    if (!t.inspect(state, false).isEmpty() || t.inspect(state, true).isEmpty())
        return 15;
    auto payload = t.report();
    int inputPorts = 0;
    for (int i = 0; i < d.routing.size(); ++i)
        inputPorts += d.routing.input(i);
    if (payload["displayName"] != modelName || !w.windowTitle().contains(modelName))
        return 30;
    if (payload["sources"].toArray().size() != inputPorts
        || payload["outputs"].toArray().size() != d.routing.size() - inputPorts
        || (inputPorts && payload["routes"].toArray().isEmpty()))
        return 16;
    auto stale = payload;
    stale["revision"] = t.revision + 1;
    if (!Timox::handshake().subprotocols().contains("vasio.api.v1") || t.matches({stale}) || !t.matches({payload}))
        return 19;
    auto rejected = payload;
    rejected["error"] = QJsonObject{{"code", "INVALID_CLIENT_ROUTING"}, {"message", "test refus"}};
    state["clientRoutingErrors"] = QJsonArray{rejected};
    if (!t.inspect(state, true).contains("test refus") || t.retry->isHidden())
        return 20;
    state["clientRoutingErrors"] = QJsonArray{stale};
    state["clientRoutings"] = QJsonArray{payload};
    if (!t.inspect(state, true).isEmpty())
        return 17;
    auto wrong = payload;
    wrong["outputs"] = QJsonArray{};
    state["clientRoutings"] = QJsonArray{wrong};
    if (t.inspect(state, true).isEmpty())
        return 29;
    t.managing = true;
    if (!t.report()["manageInputs"].toBool())
        return 33;
    t.reset();
    if (t.report().contains("manageInputs") || !testPublish(t, inputs, outputs))
        return 28;
    t.active = true;
    t.start = "1234";
    state.remove("clientRoutingErrors");
    // A closed channel of the client is reported.
    inputs.isEmpty() ? outputs.removeLast() : inputs.removeLast();
    attached();
    state["clientRoutings"] = QJsonArray{t.report()};
    if (t.inspect(state, true).isEmpty())
        return 18;
    t.reset();
    for (int i = 0; i < graph::valueCount; i++)
        if (d.data.values[i] != graph::values[i].initial)
            return 13;
    // Exercise both halves of the driver's float32 buffers without hardware, from an audible state.
    audible(d.data);
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    const int channels = d.prepare();
    static float pages[Driver::ins + Driver::outs][256];
    for (int c = 0; c < channels; c++) {
        d.format[c] = 19;
        d.buffers[c].page[0] = d.buffers[c].page[1] = pages[c];
    }
    d.frames = 256;
    Driver::current = &d;
    auto play = [&] {
        for (int n = 0; n < 100; n++) {
            for (int c = 0; c < channels; c++)
                if (d.buffers[c].input)
                    for (int j = 0; j < 256; j++)
                        pages[c][j] = .02f * std::sin(2 * M_PI * j / 32);
            d.callbacks.swap(n % 2, 0);
            QCoreApplication::processEvents();
        }
    };
    play();
    double energy = 0;
    for (const int out : routedOutputs()) {
        const int slot = d.slot[Driver::ins + out];
        for (int j = 0; j < 256; ++j) {
            if (!std::isfinite(pages[slot][j]))
                return 3;
            energy += pages[slot][j] * pages[slot][j];
        }
    }
    if (!(energy > 0) && graph::inputCount)
        return 4;
    d.close();
    // A restart must never leak even one sample through a muted lane.
    for (int l = 0; l < graph::laneCount; ++l)
        d.data.values.at(graph::lanes[l].mute) = 1;
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    Driver::current = &d;
    d.callbacks.swap(0, 0);
    for (int c = 0; c < channels; c++)
        if (!d.buffers[c].input)
            for (int j = 0; j < 256; ++j)
                if (pages[c][j] != 0)
                    return 10;
    d.close();
    d.data.values.reset();
    if (!Driver::supported(480, 480, 480, 0) || Driver::supported(256, 480, 480, 0)
        || !Driver::supported(512, 64, 2048, 8) || Driver::supported(513, 64, 2048, 8))
        return 23;
    PortRouting other({{2, true}, {1, true}, {2, false}}, {5, 7, 3});
    if (other.count(true) != 3 || other.last() != 4 || other.last(true) != 7 || other.overlap(true)
        || other.physical(true, 2) != 7 || other.physical(false, 1) != 4)
        return 24;
    other.first[1] = 6;
    if (!other.overlap(true))
        return 24;
    // Exercise the same interleaved path as the WASAPI callback without opening a device. A model made of audio files only
    // is played by SuperCollider, never by this path.
    if (graph::inputCount) {
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    w.wasapi.captureChannels = d.routing.last(true);
    w.wasapi.renderChannels = d.routing.last();
    std::vector<float> capture(size_t(80) * w.wasapi.captureChannels, .25f),
        render(size_t(80) * w.wasapi.renderChannels, 0.f);
    w.wasapi.render(capture.data(), render.data(), 80);
    for (float sample : render)
        if (!std::isfinite(sample))
            return 30;
    w.wasapi.close();
    d.filled = 0;
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    d.issue = 0;
    // The first channel that a source reads: channel 1 may be nobody's.
    capture[d.routing.physical(true, 0) - 1] = std::numeric_limits<float>::quiet_NaN();
    w.wasapi.render(capture.data(), render.data(), 1);
    const int issue = d.issue.exchange(0);
    if (!std::isfinite(render[0]) || issue != 8) {
        std::fprintf(stderr, "WASAPI invalid sample test: sample=%g, issue=%d\n", double(render[0]), issue);
        return 31;
    }
    w.wasapi.close();
    }
    if (!w.grab().save("console.png"))
        return 7;
    // Test a missing driver without instantiating any registered device.
    if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED)))
        return 8;
    auto error = d.open(QUuid{}, w.factory, (HWND)w.winId());
    CoUninitialize();
    QFile log(journalPath());
    if (!log.open(QIODevice::ReadOnly) || !log.readAll().contains("HRESULT"))
        return 19;
    if (!error.contains("HRESULT") || d.asio || d.audio)
        return 9;
    return 0;
}
int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    bool check = app.arguments().contains("--test");
    app.setApplicationName("Mix");
    syntheticTest = check;
    journal("Ouverture " + QString::fromUtf8(modelName));
    const bool generic = app.arguments().contains("--generic");
    const bool avx2 = app.arguments().contains("--avx2");
    #ifdef SCMIXER_CPU_FMA_ONLY
    const bool fma = true;
#else
    const bool fma = app.arguments().contains("--fma");
#endif
    const bool benchmarkAudio = app.arguments().contains("--benchmark-audio");
    if (benchmarkAudio && (!check || !(generic || avx2 || fma))) {
        std::fputs("--benchmark-audio exige --test et un profil CPU explicite (--generic, --fma, --avx2).\n", stderr);
        return 37;
    }
    const bool fast = __builtin_cpu_supports("fma") && __builtin_cpu_supports("avx");
    const bool contradictory = int(generic) + int(avx2) + int(fma) > 1;
    if (contradictory || (fma && !fast) || (avx2 && (!fast || !__builtin_cpu_supports("avx2")))) {
        const QString error = contradictory ? QStringLiteral("Options CPU incompatibles.")
                              : avx2 ? QStringLiteral("Ce processeur ne prend pas en charge AVX2 et FMA.")
                                     : QStringLiteral("Ce processeur ne prend pas en charge FMA et AVX.");
        journal(error);
        std::fprintf(stderr, "%s\n", qPrintable(error));
        if (!check)
            QMessageBox::critical(nullptr, "DSP", error);
        return 36;
    }
    const QString variant = avx2 ? "AVX2" : fast && !generic ? "FMA" : "x64";
    QLibrary lib(app.applicationDirPath() + "/mix-" + variant.toLower() + ".dll");
    journal("Chargement " + lib.fileName());
    auto factory = reinterpret_cast<Factory>(lib.resolve("createAudioFrames"));
    if (!factory) {
        journal(lib.errorString());
        if (!check)
            QMessageBox::critical(nullptr, "DSP", lib.errorString());
        return 1;
    }
    Window w(factory, variant);
    w.show();
    if (check)
        return test(w, app.arguments().contains("--verify-audio"), benchmarkAudio, variant);
    return app.exec();
}

