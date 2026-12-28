// SPDX-License-Identifier: GPL-3.0-or-later
#include <chrono>
#include <cstdio>
#include <xmmintrin.h>
#ifdef PROFILE
#include "../Probe.h"
using Clock = std::chrono::steady_clock;
static double stage[30];
static int calls[30];
#include "TimedGraph.h"
#else
#ifdef PREVIOUS_GRAPH
#include "OriginalGraph.h"
#else
#include "Graph.h"
#endif
#endif
int main(int argc, char **argv)
{
#if defined(PROFILE) || defined(PREVIOUS_GRAPH)
    static_assert(graph::inputCount == 8 && graph::outputCount == 4 && graph::opCount == 30);
#endif
    static_assert(graph::inputCount > 0 && graph::outputCount > 0);
    const bool measure = argc > 2 && std::string(argv[2]) == "--measure";
#if defined(PROFILE) || defined(PREVIOUS_GRAPH)
    if (measure)
        return 10;
#endif
    std::vector<long long> blockTimes;
    _mm_setcsr(_mm_getcsr() | 0x8040);
    graph::Values values;
    std::string mode = argc > 1 ? argv[1] : "full";
    if (mode == "noeq")
        for (auto &op : graph::ops)
            if (op.def == 6) {
                if (op.bypass < 0)
                    return 8;
                values.at(op.bypass) = 1;
            }
    struct Event { int tick, index; float value; };
    std::vector<Event> events;
    if (mode == "motion") {
        FILE *plan = fopen("changes.txt", "r");
        if (!plan) return 7;
        char key[64];
        int tick, op;
        float value;
        while (fscanf(plan, "%d%d%63s%f", &tick,&op,key,&value) == 4) {
            int index = graph::Values::find(op,key);
            if (index < 0) return 9;
            events.push_back({tick,index,value});
        }
        fclose(plan);
    }
    int tick=0;
    size_t cursor=0;
    graph::Executor executor(values, 48000);
    float src[graph::inputCount][64], dst[graph::outputCount][64], *in[graph::inputCount],
        *out[graph::outputCount], raw[256][graph::outputCount];
    short pcm[256][graph::inputCount];
    for (int c = 0; c < graph::inputCount; ++c)
        in[c] = src[c];
    for (int c = 0; c < graph::outputCount; ++c)
        out[c] = dst[c];
    FILE *f = fopen("input.wav", "rb"), *g = fopen("portable.raw", "wb");
    if (!f || !g || fseek(f, 44, SEEK_SET))
        return 2;
#ifdef PROFILE
    std::vector<StereoProbe> probes;
    probes.reserve(graph::laneCount);
    for (int l = 0; l < graph::laneCount; ++l)
        probes.emplace_back(graph::probeWidth(l));
    StereoProbe::Frame frame{};
    double probe = 0, total = 0;
    int blocks = 0;
#endif
    while (auto n = fread(pcm, sizeof(pcm[0]), 256, f)) {
        if (n % 64)
            return 3;
        for (size_t b = 0; b < n; b += 64) {
            for (int j = 0; j < 64; ++j)
                for (int c = 0; c < graph::inputCount; ++c)
                    src[c][j] = pcm[b+j][c] / 32768.f;
#ifdef PROFILE
            auto begin = Clock::now();
#endif
            while (cursor<events.size() && events[cursor].tick==tick) {
                auto e = events[cursor++];
                values.at(e.index) = e.value;
            }
            ++tick;
            const auto start = measure ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};
            executor.process(in, out, graph::outputCount, 64);
            if (measure)
                blockTimes.push_back(std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - start).count());
#ifdef PROFILE
            auto split = Clock::now();
            total += std::chrono::duration<double>(split-begin).count();
            ++blocks;
            for (int l = 0; l < graph::laneCount; ++l) {
                const float *channels[StereoProbe::maxChannels];
                for (int c = 0; c < graph::probeWidth(l); ++c)
                    channels[c] = executor.probe(l,c);
                probes[l].process(channels, blocks % 50 ? nullptr : &frame);
            }
            probe += std::chrono::duration<double>(Clock::now()-split).count();
#endif
            for (int j = 0; j < 64; ++j)
                for (int c = 0; c < graph::outputCount; ++c)
                    raw[b+j][c] = dst[c][j];
        }
        if (fwrite(raw, sizeof(raw[0]), n, g) != n)
            return 4;
    }
#ifdef PROFILE
    printf("PROFILE blocks %d graph %.8f probes %.8f sample %g\n",blocks,total,probe,frame.peak);
    for (int i=0;i<30;++i)
        printf("DSP %d %d %d %.8f\n",i,graph::ops[i].def,calls[i],stage[i]);
#endif
    if (measure) {
        FILE *times = fopen("block-times-ns.txt", "w");
        if (!times)
            return 11;
        for (auto ns : blockTimes)
            if (fprintf(times, "%lld\n", ns) < 0)
                return 12;
        if (fclose(times))
            return 13;
    }
    const int readError = ferror(f);
    const int inputError = fclose(f);
    const int outputError = fclose(g);
    return readError || inputError || outputError;
}
