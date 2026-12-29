// SPDX-License-Identifier: GPL-3.0-or-later
#include "Audio.h"
#include <cmath>
#include <cstdio>

extern "C" Audio *createAudioFramesV4(Data *);

int main()
{
    static_assert(graph::inputCount == 2 && graph::outputCount == 2 && graph::portCount == 2);
    Data aligned, split;
    auto *whole = createAudioFramesV4(&aligned);
    auto *partial = createAudioFramesV4(&split);
    if (!whole || !partial) {
        std::fprintf(stderr, "%s %s\n", aligned.error, split.error);
        return 1;
    }
    double energy[2]{};
    for (int block = 0; block < 1500; ++block) {
        float input[2][64], output[2][64], fragment[2][64], actual[2][64];
        for (int c = 0; c < 2; ++c)
            for (int i = 0; i < 64; ++i)
                input[c][i] = .2f * std::sin((block * 64 + i) * (.011f + .007f * c));
        const auto timeUs = [block](int offset) { return (int64_t(block) * 64 + offset) * 1000000 / 48000; };
        whole->process(input, output, 0, 64, timeUs(0));
        const int boundary = 1 + block % 63;
        for (int offset : {0, boundary}) {
            const int count = offset ? 64 - offset : boundary;
            for (int c = 0; c < 2; ++c)
                std::copy_n(input[c] + offset, count, fragment[c]);
            partial->process(fragment, actual, offset, count, timeUs(offset));
            for (int c = 0; c < 2; ++c)
                for (int i = 0; i < count; ++i) {
                    const float y = actual[c][i];
                    if (!std::isfinite(y) || y != output[c][i + offset])
                        return 2;
                    energy[c] += y * y;
                }
        }
    }
    whole->destroy();
    partial->destroy();
    std::printf("Standalone L/R energy %g %g\n", energy[0], energy[1]);
    return energy[0] > 0 && energy[1] > 0 ? 0 : 3;
}
