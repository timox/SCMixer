// SPDX-License-Identifier: GPL-3.0-or-later
// The routing executor, not a VST3 host or a DSP qualification.
#include "Graph.h"
#include <cstdio>

int main()
{
    static_assert(graph::portCount == 0 && graph::laneCount == 12 && graph::outputCount == 2);
    static_assert(graph::hostLane != graph::hostOutputLane);
    constexpr bool auxiliary = graph::inputCount == 4;
    float error = 0;
    for (int rate : {44100, 48000, 96000}) {
        graph::Values values;
        graph::Executor executor(values, rate);
        for (int phase = 0; phase < 5; ++phase) {
            for (int count : {64, 17, 1, 29}) {
                float input[4][64]{};
                float *in[4]{input[0], input[1], input[2], input[3]};
                // Include one inactive auxiliary pointer and then both absent.
                if (phase == 1 || phase == 2) in[3] = nullptr;
                if constexpr (auxiliary)
                    values.at(graph::ops[graph::lanes[graph::hostLane].ops].bypass) = float(phase == 3);
                if (phase == 2) in[2] = nullptr;
                for (int j = 0; j < count; ++j) {
                    input[0][j] = float(j) / 64;
                    input[1][j] = -.25f - float(j) / 128;
                    input[2][j] = .125f;
                    input[3][j] = -.5f;
                }
                float expected[2][64]{};
                for (int c = 0; c < 2; ++c)
                    for (int j = 0; j < count; ++j) {
                        const float *branch = auxiliary ? (phase == 3 ? nullptr : in[3-c]) : in[1-c];
                        expected[c][j] = input[c][j] + .5f * (branch ? branch[j] : 0.f);
                    }
                // In-place host buffers must not overwrite unread inputs.
                if (!executor.process(in, in, 2, count)) return 1;
                for (int c = 0; c < 2; ++c)
                    for (int j = 0; j < count; ++j) {
                        if (!std::isfinite(input[c][j])) return 2;
                        error = std::max(error, std::abs(input[c][j] - expected[c][j]));
                    }
            }
        }
        if constexpr (auxiliary) {
            if (graph::controlCount != 1) return 3;
            const auto &wet = graph::controls[0];
            float samples[4][64]{};
            float *in[]{samples[0], samples[1], samples[2], samples[3]};
            for (float pct : {0.f, 25.f, 50.f, 100.f, 37.f}) {
                values.at(wet.value) = pct;
                for (int bypass : {0, 1}) {
                    values.at(graph::ops[wet.op].bypass) = float(bypass);
                    for (int b = 0; b < 2; ++b) {
                        std::fill_n(in[0], 64, 0.f);
                        std::fill_n(in[1], 64, 2.f);
                        std::fill_n(in[3], 64, -2.f);
                        if (!executor.process(in, in, 2, 64)) return 4;
                    }
                    const float expected = bypass ? -1.f : 1.f - 2.f * pct / 100.f;
                    error = std::max(error, std::abs(in[0][63] - expected));
                }
            }
        }
    }
    std::printf("Hôte 10 transits, %d->2, erreur max %.9g\n", graph::inputCount, error);
    return error > 1e-5f;
}
