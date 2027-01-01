// SPDX-License-Identifier: GPL-3.0-or-later
#define STUDIO_TEST
#include "Plugin.cpp"
#include "public.sdk/source/common/memorystream.h"
#include "public.sdk/source/vst/hosting/parameterchanges.h"
#include <iostream>
#include <numbers>

#ifdef _WIN32
#include "public.sdk/source/vst/hosting/hostclasses.h"

// Expose the native VST 3.7.9 interface only on the second run. The first
// run must exercise the SDK's IMessage delivery through the Windows loop.
struct MeterHost final : HostApplication, IDataExchangeHandler
{
    bool native = false, pending = false;
    IDataExchangeReceiver *target = nullptr;
    alignas(32) studio::Frames data{};
    tresult PLUGIN_API queryInterface(const TUID id, void **out) override
    {
        if (native && FUnknownPrivate::iidEqual(id, IDataExchangeHandler::iid)) {
            *out = static_cast<IDataExchangeHandler *>(this);
            addRef();
            return kResultOk;
        }
        return HostApplication::queryInterface(id, out);
    }
    uint32 PLUGIN_API addRef() override { return HostApplication::addRef(); }
    uint32 PLUGIN_API release() override { return HostApplication::release(); }
    tresult PLUGIN_API openQueue(IAudioProcessor *, uint32 size, uint32, uint32 alignment,
                                 DataExchangeUserContextID id, DataExchangeQueueID *queue) override
    {
        if (size != sizeof(data) || alignment > 32 || id != studio::context)
            return kInvalidArgument;
        TBool background = true;
        target->queueOpened(id, size, background);
        if (background)
            return kResultFalse;
        *queue = 1;
        return kResultOk;
    }
    tresult PLUGIN_API closeQueue(DataExchangeQueueID) override
    {
        target->queueClosed(studio::context);
        return kResultOk;
    }
    tresult PLUGIN_API lockBlock(DataExchangeQueueID, DataExchangeBlock *block) override
    {
        if (pending)
            return kOutOfMemory;
        *block = {&data, sizeof(data), 0};
        return kResultOk;
    }
    tresult PLUGIN_API freeBlock(DataExchangeQueueID, DataExchangeBlockID, TBool send) override
    {
        pending = send;
        return kResultOk;
    }
    void dispatch()
    {
        if (pending) {
            auto quiet = data;
            quiet[0].peak = quiet[0].truePeak = 0.;
            DataExchangeBlock blocks[]{{&data, sizeof(data), 0}, {&quiet, sizeof(quiet), 1}};
            target->onDataExchangeBlocksReceived(studio::context, 2, blocks, false);
            pending = false;
        }
    }
};

static bool testMeters(MeterHost &app, Processor &processor, studio::MeterLink &link, bool bypass)
{
    ProcessSetup setup{kRealtime, kSample32, 197, 48000.};
    if (processor.setupProcessing(setup) != kResultOk || processor.setActive(true) != kResultOk)
        return false;
    processor.setProcessing(true);
    float samples[channels][197]{}, result[channels][197]{};
    float *in[channels], *out[channels];
    for (int i = 0; i < channels; ++i) {
        in[i] = samples[i];
        out[i] = result[i];
        for (int j = 0; j < 197; ++j)
            samples[i][j] = (j % 2 ? .5f : -.5f) / (i + 1);
    }
    AudioBusBuffers input{}, output{};
    input.numChannels = output.numChannels = channels;
    input.channelBuffers32 = in;
    output.channelBuffers32 = out;
    ParameterChanges automation(1);
    int32 index;
    automation.addParameterData(0, index)->addPoint(0, bypass ? 1. : 0., index);
    ProcessData data;
    data.numInputs = data.numOutputs = 1;
    data.inputs = &input;
    data.outputs = &output;
    data.inputParameterChanges = &automation;
    double peak = 0;
    for (int n = 0; n < 3200; n += data.numSamples) {
        data.numSamples = std::min(197, 3200 - n);
        if (processor.process(data) != kResultOk)
            return false;
        for (auto &side : result)
            for (int j = 0; j < data.numSamples; ++j)
                peak = std::max(peak, std::abs(double(side[j])));
    }
    if (app.native) {
        if (!app.pending || app.data[0].peak != peak)
            return false;
        for (int i = 0; i < studio::stripCount - 1; ++i) {
            const int strip = studio::stripAt(i);
            const auto &frame = app.data[1 + studio::meterPoints + i];
            if (frame.channels != studio::stripWidths[strip]
                || (bypass && frame.peak != (strip == graph::hostLane ? .5 : 0.)))
                return false;
        }
    }
    app.dispatch();
    auto deadline = GetTickCount64() + 5000;
    while (!link.received() && GetTickCount64() < deadline) {
        MSG msg;
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        MsgWaitForMultipleObjects(0, nullptr, FALSE, 10, QS_ALLINPUT);
    }
    processor.setProcessing(false);
    processor.setActive(false);
    std::cout << "Meter " << (bypass ? "bypass" : "effect") << " output=" << peak
              << " Qt=" << link.lastPeak() << " frames=" << link.received() << std::endl;
    return link.received() == 1 && link.lastPeak() == peak && (!bypass || peak == .5);
}

