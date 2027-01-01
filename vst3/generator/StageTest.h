// SPDX-License-Identifier: GPL-3.0-or-later
// Included by the host harness. Compare stage automation against the common
// executor with the exact same event boundaries, independently of global bypass.
static bool testStages(int rate)
{
    Processor plugin;
    Controller controller;
    if (plugin.initialize(nullptr) != kResultOk || controller.initialize(nullptr) != kResultOk ||
        controller.getParameterCount() != parameterCount + 1)
        return false;
    for (int i = 0; i <= parameterCount; ++i) {
        ParameterInfo info{};
        const int index = i == count ? parameterCount : i > count ? i - 1 : i;
        if (controller.getParameterInfo(i, info) != kResultOk || info.id != tag(index) ||
            bool(info.flags & ParameterInfo::kIsBypass) != (i == count))
            return false;
        if (index != parameterCount && (bool(info.flags & ParameterInfo::kCanAutomate) != hostAutomatable[index] ||
                                        bool(info.flags & ParameterInfo::kIsHidden) == hostAutomatable[index]))
            return false;
        if (i > count && (info.stepCount != (extras[index - count].level ? 0 : 1) ||
                          info.defaultNormalizedValue != initial(index)))
            return false;
    }
    constexpr int frames = 261;
    ProcessSetup setup{kRealtime, kSample32, frames, double(rate)};
    if (plugin.setupProcessing(setup) != kResultOk || plugin.setActive(true) != kResultOk)
        return false;
    plugin.setProcessing(true);
    float source[channels][frames], actual[channels][frames]{}, expected[channels][frames]{};
    float *inputs[channels], *outputs[channels];
    for (int c = 0; c < channels; ++c) {
        inputs[c] = source[c];
        outputs[c] = actual[c];
        for (int i = 0; i < frames; ++i)
            source[c][i] = .125f * std::sin((i + 1) * (c + 1) * .17f);
    }
    AudioBusBuffers input{}, output{};
    input.numChannels = output.numChannels = channels;
    input.channelBuffers32 = inputs;
    output.channelBuffers32 = outputs;
    ParameterChanges changes(parameterCount + 1);
    int32 index;
    constexpr int offsets[]{17, 107, 191};
    // Stagger adjacent controls so swapping two instances or branches is observable.
    auto target = [](int i, int offset) {
        const bool flip = offset == 191 || (offset == 17) == ((i - count) % 2 == 0);
        return flip ? 1 - initial(i) : initial(i);
    };
    for (int i = count; i < parameterCount; ++i) {
        auto *queue = changes.addParameterData(tags[i], index);
        for (int offset : offsets)
            queue->addPoint(offset, target(i, offset), index);
    }
    ProcessData data;
    data.numInputs = data.numOutputs = 1;
    data.numSamples = frames;
    data.inputs = &input;
    data.outputs = &output;
    data.inputParameterChanges = &changes;
    if (plugin.process(data) != kResultOk)
        return false;
    plugin.setProcessing(false);
    plugin.setActive(false);
    graph::Values values;
    graph::Executor reference(values, rate);
    float transport[3]{};
    for (int start = 0; start < frames;) {
        int n = std::min(graph::Frames, frames - start);
        if (!extras.empty()) {
            for (int i = count; i < parameterCount; ++i) {
                const auto &extra = extras[i - count];
                if (extra.level && start <= offsets[2]) {
                    n = 1;
                    int previousOffset = -1;
                    double previous = initial(i), normalized = previous;
                    for (int offset : offsets) {
                        const auto next = target(i, offset);
                        if (start <= offset) {
                            normalized = previous + (next - previous) * double(start - previousOffset) / (offset - previousOffset);
                            break;
                        }
                        previousOffset = offset;
                        previous = normalized = next;
                    }
                    values.at(extra.value) = float(normalized * 4);
                } else if (!extra.level) {
                    for (int offset : offsets) {
                        if (offset > start) n = std::min(n, offset - start);
                        if (offset == start) values.at(extra.value) = float(target(i, offset));
                    }
                }
            }
        }
        float *in[graph::inputCount]{}, *out[channels]{};
        for (int c = 0; c < channels; ++c) {
            in[c] = source[c] + start;
            out[c] = expected[c] + start;
        }
        if (!reference.process(in, out, channels, n, transport))
            return false;
        start += n;
    }
    for (int c = 0; c < channels; ++c)
        for (int i = 0; i < frames; ++i)
            if (!std::isfinite(actual[c][i]) || !std::isfinite(expected[c][i]) ||
                std::abs(actual[c][i] - expected[c][i]) > 1e-5f)
                return false;

    MemoryStream saved, legacy;
    if (plugin.getState(&saved) != kResultOk)
        return false;
    IBStreamer writer(&legacy, kLittleEndian);
    writer.writeInt32(1);
    writer.writeInt32(count + 1);
    writer.writeInt32u(0);
    writer.writeDouble(1.);
    for (int i = 0; i < count; ++i) {
        writer.writeInt32u(tags[i]);
        writer.writeDouble(initial(i));
    }
    for (auto *stream : {&legacy, &saved, &legacy}) {
        stream->seek(0, IBStream::kIBSeekSet, nullptr);
        if (plugin.setState(stream) != kResultOk)
            return false;
        MemoryStream restored;
        if (plugin.getState(&restored) != kResultOk)
            return false;
        restored.seek(0, IBStream::kIBSeekSet, nullptr);
        if (controller.setComponentState(&restored) != kResultOk ||
            controller.getParamNormalized(0) != double(stream == &legacy))
            return false;
        for (int i = count; i < parameterCount; ++i)
            if (controller.getParamNormalized(tags[i]) != (stream == &legacy ? initial(i) : 1 - initial(i)))
                return false;
    }
    controller.terminate();
    plugin.terminate();
    std::cout << rate << " Hz: " << extras.size() << " executor controls; automation and recall OK\n";
    return true;
}
