// SPDX-License-Identifier: GPL-3.0-or-later
// Audio DLL of the portable console: the generic graph executor and one stereo probe per lane.
#include "Graph.h"
#include "Audio.h"
#include <cstdio>
#include <xmmintrin.h>

struct Console final : Audio
{
    Data &data;
    graph::Executor executor;
    StereoProbe probe[graph::laneCount];
    float meterSamples[graph::laneCount][2][64]{};
    StereoProbe pointProbe[graph::pointCount ? graph::pointCount : 1];
    float pointSamples[graph::pointCount ? graph::pointCount : 1][2][64]{};
    unsigned block = 0;
    explicit Console(Data &d)
        : data(d)
        , executor(d.values, &d.files)
    { }
    void destroy() override { delete this; }
    bool process(float in[][64], float out[][64], int filled, int count) override
    {
        unsigned saved = _mm_getcsr();
        _mm_setcsr(saved | 0x8040);
        float *inputs[graph::inputCount ? graph::inputCount : 1], *outputs[graph::outputCount ? graph::outputCount : 1];
        for (int c = 0; c < graph::inputCount; ++c)
            inputs[c] = in[c];
        for (int c = 0; c < graph::outputCount; ++c)
            outputs[c] = out[c];
        auto fileChange=data.files.begin(data.values);
        executor.process(inputs, outputs, graph::outputCount, count);
        data.files.end();
        // Only probes need complete 64-frame windows. Audio never waits for the next callback.
        for (int l = 0; l < graph::laneCount; ++l)
            for (int side = 0; side < 2; ++side)
                std::copy_n(executor.probe(l, side), count, meterSamples[l][side] + filled);
        for (int p = 0; p < graph::pointCount; ++p)
            for (int side = 0; side < 2; ++side)
                std::copy_n(executor.point(p, side), count, pointSamples[p][side] + filled);
        filled += count;
        bool publish = false;
        if (filled == 64) {
            publish = (++block % 50 == 0) && !data.pending.load(std::memory_order_acquire);
            for (int l = 0; l < graph::laneCount; ++l)
                probe[l].process(meterSamples[l][0], meterSamples[l][1], publish ? &data.frame[l] : nullptr, nullptr);
            for (int p = 0; p < graph::pointCount; ++p)
                pointProbe[p].process(pointSamples[p][0], pointSamples[p][1], publish ? &data.point[p] : nullptr,
                                      nullptr);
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
Audio *createAudioFramesV2(Data *d)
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
