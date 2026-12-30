// SPDX-License-Identifier: GPL-3.0-or-later
#include "AuditionPlayback.h"
#include <cstdio>

int main()
{
    Audition active(48000, "host.wav", "aux.wav"), inactive(48000, "host.wav", {}),
        silent(48000, "silence.wav", "aux.wav");
    Audition live(48000, {}, "aux.wav");
    float left[4][64], right[4][64];
    double energy = 0, delta = 0;
    for (int k = 0; k < 200; ++k) {
        float *a[] = {left[0], right[0]}, *b[] = {left[1], right[1]}, *s[] = {left[2], right[2]};
        if (!active.process(a, 64, k >= 50) || !inactive.process(b, 64, false) || !silent.process(s, 64, true))
            return 1;
        float *direct[] = {left[3], right[3]};
        if (!live.process(direct, 64, k >= 50, active.samples[0], active.samples[1]))
            return 5;
        for (int c = 0; c < 2; ++c)
            for (int n = 0; n < 64; ++n) {
                if (direct[c][n] != a[c][n])
                    return 6;
                if (s[c][n] != 0 || !std::isfinite(a[c][n]) || !std::isfinite(b[c][n]))
                    return 2;
                if (k < 50 && a[c][n] != b[c][n])
                    return 3;
                energy += b[c][n] * b[c][n];
                delta += std::abs(a[c][n] - b[c][n]);
            }
    }
    Playback playback{live, 2};
    float *out[] = {left[3], right[3]};
    const float *in[] = {active.samples[0], active.samples[1]};
    for (auto flags : {paOutputUnderflow, paInputOverflow, 0UL}) {
        if (Playback::render(in, out, 64, nullptr, flags, &playback) != paContinue || playback.failed
            || playback.notice != 1)
            return 7;
    }
    if (Playback::render(nullptr, out, 64, nullptr, 0, &playback) != paAbort || !playback.failed)
        return 8;
    std::printf("main energy %.9g, sum of absolute differences %.9g\n", energy, delta);
    return energy > 0 && delta > 0 ? 0 : 4;
}
