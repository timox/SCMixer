// SPDX-License-Identifier: GPL-3.0-or-later
// Portable console of a SCMixer model: the window, the surface built from the graph and the --test checks run by
// the build on Windows.
#include "PortableWindow.h"
#include "Model.h"
#include "DevicePanel.h"
#include "Timox.h"
#include "TestPublish.h"
#include "TestAsio.h"
#include <QtWidgets>
#include <QCryptographicHash>
#include <QWinEventNotifier>
#include <QSysInfo>
#include <QScopeGuard>
#include <cstdio>
#include <limits>
#include <numeric>
#include "FaustFiles.h"
#include "FaustControls.h"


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

struct Window : PortableWindow
{
    Mixer::Surface *surface;
    std::unique_ptr<Mixer::FaustControls> nativeControls;
    std::unique_ptr<Mixer::FaustFiles> files;
    // One file per model: its name and its steps, which stay the same when a value changes.
    static QString choices(const QString &kind = "controleurs")
    {
        QCryptographicHash model(QCryptographicHash::Sha256);
        model.addData(QByteArray::fromHex(displayNameHex));
        for (const QJsonValue lane : hexJson(graphJsonHex)["lanes"].toArray()) {
            model.addData(lane["id"].toString().toUtf8());
            for (const QJsonValue op : lane["ops"].toArray())
                if (op["id"] != lane["sourceId"].toString()+"#file")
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
    static QString helper() { return QCoreApplication::applicationDirPath() + "/midi/midi-device.exe"; }
    ~Window() override
    {
        audioChanged={};audioSettled={};
        if (files) files->shutdown();
        thread.quit();thread.wait();
        files.reset();
    }
    void resetMeters() override { surface->resetMeters(); }
    Window(Factory make, FilePreparationFactory preparation, const QString &variant)
        : PortableWindow(make, variant, modelName, portNames(), modelPorts)
    {
        // Compiled topology is the authority for both device selection and routing.
        panel->inputless=graph::inputCount==0;
        setWindowTitle(QString::fromUtf8(modelName) + "  |  SCMixer");
        resize(Mixer::portableWindow);
        setStyleSheet(Mixer::style());
        Mixer::Options options;
        options.layout = hexJson(layoutJsonHex).object();
        options.graph = hexJson(graphJsonHex).object();
        options.parameterSlots = hexJson(parameterSlotsJsonHex).array();
        options.modelName = QString::fromUtf8(QByteArray::fromHex(displayNameHex));
        options.sourceVersion = QString::fromUtf8(sourceScmixerVersion);
        options.eqContract = hexJson(eqContractJsonHex).object();
        options.bind = [this](const QString &key) -> std::atomic<float> * {
            const int i = valueIndex(key);
            return i < 0 ? nullptr : &driver.data.values.at(i);
        };
        options.device = configuration;
        const auto base = options.layout.value("interface")["control"].toObject();
        const bool controlled = !base["engines"].toArray().isEmpty();
        const auto laneList = options.graph["lanes"].toArray();
        // File sources use the same native Faust engine as the rest of the graph.
        const bool reads = std::any_of(laneList.begin(), laneList.end(),
                                       [](const QJsonValue &lane) {
                                           if (lane.toObject().contains("file")) return true;
                                           const auto ops=lane["ops"].toArray();
                                           return std::any_of(ops.begin(),ops.end(),[](const QJsonValue &op) {return op["kind"]=="laneFile";});
                                       });
        if (controlled || reads) {
            auto ui = options.layout["interface"].toObject();
            ui["control"] = controllers(base);
            options.layout["interface"] = ui;
            options.control = [](const QJsonObject &) { };
        }
        surface = new Mixer::Surface(
            [this] {
                timox.edited();

            },
            options);
        surface->setParent(this);
#if SCMIXER_LINK_FILES
        for(auto *widget:surface->findChildren<QWidget*>())
            if(auto *player=dynamic_cast<LinkPlayer*>(widget))player->beatGrid->setReference(hexJson(filePlayerSheetHex).object());
#endif
        if (controlled) {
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
        if constexpr (graph::fileCount>0) {
            QFile file(choices("fichiers"));
            const auto kept=!syntheticTest && file.open(QIODevice::ReadOnly)
                ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
            files=std::make_unique<Mixer::FaustFiles>(*surface,driver.data,worker,
                [this] {return driver.audio!=nullptr;},preparation,options.graph,kept,[this](const QJsonObject &all) {
                    QSaveFile file(choices("fichiers"));
                    if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(all).toJson())<0 || !file.commit())
                        journal("Fichiers non enregistrés · "+file.errorString());
                });
            audioChanged=[this] {files->consume();};
            audioSettled=[this](bool active) {files->settled(active);};
        }
        // Nothing plays before the driver is chosen: the portable opens on its settings.
        showConfiguration = [this] { surface->tabWidget()->setCurrentIndex(surface->configurationTab()); };
        showConfiguration();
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
        root->addWidget(surface);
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
        if (files) files->observed();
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
            const bool publishedNow = w.driver.process(audio, in, output, 0, 64,w.driver.renderTime());
            if (benchmark && block >= warmup)
                times.push_back(clock.nsecsElapsed());
            published |= publishedNow;
            if (benchmark && publishedNow) {
                // Simulate the existing event consumer between blocks, outside the measured interval.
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
        return Result{energy, published};
    };
    if (benchmark)
        render("saved");
    audible(data);
    if (route)
        (*level)->setValueNotify((*level)->range().max);
    const auto fullResult = render("open");
    const double full = fullResult.energy;
    const bool received = fullResult.published && std::all_of(std::begin(data.frame), std::end(data.frame), [](const auto &f) {
                              return std::all_of(f.levels, f.levels + f.channels, [](double v) { return std::isfinite(v); });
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
#if SCMIXER_LINK_FILES
static bool testLinkFile(Window &w, Audio &audio)
{
    auto &d=w.driver;
    d.data.link.enable(false);
    auto *player=static_cast<LinkPlayer*>(nullptr);
    for(auto *widget:w.surface->findChildren<QWidget*>())
        if(auto *linked=dynamic_cast<LinkPlayer*>(widget)) {player=linked;break;}
    if(!player || !w.files)return false;
    d.audio=&audio;
    const auto reset=qScopeGuard([&]{d.audio=nullptr;});
    w.files->settled(true);
    // Transport remains testable when the model intentionally mutes its output.
    for(const auto &binding:w.surface->controlBindings())if(binding.control=="mute")binding.apply(1);
    float inputs[Driver::ins][64]{},outputs[Driver::outs ? Driver::outs : 1][64]{};
    int64_t time=d.renderTime();
    auto render=[&] {
        QCoreApplication::processEvents();
        QMetaObject::invokeMethod(&w.worker,[]{},Qt::BlockingQueuedConnection);
        if(d.data.pending.load(std::memory_order_acquire))w.files->observed();
        d.data.pending.store(false,std::memory_order_release);
        for(int block=0;block<50;++block) {
            audio.process(inputs,outputs,0,64,time);
            time+=1333;
        }
        w.files->consume();w.files->observed();
        d.data.pending.store(false,std::memory_order_release);
    };
    // Accepted Link commands must be reversible before any file is loaded.
    auto *sync=player->findChild<QCheckBox*>("file-link-sync");
    if(!sync || sync->isChecked())return false;
    sync->click();render();
    if(!sync->isChecked())return false;
    for(const char *name:{"file-link-leader","file-link-publish"}) {
        auto *toggle=player->findChild<QCheckBox*>(name);
        if(!toggle || toggle->isChecked())return false;
        toggle->click();render();
        if(!toggle->isChecked())return false;
        toggle->click();render();
        if(toggle->isChecked())return false;
    }
    QTemporaryDir directory;
    if(!directory.isValid())return false;
    const auto path=directory.filePath("reference.wav");
    SF_INFO info{};info.channels=2;info.samplerate=48000;info.format=SF_FORMAT_WAV|SF_FORMAT_PCM_16;
    auto *file=sf_wchar_open(reinterpret_cast<const wchar_t*>(path.utf16()),SFM_WRITE,&info);
    if(!file)return false;
    std::vector<float> pcm(48000*2);
    for(int i=0;i<48000;++i)pcm[i*2]=pcm[i*2+1]=float(.1*std::sin(i*440.*6.283185307179586/48000));
    const bool written=sf_writef_float(file,pcm.data(),48000)==48000;
    const int closed=sf_close(file);
    if(!written || closed)return false;
    player->chosen(path);
    QElapsedTimer deadline;deadline.start();
    while(player->file()!=path && deadline.elapsed()<5000) {
        QCoreApplication::processEvents(QEventLoop::AllEvents,10);
        render();
    }
    if(player->file()!=path)return false;
    auto *play=player->findChild<QPushButton*>("file-play");
    if(!play || !play->isEnabled())return false;
    play->click();render();
    if(!player->isPlaying() || !player->error().isEmpty())return false;
    for(const auto &channel:outputs)for(float sample:channel)if(!std::isfinite(sample))return false;
    play->click();render();
    bool editableGridChecked=false;
    if(w.surface->controlEditable("fileLink.gridBpm") && w.surface->controlEditable("fileLink.gridOffset")) {
        Mixer::ValueControl *bpmControl=nullptr;
        for(auto *widget:w.surface->findChildren<QWidget*>())if(auto *knob=dynamic_cast<Mixer::ValueControl*>(widget))
            if(knob->property("mixerKey").toString().startsWith(player->property("fileLaneId").toString()+":") && knob->property("mixerKey").toString().endsWith(":gridBpm"))bpmControl=knob;
        if(!bpmControl)return false;
        auto *tempo=player->beatGrid->findChild<QDoubleSpinBox*>("beat-grid-bpm");
        auto *origin=player->beatGrid->findChild<QDoubleSpinBox*>("beat-grid-origin");
        auto *apply=player->beatGrid->findChild<QPushButton*>("beat-grid-apply");
        const auto bpmKey=bpmControl->property("mixerKey").toString();
        const auto frozenIndex=valueIndex(bpmKey.left(bpmKey.lastIndexOf(':')+1)+"gridFrozen");
        if(frozenIndex<0)return false;
        if(d.data.values[frozenIndex]>0) {
            player->editing();
            if(apply->isEnabled())return false;
        } else {
        bpmControl->setValueNotify(127.5);
        if(tempo->value()!=127.5)return false;
        origin->setValue(.5);bpmControl->setValueNotify(128);
        if(apply->isEnabled() || origin->value()!=.5)return false;
        player->editing();
        if(tempo->value()!=128 || !apply->isEnabled())return false;
        QStringList observed;
        const auto controlsEdited=w.surface->valuesEdited;
        const auto restoreObserver=qScopeGuard([&]{w.surface->valuesEdited=controlsEdited;});
        w.surface->valuesEdited=[&](const QStringList &keys){observed.append(keys);if(controlsEdited)controlsEdited(keys);};
        player->beatGrid->requested(128.125,.125);render();
        const auto originKey=bpmKey.left(bpmKey.lastIndexOf(':')+1)+"gridOffset";
        if(observed!=QStringList{bpmKey,originKey})return false;
        observed.clear();
        player->beatGrid->requested(128.125,.125);render();
        if(!observed.isEmpty())return false;
        int refreshed=0;
        for(auto *widget:w.surface->findChildren<QWidget*>())if(auto *knob=dynamic_cast<Mixer::ValueControl*>(widget)) {
            if(knob->property("portableFamily")!="fileLink")continue;
            const auto key=knob->property("mixerKey").toString();
            if(!key.startsWith(player->property("fileLaneId").toString()+":"))continue;
            if(key.endsWith(":gridBpm")){if(knob->value()!=128.125)return false;++refreshed;}
            if(key.endsWith(":gridOffset")){if(knob->value()!=.125)return false;++refreshed;}
        }
        if(refreshed!=2)return false;
        editableGridChecked=true;
        }
        Mixer::Options fixed;
        fixed.graph=hexJson(graphJsonHex).object();fixed.layout=hexJson(layoutJsonHex).object();
        fixed.parameterSlots=hexJson(parameterSlotsJsonHex).array();
        auto interfaceSpec=fixed.layout["interface"].toObject();auto constants=interfaceSpec["constants"].toArray();
        constants.append("fileLink.gridBpm");interfaceSpec["constants"]=constants;fixed.layout["interface"]=interfaceSpec;
        fixed.bind=[&d](const QString &key)->std::atomic<float>* {const int index=valueIndex(key);return index<0 ? nullptr : &d.data.values.at(index);};
        auto fixedSurface=std::make_unique<Mixer::Surface>([]{},fixed);
        const auto bpmIndex=valueIndex(bpmControl->property("mixerKey").toString());
        const QJsonObject incompatible{{player->property("fileLaneId").toString(),QJsonObject{{"gridBpm",d.data.values[bpmIndex]==120 ? 121 : 120},{"gridOffset",.125}}}};
        bool refused=false;
        try {
            Mixer::FaustFiles invalid(*fixedSurface,d.data,w.worker,[]{return false;},nullptr,fixed.graph,incompatible,[](const QJsonObject&){});
        } catch(const std::runtime_error &error) {refused=QString::fromUtf8(error.what()).contains("paramètres fixés");}
        if(!refused)return false;
    }
    QSaveFile report("link-player-test.json");
    const auto proof=QJsonDocument(QJsonObject{{"format","scmixer.link-player-test.v1"},{"passed",true},
        {"editableGridChecked",editableGridChecked}}).toJson();
    if(!report.open(QIODevice::WriteOnly) || report.write(proof)!=proof.size() || !report.commit())return false;
    std::puts("Link file: exported widget, unloaded commands, PCM load, shared transport and bidirectional grid observations passed");
    return true;
}
#endif
int test(Window &w, bool verifyAudio, bool benchmark, const QString &variant)
{
    if (benchmark && (QCoreApplication::arguments().contains("--engine")
                      || QCoreApplication::arguments().contains("--midi-device"))) {
        std::fputs("Audio benchmark: ce modèle doit utiliser exclusivement Faust.\n", stderr);
        return 37;
    }
    if (QCoreApplication::arguments().contains("--midi-device"))
        return testDevice() ? 0 : 35;
    QApplication::processEvents();
    if (QCoreApplication::arguments().contains("--test-controllers")
        && !Mixer::FaustControls::testControllers(*w.surface, [&w](const QString &key) -> std::atomic<float> * {
            const int i = valueIndex(key);
            return i < 0 ? nullptr : &w.driver.data.values.at(i);
        })) {
        std::fputs("MIDI/OSC: contrat des commandes Faust non validé\n", stderr);
        return 39;
    }
    if (QCoreApplication::arguments().contains("--test-asio-capacity") && !testAsioCapacity()) {
        std::fputs("ASIO: contrat d’ouverture unique non validé\n", stderr);
        return 33;
    }
    if (!w.surface->coversControls() || w.surface->window() != &w || !w.rect().contains(w.surface->geometry())) {
        std::fputs("Mixer: command coverage or window layout incorrect\n", stderr);
        return 29;
    }
    // Qualify the actual file-insert widgets and binding path in an exported
    // file model, rather than a second UI implementation or a fake DSP.
    for(auto *widget:w.surface->findChildren<QWidget*>()) {
        auto *player=dynamic_cast<FilePlayer*>(widget);
        if(!player || player->property("fileOpId").toString().isEmpty())continue;
        const auto laneId=player->property("fileLaneId").toString();
        const auto opId=player->property("fileOpId").toString();
        for(const QJsonValue row:hexJson(graphJsonHex)["lanes"].toArray()) {
            if(row["id"]!=laneId)continue;
            const auto ops=row["ops"].toArray();
            for(int i=0;i<ops.size();++i) {
                const auto op=ops[i].toObject();
                if(op["id"]!=opId)continue;
                if(player->loops()!=(op["args"]["loop"].toDouble()!=0))return 38;
                if(!op["inserted"].toBool())continue;
                const auto constants=hexJson(layoutJsonHex)["interface"]["constants"].toArray();
                for(const auto &control:QStringList{"@bypass","replace","level"}) {
                    const auto catalog=QString("laneFile.")+(control=="@bypass" ? "active" : control);
                    if(constants.contains(catalog))continue;
                    const auto key=Mixer::valueKey(laneId,i,control);
                    const auto &bindings=w.surface->controlBindings();
                    const auto found=std::find_if(bindings.begin(),bindings.end(),[&](const auto &binding){return binding.key==key;});
                    if(found==bindings.end())return 39;
                    if(control=="@bypass") {
                        auto &value=w.driver.data.values.at(valueIndex(key));const float before=value;
                        found->apply(1);if(value!=0)return 40;
                        found->apply(0);if(value!=1)return 40;
                        value=before;found->refresh();
                    }
                }
            }
        }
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
        d.process(*audio, inputs, outputs, 0, 64,d.renderTime());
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
    t.reset();
    if (!testPublish(t, inputs, outputs))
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
    if (!AsioFormat::supported(480, 480, 480, 0) || AsioFormat::supported(256, 480, 480, 0)
        || !AsioFormat::supported(512, 64, 2048, 8) || AsioFormat::supported(513, 64, 2048, 8))
        return 23;
    auto &settings = *w.panel;
    settings.present({44100, 64, 1024, 256, -1});
    if (settings.ready())
        return 42;
    settings.frequency->setCurrentIndex(1);
    if (!settings.ready() || !settings.changeRate() || settings.requested() != 0)
        return 42;
    settings.resetFormat();
    settings.present({48000, 96, 1024, 512, -1});
    if (!settings.ready() || settings.requested() != 512 || settings.powers->count() != 4)
        return 43;
    settings.resetFormat();
    if (!settings.present({44100, 256, 256, 256, 0, -1000}).contains("-1000") || settings.ready())
        return 44;
    settings.resetFormat();
    PortRouting other({{2, true}, {1, true}, {2, false}}, {5, 7, 3});
    if (other.count(true) != 3 || other.last() != 4 || other.last(true) != 7 || other.overlap(true)
        || other.physical(true, 2) != 7 || other.physical(false, 1) != 4)
        return 24;
    other.first[1] = 6;
    if (!other.overlap(true))
        return 24;
    // Exercise the actual Window's topology-derived panel in both fixtures:
    // mixed physical/file models require a matching capture; file-only do not.
    {
        const bool captureNeeded=graph::inputCount>0;
        auto *panel=w.panel;
        const QSignalBlocker noHardwareDiscovery(panel->devices);
        const int previous=panel->devices->currentIndex();
        const QJsonObject endpoint{{"id","output"},{"name","Output"},
            {"interface",captureNeeded ? "same-device" : ""},{"channels",4},{"sampleRate",48000}};
        const QJsonArray inputs{
            QJsonObject{{"id","foreign"},{"name","Other device"},{"interface","foreign-device"},{"channels",8}},
            QJsonObject{{"id","capture"},{"name","Capture"},{"interface","same-device"},{"channels",8}}};
        panel->listWasapi(QJsonObject{{"inputs",inputs},{"outputs",QJsonArray{endpoint}}});
        panel->devices->setCurrentIndex(panel->devices->findData(QStringLiteral("wasapi")));
        panel->wasapiOutput->setCurrentIndex(1);panel->wasapiMode->setCurrentIndex(1);
        if(captureNeeded) {
            if(!panel->wasapiInput->isEnabled() || panel->wasapiInput->count()!=2 || panel->ready())return 41;
            panel->wasapiInput->setCurrentIndex(1);
        } else if(panel->wasapiInput->isEnabled() || panel->wasapiInput->currentIndex()!=0)return 41;
        auto route=defaultRouting();
        if(!panel->ready() || !panel->apply(route).isEmpty() || (route.count(true)>0)!=captureNeeded)return 41;
        panel->devices->setCurrentIndex(previous);
    }
    // Exercise the actual interleaved render path, including a null capture for
    // file-only models, without claiming a physical WASAPI device was opened.
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    w.wasapi.captureChannels = d.routing.last(true);
    w.wasapi.renderChannels = d.routing.last();
    std::vector<float> capture(size_t(80) * w.wasapi.captureChannels, .25f),
        render(size_t(80) * w.wasapi.renderChannels, 0.f);
    w.wasapi.render(capture.empty() ? nullptr : capture.data(), render.data(), 80);
    for (float sample : render)
        if (!std::isfinite(sample))
            return 30;
    w.wasapi.close();
    if (graph::inputCount) {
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
    AsioFormat actual;
    auto error = d.open(QUuid{}, w.factory, (HWND)w.winId(), 0, false, actual);
    CoUninitialize();
    QFile log(journalPath());
    if (!log.open(QIODevice::ReadOnly) || !log.readAll().contains("HRESULT"))
        return 19;
    if (!error.contains("HRESULT") || d.asio || d.audio)
        return 9;
#if SCMIXER_LINK_FILES
    if (QCoreApplication::arguments().contains("--test-link-file")) {
        auto *audio=w.factory(&d.data);
        if(!audio)return 2;
        const bool linked=testLinkFile(w,*audio);
        audio->destroy();
        if(!linked)return 41;
    }
#endif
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
    auto factory = reinterpret_cast<Factory>(lib.resolve("createAudioFramesV4"));
    if (!factory) {
        journal(lib.errorString());
        if (!check)
            QMessageBox::critical(nullptr, "DSP", lib.errorString());
        return 1;
    }
    auto preparation=reinterpret_cast<FilePreparationFactory>(lib.resolve("createFilePreparation"));
    if (!preparation) {journal(lib.errorString());return 1;}
    try {
        Window w(factory, preparation, variant);
        w.show();
        if (check)
            return test(w, app.arguments().contains("--verify-audio"), benchmarkAudio, variant);
        if(app.arguments().contains("--beat-grid")) {
            LinkPlayer *player=nullptr;
            for(auto *widget:w.surface->findChildren<QWidget*>())if(auto *linked=dynamic_cast<LinkPlayer*>(widget)) {
                if(player){QMessageBox::critical(&w,"Link player","Le lancement commun exige un seul lecteur Link dans le modèle.");return 38;}
                player=linked;
            }
            if(!player){QMessageBox::critical(&w,"Link player","Ce modèle ne contient aucun lecteur Link.");return 38;}
            player->findChild<QPushButton*>("file-beat-editor")->click();
        }
        return app.exec();
    } catch(const std::exception &failure) {
        const auto error=QString::fromUtf8(failure.what())+"\n"+Window::choices("fichiers");
        journal("Démarrage refusé · "+error);
        std::fprintf(stderr,"Démarrage refusé : %s\n",qPrintable(error));
        if(!check)QMessageBox::critical(nullptr,"Lecteur — démarrage refusé",error);
        return 42;
    }
}

