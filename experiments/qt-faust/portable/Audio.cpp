// SPDX-License-Identifier: GPL-3.0-or-later
// Audio DLL of the portable console: the generic graph executor and one probe per measured point.
#include "Graph.h"
#include "Audio.h"
#include <cstdio>
#include <xmmintrin.h>

struct Console final : Audio
{
    Data &data;
    graph::Executor executor;
    struct Measurement
    {
        StereoProbe probe;
        graph::Block samples;
        explicit Measurement(int width) : probe(width), samples(size_t(width) * graph::Frames) {}
        template<class Read> void capture(Read read, int filled, int count)
        {
            for (int c = 0; c < probe.width; ++c)
                std::copy_n(read(c), count, graph::channel(samples, c) + filled);
        }
        void publish(StereoProbe::Frame *frame)
        {
            const float *channels[StereoProbe::maxChannels];
            for (int c = 0; c < probe.width; ++c)
                channels[c] = graph::channel(samples, c);
            probe.process(channels, frame);
        }
    };
    std::vector<Measurement> meters, points;
    unsigned block = 0;
    explicit Console(Data &d)
        : data(d)
        , executor(d.values, 48000, &d.files
#if SCMIXER_LINK_FILES
                   , &d.link
#endif
        )
    {
        meters.reserve(graph::laneCount);
        for (int l = 0; l < graph::laneCount; ++l)
            meters.emplace_back(graph::probeWidth(l));
        points.reserve(graph::pointCount);
        for (int width : graph::pointWidths)
            points.emplace_back(width);
    }
    void destroy() override { delete this; }
    bool process(float in[][64], float out[][64], int filled, int count, int64_t renderTimeUs) override
    {
        unsigned saved = _mm_getcsr();
        _mm_setcsr(saved | 0x8040);
        float *inputs[graph::inputCount ? graph::inputCount : 1], *outputs[graph::outputCount ? graph::outputCount : 1];
        for (int c = 0; c < graph::inputCount; ++c)
            inputs[c] = in[c];
        for (int c = 0; c < graph::outputCount; ++c)
            outputs[c] = out[c];
        auto fileChange=data.files.begin(data.values);
        executor.process(inputs, outputs, graph::outputCount, count, nullptr, renderTimeUs);
        data.files.end();
        // Only probes need complete 64-frame windows. Audio never waits for the next callback.
        for (int l = 0; l < graph::laneCount; ++l)
            meters[l].capture([&](int side) { return executor.probe(l, side); }, filled, count);
        for (int p = 0; p < graph::pointCount; ++p)
            points[p].capture([&](int side) { return executor.point(p, side); }, filled, count);
        filled += count;
        bool publish = false;
        if (filled == 64) {
            publish = (++block % 50 == 0) && !data.pending.load(std::memory_order_acquire);
            for (int l = 0; l < graph::laneCount; ++l)
                meters[l].publish(publish ? &data.frame[l] : nullptr);
            for (int p = 0; p < graph::pointCount; ++p)
                points[p].publish(publish ? &data.point[p] : nullptr);
            if (publish) {
                for (int i=0;i<graph::opCount;++i) data.file[i]=executor.fileObservation(i);

                data.pending.store(true, std::memory_order_release);
            }
        }
        _mm_setcsr(saved);
        return publish || fileChange;
    }
};
extern "C"
#ifdef _WIN32
__declspec(dllexport)
#endif
Audio *createAudioFramesV4(Data *d)
{
    d->error[0] = 0;
    try {
        return new Console(*d);
    } catch (const std::exception &e) {
        std::snprintf(d->error, sizeof d->error, "%s", e.what());
    } catch (...) {
        std::snprintf(d->error, sizeof d->error, "Exception inconnue");
    }
    return nullptr;
}

extern "C"
#ifdef _WIN32
__declspec(dllexport)
#endif
dsp *createFilePreparation()
{
    return makeFilePreparation();
}
