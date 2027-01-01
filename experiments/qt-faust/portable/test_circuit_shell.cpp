// SPDX-License-Identifier: GPL-3.0-or-later
// Empty circuit exported by the real authoring supervisor: no DSP factory.
#include "Graph.h"
#include <cstdio>

int main()
{
    static_assert(defCount == 0);
    static_assert(graph::outputCount == 2);
    graph::Values values;
    graph::Executor executor(values, 48000);
    float source[graph::inputCount][graph::Frames]{};
    float destination[2][graph::Frames]{};
    float *inputs[graph::inputCount], *outputs[]{destination[0], destination[1]};
    for (int c = 0; c < graph::inputCount; ++c)
        inputs[c] = source[c];
    // Use asymmetric signals above unity on the main input, and distinct
    // auxiliary samples if present. No normalisation or hidden mixing.
    for (int count : {64, 17, 1, 29}) {
        for (int c = 0; c < graph::inputCount; ++c)
            for (int j = 0; j < count; ++j)
                source[c][j] = (c + 1) * (j % 2 ? -2.25f : 1.5f);
        if (!executor.process(inputs, outputs, 2, count))
            return 1;
        for (int c = 0; c < 2; ++c)
            for (int j = 0; j < count; ++j)
                if (destination[c][j] != source[c][j]) {
                    std::fprintf(stderr, "Canal %d, échantillon %d : %g au lieu de %g\n", c, j,
                                 destination[c][j], source[c][j]);
                    return 2;
                }
    }
    std::printf("Circuit vide %d->2 : identité exacte sur 111 échantillons par canal\n", graph::inputCount);
}
