// SPDX-License-Identifier: GPL-3.0-or-later
// Routing of the generic executor on a graph without SynthDef (test_graph.py writes GraphData.h): copies,
// sums, A/B selection, sends through a bus with a channel map, lane mute and physical outputs.
#include "Graph.h"
#include <cstdio>

int main()
{
    graph::Values v;
    graph::Executor executor(v);
    static float in[graph::inputCount][64], out[graph::outputCount][64];
    float *inputs[graph::inputCount], *outputs[graph::outputCount];
    for (int c = 0; c < graph::inputCount; ++c)
        inputs[c] = in[c];
    for (int c = 0; c < graph::outputCount; ++c)
        outputs[c] = out[c];
    for (int j = 0; j < 64; ++j) {
        in[0][j] = .5f; // A gauche
        in[1][j] = .25f; // A droite
        in[2][j] = .1f; // B (mono)
    }
    const float bus = std::pow(10.f, -6 / 20.f);
    const float mix = .5f; // volume of A
    int failures = 0;
    auto expect = [&](const char *what, float got, float want) {
        if (std::abs(got - want) > 1e-5f) {
            std::printf("%s : %g au lieu de %g\n", what, got, want);
            ++failures;
        }
    };
    // Two blocks: the gain ramps start at their value, the second block is steady.
    for (int block = 0; block < 2; ++block)
        executor.process(inputs, outputs, graph::outputCount, 64);
    // Master L = A L (direct, after its Mix) + A R via the bus before Mix (map 2 -> 1, -6 dB, then the bus sums its copy at 0.5 + 0.5).
    expect("Master gauche", out[0][63], .5f * mix + .25f * bus);
    // Master R = A R (direct) + B selected through point B (B duplicated on both sides by its direct send).
    expect("Master droite", out[1][63], .25f * mix + .1f);
    // Cue receives only B.
    expect("Cue gauche", out[2][63], .1f);
    // Measured on the way: the input of A, its Mix, and the bus at its laneMeter after the sum. Reading them changes no output.
    expect("Mesure entrée A gauche", executor.point(0, 0)[63], .5f);
    expect("Mesure entrée A droite", executor.point(0, 1)[63], .25f);
    expect("Mesure du Mix de A", executor.point(1, 0)[63], .5f * mix);
    expect("Mesure du bus", executor.point(2, 0)[63], .25f * bus);
    expect("Entrée du bus", executor.point(3, 0)[63], .25f * bus);
    expect("Entrée Master gauche", executor.point(4, 0)[63], out[0][63]);
    expect("Entrée Master droite", executor.point(4, 1)[63], out[1][63]);
    // Muting the bus removes its contribution after the ramp of one block.
    v.at(graph::lanes[2].mute) = 1;
    for (int block = 0; block < 2; ++block)
        executor.process(inputs, outputs, graph::outputCount, 64);
    expect("Master gauche, bus muet", out[0][63], .5f * mix);
    std::puts(failures ? "ÉCHEC" : "OK");
    return failures != 0;
}
