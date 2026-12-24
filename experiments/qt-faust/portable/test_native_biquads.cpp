#include "StereoEq.h"
#include "NativeBiquad.h"
#include "MixArithmetic.h"
#include <cassert>
#include <limits>

using namespace mxbiquad;

int main()
{
    Section<Kind::Peak, Stereo> pair;
    Section<Kind::Peak> scalarL, scalarR;
    for (int t = 0; t < 65536; ++t) {
        if (t == 32768) {
            pair = {};
            scalarL = scalarR = {};
        }
        float a = float(t % 27 - 13) / 16, b = t < 8192 ? 0.f : float(t % 19 - 9) / 16;
        float f = 75.f + (t / 64 % 97) * 50, db = float((t / 256) % 25 - 12);
        auto y = pair(a, b, f, .7f, db, t);
        assert(y.left == scalarL(a, f, .7f, db, t));
        assert(y.right == scalarR(b, f, .7f, db, t));
    }
    // Check signed zeros, products that round to zero, and actual fused cancellation.
    auto same = [](float got, float ref) {
        assert(got == ref && std::signbit(got) == std::signbit(ref));
    };
    for (float x : {0.f, -0.f, .125f, -.75f, -std::numeric_limits<float>::min(), 1.00000011920928955078125f}) {
        for (float y : {0.f, -0.f, .25f, -.5f, .99999988079071044921875f}) {
            same(mxmix::madd(x, 1.f, y), std::fma(x, 1.f, y));
            same(mxmix::madd(x, -1.f, y), std::fma(x, -1.f, y));
            same(mxmix::madd(x, y, 0.f), std::fma(x, y, 0.f));
            same(mxmix::madd(x, y, -0.f), std::fma(x, y, -0.f));
            same(mxmix::madd(x, y, -1.f), std::fma(x, y, -1.f));
        }
    }

    Section<Kind::Sos> gain;
    for (int i = 0; i < 192; ++i) {
        float y = gain(1, i < 64 ? 0 : 1, 0, 0, 0, 0, i);
        float expected = i < 64 ? 0.f : i >= 128 ? 1.f : float((i - 64) / 3) / 21.f;
        assert(std::abs(y - expected) < 1e-7);
    }

    // SuperCollider 3.14.1 FilterUGens.cpp, BPeakEQ_Ctor and BPeakEQ_next_kkk.
    // At nonzero gain, treating rq as an octave width changes the response.
    for (double db : {-9., 6.}) {
        const double w = 2. * std::acos(-1.) * 1000. / 48000.;
        const double alpha = std::sin(w) * .5 * .7, a = std::pow(10., db / 40.);
        const double d = 1. + alpha / a;
        const Coeff expected = {(1. + alpha * a) / d, -2. * std::cos(w) / d, (1. - alpha * a) / d,
                                2. * std::cos(w) / d, (alpha / a - 1.) / d};
        const auto actual = design(Kind::Peak, 1000., .7, db);
        for (int i = 0; i < 5; ++i)
            assert(std::abs(actual[i] - expected[i]) < 1e-14);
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

    // Compare stereo processing against four independent scalar filters.
    // Split calls inside coefficient triples and switch a warmed band on/off.
    mxoutput::Band band;
    Section<Kind::Sos> stages[2][2];
    int index[] = {0,1,2,3,4,5,6,7,8,9,10};
    float v[] = {1,0,0,.4f,-.2f,.8f,.1f,.2f,.2f,-.1f,0};
    for (int block = 0; block < 20; ++block) {
        float old = v[10];
        v[10] = float((block / 2) % 2);
        v[0] = 1.f + .01f * block;
        // Warm the identity section, change to a real second stage,
        // then return to identity before the next change of slope.
        const bool steep = (block >= 4 && block < 7) || block >= 15;
        v[5] = steep ? .8f : 1.f;
        v[6] = steep ? .1f : 0.f;
        v[7] = steep ? .2f : 0.f;
        v[8] = steep ? .2f - .01f * block : 0.f;
        v[9] = steep ? -.1f : 0.f;
        int pos = 0;
        for (int n : {1, 16, 5, 41, 1}) {
            __m128 bus[64];
            for (int i = 0; i < n; ++i)
                bus[i] = _mm_setr_ps(.01f*(i+1), -.02f*(i+2), 0, 0);
            if (!pos)
                band.begin(v, index);
            band.process(bus, n, pos);
            for (int i = 0; i < n; ++i) {
                for (int ch = 0; ch < 2; ++ch) {
                    const float x = ch ? -.02f*(i+2) : .01f*(i+1);
                    float y = x;
                    for (int k = 0; k < 2; ++k) {
                        auto *a = v + 5*k;
                        y = stages[ch][k](y,a[0],a[1],a[2],a[3],a[4],pos+i);
                    }
                    float wet = old + (v[10]-old)*(pos+i)/64.f;
                    assert(bus[i][ch] == x + (y-x)*wet);
                }
            }
            pos += n;
        }
    }

    // Unity can skip arithmetic, but not the priming sample, delay
    // history, or denormal cleanup on a split block.
    mxoutput::StereoSection unity;
    unity.coeff[0] = 1.;
    __m128 sample = _mm_setr_ps(.25f, -.75f, 0, 0);
    assert(unity.trackUnity(&sample, 1, 0));
    assert(unity.z1[0] == .25 && unity.z2[1] == -.75);
    sample = _mm_setr_ps(1.e-20f, .5f, 0, 0);
    assert(unity.trackUnity(&sample, 1, 63));
    assert(unity.z1[0] == 0 && unity.z1[1] == .5 && unity.z2[0] == .25);
    for (float special : {-0.f, std::numeric_limits<float>::infinity(), std::numeric_limits<float>::quiet_NaN()}) {
        sample = _mm_setr_ps(special, 1, 0, 0);
        assert(!unity.trackUnity(&sample, 1, 0));
    }
    assert(unity.z1[1] == .5 && unity.z2[0] == .25);

    // Compare the grouped equalizer with eight independent bands. Separate
    // adjacent histories, return to identical coefficients, then open a band
    // to expose any lost state. Interrupt ramps and bypass inside callbacks.
    mxoutput::Equalizer grouped;
    mxoutput::Band separate[8];
    float params[8*11]{};
    int ids[8][11];
    for (int k = 0; k < 8; ++k)
        for (int j = 0; j < 11; ++j)
            ids[k][j] = 11*k+j;
    for (int block = 0; block < 40; ++block) {
        for (int k = 0; k < 8; ++k) {
            float *p = params + 11*k;
            p[0] = .9f;
            p[3] = (block == 4 && k == 3) ? .7f : .45f;
            p[4] = -.12f;
            p[5] = .85f;
            p[6] = .1f;
            p[8] = (block == 10 && k == 6) ? -.2f : .3f;
            p[9] = -.15f;
            p[10] = (block == 2 && k == 2) || (block == 6 && k == 3)
                || (block == 12 && k == 6) || (block >= 15 && (block+k)%4 == 0);
            separate[k].begin(params, ids[k]);
        }
        float left[64], right[64], dry[64]{};
        float *out[] = {left,right}, *in[] = {dry,dry};
        int pos = 0;
        for (int n : {1,2,17,40,4}) {
            __m128 bus[64];
            for (int j = 0; j < n; ++j) {
                left[pos+j] = .003f*(j+block+1);
                right[pos+j] = -.002f*(j+3);
                bus[j] = _mm_setr_ps(left[pos+j],right[pos+j],0,0);
            }
            bool bypass = block == 6 && pos == 3;
            grouped.process(in,out,pos,n,pos,params,ids,bypass);
            for (auto &section : separate)
                section.process(bus,n,pos);
            for (int j = 0; j < n; ++j)
                for (int ch = 0; ch < 2; ++ch)
                    assert(out[ch][pos+j] == (bypass ? 0.f : bus[j][ch]));
            for (int k = 0; k < 8; ++k) {
                assert(grouped.bands[k].first.sameState(separate[k].first));
                assert(grouped.bands[k].second.sameState(separate[k].second));
            }
            pos += n;
        }
    }
}
