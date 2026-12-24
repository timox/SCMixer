#include "StereoEq.h"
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
        v[8] = .2f - .01f * block;
        int pos = 0;
        for (int n : {1, 16, 5, 41, 1}) {
            __m128 bus[64];
            for (int i = 0; i < n; ++i)
                bus[i] = _mm_setr_ps(.01f*(i+1), -.02f*(i+2), 0, 0);
            band.process(bus, n, pos, v, index);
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
}
