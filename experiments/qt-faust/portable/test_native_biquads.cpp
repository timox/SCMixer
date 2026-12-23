#include "NativeBiquad.h"
#include <cassert>

using namespace mxbiquad;

int main()
{
    Section<Kind::Sos> gain;
    for (int i = 0; i < 192; ++i) {
        float y = gain(1, i < 64 ? 0 : 1, 0, 0, 0, 0, i);
        float expected = i < 64 ? 0.f : i >= 128 ? 1.f : float((i - 64) / 3) / 21.f;
        assert(std::abs(y - expected) < 1e-7);
    }

    Section<Kind::Peak> left, right;
    for (int i = 0; i < 256; ++i) {
        const float input = i == 63 ? 1.f : 0.f;
        const float db = i >= 64 && i < 128 ? 6.f : 0.f;
        float y = left(input, 1000, 1, db, i);
        assert(right(0, 1000, 1, db, i) == 0);
        assert(std::isfinite(y));
        if (i < 64 || i >= 192)
            assert(std::abs(y - input) < 1e-6);
        if (i == 70)
            assert(std::abs(y) > 1e-5); // Neutral EQ must retain its history.
    }
    left = {};
    assert(left(0, 1000, 1, 6, 0) == 0);
}
