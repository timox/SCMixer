// SPDX-License-Identifier: GPL-3.0-or-later
// Independent of the library models: two different intermediate points,
// one mono and one stereo. Include an impulse that crosses full scale.
#include <Probe.h>
#include <iostream>

namespace graph {
constexpr int Frames = 64, pointCount = 2;
constexpr int pointWidths[] = {1, 2};
}
namespace studio {
constexpr int meterPoints = 2, stripCount = 3, outputStrip = 1;
constexpr int stripWidths[] = {2, 2, 4};
using Frames = std::array<StereoProbe::Frame, 5>;
}
constexpr int channels = 2;
#include "MeterSource.h"

int main()
{
    for (int rate : {44100, 48000, 96000}) {
        MeterSource source(rate);
        int period = int(std::round(rate / (64. * 15))) * 64;
        int received = 0;
        bool valid = true;
        for (int start = 0; start < period * 2;) {
            const int n = std::min(197, period * 2 - start);
            float left[197]{}, right[197]{}, mono[197]{};
            float *out[]{left, right};
            for (int i = 0; i < n; ++i) {
                const int at = start + i;
                if (at < period) {
                    left[i] = at % 2 ? .5f : -.5f;
                    right[i] = left[i] * .5f;
                    mono[i] = at == period - 1 ? 1.25f : 0.f;
                }
            }
            source.capture(out, n, [&](int p, int c) -> const float * {
                if (p == 2) return out[c];
                if (p == 3) return c == 3 ? mono : nullptr;
                return p ? out[1 - c] : mono;
            }, [&](const studio::Frames &data) {
                const auto &[end, point, swapped, entry, transit] = data;
                valid &= entry.channels == 2 && entry.peak == end.peak && transit.channels == 4 &&
                         transit.peak == point.peak && transit.levels[0] == 0;
                valid &= end.channels == 2 && point.channels == 1 && swapped.channels == 2;
                if (!received)
                    valid &= end.peak == .5 && point.peak == 1.25 && swapped.peak == .5 &&
                             end.levels[0] > 0 && end.levels[0] == 2 * end.levels[1] &&
                             end.levels[0] == swapped.levels[1] && point.truePeak >= point.peak;
                else
                    valid &= end.peak == 0 && point.peak == 0 && swapped.peak == 0;
                ++received;
            });
            start += n;
        }
        if (!valid || received != 2)
            return 1;
        std::cout << rate << " Hz: output, mono, stereo, transient and silence OK\n";
    }
}
