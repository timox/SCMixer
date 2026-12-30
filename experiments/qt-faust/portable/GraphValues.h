// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Values of the portable graph shared by the interface and the audio DLL: one atomic float per setting.
#include <atomic>
#include <memory>
#include <string>
#include "GraphData.h"

namespace graph {
struct Values
{
    std::unique_ptr<std::atomic<float>[]> v{new std::atomic<float>[valueCount ? valueCount : 1]};
    Values() { reset(); }
    void reset()
    {
        for (int i = 0; i < valueCount; ++i)
            v[i] = values[i].initial;
    }
    float operator[](int i) const
    {
        if (i < 0)
            return 0.f;
        const float base = v[i].load(std::memory_order_relaxed);
#ifdef SCMIXER_PARAMETER_LINKS
        if (const int slot = linkSlots[i]; slot >= 0) {
            // Use the exposed source value, never its DSP result. Host automation
            // and saved state retain the target's independent base value.
            const auto &link = parameterLinks[slot];
            const auto &target = controls[link.target];
            const double delta = link.offset(v[link.source].load(std::memory_order_relaxed));
            return float(std::clamp(base + delta, double(target.min), double(target.max)));
        }
#endif
        return base;
    }
    // A Wet/Dry sum exposes one percentage. Read it once for both complementary gains.
    struct Gains { float left, right; };
    Gains sumGains(const Op &op) const
    {
        if (op.bypass < 0)
            return {(*this)[op.values], (*this)[op.values + 1]};
        const float wet = (*this)[op.bypass] ? 1.f : (*this)[op.values] / 100.f;
        return {wet, 1.f - wet};
    }
    std::atomic<float> &at(int i) { return v[i]; }
    // Value of an operation by its control name, or -1.
    static int find(int op, const char *control)
    {
        for (int k = ops[op].values; k < ops[op].values + ops[op].count; ++k)
            if (std::string(values[k].control) == control)
                return k;
        return -1;
    }
};
} // namespace graph
