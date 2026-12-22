#include "Multiband.h"
#include <cassert>

int main()
{
    double profile[45]{250, 4000};
    for (int i = 2; i < 18; i += 2)
        profile[i] = 1;
    const double band[] = {1, -24, 1, .25, 5, 100, 1, 0, 0};
    for (int i = 18; i < 45; i += 9)
        std::copy(std::begin(band), std::end(band), profile + i);
    MultibandControls controls;
    for (auto &row : controls.band)
        for (int i = 0; i < MultibandControls::fields; ++i)
            row[i] = band[i];
    Multiband compressor(profile, &controls);
    Multiband partitioned(profile, &controls);
    double dryEnergy = 0, compressedEnergy = 0;
    for (int block = 0; block < 240; ++block) {
        float left[64], right[64], splitLeft[64], splitRight[64];
        for (int i = 0; i < 64; ++i) {
            left[i] = splitLeft[i] = .8 * std::sin(2 * M_PI * 1000 * (block * 64 + i) / 48000.);
            right[i] = splitRight[i] = left[i] * .25f;
        }
        if (block == 8)
            controls.band[1][0] = 0;
        compressor.render(left, right, 64, true);
        partitioned.render(splitLeft, splitRight, 19, true);
        partitioned.render(splitLeft + 19, splitRight + 19, 45, true);
        for (int i = 0; i < 64; ++i) {
            const float dry = .8 * std::sin(2 * M_PI * 1000 * (block * 64 + i) / 48000.);
            assert(std::isfinite(left[i]) && std::isfinite(right[i]));
            assert(left[i] == splitLeft[i] && right[i] == splitRight[i]);
            assert(std::abs(right[i] - .25 * left[i]) < 1e-6);
            if (block < 8)
                assert(left[i] == dry);
            if (block > 140) {
                compressedEnergy += left[i] * left[i];
                dryEnergy += dry * dry;
            }
        }
    }
    assert(compressedEnergy > 0 && compressedEnergy < dryEnergy * .5);

    float left[] = {.12f, -.34f}, right[] = {.44f, -.56f};
    controls.enabled = false;
    compressor.render(left, right, 2, false);
    assert(left[0] == .12f && left[1] == -.34f && right[0] == .44f && right[1] == -.56f);
    profile[36 + 8] = 2;
    profile[36] = 0;
    for (int i = 0; i < MultibandControls::fields; ++i) {
        controls.band[1][i] = profile[27 + i];
        controls.band[2][i] = profile[36 + i];
    }
    controls.enabled = true;
    controls.band[2][1] = -60;
    Multiband editedBeforeStart(profile, &controls);
    profile[36 + 1] = -60;
    Multiband freshProfile(profile);
    float liveL[64]{}, liveR[64]{}, savedL[64]{}, savedR[64]{};
    for (int i = 0; i < 64; ++i) {
        liveL[i] = savedL[i] = .8 * std::sin(2 * M_PI * 10000 * i / 48000.);
        liveR[i] = savedR[i] = liveL[i];
    }
    editedBeforeStart.render(liveL, liveR, 64, true);
    freshProfile.render(savedL, savedR, 64, true);
    assert(std::equal(std::begin(liveL), std::end(liveL), std::begin(savedL)));
}