struct TestHost final : IComponentHandler
{
    std::string calls;
    ParamID expected = tags[0];
    double value = -1;
    IPlugView *dismiss = nullptr;
    tresult PLUGIN_API queryInterface(const TUID, void **out) override
    {
        *out = nullptr;
        return kNoInterface;
    }
    uint32 PLUGIN_API addRef() override { return 1; }
    uint32 PLUGIN_API release() override { return 1; }
    tresult PLUGIN_API beginEdit(ParamID id) override
    {
        calls += id == expected ? 'B' : '?';
        if (dismiss) {
            dismiss->removed();
            dismiss->release();
            dismiss = nullptr;
            return kResultFalse;
        }
        return kResultOk;
    }
    tresult PLUGIN_API performEdit(ParamID id, ParamValue v) override
    {
        calls += id == expected ? 'P' : '?';
        value = v;
        return kResultOk;
    }
    tresult PLUGIN_API endEdit(ParamID id) override
    {
        calls += id == expected ? 'E' : '?';
        return kResultOk;
    }
    tresult PLUGIN_API restartComponent(int32 flags) override { return flags == kLatencyChanged ? kResultOk : kNotImplemented; }
};

static int testWindow(bool native)
{
    auto parent = CreateWindowExW(0, L"STATIC", L"Host", WS_OVERLAPPEDWINDOW, 0, 0, 940, 660,
                                  nullptr, nullptr, nullptr, nullptr);
    MeterHost app;
    app.native = native;
    auto *context = static_cast<IHostApplication *>(&app);
    Processor processor;
    TestHost host;
    Controller ctrl;
    if (!parent || ctrl.initialize(context) != kResultOk || ctrl.createView("other"))
        return 21;
    if (processor.initialize(context) != kResultOk || processor.connect(&ctrl) != kResultOk
        || ctrl.connect(&processor) != kResultOk)
        return 29;
    FUnknownPtr<IDataExchangeReceiver> receiver(static_cast<IEditController *>(&ctrl));
    if (!receiver)
        return 31;
    app.target = receiver;
    ctrl.setComponentHandler(&host);
    ShowWindow(parent, SW_SHOW);
    auto *view = ctrl.createView(ViewType::kEditor);
    if (!view || view->attached(parent, "other") == kResultOk)
        return 22;
    for (int pass = 0; pass < 2; ++pass) {
        if (view->attached(parent, kPlatformTypeHWND) != kResultOk)
            return 23;
        const auto deadline = GetTickCount64() + 15000;
        while (ctrl.panels.empty() && GetTickCount64() < deadline) {
            MSG msg;
            while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
                TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            MsgWaitForMultipleObjects(0, nullptr, FALSE, 20, QS_ALLINPUT);
        }
        if (ctrl.panels.size() != 1 || !IsChild(parent, ctrl.panels.front()))
            return 24;
        host.calls.clear();
        if (!testMeters(app, processor, *ctrl.displays.at(ctrl.panels.front()), pass == 1) || !host.calls.empty())
            return 30;
        for (int i = count; i < parameterCount; ++i) {
            host.expected = tags[i];
            host.calls.clear();
            const double normalized = 1 - initial(i);
            const float value = float(ctrl.normalizedParamToPlain(tags[i], normalized));
            SendMessageW(GetParent(ctrl.panels.front()), studio::edit, i, std::bit_cast<uint32_t>(value));
            if (host.calls != "BPE" || host.value != normalized || ctrl.getParamNormalized(tags[i]) != normalized
                || ctrl.getParamNormalized(0) != 0)
                return 33;
            ctrl.setParamNormalized(tags[i], initial(i));
        }
        if (count) {
            host.expected = tags[0];
            host.calls.clear();
            if (ctrl.setParamNormalized(tags[0], .75) != kResultOk || !host.calls.empty())
                return 25;
            const auto plain = float(ctrl.normalizedParamToPlain(tags[0], 0.));
            SendMessageW(GetParent(ctrl.panels.front()), studio::edit, 0, std::bit_cast<uint32_t>(plain));
            if (host.calls != "BPE" || std::abs(host.value) > 1e-5 || ctrl.getParamNormalized(tags[0]) != host.value)
                return 27;
            if (pass == 1) {
                host.calls.clear();
                host.dismiss = view;
                SendMessageW(GetParent(ctrl.panels.front()), studio::edit, 0, std::bit_cast<uint32_t>(plain));
                if (host.calls != "B" || host.dismiss || !ctrl.panels.empty())
                    return 28;
                view = nullptr;
                break;
            }
        }
        if (view->removed() != kResultOk || !ctrl.panels.empty())
            return 26;
    }
    if (view)
        view->release();
    ctrl.disconnect(&processor);
    processor.disconnect(&ctrl);
    processor.terminate();
    ctrl.terminate();
    DestroyWindow(parent);
    return 0;
}
#endif

