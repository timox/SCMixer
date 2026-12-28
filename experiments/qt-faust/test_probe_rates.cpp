#include "Probe.h"
#include <iostream>

int main()
{
    for (int rate : {44100, 48000, 96000, 192000}) {
        StereoProbe probe(2, rate);
        StereoProbe::Frame frame{};
        float samples[64];
        const int blocks = int(std::round(rate * .4 / 64));
        for (int i = 0; i < blocks * 2; ++i) {
            for (int j = 0; j < 64; ++j)
                samples[j] = float(.5 * std::sin(2 * StereoProbe::pi * 1000 * (i * 64 + j) / rate));
            probe.process(samples, samples, &frame);
        }
        auto band = std::max_element(frame.bands, frame.bands + 31) - frame.bands;
        if (band != 17 || std::abs(frame.rms - std::sqrt(.125)) > .001)
            return 1;
        std::fill_n(samples, 64, 0.f);
        for (int i = 0; i <= blocks; ++i) {
            probe.process(samples, samples, &frame);
            if (i == blocks / 2 && std::abs(frame.rms - .25) > .005)
                return 2;
        }
        if (frame.rms > 1e-6)
            return 3;
        std::fill_n(samples, 64, .5f);
        probe.process(samples, samples, nullptr);
        probe.reset();
        std::fill_n(samples, 64, 0.f);
        probe.process(samples, samples, &frame);
        if (frame.peak != 0 || frame.truePeak != 0 || frame.rms != 0 || frame.bands[17] != 0)
            return 4;
        std::cout << rate << " Hz: 1 kHz, 400 ms OK\n";
    }
}
