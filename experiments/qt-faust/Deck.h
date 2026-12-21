#pragma once
#include <faust/dsp/dsp.h>
#include <faust/gui/MapUI.h>
#include <faust/gui/meta.h>
#include "deckEq.hpp"
#undef FAUSTCLASS
#include "deckVcf.hpp"
constexpr int N = 64;
struct Deck
{
    deckEq eq;
    deckVcf vcf;
    MapUI controls, filter;
    float tmp[2][N], filtered[2][N];
    bool enabled = false, cue = false;
    Deck()
    {
        eq.init(48000);
        vcf.init(48000);
        eq.buildUserInterface(&controls);
        vcf.buildUserInterface(&filter);
    }
    void render(float **in, float out[][N])
    {
        float *a[] = {tmp[0], tmp[1]}, *b[] = {filtered[0], filtered[1]};
        eq.compute(N, in, a);
        if (enabled)
            vcf.compute(N, a, b);
        for (int ch = 0; ch < 2; ch++)
            for (int j = 0; j < N; j++) {
                float y = (enabled ? b : a)[ch][j] * 0.7071067811865475f;
                out[ch][j] += y;
                if (cue)
                    out[2 + ch][j] += y;
            }
    }
};