#include "StageTest.h"

// The CI model contains one declared limiter. Exercise its actual compiled
// Faust class and compare its measured impulse displacement to the host report.
static bool testLookahead(Processor &processor, int rate)
{
    if (std::strcmp(MODEL_NAME, "CI Stereo Circuit") != 0) return true;
    const int expected = 2 * (rate / 100); // qualified rates: 44.1/48/96 kHz
    if (processor.getLatencySamples() != uint32(expected)) return false;
    int tested = 0;
    for (int i = 0; i < defCount; ++i) {
        if (!lookahead[i].windows) continue;
        std::unique_ptr<dsp> unit(makeDef(i));
        unit->init(rate);
        if (unit->getNumInputs() != 2 || unit->getNumOutputs() != 2) return false;
        const int impulse = expected + 128;
        int found = -1;
        float input[2][graph::Frames]{}, output[2][graph::Frames]{};
        float *in[]{input[0], input[1]}, *out[]{output[0], output[1]};
        for (int start = 0; start < impulse + expected + 128; start += graph::Frames) {
            std::fill_n(input[0], graph::Frames, 0.f);
            std::fill_n(input[1], graph::Frames, 0.f);
            if (impulse >= start && impulse < start + graph::Frames)
                input[0][impulse - start] = input[1][impulse - start] = .01f;
            unit->compute(graph::Frames, in, out);
            for (int j = 0; j < graph::Frames; ++j)
                if (found < 0 && std::abs(output[0][j]) > 1e-5f) found = start + j;
        }
        if (found - impulse != expected) return false;
        ++tested;
    }
    std::cout << rate << " Hz: host latency " << processor.getLatencySamples() << " samples, measured limiter impulse\n";
    return tested == 1;
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "--stages")) {
        for (int rate : {44100, 48000, 96000})
            if (!testStages(rate))
                return 32;
        return 0;
    }
#ifdef _WIN32
    if (argc == 2 && !strcmp(argv[1], "--window"))
        return testWindow(false);
    if (argc == 2 && !strcmp(argv[1], "--exchange"))
        return testWindow(true);
