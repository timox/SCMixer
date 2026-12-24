// SPDX-License-Identifier: GPL-3.0-or-later
#include <cstdio>
#include <random>
#include <xmmintrin.h>
#include "Graph.h"

int main(int argc, char **argv)
{
    using namespace graph;
    _mm_setcsr(_mm_getcsr() | 0x8040);
    constexpr int frames = 48000 * 12;
    std::mt19937 rng(42);
    std::vector<std::vector<float>> src(inputCount, std::vector<float>(frames));
    for (auto &channel : src)
        for (auto &x : channel)
            x = (int(rng() % 3600) - 1800) / 32768.f;
    std::vector<std::vector<float>> dst(outputCount, std::vector<float>(frames));
    std::vector<float *> in(inputCount), out(outputCount);
    Values settings;
    Executor executor(settings);
    int commands = 0;
    for (int t = 0; t < frames; t += 64) {
        for (int i = 0; i < inputCount; ++i)
            in[i] = src[i].data() + t;
        for (int i = 0; i < outputCount; ++i)
            out[i] = dst[i].data() + t;
        if (argc > 1)
            for (int k = 0; k < controlCount; ++k) {
                const auto &c = controls[k];
                if ((t / 64 + k * 17) % 79 || std::string(values[c.value].control).find("mxVar") != 0)
                    continue;
                float r = .15f + .7f * float(rng() % 1000) / 1000.f;
                settings.at(c.value) = c.boolean ? float(r > .5f) : c.min + (c.max - c.min) * r;
                ++commands;
            }
        executor.process(in.data(), out.data(), outputCount, 64);
    }
    FILE *f = fopen("alt.raw", "wb");
    if (!f) return 2;
    for (const auto &channel : dst)
        if (fwrite(channel.data(), sizeof(float), frames, f) != frames) return 3;
    printf("%d\n", commands);
    return fclose(f);
}
