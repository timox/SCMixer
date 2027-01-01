// SPDX-License-Identifier: GPL-3.0-or-later
#define STUDIO_TEST
#include "Plugin.cpp"
#include "public.sdk/source/vst/hosting/parameterchanges.h"
#include <iostream>
#include <numbers>

// Measure the shipped defaults through the host callback, independently of the graph reference.
bool measure(int rate, int hz, double amplitude, bool neutral = false)
{
    Processor plugin;
    constexpr int frames = 100;
    ProcessSetup setup{kRealtime, kSample32, frames, double(rate)};
    if (plugin.initialize(nullptr) != kResultOk || plugin.setupProcessing(setup) != kResultOk ||
        plugin.setActive(true) != kResultOk)
        return false;
    float left[frames], right[frames]{}, a[frames], b[frames];
    float *in[]{left, right}, *out[]{a, b};
    AudioBusBuffers input{}, output{};
    input.numChannels = output.numChannels = 2;
    input.channelBuffers32 = in;
    output.channelBuffers32 = out;
    ProcessData d;
    d.numInputs = d.numOutputs = 1;
    d.inputs = &input;
    d.outputs = &output;
    d.numSamples = frames;
    ParameterChanges changes(count);
    if (neutral) {
        for (int i = 0; i < count; ++i) {
            if (std::strcmp(graph::values[graph::controls[i].value].control, "Boost") == 0) {
                int32 index;
                changes.addParameterData(tags[i], index)->addPoint(0, 0, index);
                d.inputParameterChanges = &changes;
            }
        }
    }
    double peak = 0, power = 0, sine = 0, cosine = 0;
    const double omega = 2 * std::numbers::pi * hz / rate;
    for (int n = 0; n < 2 * rate; n += frames) {
        for (int i = 0; i < frames; ++i)
            left[i] = float(amplitude * std::sin(omega * (n + i)));
        if (plugin.process(d) != kResultOk)
            return false;
        d.inputParameterChanges = nullptr;
        for (int i = 0; i < frames; ++i) {
            double y = a[i];
            if (!std::isfinite(y) || b[i] != 0)
                return false;
            peak = std::max(peak, std::abs(y));
            if (n >= rate) {
                if (neutral && std::abs(y - left[i]) > 1e-6)
                    return false;
                power += y * y;
                sine += y * std::sin(omega * (n + i));
                cosine += y * std::cos(omega * (n + i));
            }
        }
    }
    plugin.setActive(false);
    plugin.terminate();
    double fundamental = 2 * std::hypot(sine, cosine) / rate;
    double gain = 20 * std::log10(fundamental / amplitude);
    double residual = std::sqrt(std::max(0., 2 * power / rate - fundamental * fundamental)) / fundamental;
    std::cout << rate << " Hz, " << hz << " Hz, input " << amplitude << ", gain " << gain
              << " dB, peak " << peak << ", THD+N " << residual * 100 << "%\n";
    if (peak > 0.98001 || !(residual < 0.001))
        return false;
    if (amplitude > 0.5)
        return gain >= -0.01 && gain < 0.3;
    const double expected = !neutral && hz == 80 ? 6 : 0;
    return std::abs(gain - expected) < 0.1;
}

int main()
{
    bool ok = true;
    for (int rate : {44100, 48000, 96000}) {
        ok &= measure(rate, 80, 0.1);
        ok &= measure(rate, 80, 0.1, true);
        ok &= measure(rate, 1000, 0.1);
        ok &= measure(rate, 80, 0.95);
    }
    return ok ? 0 : 1;
}
