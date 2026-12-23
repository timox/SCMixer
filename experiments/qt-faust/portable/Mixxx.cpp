// SPDX-License-Identifier: GPL-3.0-or-later
#include "PortableWindow.h"
#include "Profile.h"
#include "DevicePanel.h"
#include "Timox.h"
#include "TestPublish.h"
#include <QtWidgets>
#include <QWinEventNotifier>
#include <cstdio>
#include <limits>
#include "MixerSurface.h"
#include "TouchOscProfile.h"
static void mixxxPorts(const Data &data, const Routing &routing, QJsonArray &sources, QJsonArray &outputs,
                       QJsonArray &routes)
{

    for (int i = 0; i < inputStrips + 2; i++) {
        auto &p = data.strip[i].p;
        auto amp = [](float v) {
            return v <= -60 ? 0. : pow(10., v / 20.);
        };
        const int first = routing.channel(i);
        if (!first)
            continue;
        QJsonArray pair{first, first + 1};
        if (i < inputStrips) {
            auto id = QString("deck-%1").arg(i + 1);
            sources.append(QJsonObject{{"id", id},
                                       {"name", QString("Platine %1").arg(i + 1)},
                                       {"inputChannels", pair},
                                       {"gain", amp(p[Gain]) * amp(p[Level])},
                                       {"mute", bool(p[Mute].load())}});
            if (routing.first[inputStrips])
                routes.append(QJsonObject{{"sourceId", id}, {"outputId", "master"}, {"gain", 1}});
            if (routing.first[inputStrips + 1])
                routes.append(QJsonObject{{"sourceId", id}, {"outputId", "cue"}, {"gain", double(p[Cue].load())}});
        } else
            outputs.append(QJsonObject{{"id", i == inputStrips ? "master" : "cue"},
                                       {"name", i == inputStrips ? "Master" : "Cue"},
                                       {"outputChannels", pair},
                                       {"gain", p[Mute] ? 0. : amp(p[Level])}});
    }
}
static QStringList portNames()
{
    QStringList names;
    for (int i = 0; i < inputStrips; ++i)
        names.append(QString::number(i + 1));
    names.append(QStringLiteral("Master"));
    names.append(QStringLiteral("Cue"));
    return names;
}

struct Window : PortableWindow
{
    Mixer::Surface *surface;
    void resetMeters() override
    {
        for (auto m : surface->meters)
            m->setValue(0);
    }
    Window(Factory make, bool fast)
        : PortableWindow(make, fast, modelName, firstChannel, portNames(), mixxxPorts)
    {
        for (int i = 0; i < inputStrips + 2; i++)
            for (int k = 0; k < Count; k++)
                driver.data.strip[i].p[k] = initial[i][k];
        setWindowTitle(QString::fromUtf8(modelName) + "  |  SCMixer");
        resize(1330, 850);
        setStyleSheet(Mixer::style());
        const auto layout = QJsonDocument::fromJson(QByteArray::fromHex(layoutJsonHex)).object();
        surface = new Mixer::Surface(
            driver.data.strip, [this] { timox.edited(); }, nullptr, layout,
            QString::fromUtf8(QByteArray::fromHex(displayNameHex)), QString::fromUtf8(sourceScmixerVersion),
            inputStrips, QJsonDocument::fromJson(QByteArray::fromHex(programJsonHex)).array(), {}, {},
            compiledTouchOsc());
        for (int i = 0; i < inputStrips + 2; i++) {
            auto title = [this, i] {
                surface->pair(i, panel->pairs[i]->currentText());
            };
            title();
            connect(panel->pairs[i], &QComboBox::currentIndexChanged, surface, title);
        }
        root->insertWidget(2, surface);
    }
    void updateMeters() override
    {
        for (int i = 0; i < inputStrips + 2; i++) {
            auto &f = driver.data.frame[i];
            surface->scope[i]->feed(f);
            for (int k = 0; k < 2; k++)
                surface->meters[i * 2 + k]->setValue(
                    std::clamp(int(100 + 33.33 * log10(std::max(1e-6, k ? f.right : f.left))), 0, 100));
        }
    }
};
// Exercise the real DSP and all stereo taps in the Windows executable.
static bool testTouchOscSignal(Window &w, Audio &audio)
{
    auto &data = w.driver.data;
    const auto sliders = w.surface->findChildren<QAbstractSlider *>();
    const auto level = std::find_if(sliders.cbegin(), sliders.cend(), [](const auto *slider) {
        return slider->property("mixerStrip").isValid() && slider->property("mixerStrip").toInt() == 0
            && slider->property("mixerParam").isValid() && slider->property("mixerParam").toInt() == Level;
    });
    if (level == sliders.cend())
        return false;
    float original[inputStrips + 2][Count];
    for (int i = 0; i < inputStrips + 2; ++i) {
        for (int k = 0; k < Count; ++k)
            original[i][k] = data.strip[i].p[k];
        data.strip[i].p[Mute] = 0;
        data.strip[i].p[Level] = 0;
        if (i < inputStrips) {
            data.strip[i].p[Gain] = 0;
            data.strip[i].p[Cue] = 1;
        }
    }
    const int initialLevel = (*level)->value();
    (*level)->setValue((*level)->maximum());
    float source[2 * inputStrips][64]{}, in[2 * inputStrips][64]{}, out[4][64]{};
    for (int c = 0; c < 2 * inputStrips; ++c)
        for (int n = 0; n < 64; ++n)
            source[c][n] = .08f * std::sin(2 * M_PI * (c + 1) * n / 64.);
    auto render = [&] {
        data.pending = false;
        for (int block = 0; block < 100; ++block) {
            // The console processes its input buffer in place.
            std::memcpy(in, source, sizeof in);
            audio.process(in, out, 0, 64);
        }
        double energy = 0;
        for (float sample : out[0])
            energy += sample * sample;
        return energy;
    };
    const auto full = render();
    const bool received = data.pending && std::all_of(std::begin(data.frame), std::end(data.frame), [](const auto &f) {
                              return f.left > 0 && f.right > 0 && std::isfinite(f.left) && std::isfinite(f.right);
                          });
    w.updateMeters();
    (*level)->setValue((*level)->minimum());
    const auto reduced = render();
    const bool linked = data.strip[0].p[Level] == -60 && std::abs(full - reduced) > 1e-8;
    (*level)->setValue(initialLevel);
    for (int i = 0; i < inputStrips + 2; ++i)
        for (int k = 0; k < Count; ++k)
            data.strip[i].p[k] = original[i][k];
    data.pending = false;
    QFile report("touchosc-audio-test.txt");
    if (!report.open(QIODevice::WriteOnly | QIODevice::Text))
        return false;
    QTextStream log(&report);
    log << "Stereo probes with signal: " << (received ? inputStrips + 2 : 0) << '\n'
        << "Master energy at 0 dB: " << full << '\n'
        << "Master energy with first deck fader at minimum: " << reduced << '\n';
    return received && linked;
}

