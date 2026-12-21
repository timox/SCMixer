// SPDX-License-Identifier: GPL-3.0-or-later
#include "../Deck.h"
#include "Audio.h"
#include <xmmintrin.h>
#include <stdexcept>
Biquad peak(double hz, double bw, double db)
{
    double w = 2 * M_PI * hz / 48000, al = sin(w) * sinh(log(2.) * .5 * bw * w / sin(w)), A = pow(10., db / 40),
           den = 1 + al / A, b = 2 * cos(w) / den, c = (1 - al / A) / den;
    return {(1 + al * A) / den, -b, (1 - al * A) / den, b, -c};
}
Biquad shelf(double hz, double rs, bool high, double db = 0)
{
    double w = 2 * M_PI * hz / 48000, A = pow(10., db / 40), p = A + 1, m = A - 1, c = cos(w) * (high ? -1 : 1),
           sign = high ? -1 : 1;
    double t = sqrt(A) * sin(w) * sqrt((A + 1 / A) * (rs - 1) + 2), d = p + m * c + t;
    return {A * (p - m * c + t) / d, 2 * sign * A * (m - p * c) / d, A * (p - m * c - t) / d,
            2 * sign * (m + p * c) / d, -(p + m * c - t) / d};
}
struct Ramp
{
    float value = 0;
    bool first = true;
    void apply(float *l, float *r, float target, int count)
    {
        // The first sample must respect the controls already set before Start.
        if (first) {
            value = target;
            first = false;
        }
        for (int j = 0; j < count; j++) {
            float g = value + (target - value) * ((j + 1.f) / count);
            l[j] *= g;
            r[j] *= g;
        }
        value = target;
    }
};
float amp(float db)
{
    return db <= -60 ? 0 : powf(10, db / 20);
}
struct Channel
{
    Deck deck;
    float *zones[6];
    Ramp gain, level;
    float wet = 0, send = 0;
    Channel()
    {
        const char *names[] = {"airDb", "presenceDb", "bodyDb", "bassDb", "centerHz", "filterQ"};
        for (int k = 0; k < 6; k++) {
            zones[k] = (k < 4 ? deck.controls : deck.filter).getParamZone(names[k]);
            if (!zones[k])
                throw std::runtime_error(names[k]);
        }
    }
    void mix(Strip &s, float *l, float *r, float sum[][N], int count)
    {
        for (int k = 0; k < 6; k++)
            *zones[k] = s.p[Air + k].load();
        gain.apply(l, r, amp(s.p[Gain]), count);
        float *input[] = {l, r};
        float *dry[] = {deck.tmp[0], deck.tmp[1]}, *fx[] = {deck.filtered[0], deck.filtered[1]};
        deck.eq.compute(count, input, dry);
        float next = s.p[Filter], cue = s.p[Cue];
        if (next || wet) {
            if (!wet)
                deck.vcf.instanceClear();
            deck.vcf.compute(count, dry, fx);
            for (int c = 0; c < 2; c++)
                for (int j = 0; j < count; j++)
                    dry[c][j] += (fx[c][j] - dry[c][j]) * (wet + (next - wet) * ((j + 1.f) / count));
        }
        level.apply(dry[0], dry[1], s.p[Mute] ? 0 : amp(s.p[Level]), count);
        for (int c = 0; c < 2; c++)
            for (int j = 0; j < count; j++) {
                float v = dry[c][j] * .7071067811865475f;
                sum[c][j] += v;
                sum[c + 2][j] += v * (send + (cue - send) * ((j + 1.f) / count));
            }
        wet = next;
        send = cue;
    }
};
struct Bus
{
    Biquad eq[2][3]{};
    float last[3] = {99, 99, 99};
    Ramp level;
    void render(Strip &s, float *l, float *r, int count)
    {
        float db[] = {s.p[Bass], s.p[Presence], s.p[Air]};
        for (int k = 0; k < 3; k++)
            if (db[k] != last[k]) {
                auto next = k == 1 ? peak(1000, .7, db[k]) : shelf(k ? 8000 : 200, .5, k == 2, db[k]);
                for (auto &side : eq) {
                    next.x = side[k].x;
                    next.y = side[k].y;
                    side[k] = next;
                }
                last[k] = db[k];
            }
        for (int j = 0; j < count; j++)
            for (int c = 0; c < 2; c++) {
                float &sample = (c ? r : l)[j];
                for (auto &section : eq[c])
                    sample = section.run(sample);
            }
        level.apply(l, r, s.p[Mute] ? 0 : amp(s.p[Level]), count);
    }
};
struct Console final : Audio
{
    Data &data;
    Channel decks[4];
    Bus bus[2];
    StereoProbe probe[6];
    unsigned block = 0;
    explicit Console(Data &d)
        : data(d)
    { }
    void destroy() override { delete this; }
    float meterSamples[6][2][N]{};
    void process(float in[][64], float out[][64], int filled, int count) override
    {
        unsigned saved = _mm_getcsr();
        _mm_setcsr(saved | 0x8040);
        // Only probes need complete 64-frame windows. Audio never waits for the next callback.
        auto capture = [&](int i, const float *l, const float *r) {
            std::copy_n(l, count, meterSamples[i][0] + filled);
            std::copy_n(r, count, meterSamples[i][1] + filled);
        };
        float sum[4][N]{};
        for (int i = 0; i < 4; i++) {
            auto l = in[2 * i], r = in[2 * i + 1];
            capture(i, l, r);
            decks[i].mix(data.strip[i], l, r, sum, count);
        }
        for (int i = 0; i < 2; i++) {
            auto l = sum[2 * i], r = sum[2 * i + 1];
            bus[i].render(data.strip[4 + i], l, r, count);
            capture(4 + i, l, r);
        }
        for (int c = 0; c < 4; c++)
            std::copy_n(sum[c], count, out[c]);
        filled += count;
        if (filled == N) {
            bool publish = (++block % 50 == 0) && !data.pending.load(std::memory_order_acquire);
            for (int i = 0; i < 6; i++)
                probe[i].process(meterSamples[i][0], meterSamples[i][1], publish ? &data.frame[i] : nullptr, nullptr);
            if (publish) {
                data.pending.store(true, std::memory_order_release);
                SetEvent(data.event);
            }
        }
        _mm_setcsr(saved);
    }
};
extern "C" __declspec(dllexport) Audio *createAudioFrames(Data *d)
{
    try {
        return new Console(*d);
    } catch (...) {
        return nullptr;
    }
}
