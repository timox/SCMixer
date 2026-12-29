// SPDX-License-Identifier: GPL-3.0-or-later
// Routing of the generic executor on a graph without SynthDef (test_graph.py writes GraphData.h): copies,
// sums, A/B selection, sends through a bus with a channel map, lane mute and physical outputs.
#include "Graph.h"
#include "../Probe.h"
#include <cstdio>

int main()
{
    graph::Values v;
    graph::Executor executor(v, 48000);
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
        for (int c = 0; c < 6; ++c)
            in[3 + c][j] = float(c + 1) / 8.f;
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
    expect("Sonde source avec Mix", graph::probeWidth(0), 2);
    expect("Sonde après Mix", executor.probe(0, 0)[63], .5f * mix);
    // The neutral entry must observe its real six-channel bus, not an unwritten post-Mix.
    expect("Largeur entrée neutre", graph::probeWidth(5), 6);
    for (int c = 0; c < 6; ++c) {
        expect("Sortie circuit neutre", out[4 + c][63], in[3 + c][63]);
        if (c < graph::probeWidth(5))
            expect("Sonde entrée neutre", executor.probe(5, c)[63], in[3 + c][63]);
    }
    expect("Mesure du bus", executor.point(2, 0)[63], .25f * bus);
    expect("Entrée du bus", executor.point(3, 0)[63], .25f * bus);
    expect("Entrée Master gauche", executor.point(4, 0)[63], out[0][63]);
    expect("Entrée Master droite", executor.point(4, 1)[63], out[1][63]);
    // The existing bus now has two additional measured channels, not sent to Master.
    // The same scope/meter probe must read all of them at the entry and end.
    expect("Largeur du bus", graph::probeWidth(2), 4);
    expect("Largeur de l’entrée mesurée", graph::pointWidths[3], 4);
    expect("Largeur du Mix", graph::pointWidths[1], 2);
    expect("Largeur de l’entrée mono", graph::pointWidths[5], 1);
    StereoProbe entry(graph::pointWidths[3]), lane(graph::probeWidth(2)), mono(graph::pointWidths[5]);
    StereoProbe::Frame entryFrame{}, laneFrame{}, monoFrame{};
    for (int block = 0; block < 301; ++block) {
        executor.process(inputs, outputs, graph::outputCount, 64);
        const float *fromEntry[4], *fromLane[4];
        for (int c = 0; c < 4; ++c) {
            fromEntry[c] = executor.point(3, c);
            fromLane[c] = executor.probe(2, c);
        }
        entry.process(fromEntry, &entryFrame);
        lane.process(fromLane, &laneFrame);
        const float *fromMono[]{executor.point(5, 0)};
        mono.process(fromMono, &monoFrame);
    }
    for (const auto *frame : {&entryFrame, &laneFrame}) {
        expect("Voies mesurées", frame->channels, 4);
        expect("Niveau voie 3", frame->levels[2], .5f * bus);
        expect("Niveau voie 4", frame->levels[3], .25f * bus);
        expect("Crête globale", frame->peak, .5f * bus);
        expect("RMS global", frame->rms, std::sqrt((.25f * .25f + .5f * .5f + .25f * .25f) / 4) * bus);
        expect("Puissance non définie sans affectation des haut-parleurs", frame->power, -1);
        expect("Corrélation non définie", frame->correlation, -2);
        expect("Crête inter-échantillons non définie", frame->truePeak, -1);
    }
    expect("Une seule voie mono", monoFrame.channels, 1);
    expect("RMS mono", monoFrame.rms, .1f);
    expect("Crête mono", monoFrame.peak, .1f);
    expect("Corrélation mono non définie", monoFrame.correlation, -2);
    // Muting the bus removes its contribution after the ramp of one block.
    v.at(graph::lanes[2].mute) = 1;
    for (int block = 0; block < 2; ++block)
        executor.process(inputs, outputs, graph::outputCount, 64);
    expect("Master gauche, bus muet", out[0][63], .5f * mix);
    // Change the same controls at the same sample positions, including a retarget mid-transition.
    // The alternate partition ends a fade-out inside a callback; reactivation must see the same DSP state.
    constexpr int transitionFrames = 400;
    float trace[2][graph::outputCount][transitionFrames]{};
    float sumGain[transitionFrames]{};
    const int events[] = {0, 64, 128, 160, 192, 272, 336, transitionFrames};
    const float bypass[] = {1, 0, 1, 0, 1, 0, 0};
    const float selected[] = {1, 0, 1, .5f, 1, .25f, .25f};
    const float left[] = {.5f, 0, 1, .25f, .25f, .25f, .25f};
    const float right[] = {.5f, .5f, .25f, .25f, .75f, .75f, .75f};
    const float direct[] = {1, .3f, .75f, .2f, 1, .9f, .9f};
    const float mapped[] = {bus, .25f, .9f, .1f, .2f, bus, bus};
    const int blocks[] = {7, 25, 16, 9, 60};
    const int sum = graph::lanes[2].ops + 2;  // entry anchor, Tap, Sum
    if (graph::ops[sum].kind != graph::Sum) return 2;
    for (int partition = 0; partition < 2; ++partition) {
        graph::Values controls;
        graph::Executor render(controls, 48000);
        int part = 0;
        for (int event = 0; event + 1 < int(sizeof(events) / sizeof(*events)); ++event) {
            controls.at(graph::ops[1].bypass) = bypass[event];
            controls.at(graph::ops[sum].values) = left[event];
            controls.at(graph::ops[sum].values + 1) = right[event];
            controls.at(graph::ops[graph::lanes[1].ops + 3].values) = selected[event];
            controls.at(graph::sends[graph::lanes[0].sends].gain) = direct[event];
            controls.at(graph::sends[graph::lanes[0].sends + 1].gain) = mapped[event];
            for (int offset = events[event]; offset < events[event + 1];) {
                const int limit = partition ? blocks[part++ % (sizeof(blocks) / sizeof(*blocks))] : 64;
                const int count = std::min(limit, events[event + 1] - offset);
                render.process(inputs, outputs, graph::outputCount, count);
                for (int c = 0; c < graph::outputCount; ++c)
                    std::copy_n(outputs[c], count, trace[partition][c] + offset);
                if (!partition)
                    for (int j = 0; j < count; ++j)
                        sumGain[offset + j] = render.point(2, 0)[j] / render.point(3, 0)[j];
                offset += count;
            }
        }
    }
    // Reference endpoints: A/B needs all 64 samples to reach A and then starts its reverse.
    expect("Select avant la fin", trace[0][2][126], .1f / 64);
    expect("Select fin de transition", trace[0][2][127], 0);
    // The input and its copy are equal: their sum gain exposes the SC left/right phase.
    expect("Sum premier échantillon inchangé", sumGain[64], 1);
    expect("Sum dernier échantillon de transition", sumGain[127], .5f + .5f / 64);
    expect("Sum cible établie", sumGain[128], .5f);
    // At 160 the previous gains are halfway (.5, .375); retarget left only.
    expect("Sum reprise à mi-transition", sumGain[160], .875f);
    expect("Sum deuxième reprise", sumGain[192], .625f);
    float maxError = 0;
    for (int c = 0; c < graph::outputCount; ++c)
        for (int j = 0; j < transitionFrames; ++j) {
            const float error = std::abs(trace[0][c][j] - trace[1][c][j]);
            if (!std::isfinite(error))
                throw std::runtime_error("Signal non fini pendant la transition");
            maxError = std::max(maxError, error);
        }
    std::printf("Écart maximal des transitions suivant le découpage : %.9g\n", maxError);
    expect("Transitions indépendantes de la taille de bloc", maxError, 0);
    // A Lag in seconds must retain its duration at the host's actual rate.
    graph::Values lagControls;
    lagControls.at(graph::ops[2].aux) = .01f;
    graph::Executor lagged(lagControls, 96000);
    lagged.process(inputs, outputs, graph::outputCount, 64);
    lagControls.at(graph::ops[2].a) = 0.f;
    for (int block = 0; block < 15; ++block)
        lagged.process(inputs, outputs, graph::outputCount, 64);
    const float lagAfter10ms = lagged.point(1, 0)[63];
    std::printf("Lag à 96 kHz après 10 ms : %.9g\n", lagAfter10ms);
    expect("Lag à 96 kHz", lagAfter10ms, .5f * mix * .001f);
    try {
        graph::Executor invalid(lagControls, 0);
        ++failures;
    } catch (const std::invalid_argument &) {
    }
    std::puts(failures ? "ÉCHEC" : "OK");
    return failures != 0;
}
