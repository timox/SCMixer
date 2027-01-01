// SPDX-License-Identifier: GPL-3.0-or-later
// Accumulate the actual output across host callbacks and automation splits.
// StereoProbe consumes complete 64-sample windows. Never pad a short callback.
class MeterSource
{
    static_assert(graph::Frames == 64 && graph::pointCount == studio::meterPoints);
    struct Input {
        StereoProbe probe;
        float samples[StereoProbe::maxChannels][64]{};
        Input(int width, int rate) : probe(width, rate) {}
    };
    std::vector<Input> inputs;
    studio::Frames frames{};
    int filled = 0, blocks = 0, interval;
public:
    explicit MeterSource(int rate) : interval(std::max(1, int(std::round(rate / (64. * 15)))))
    {
        inputs.reserve(frames.size());
        inputs.emplace_back(channels, rate);
        for (auto width : graph::pointWidths)
            inputs.emplace_back(width, rate);
        for (int i = 0; i < studio::stripCount; ++i)
            if (i != studio::outputStrip)
                inputs.emplace_back(studio::stripWidths[i], rate);
    }
    void reset()
    {
        filled = blocks = 0;
        for (auto &input : inputs)
            input.probe.reset();
    }
    template<class ReadPoint, class Publish>
    void capture(float *const *out, int length, ReadPoint read, Publish publish)
    {
        for (int offset = 0; offset < length;) {
            int n = std::min(length - offset, 64 - filled);
            for (size_t i = 0; i < inputs.size(); ++i) {
                auto &input = inputs[i];
                for (int c = 0; c < input.probe.width; ++c) {
                    const float *src = i ? read(int(i - 1), c) : out[c];
                    if (src)
                        std::copy_n(src + offset, n, input.samples[c] + filled);
                    else
                        std::fill_n(input.samples[c] + filled, n, 0.f);
                }
            }
            offset += n;
            filled += n;
            if (filled != 64)
                continue;
            filled = 0;
            bool emitFrame = ++blocks >= interval;
            for (size_t i = 0; i < inputs.size(); ++i) {
                auto &input = inputs[i];
                const float *channelsIn[StereoProbe::maxChannels];
                for (int c = 0; c < input.probe.width; ++c)
                    channelsIn[c] = input.samples[c];
                input.probe.process(channelsIn, emitFrame ? &frames[i] : nullptr);
            }
            if (emitFrame) {
                blocks = 0;
                publish(frames);
            }
        }
    }
};
