#include "Graph.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <memory>
int main(int argc, char **argv)
{
    if (argc != 2 || std::atoi(argv[1]) <= 0)
        return 6;
    const int sampleRate = std::atoi(argv[1]);
    constexpr int width = graph::outputCount;
    constexpr int aux = graph::inputCount - width;
    static_assert(graph::portCount == 0 && (aux == 1 || aux == 2));
    constexpr int compressor = aux == 2 ? 1 : 0;
    static_assert(graph::opCount == compressor + 1 && graph::ops[compressor].kind == graph::Dsp);
    static_assert(aux == 1 || graph::ops[0].kind == graph::Sidechain);
    graph::Values shared;
    graph::Executor executor(shared, sampleRate);
    std::unique_ptr<graph::Executor> partitioned;
    if constexpr (aux == 2) partitioned = std::make_unique<graph::Executor>(shared, sampleRate);
    std::unique_ptr<dsp> reference(makeDef(aux == 2 ? 1 : 0));
    if (reference->getNumInputs() != width + 1 || reference->getNumOutputs() != width)
        return 1;
    reference->init(sampleRate);
    MapUI ui;
    reference->buildUserInterface(&ui);
    for (auto name = defControls[aux == 2 ? 1 : 0]; **name; ++name) {
        const int index = graph::Values::find(compressor, *name);
        if (index < 0)
            return 2;
        *ui.getParamZone(*name) = shared[index];
    }
    *ui.getParamZone("keyBus") = 1;
    float input[width + aux][64]{}, actual[width][64]{}, expected[width][64]{}, zero[64]{};
    float *in[width + aux], *refIn[width + 1], *out[width], *refOut[width];
    for (int c = 0; c < width; ++c) {
        in[c] = refIn[c] = input[c];
        out[c] = actual[c];
        refOut[c] = expected[c];
    }
    refIn[width] = input[width];
    constexpr int phases = aux == 2 ? 5 : 3;
    double energy[phases]{}, error = 0, partitionError = 0;
    for (int phase = 0; phase < phases; ++phase) {
        // Active silence, active external signal, then host deactivation (no aux buffer).
        for (int block = 0; block < 500; ++block) {
            int n = block % 2 ? 64 : 31;
            for (int j = 0; j < n; ++j) {
                for (int c = 0; c < width; ++c)
                    input[c][j] = c ? -0.4f : 0.6f;
                input[width][j] = phase == 1 || (aux == 2 && phase == 3) ? 0.9f : 0.f;
                if constexpr (aux == 2) {
                    input[width + 1][j] = phase == 2 ? 0.9f : phase == 3 ? -0.9f : 0.f;
                    zero[j] = std::max(std::abs(input[width][j]), std::abs(input[width + 1][j]));
                }
            }
            in[width] = phase == phases - 1 ? nullptr : input[width];
            if constexpr (aux == 2) {
                in[width + 1] = phase == phases - 1 ? nullptr : input[width + 1];
                refIn[width] = zero;
            } else
                refIn[width] = phase == 2 ? zero : input[width];
            if (!executor.process(in, out, width, n))
                return 3;
            reference->compute(n, refIn, refOut);
            if constexpr (aux == 2) {
                float alternate[width][64]{};
                for (int offset = 0; offset < n; ) {
                    const int part = std::min(n - offset, 13);
                    float *partIn[width + aux], *partOut[width];
                    for (int c = 0; c < width + aux; ++c) partIn[c] = in[c] ? in[c] + offset : nullptr;
                    for (int c = 0; c < width; ++c) partOut[c] = alternate[c] + offset;
                    if (!partitioned->process(partIn, partOut, width, part)) return 3;
                    offset += part;
                }
                for (int c = 0; c < width; ++c)
                    for (int j = 0; j < n; ++j)
                        partitionError = std::max(partitionError, double(std::abs(out[c][j] - alternate[c][j])));
            }
            for (int c = 0; c < width; ++c)
                for (int j = 0; j < n; ++j) {
                    if (!std::isfinite(out[c][j]))
                        return 4;
                    error = std::max(error, double(std::abs(out[c][j] - refOut[c][j])));
                    if (block >= 450)
                        energy[phase] += double(out[c][j]) * out[c][j];
                }
        }
    }
    std::printf("Sidechain %d+%d -> %d, %d Hz, max error %.9g, energy", width, aux, width, sampleRate, error);
    std::printf(" partition error %.9g,", partitionError);
    for (double value : energy) std::printf(" %.9g", value);
    std::printf("\n");
    bool active = energy[0] > energy[1] && energy[phases - 1] > energy[1];
    if constexpr (aux == 2)
        active = active && energy[0] > energy[2] && energy[0] > energy[3]
                        && energy[4] > energy[2] && energy[4] > energy[3];
    return error <= 1e-5 && partitionError <= 1e-5 && active ? 0 : 5;
}
