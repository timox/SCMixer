// SPDX-License-Identifier: GPL-3.0-or-later
// Offline comparison of the existing probe with and without a short-term reader.
// BASELINE selects only the previous header signature for a before/after measurement.
#include <Probe.h>
#include <chrono>
#include <cstdio>
#include <cstdint>
#include <string>
#include <vector>
#include <limits>
#include <xmmintrin.h>
int main(int argc, char **argv)
{
    if (argc != 4 && argc != 5) {
        std::fprintf(stderr, "Usage: bench_probe_consumers probes blocks with-loudness(0|1) [frames.raw]\n");
        return 2;
    }
    const int n = std::stoi(argv[1]), blocks = std::stoi(argv[2]), mode = std::stoi(argv[3]);
    if (n <= 0 || blocks <= 200 || (mode != 0 && mode != 1))
        return 2;
    const bool longTerm = mode != 0;
    std::vector<StereoProbe> probes(n);
    std::vector<std::array<float, 128>> src(n);
    std::vector<StereoProbe::Frame> frames(n);
    std::vector<StereoProbe::Loudness> loud(n);
#ifndef BASELINE
    std::vector<StereoProbe::LoudnessHistory> history(longTerm ? n : 0);
#endif
    _mm_setcsr(_mm_getcsr() | 0x8040);
    uint32_t x = 42;
    std::vector<double> times;
    times.reserve(blocks);
    FILE *f = argc > 4 ? fopen(argv[4], "wb") : nullptr;
    if (argc > 4 && !f)
        return 2;
    for (int b = 0; b < blocks; b++) {
        for (int p = 0; p < n; p++)
            for (int j = 0; j < 64; j++) {
                x = x * 1664525u + 1013904223u;
                float l = (int(x >> 16) - 32768) / 65536.f;
                x = x * 1664525u + 1013904223u;
                float r = (int(x >> 16) - 32768) / 65536.f;
                if (b % 400 < 100)
                    r = l;
                else if (b % 400 < 200)
                    r = -l;
                else if (b % 400 >= 300)
                    r = l = 0;
                src[p][j] = l;
                src[p][64 + j] = r;
            }
        if (b % 400 == 299) {
            src[0][0] = std::numeric_limits<float>::quiet_NaN();
            src[0][79] = std::numeric_limits<float>::infinity();
        }
        bool pub = b % 50 == 0, pubLoud = b % 75 == 0;
        auto t = std::chrono::steady_clock::now();
        for (int p = 0; p < n; p++) {
#ifdef BASELINE
            probes[p].process(src[p].data(), src[p].data() + 64, pub ? &frames[p] : nullptr,
                              longTerm && pubLoud ? &loud[p] : nullptr);
#else
            if (longTerm)
                probes[p].process(src[p].data(), src[p].data() + 64, pub ? &frames[p] : nullptr, history[p],
                                  pubLoud ? &loud[p] : nullptr);
            else
                probes[p].process(src[p].data(), src[p].data() + 64, pub ? &frames[p] : nullptr);
#endif
        }
        auto ns = std::chrono::duration<double, std::nano>(std::chrono::steady_clock::now() - t).count();
        if (b >= 200)
            times.push_back(ns);
        if (f) {
            if (pub && fwrite(frames.data(), sizeof(frames[0]), n, f) != size_t(n))
                return 2;
            if (longTerm && pubLoud && fwrite(loud.data(), sizeof(loud[0]), n, f) != size_t(n))
                return 2;
        }
    }
    if (f && fclose(f))
        return 2;
    double sum = 0;
    for (auto t : times)
        sum += t;
    std::sort(times.begin(), times.end());
    size_t bytesPerProbe = sizeof(StereoProbe);
#ifndef BASELINE
    bytesPerProbe = probes.front().bytes();
#endif
#ifndef BASELINE
    if (longTerm)
        bytesPerProbe += sizeof(StereoProbe::LoudnessHistory);
#endif
    printf("%d %d %d size %zu mean %.6f p99 %.6f max %.6f\n", n, blocks, longTerm, bytesPerProbe,
           sum / times.size() / 1000, times[times.size() * 99 / 100] / 1000, times.back() / 1000);
}
