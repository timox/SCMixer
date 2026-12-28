// SPDX-License-Identifier: GPL-3.0-or-later
// Offline measurement on test_graph.py's fixture. No driver, probe processing or logging in the timed loop.
#include <Graph.h>
#include <chrono>
#include <cstdio>

int main(int argc, char **argv)
{
    static_assert(graph::meterCount == 1, "The fixture must exercise one Meter");
    constexpr int lane = [] {
        for (auto op : graph::ops)
            if (op.kind == graph::Meter)
                return op.lane;
        return -1;
    }();
    static_assert(lane >= 0 && graph::lanes[lane].width == 2, "The fixture Meter must be stereo");
    graph::Values v;
    graph::Executor executor(v, 48000);
    float in[graph::inputCount][64], out[graph::outputCount][64];
    float *inputs[graph::inputCount], *outputs[graph::outputCount];
    for (int c = 0; c < graph::inputCount; ++c) {
        inputs[c] = in[c];
        for (int j = 0; j < 64; ++j)
            in[c][j] = float((j + c * 7) % 31 - 15) / 32.f;
    }
    for (int c = 0; c < graph::outputCount; ++c)
        outputs[c] = out[c];
    auto render = [&](int block) {
        in[0][0] = float(block % 23 - 11) / 16.f;
        executor.process(inputs, outputs, graph::outputCount, 64);
    };
    if (argc == 2) {
        // Compare all samples at physical outputs and on requested probe anchors, including mute changes.
        FILE *f = std::fopen(argv[1], "wb");
        if (!f)
            return 1;
        for (int block = 0; block < 200; ++block) {
            v.at(graph::lanes[lane].mute) = (block % 31) == 0 ? 1.f : 0.f;
            render(block);
            if (std::fwrite(out, sizeof out, 1, f) != 1)
                return 2;
            for (int p = 0; p < graph::pointCount; ++p)
                for (int c = 0; c < 2; ++c)
                    if (std::fwrite(executor.point(p, c), sizeof(float), 64, f) != 64)
                        return 3;
        }
        return std::fclose(f);
    }
    if (argc != 1)
        return 4;
    constexpr int blocks = 1000000;
    for (int b = 0; b < 2000; ++b)
        executor.process(inputs, outputs, graph::outputCount, 64);
    const auto start = std::chrono::steady_clock::now();
    for (int b = 0; b < blocks; ++b) {
        render(b);
        // Keep outputs and requested probe buffers observable to the compiler, with no runtime processing.
        asm volatile("" : "+m"(out), "+m"(executor) : : "memory");
    }
    const auto elapsed = std::chrono::steady_clock::now() - start;
    std::printf("%.6f\n", std::chrono::duration<double, std::micro>(elapsed).count() / blocks);
}
