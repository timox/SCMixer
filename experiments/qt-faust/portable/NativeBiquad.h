// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <cmath>
#include <emmintrin.h>

// SuperCollider 3.14.1 FilterUGens.cpp: SOS_next_k and BPerformFilterLoop.
// FaustCollision emits one node per channel. Each node owns its own history.
// At 48 kHz, the server advances coefficients after each of 21 triples,
// then computes the 64th sample. A driver callback can split any triple.
namespace mxbiquad {
enum class Kind { Low, High, Peak, LowShelf, HighShelf, AllPass, Sos };
using Coeff = std::array<double, 5>;

inline Coeff design(Kind kind, double frequency, double q, double db)
{
    const double w = 6.283185307179586 * frequency / 48000.;
    const double c = std::cos(w);
    const double s = std::sin(w) * 0.5;
    if (kind == Kind::Low || kind == Kind::High || kind == Kind::AllPass) {
        const double alpha = s * q;
        const double r = 1. / (1. + alpha);
        const double b1 = 2. * c * r, b2 = (1. - alpha) * -r;
        if (kind == Kind::AllPass)
            return {-b2, -b1, 1., b1, b2};
        const double sign = kind == Kind::Low ? 1. : -1.;
        const double a = (1. - sign * c) * 0.5 * r;
        return {a, sign * 2. * a, a, b1, b2};
    }
    const double A = std::pow(10., db * 0.025);
    if (kind == Kind::Peak) {
        const double alpha = s * q;
        const double r = 1. / (1. + alpha / A);
        const double b1 = 2. * r * c;
        return {(1. + alpha * A) * r, -b1, (1. - alpha * A) * r, b1, (1. - alpha / A) * -r};
    }
    const double alpha = s * std::sqrt((A + 1. / A) * (q - 1.) + 2.);
    const double k = 2. * std::sqrt(A) * alpha;
    const double up = A + 1., down = A - 1., i = up * c, j = down * c;
    if (kind == Kind::LowShelf) {
        const double r = 1. / (up + j + k);
        return {A * (up - j + k) * r, 2. * A * (down - i) * r, A * (up - j - k) * r,
                2. * (down + i) * r, (up + j - k) * -r};
    }
    const double r = 1. / (up - j + k);
    return {A * (up + j + k) * r, -2. * A * (down + i) * r, A * (up + j - k) * r,
            -2. * (down - i) * r, (up - j - k) * -r};
}

struct Channels {
    float left, right;
};

struct Scalar { using Sample = double; };
struct Stereo { using Sample = __m128d; };

// Only the sample history is vectorized. The generator proves that both
// calls see the same coefficients, clock and unconditional update sequence.
template<Kind K, class Layout = Scalar> class Section
{
    using State = typename Layout::Sample;
    Coeff current{}, target{}, slope{};
    State z1{}, z2{};
    float frequency = 0, q = 0, db = 0;
    bool initial = true, moving = false;

    void update(const Coeff &next)
    {
        if (initial)
            current = next;
        target = next;
        moving = current != target;
        if (moving)
            for (int i = 0; i < 5; ++i)
                slope[i] = (target[i] - current[i]) * (1. / 21.);
    }
    static double zap(double x)
    {
        return std::abs(x) > 1e-15 && std::abs(x) < 1e15 ? x : 0.;
    }
    static __m128d zap(__m128d x)
    {
        const auto magnitude = _mm_andnot_pd(_mm_set1_pd(-0.), x);
        return _mm_and_pd(x, _mm_and_pd(_mm_cmpgt_pd(magnitude, _mm_set1_pd(1e-15)),
                                        _mm_cmplt_pd(magnitude, _mm_set1_pd(1e15))));
    }
    State step(State x, unsigned pos)
    {
        // The constructor primes the filter with one sample from zero state.
        if (initial) {
            z1 = x;
            initial = false;
        }
        const auto &[a0, a1, a2, b1, b2] = current;
        const State z = x + b1 * z1 + b2 * z2;
        const State y = a0 * z + a1 * z1 + a2 * z2;
        z2 = z1;
        z1 = z;
        if (pos == 63) {
            z1 = zap(z1);
            z2 = zap(z2);
            if constexpr (K != Kind::Sos)
                current = target;
            moving = false;
        } else if (moving && pos % 3 == 2) {
            for (int i = 0; i < 5; ++i)
                current[i] += slope[i];
        }
        return y;
    }

    void prepare(float f, float rq, float gain, int tick)
    {
        const unsigned pos = unsigned(tick) & 63;
        if (!pos && (initial || f != frequency || rq != q || gain != db)) {
            frequency = f;
            q = rq;
            db = gain;
            update(design(K, f, rq, gain));
        }
    }

public:
    float operator()(float x, float f, float rq, float gain, int tick)
    {
        prepare(f, rq, gain, tick);
        return float(step(x, unsigned(tick) & 63));
    }
    Channels operator()(float left, float right, float f, float rq, float gain, int tick)
    {
        prepare(f, rq, gain, tick);
        auto y = _mm_cvtpd_ps(step(_mm_set_pd(right, left), unsigned(tick) & 63));
        return {_mm_cvtss_f32(y), _mm_cvtss_f32(_mm_shuffle_ps(y, y, 1))};
    }
    float operator()(float x, float a0, float a1, float a2, float b1, float b2, int tick)
    {
        const unsigned pos = unsigned(tick) & 63;
        if (!pos)
            update({a0, a1, a2, b1, b2});
        return step(x, pos);
    }
};
} // namespace mxbiquad
