// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cmath>

namespace mxmix {
// Only fold operations with one rounding. Preserve real fused operations,
// including the ones computing pan indices. Specialize only compile-time constants.
inline float madd(float x, float y, float z)
{
#if defined(__GNUC__) && !defined(__FMA__)
    if (__builtin_constant_p(y) && y == 1.f)
        return x + z;
    if (__builtin_constant_p(y) && y == -1.f)
        return z - x;
    if (__builtin_constant_p(z) && z == 0.f) {
        // Add the signed zero only for an exact zero product. A nonzero
        // product rounded to -0 must retain its sign.
        const float product = x * y;
        return (x == 0.f || y == 0.f) ? product + z : product;
    }
#endif
    return std::fma(x, y, z);
}
}
