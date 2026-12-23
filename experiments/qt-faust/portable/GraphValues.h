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
    float operator[](int i) const { return i < 0 ? 0.f : v[i].load(std::memory_order_relaxed); }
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
