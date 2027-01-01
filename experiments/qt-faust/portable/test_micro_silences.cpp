// SPDX-License-Identifier: GPL-3.0-or-later
#include <faust/dsp/dsp.h>
#include <faust/gui/MapUI.h>
#include <faust/gui/meta.h>
#include "effect.hpp"
#include <algorithm>
#include <cstdio>

int main()
{
    for (int rate : {48000, 192000, 384000}) {
        MicroSilences effect;
        effect.init(rate);
        MapUI ui;
        effect.buildUserInterface(&ui);
        const auto configure = [&](const char *name, float value) {
            auto *zone = ui.getParamZone(name);
            if (!zone)
                return false;
            *zone = value;
            return true;
        };
        // One window straddles the cycle boundary; it overlaps the first.
        if (!configure("cycleMs", 10) || !configure("y", .25f) ||
            !configure("t0", 0) || !configure("t1", 2) ||
            !configure("t2", 9.875f))
            return 1;
        const int cycle = rate / 100;
        const int length = rate / 4000;
        const int onsets[] = {0, rate / 500, cycle - rate / 8000};
        float in[2][64]{}, out[2][64]{};
        float *input[]{in[0], in[1]}, *output[]{out[0], out[1]};
        int cursor = 0;
        while (cursor < 3 * cycle) {
            const int count = std::min(17 + cursor % 46, 3 * cycle - cursor);
            for (int i = 0; i < count; ++i) {
                in[0][i] = 2.5f;
                in[1][i] = -1.75f;
            }
            effect.compute(count, input, output);
            for (int i = 0; i < count; ++i) {
                const int phase = (cursor+i)%cycle;
                const bool muted = std::any_of(std::begin(onsets), std::end(onsets), [=](int start) {
                    return (phase - start + cycle) % cycle < length;
                });
                for (int channel = 0; channel < 2; ++channel) {
                    const float wanted = muted ? 0.f : in[channel][i];
                    if (out[channel][i] != wanted) {
                        std::fprintf(stderr, "%d Hz, frame %d, canal %d : %g au lieu de %g\n",
                                     rate, cursor+i, channel, out[channel][i], wanted);
                        return 2;
                    }
                }
            }
            cursor += count;
        }
        // A zero length disables every window, without a gain change or ramp.
        configure("y", 0);
        effect.compute(1, input, output);
        if (out[0][0] != in[0][0] || out[1][0] != in[1][0])
            return 3;
        std::printf("%d Hz : 3 cycles, positions et durée exactes, signal inchangé hors fenêtre\n", rate);
    }
}
