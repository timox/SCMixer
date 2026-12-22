// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "../Probe.h"
#include <atomic>

struct MultibandControls
{
    static constexpr int fields = 6;
    std::atomic<bool> enabled{true};
    std::atomic<float> band[3][fields]{};
};

// Butterworth sections and the phase-matching all-pass used by SCMixer's LR4 split.
inline Biquad crossoverSection(double hz, bool high, bool allpass = false)
{
    const double w = 2 * M_PI * hz / 48000, cosine = std::cos(w), alpha = std::sin(w) / std::sqrt(2.);
    const double norm = 1 / (1 + alpha);
    if (allpass)
        return {(1 - alpha) * norm, -2 * cosine * norm, 1, 2 * cosine * norm, -(1 - alpha) * norm};
    const double edge = (1 + (high ? cosine : -cosine)) * norm / 2;
    return {edge, high ? -2 * edge : 2 * edge, edge, 2 * cosine * norm, -(1 - alpha) * norm};
}

class Multiband
{
    struct Cascade
    {
        Biquad filter[2][2]{};
        double mul[2]{1, 1}, add[2]{};
        void prepare(Biquad section, const double *settings)
        {
            for (int i = 0; i < 2; ++i) {
                for (auto &side : filter)
                    side[i] = section;
                if (settings) {
                    mul[i] = settings[2 * i];
                    add[i] = settings[2 * i + 1];
                }
            }
        }
        double run(int side, double x)
        {
            for (int i = 0; i < 2; ++i)
                x = filter[side][i].run(x) * mul[i] + add[i];
            return x;
        }
    };
    struct Band
    {
        const std::atomic<float> *controls;
        double values[MultibandControls::fields], target[MultibandControls::fields];
        double mul, add, lag, envelope = 0;
        double threshold, attack, release;
        void updateCoefficients()
        {
            threshold = std::pow(10., values[1] / 20.);
            attack = std::exp(std::log(.001) / (48 * values[4]));
            release = std::exp(std::log(.001) / (48 * values[5]));
        }

        Band(const double *saved, const std::atomic<float> *live)
            : controls(live)
            , mul(saved[6])
            , add(saved[7])
            , lag(saved[8] > 0 ? std::exp(std::log(.001) / (48000 * saved[8])) : 0)
        {
            std::copy_n(saved, MultibandControls::fields, values);
            load();
            std::copy_n(target, MultibandControls::fields, values);
            updateCoefficients();
        }

        void load()
        {
            for (int i = 0; i < MultibandControls::fields; ++i)
                target[i] = controls ? controls[i].load(std::memory_order_relaxed) : values[i];
            if (!lag && !std::equal(target + 1, target + MultibandControls::fields, values + 1)) {
                std::copy(target + 1, target + MultibandControls::fields, values + 1);
                updateCoefficients();
            }
        }

        void run(double &left, double &right)
        {
            if (lag) {
                for (int i = 1; i < MultibandControls::fields; ++i)
                    values[i] = target[i] + lag * (values[i] - target[i]);
                updateCoefficients();
            }
            const double peak = std::max(std::abs(left), std::abs(right));
            envelope = peak + (envelope - peak) * (peak < envelope ? release : attack);
            if (target[0])
                return;
            const double ratio = envelope / threshold;
            const double slope = ratio < 1 ? values[2] : values[3];
            double gain = slope == 1 ? 1 : std::pow(ratio, slope - 1);
            if (ratio < 1) {
                if (gain < 1e-15)
                    gain = 0;
                if (gain > 1e15)
                    gain = 1;
            }
            left = left * gain * mul + add;
            right = right * gain * mul + add;
        }
    };
    Cascade low, upper, midInput, mid, high;
    Biquad phase[2];
    Band band[3];
    const MultibandControls *controls;

public:
    Multiband(const double *params, const MultibandControls *live = nullptr)
        : band{{params + 18, live ? live->band[0] : nullptr},
               {params + 27, live ? live->band[1] : nullptr},
               {params + 36, live ? live->band[2] : nullptr}}
        , controls(live)
    {
        low.prepare(crossoverSection(params[0], false), params + 2);
        upper.prepare(crossoverSection(params[0], true), nullptr);
        midInput.prepare(crossoverSection(params[0], true), params + 6);
        mid.prepare(crossoverSection(params[1], false), params + 10);
        high.prepare(crossoverSection(params[1], true), params + 14);
        phase[0] = phase[1] = crossoverSection(params[1], false, true);
    }

    void render(float *left, float *right, int count, bool enabled)
    {
        for (auto &item : band)
            item.load();
        const bool active = (controls ? controls->enabled.load(std::memory_order_relaxed) : enabled)
            && !(band[0].target[0] && band[1].target[0] && band[2].target[0]);
        for (int sample = 0; sample < count; ++sample) {
            double parts[3][2];
            float *channels[] = {left, right};
            for (int side = 0; side < 2; ++side) {
                auto &input = channels[side][sample];
                if (!std::isfinite(input))
                    input = 0;
                parts[0][side] = phase[side].run(low.run(side, input));
                parts[1][side] = mid.run(side, midInput.run(side, input));
                parts[2][side] = high.run(side, upper.run(side, input));
            }
            for (int i = 0; i < 3; ++i)
                band[i].run(parts[i][0], parts[i][1]);
            if (active)
                for (int side = 0; side < 2; ++side)
                    channels[side][sample] = parts[0][side] + parts[1][side] + parts[2][side];
        }
    }
};