int test(Window &w, bool verifyTouchOscAudio)
{
    QApplication::processEvents();
    if (!w.surface->coversControls() || w.surface->window() != &w || !w.rect().contains(w.surface->geometry())) {
        std::fputs("Mixer: command coverage or window layout incorrect\n", stderr);
        return 29;
    }
    auto *canvas = w.surface->findChild<QWidget *>("touchosc-canvas");
    const bool imported = canvas != nullptr;
    if (verifyTouchOscAudio && !imported) {
        std::fputs("TouchOSC: no compiled canvas for audio qualification\n", stderr);
        return 32;
    }
    if (imported || hasProgram || inputStrips != 4
        || std::any_of(std::begin(stripScales), std::end(stripScales), [](double value) { return value != 1; })) {
        auto &d = w.driver;
        std::copy_n(firstChannel, inputStrips + 2, d.routing.first);
        auto audio = w.factory(&d.data);
        if (!audio || d.prepare() != 2 * (inputStrips + 2))
            return 30;
        float inputs[2 * inputStrips][64]{}, outputs[4][64]{};
        inputs[0][0] = 0.1f;
        audio->process(inputs, outputs, 0, 64);
        const bool touchOscSignal = !verifyTouchOscAudio || testTouchOscSignal(w, *audio);
        audio->destroy();
        if (!touchOscSignal) {
            std::fputs("TouchOSC: DSP binding or stereo probe validation failed\n", stderr);
            return 32;
        }
        for (auto &channel : outputs)
            for (float sample : channel)
                if (!std::isfinite(sample))
                    return 31;
        const auto payload = w.timox.report();
        if (payload["routes"].toArray().size() != 2 * inputStrips || payload["sources"].toArray().size() != inputStrips
            || payload["outputs"].toArray().size() != 2)
            return 16;
        if (imported && !canvas->grab().save("touchosc.png"))
            return 7;
        return w.grab().save("console.png") ? 0 : 7;
    }
    auto &d = w.driver;
    auto &t = w.timox;
    if (!w.panel->apply(d.routing).isEmpty())
        return 21;
    d.prepare();
    t.active = true;
    QJsonObject state{
        {"engine",
         QJsonObject{{"physicalDriverId", "test"}, {"sampleRate", 48000}, {"bufferFrames", 256}, {"state", "running"}}},
        {"physicalDrivers", QJsonArray{QJsonObject{{"id", "test"}, {"name", "SSL test"}}}}};
    if (t.inspect(state, false).isEmpty() || !t.description.contains("SSL test"))
        return 14;
    QJsonArray inputs, outputs;
    for (int k = 0; k < 6; k++)
        for (int j = 0; j < 2; j++)
            (k < 4 ? inputs : outputs).append(firstChannel[k] + j);
    auto attached = [&] {
        QJsonObject client{
            {"pid", t.pid}, {"processStart", "1234"}, {"inputChannels", inputs}, {"outputChannels", outputs}};
        state["virtualDrivers"] = QJsonArray{QJsonObject{{"id", "TimoxVasio"}, {"clients", QJsonArray{client}}}};
    };
    attached();
    if (!t.inspect(state, false).isEmpty() || t.inspect(state, true).isEmpty())
        return 15;
    auto payload = t.report();
    if (payload["displayName"] != modelName || !w.windowTitle().contains(modelName))
        return 30;
    if (payload["routes"].toArray().size() != 8 || payload["sources"].toArray().size() != 4
        || payload["outputs"].toArray().size() != 2)
        return 16;
    auto stale = payload;
    stale["revision"] = t.revision + 1;
    if (!Timox::handshake().subprotocols().contains("vasio.api.v1") || t.matches({stale}) || !t.matches({payload}))
        return 19;
    auto rejected = payload;
    rejected["error"] = QJsonObject{{"code", "INVALID_CLIENT_ROUTING"}, {"message", "test refus"}};
    state["clientRoutingErrors"] = QJsonArray{rejected};
    t.pending = true;
    if (!t.inspect(state, true).contains("test refus") || t.pending || t.retry->isHidden())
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
    auto original = d.routing;
    state.remove("clientRoutingErrors");
    const int cueOnlyPairs[] = {1, 3, 5, 7, 0, 1};
    std::copy_n(cueOnlyPairs, std::min(std::size(cueOnlyPairs), std::size(d.routing.first)), d.routing.first);
    outputs = QJsonArray{1, 2};
    inputs = QJsonArray{1, 2, 3, 4, 5, 6, 7, 8};
    attached();
    auto cueOnly = t.report();
    state["clientRoutings"] = QJsonArray{cueOnly};
    if (cueOnly["outputs"].toArray().size() != 1 || cueOnly["outputs"].toArray().first().toObject()["id"] != "cue"
        || cueOnly["routes"].toArray().size() != 4 || !t.inspect(state, true).isEmpty())
        return 22;
    inputs.removeLast();
    attached();
    if (t.inspect(state, true).isEmpty())
        return 18;
    d.routing = original;
    t.reset();
    Strip neutral;
    for (int i = 0; i < 6; i++)
        for (int k = 0; k < Count; k++) {
            auto &v = d.data.strip[i].p[k];
            if (v.load() != float(initial[i][k]))
                return 13;
            v = neutral.p[k].load();
        }
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    float in[8][256], out[4][256];
    // Exercise both halves of the driver's float32 buffers without hardware.
    for (int c = 0; c < 12; c++) {
        d.format[c] = 19;
        d.buffers[c].page[0] = c < 8 ? in[c] : out[c - 8];
        d.buffers[c].page[1] = d.buffers[c].page[0];
    }
    Driver::current = &d;

    auto play = [&] {
        for (int n = 0; n < 100; n++) {
            for (auto &ch : in)
                for (int j = 0; j < 256; j++)
                    ch[j] = .02f * sin(2 * M_PI * j / 32);
            d.callbacks.swap(n % 2, 0);
            QCoreApplication::processEvents();
        }
    };
    play();
    if (std::abs(out[0][8] - .05656854) > .0001 || out[2][8] != 0)
        return 3;
    d.data.strip[0].p[Cue] = 1;
    for (int k = 1; k < 4; k++)
        d.data.strip[k].p[Mute] = 1;
    play();
    if (std::abs(out[0][8] - .014142) > .0001 || out[2][8] != out[0][8])
        return 4;
    for (auto &f : d.data.frame)
        if (!(f.left > 0 && f.right > 0))
            return 5;
    d.data.strip[0].p[Filter] = 1;
    d.data.strip[0].p[Frequency] = 100;
    play();
    if (!(std::abs(out[0][8]) < .003))
        return 6;
    d.close();
    // A restart must never leak even one sample through a closed strip or bus.
    for (int mode = 0; mode < 3; mode++) {
        for (int i = 0; i < 6; i++) {
            auto &s = d.data.strip[i];
            s.p[Filter] = 0;
            s.p[Mute] = mode == 0 ? i < 4 : mode == 1 && i >= 4;
            s.p[Level] = mode == 2 ? -60 : 0;
        }
        d.audio = w.factory(&d.data);
        if (!d.audio)
            return 2;
        Driver::current = &d;
        d.callbacks.swap(0, 0);
        for (auto &channel : out)
            for (float sample : channel)
                if (sample != 0)
                    return 10 + mode;
        d.close();
    }
    if (!Driver::supported(480, 480, 480, 0) || Driver::supported(256, 480, 480, 0)
        || !Driver::supported(512, 64, 2048, 8) || Driver::supported(513, 64, 2048, 8))
        return 23;
    StereoRouting<1, 1> other{{5, 3}};
    if (other.count(true) != 2 || other.last() != 4 || other.last(true) != 6)
        return 24;
    for (int frames : {256, 480, 512, 127})
        for (int bus : {0, 1}) {
            const int pairs[] = {1, 3, 5, 7, bus ? 0 : 3, bus ? 1 : 0};
            std::copy_n(pairs, std::min(std::size(pairs), std::size(d.routing.first)), d.routing.first);
            d.frames = frames;
            if (d.prepare() != 10 || d.buffers[8].index != (bus ? 0 : 2))
                return 25;
            float samples[10][513]{};
            for (int c = 0; c < 10; c++) {
                d.buffers[c].page[0] = samples[c];
                d.format[c] = 19;
            }
            for (auto &strip : d.data.strip) {
                strip.p[Level] = 0;
                strip.p[Mute] = 0;
                strip.p[Cue] = 0;
            }
            d.audio = w.factory(&d.data);
            if (!d.audio)
                return 2;
            Driver::current = &d;
            for (int k = 0; k < 4; k++) {
                for (int j = 0; j < frames; j++)
                    samples[0][j] = .01f * (1 + (j % 8));
                std::fill_n(samples[8], 513, -1.f);
                d.callbacks.swap(0, 0);
                for (int j = 0; j < frames; j++)
                    if (!(std::abs(samples[8][j] - (bus ? 0.f : samples[0][j] * .70710678f)) < .0001f))
                        return 26;
                if (samples[8][frames] != -1.f)
                    return 27;
            }
            d.close();
        }
    // Exercise the same interleaved path as the WASAPI callback without opening a device.
    const int wasapiPairs[] = {3, 0, 0, 0, 3, 0};
    std::copy_n(wasapiPairs, std::min(std::size(wasapiPairs), std::size(d.routing.first)), d.routing.first);
    for (int i = 0; i < 6; ++i) {
        d.data.strip[i].p[Level] = 0;
        d.data.strip[i].p[Mute] = 0;
    }
    d.data.strip[0].p[Gain] = 0;
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    w.wasapi.captureChannels = w.wasapi.renderChannels = 4;
    float capture[80][4]{}, render[80][4]{};
    for (auto &frame : capture)
        frame[2] = .25f;
    w.wasapi.render(&capture[0][0], &render[0][0], 80);
    for (const auto &frame : render)
        if (frame[0] != 0 || frame[1] != 0 || frame[3] != 0 || std::abs(frame[2] - .25f * .70710678f) > .0001f)
            return 30;
    // Start from a fresh DSP so a legitimate filter tail cannot mask the silence check.
    w.wasapi.close();
    d.filled = 0;
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    d.issue = 0;
    capture[0][2] = std::numeric_limits<float>::quiet_NaN();
    w.wasapi.render(&capture[0][0], &render[0][0], 1);
    const int issue = d.issue.exchange(0);
    if (!std::isfinite(render[0][2]) || std::abs(render[0][2]) > .0001f || issue != 8) {
        std::fprintf(stderr, "WASAPI invalid sample test: sample=%g, issue=%d\n", double(render[0][2]), issue);
        return 31;
    }
    w.wasapi.render(&capture[0][0], &render[0][0], 1);
    if (d.issue != 0)
        return 32;
    w.wasapi.close();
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
    app.setApplicationName("Mixxx");
    syntheticTest = check;
    journal("Ouverture " + QString::fromUtf8(modelName));
    bool fast
        = __builtin_cpu_supports("fma") && __builtin_cpu_supports("avx") && !app.arguments().contains("--generic");
    QLibrary lib(app.applicationDirPath() + (fast ? "/mix-fma.dll" : "/mix-x64.dll"));
    journal("Chargement " + lib.fileName());
    auto factory = reinterpret_cast<Factory>(lib.resolve("createAudioFrames"));
    if (!factory) {
        journal(lib.errorString());
        if (!check)
            QMessageBox::critical(nullptr, "DSP", lib.errorString());
        return 1;
    }
    Window w(factory, fast);
    w.show();
    if (check)
        return test(w, app.arguments().contains("--verify-touchosc-audio"));
    return app.exec();
}