#endif
    Processor processor;
    if (processor.initialize(nullptr) != kResultOk)
        return 1;
    constexpr int frames = 197;
    for (int rate : {44100, 48000, 96000}) {
        const bool key = aux && rate != 44100;
        if (aux && processor.activateBus(kAudio, kInput, 1, key) != kResultOk)
            return 9;
        ProcessSetup setup{kRealtime, kSample32, frames, double(rate)};
        if (processor.setupProcessing(setup) != kResultOk || processor.setActive(true) != kResultOk)
            return 2;
        if (!testLookahead(processor, rate)) return 35;
        float source[channels][frames], result[channels][frames]{}, ref[channels][frames]{};
        float *in[graph::inputCount]{}, *out[channels]{};
        for (int c = 0; c < channels; ++c) {
            in[c] = source[c];
            out[c] = result[c];
            for (int i = 0; i < frames; ++i)
                source[c][i] = 0.1f * std::sin((i + 1) * (c + 1) * 0.11f);
        }
        AudioBusBuffers input[1 + aux]{}, output{};
        input[0].numChannels = output.numChannels = channels;
        input[0].channelBuffers32 = in;
        output.channelBuffers32 = out;
        float side[frames];
        std::fill_n(side, frames, 0.9f);
        float right[frames];
        std::fill_n(right, frames, -0.9f);
        float *keyChannels[] = {side, right};
        if constexpr (aux) {
            SpeakerArrangement arrangement{};
            if (processor.getBusArrangement(kInput, 1, arrangement) != kResultOk || arrangement != auxLayout)
                return 33;
            input[1].numChannels = auxChannels;
            input[1].silenceFlags = auxChannels == 2 && rate == 48000 ? 1 : 0;
            input[1].channelBuffers32 = key ? keyChannels : nullptr;
        }
        ParameterChanges changes(count + 1);
        int32 index;
        auto bypass = changes.addParameterData(0, index);
        bypass->addPoint(0, 0, index);
        bypass->addPoint(153, 1, index);
        graph::Values values;
        std::array<int, count> modulationRank{};
        modulationRank.fill(-1);
        int modulated = 0;
        constexpr std::array<int, 3> offsets{-1, 47, 101};
        auto depth = [](int rank, int point) {
            if (point == 0)
                return .5;
            return (rank + point) % 2 == 0 ? .25 : .75;
        };
        for (int i = 0; i < count; ++i) {
            auto &c = graph::controls[i];
            if (std::strcmp(graph::values[c.value].control, "bypass") == 0) {
                changes.addParameterData(tags[i], index)->addPoint(0, 0, index);
                values.at(c.value) = 0;
            } else if (std::strncmp(graph::values[c.value].control, "modDepth_", 9) == 0) {
                modulationRank[i] = modulated++;
                auto *queue = changes.addParameterData(tags[i], index);
                for (int point = 1; point < int(offsets.size()); ++point)
                    queue->addPoint(offsets[point], depth(modulationRank[i], point), index);
            }
        }
        ProcessData d;
        d.numInputs = 1 + aux;
        d.numOutputs = 1;
        d.inputs = input;
        d.outputs = &output;
        d.numSamples = frames;
        // Previous block endpoint is at sample -1, not a synthetic host point at 0.
        ParameterChanges preceding(count + 1);
        for (int i = 0; i < count; ++i)
            if (modulationRank[i] >= 0)
                preceding.addParameterData(tags[i], index)->addPoint(0, .5, index);
        d.inputParameterChanges = &preceding;
        d.numSamples = 0;
        if (processor.process(d) != kResultOk) return 34;
        d.numSamples = frames;
        d.inputParameterChanges = &changes;
        if (processor.process(d) != kResultOk)
            return 3;
        graph::Executor executor(values, rate);
        float transport[3]{};
        for (int start = 0; start < 153;) {
            int length = std::min(graph::Frames, 153 - start);
            if (modulated && start <= offsets.back()) {
                length = 1;
                for (int i = 0; i < count; ++i) {
                    if (modulationRank[i] < 0) continue;
                    const auto &c = graph::controls[i];
                    double normalized = depth(modulationRank[i], 2);
                    for (int point = 1; point < int(offsets.size()); ++point) {
                        if (start <= offsets[point]) {
                            const auto fraction = double(start - offsets[point - 1]) / (offsets[point] - offsets[point - 1]);
                            const auto previous = depth(modulationRank[i], point - 1);
                            normalized = previous + fraction * (depth(modulationRank[i], point) - previous);
                            break;
                        }
                    }
                    values.at(c.value) = float(c.min + normalized * (c.max - c.min));
                }
            }
            float *x[graph::inputCount]{};
            float *y[channels]{};
            for (int c = 0; c < channels; ++c) {
                x[c] = source[c] + start;
                y[c] = ref[c] + start;
            }
            if constexpr (aux)
                for (int c = 0; c < auxChannels; ++c)
                    if (key && !(input[1].silenceFlags & (1ULL << c)))
                        x[channels + c] = keyChannels[c] + start;
            if (!executor.process(x, y, channels, length, transport))
                return 4;
            start += length;
        }
        double energy = 0, maxError = 0;
        for (int c = 0; c < channels; ++c)
            for (int i = 0; i < frames; ++i) {
                float expected = i < 153 ? ref[c][i] : source[c][i];
                if (!std::isfinite(result[c][i]) || !std::isfinite(expected)
                    || std::abs(result[c][i] - expected) > 1e-5f)
                    return 5;
                maxError = std::max(maxError, double(std::abs(result[c][i] - expected)));
                if (i < 153)
                    energy += result[c][i] * result[c][i];
            }
        std::cout << rate << " Hz, energy " << energy << "\n";
        MemoryStream stream;
        if (processor.getState(&stream) != kResultOk)
            return 6;
        stream.seek(0, IBStream::kIBSeekSet, nullptr);
        Controller controller;
        if (controller.initialize(nullptr) != kResultOk || controller.setComponentState(&stream) != kResultOk
            || controller.getParamNormalized(0) != 1)
            return 7;
        for (int i = 0; i < count; ++i) {
            if (modulationRank[i] < 0)
                continue;
            const auto &c = graph::controls[i];
            const double last = depth(modulationRank[i], int(offsets.size()) - 1);
            if (controller.getParamNormalized(tags[i]) != last
                || std::abs(controller.normalizedParamToPlain(tags[i], last) - (c.min + last * (c.max - c.min))) > 1e-5)
                return 17;
        }
        if (modulated)
            std::cout << rate << " Hz, modulation depth queues " << modulated
                      << ", max error " << maxError << ", component state OK\n";
        // A separate published identity has wider normalized domains. Exercise
        // their exact endpoints via VST3 automation and prove no output ceiling.
        const bool boostExtended = std::strcmp(MODEL_NAME, "LowEnd Boost Extended") == 0;
        if (boostExtended || std::strcmp(MODEL_NAME, "LowEnd Extended") == 0) {
            ParameterChanges extreme(count + 1);
            extreme.addParameterData(0, index)->addPoint(0, 0, index);
            int found = 0;
            for (int i = 0; i < count; ++i) {
                const auto &c = graph::controls[i];
                const char *name = graph::values[c.value].control;
                if (boostExtended) {
                    const bool boost = std::strcmp(name, "Boost") == 0;
                    const bool freq = std::strcmp(name, "Frequency") == 0;
                    const bool focus = std::strcmp(name, "Focus") == 0;
                    if (!(boost || freq || focus))
                        continue;
                    const double lo = boost ? 0 : (freq ? 20 : .5);
                    const double hi = boost ? 36 : (freq ? 500 : 4);
                    if (controller.normalizedParamToPlain(tags[i], 0) != lo ||
                        controller.normalizedParamToPlain(tags[i], 1) != hi)
                        return 10;
                    extreme.addParameterData(tags[i], index)->addPoint(0, 1, index);
                    ++found;
                } else if (std::strcmp(name, "punch") == 0 || std::strcmp(name, "sustain") == 0) {
                    if (controller.normalizedParamToPlain(tags[i], 0) != -36 ||
                        controller.normalizedParamToPlain(tags[i], 1) != 36)
                        return 10;
                    extreme.addParameterData(tags[i], index)->addPoint(0, 1, index);
                    ++found;
                } else if (std::strcmp(name, "ratio") == 0) {
                    if (controller.normalizedParamToPlain(tags[i], 0) != 1 ||
                        controller.normalizedParamToPlain(tags[i], 1) != 100)
                        return 11;
                    extreme.addParameterData(tags[i], index)->addPoint(0, 0, index);
                    ++found;
                } else if (std::strcmp(name, "crossover") == 0 || std::strcmp(name, "mix") == 0) {
                    extreme.addParameterData(tags[i], index)->addPoint(0, 1, index);
                    ++found;
                } else if (std::strcmp(name, "threshold") == 0) {
                    if (controller.normalizedParamToPlain(tags[i], 0) != -72 ||
                        controller.normalizedParamToPlain(tags[i], 1) != 0)
                        return 12;
                    ++found;
                }
            }
            if (found != (boostExtended ? 3 : 6))
                return 13;
            double peak = 0, leftPeak = 0;
            d.inputParameterChanges = &extreme;
            for (int n = 0; n < 2 * rate; n += frames) {
                for (int c = 0; c < channels; ++c)
                    for (int i = 0; i < frames; ++i)
                        source[c][i] = float((boostExtended && c == 1 ? .4 : .1) *
                                             std::sin(2 * std::numbers::pi * (boostExtended ? 500 : 40) *
                                                      (n + i) / rate));
                if (processor.process(d) != kResultOk)
                    return 14;
                d.inputParameterChanges = nullptr;
                if (n >= rate)
                    for (int c = 0; c < channels; ++c)
                        for (int i = 0; i < frames; ++i) {
                            if (!std::isfinite(result[c][i]))
                                return 15;
                            peak = std::max(peak, double(std::abs(result[c][i])));
                            if (c == 0)
                                leftPeak = std::max(leftPeak, double(std::abs(result[c][i])));
                        }
            }
            if (boostExtended) {
                std::cout << rate << " Hz, LowEnd Boost Extended automated peaks " << leftPeak << ", " << peak << "\n";
                if (!(leftPeak > 6.2 && leftPeak < 6.4 && peak > 24.9 && peak < 25.5))
                    return 16;
            } else {
                std::cout << rate << " Hz, LowEnd Extended automated peak " << peak << "\n";
                if (!(peak > 5))
                    return 16;
            }
        }
        if (std::strcmp(MODEL_NAME, "Volume Gain Qualification") == 0) {
            constexpr std::array<double, 3> maxima{1., 8., 64.};
            if (count != int(maxima.size()) || channels != 2 || aux)
                return 18;
            for (int i = 0; i < count; ++i) {
                if (controller.normalizedParamToPlain(tags[i], 0) != 0 ||
                    controller.normalizedParamToPlain(tags[i], 1) != maxima[i] ||
                    controller.normalizedParamToPlain(tags[i], controller.getParamNormalized(tags[i])) != 1)
                    return 19;
            }
            constexpr std::array<float, 4> inputs{.5f, 4.f, .5f, .5f};
            constexpr std::array<float, 4> gains{1.f, 1.f, 8.f, 64.f};
            for (int n = 0; n < int(inputs.size()); ++n) {
                ParameterChanges gainChange(count + 1);
                gainChange.addParameterData(0, index)->addPoint(0, 0, index);
                for (int i = 0; i < count; ++i)
                    gainChange.addParameterData(tags[i], index)->addPoint(
                        0, (n == i + 1 ? gains[n] : 1.) / maxima[i], index);
                for (int c = 0; c < channels; ++c)
                    for (int i = 0; i < frames; ++i)
                        source[c][i] = (i + c) % 2 ? -inputs[n] : inputs[n];
                d.inputParameterChanges = &gainChange;
                if (processor.process(d) != kResultOk)
                    return 20;
                d.inputParameterChanges = nullptr;
                if (processor.process(d) != kResultOk)
                    return 21;
                double peak = 0, error = 0;
                for (int c = 0; c < channels; ++c)
                    for (int i = 0; i < frames; ++i) {
                        if (!std::isfinite(result[c][i]))
                            return 22;
                        peak = std::max(peak, double(std::abs(result[c][i])));
                        error = std::max(error, double(std::abs(result[c][i] - source[c][i] * gains[n])));
                    }
                std::cout << rate << " Hz, input " << inputs[n] << ", host gain " << gains[n]
                          << ", peak " << peak << ", error " << error << "\n";
                if (error > 1e-5 || peak != inputs[n] * gains[n])
                    return 23;
            }
        }
        controller.terminate();
        // Restore the state saved before the extra test; the next sample rate
        // must start with the same model values as the ordinary graph oracle.
        stream.seek(0, IBStream::kIBSeekSet, nullptr);
        if (processor.setState(&stream) != kResultOk)
            return 8;
        processor.setActive(false);
    }
    processor.terminate();
}
