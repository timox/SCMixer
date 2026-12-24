// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cmath>
#include <cstring>
#include <emmintrin.h>

namespace mxoutput {
// Low two lanes are L/R. Keep the two double histories separate and round
// to float between SOS sections, as in SuperCollider's SOS_next_k.
struct StereoSection {
    __m128d z1{}, z2{};
    double coeff[5]{}, slope[5]{};
    bool first = true, moving = false;

    void begin(const float *values, const int *index)
    {
        moving = false;
        for (int i = 0; i < 5; ++i) {
            double next = values[index[i]];
            if (first)
                coeff[i] = next;
            slope[i] = (next - coeff[i]) * (1. / 21.);
            moving |= next != coeff[i];
        }
    }

    bool sameState(const StereoSection &other) const
    {
        // Compare the actual bits, including signed zeros. An inactive slope
        // is overwritten by begin() before it can affect a later ramp.
        return first == other.first && moving == other.moving
            && std::memcmp(coeff, other.coeff, sizeof coeff) == 0
            && std::memcmp(&z1, &other.z1, sizeof z1) == 0
            && std::memcmp(&z2, &other.z2, sizeof z2) == 0
            && (!moving || std::memcmp(slope, other.slope, sizeof slope) == 0);
    }

    static __m128d zap(__m128d x)
    {
        auto a = _mm_andnot_pd(_mm_set1_pd(-0.), x);
        return _mm_and_pd(x, _mm_and_pd(_mm_cmplt_pd(a, _mm_set1_pd(1e15)), _mm_cmpgt_pd(a, _mm_set1_pd(1e-15))));
    }

    template<bool Ramp> void run(__m128 *samples, int size, int pos)
    {
        auto p = z1, q = z2;
        auto a = _mm_set1_pd(coeff[0]), b = _mm_set1_pd(coeff[1]), c = _mm_set1_pd(coeff[2]);
        auto d = _mm_set1_pd(coeff[3]), e = _mm_set1_pd(coeff[4]);
        for (int i = 0; i < size; ++i) {
            auto z = _mm_cvtps_pd(samples[i]) + d * p + e * q;
            samples[i] = _mm_cvtpd_ps(a * z + b * p + c * q);
            q = p;
            p = z;
            if constexpr (Ramp) {
                if ((i + pos) % 3 == 2) {
                    a += _mm_set1_pd(slope[0]);
                    b += _mm_set1_pd(slope[1]);
                    c += _mm_set1_pd(slope[2]);
                    d += _mm_set1_pd(slope[3]);
                    e += _mm_set1_pd(slope[4]);
                }
            }
        }
        if constexpr (Ramp) {
            coeff[0] = _mm_cvtsd_f64(a);
            coeff[1] = _mm_cvtsd_f64(b);
            coeff[2] = _mm_cvtsd_f64(c);
            coeff[3] = _mm_cvtsd_f64(d);
            coeff[4] = _mm_cvtsd_f64(e);
        }
        z1 = pos + size == 64 ? zap(p) : p;
        z2 = pos + size == 64 ? zap(q) : q;
    }

    void process(__m128 *samples, int size, int pos)
    {
        if (first) {
            z1 = _mm_cvtps_pd(samples[0]);
            first = false;
        }
        if (moving)
            run<true>(samples, size, pos);
        else
            run<false>(samples, size, pos);
    }
};

struct Band {
    StereoSection first, second;
    float previous = 0, target = 0;

    void begin(const float *values, const int *index)
    {
        first.begin(values, index);
        second.begin(values, index + 5);
        previous = first.first ? values[index[10]] : target;
        target = values[index[10]];
    }

    bool dry() const { return target == 0 && previous == 0; }

    void process(__m128 *bus, int size, int pos)
    {
        __m128 wet[64];
        std::copy_n(bus, size, wet);
        first.process(wet, size, pos);
        second.process(wet, size, pos);
        if (dry())
            return; // Both histories have advanced, including disabled bands.
        for (int j = 0; j < size; ++j) {
            float gain = previous + (target - previous) * float(pos + j) / 64.f;
            bus[j] += (wet[j] - bus[j]) * _mm_set1_ps(gain);
        }
    }
};

struct Equalizer {
    Band bands[8];

    void process(float **in, float **out, int start, int size, int pos, const float *v,
                 const int (&index)[8][11], bool bypass)
    {
        __m128 bus[64];
        for (int i = 0; i < size; ++i)
            bus[i] = _mm_setr_ps(out[0][start+i], out[1][start+i], 0, 0);
        if (!pos)
            for (int k = 0; k < 8; ++k)
                bands[k].begin(v, index[k]);
        for (int k = 0; k < 8;) {
            // Adjacent dry bands see the same input. Advance equal histories
            // once, then give each band its own state for the next callback.
            int end = k + 1;
            if (bands[k].dry())
                while (end < 8 && bands[end].dry()
                       && bands[k].first.sameState(bands[end].first)
                       && bands[k].second.sameState(bands[end].second))
                    ++end;
            bands[k].process(bus, size, pos);
            for (int j = k + 1; j < end; ++j) {
                bands[j].first = bands[k].first;
                bands[j].second = bands[k].second;
            }
            k = end;
        }
        for (int i = 0; i < size; ++i) {
            out[0][start+i] = bypass ? in[0][start+i] : bus[i][0];
            out[1][start+i] = bypass ? in[1][start+i] : bus[i][1];
        }
    }
};
} // namespace mxoutput
