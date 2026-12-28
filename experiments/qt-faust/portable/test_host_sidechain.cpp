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
    static_assert(graph::portCount == 0 && graph::inputCount == width + 1 && graph::opCount == 1);
    graph::Values shared;
    graph::Executor executor(shared, sampleRate);
    std::unique_ptr<dsp> reference(makeDef(0));
    if (reference->getNumInputs() != width + 1 || reference->getNumOutputs() != width)
        return 1;
    reference->init(sampleRate);
    MapUI ui;
    reference->buildUserInterface(&ui);
    for (auto name = defControls[0]; **name; ++name) {
        const int index = graph::Values::find(0, *name);
        if (index < 0)
            return 2;
        *ui.getParamZone(*name) = shared[index];
    }
    *ui.getParamZone("keyBus") = 1;
    float input[width + 1][64]{}, actual[width][64]{}, expected[width][64]{}, zero[64]{};
    float *in[width + 1], *refIn[width + 1], *out[width], *refOut[width];
    for (int c = 0; c < width; ++c) {
        in[c] = refIn[c] = input[c];
        out[c] = actual[c];
        refOut[c] = expected[c];
    }
    refIn[width] = input[width];
    double energy[3]{}, error = 0;
    for (int phase = 0; phase < 3; ++phase) {
        // Active silence, active external signal, then host deactivation (no aux buffer).
        for (int block = 0; block < 500; ++block) {
            int n = block % 2 ? 64 : 31;
            for (int j = 0; j < n; ++j) {
                for (int c = 0; c < width; ++c)
                    input[c][j] = c ? -0.4f : 0.6f;
                input[width][j] = phase == 1 ? 0.9f : 0.f;
            }
            in[width] = phase == 2 ? nullptr : input[width];
            refIn[width] = phase == 2 ? zero : input[width];
            if (!executor.process(in, out, width, n))
                return 3;
            reference->compute(n, refIn, refOut);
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
    std::printf("Sidechain %d+1 -> %d, %d Hz, max error %.9g, energy silent=%g active=%g deactivated=%g\n", width, width, sampleRate,
                error, energy[0], energy[1], energy[2]);
    return error <= 1e-5 && energy[0] > energy[1] && energy[2] > energy[1] ? 0 : 5;
}
