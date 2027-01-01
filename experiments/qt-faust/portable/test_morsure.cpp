// SPDX-License-Identifier: GPL-3.0-or-later
#include <faust/dsp/dsp.h>
#include <faust/gui/MapUI.h>
#include <faust/gui/meta.h>
#include "original.hpp"
// Faust's generated header uses this macro for the class name.
#undef FAUSTCLASS
#include "rebuilt.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>

int main()
{
    for (int rate : {44100, 48000, 96000, 192000}) {
        OriginalMorsure original;
        RebuiltMorsure rebuilt;
        MapUI originalUI, rebuiltUI;
        original.init(rate);
        rebuilt.init(rate);
        original.buildUserInterface(&originalUI);
        rebuilt.buildUserInterface(&rebuiltUI);
        const auto configure = [&](const char *name, float value) {
            auto *a = originalUI.getParamZone(name);
            auto *b = rebuiltUI.getParamZone(name);
            if (!a || !b)
                return false;
            *a = *b = value;
            return true;
        };
        float in[2][256]{}, outA[2][256]{}, outB[2][256]{};
        float *input[]{in[0], in[1]}, *a[]{outA[0], outA[1]}, *b[]{outB[0], outB[1]};
        float peak = 0;
        int cursor = 0;
        // Eight seconds, with sync off, unavailable host tempo, host BPM only,
        // host-position sync, changes in controls and a tempo outside the clamp.
        for (int block = 0; cursor < 8 * rate; ++block) {
            const int count = std::min(17 + (block * 31) % 240, 8 * rate - cursor);
            const int segment = cursor / rate;
            if (!configure("sync", segment >= 1 ? 1.f : 0.f) ||
                !configure("hostBpm", segment < 2 ? 0.f : segment < 7 ? 177.f : 321.f) ||
                !configure("hostPositioned", segment >= 3 ? 1.f : 0.f) ||
                !configure("hostPhase", std::fmod(float(cursor) / rate * 0.41f, 1.f)))
                return 1;
            if (segment >= 4 &&
                (!configure("drive", segment == 4 ? 1.f : 24.f) ||
                 !configure("base", segment == 5 ? 1500.f : 70.f) ||
                 !configure("decay", segment == 6 ? 12.f : 1.f) ||
                 !configure("octaves", segment == 6 ? 5.f : 1.f) ||
                 !configure("resonance", segment == 7 ? .95f : .1f) ||
                 !configure("niveau", segment == 7 ? .8f : .42f) ||
                 !configure("bpm", segment == 7 ? 220.f : 60.f)))
                return 2;
            for (int i = 0; i < count; ++i) {
                const double t = double(cursor + i) / rate;
                in[0][i] = float(.37 * std::sin(628.3185307179587 * t) + .21 * std::sin(14996.547332 * t));
                in[1][i] = float(.23 * std::sin(979.548589 * t) - .14 * std::cos(32469.995 * t));
            }
            original.compute(count, input, a);
            rebuilt.compute(count, input, b);
            for (int ch = 0; ch < 2; ++ch) {
                for (int i = 0; i < count; ++i) {
                    if (!std::isfinite(a[ch][i]) || std::memcmp(&a[ch][i], &b[ch][i], sizeof(float)) != 0) {
                        std::fprintf(stderr, "%d Hz, frame %d, canal %d : %g != %g\n", rate, cursor+i, ch, a[ch][i], b[ch][i]);
                        return 3;
                    }
                    peak = std::max(peak, std::abs(a[ch][i]));
                }
            }
            cursor += count;
        }
        if (peak == 0)
            return 4;
        std::printf("%d Hz : %d trames stéréo, écart bit à bit nul, crête %g\n", rate, cursor, peak);
    }
}
