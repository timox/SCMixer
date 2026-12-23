// SPDX-License-Identifier: GPL-3.0-or-later
#include "../Deck.h"
#undef FAUSTCLASS
#include "busEq.hpp"
#include "Audio.h"
#include <xmmintrin.h>
#include <stdexcept>
#include <memory>
#include <vector>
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
    double lag = 0;
    void setLag(double seconds) { lag = seconds > 0 ? std::exp(std::log(.001) / (48000 * seconds)) : 0; }
    float value = 0;
    bool first = true;
    void apply(float *l, float *r, float target, int count)
    {
        // The first sample must respect the controls already set before Start.
        if (first) {
            value = target;
            first = false;
        }
        if (lag) {
            for (int j = 0; j < count; j++) {
                value = target + (value - target) * lag;
                l[j] *= value;
                r[j] *= value;
            }
            return;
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
struct Effect
{
    EffectStep spec;
    std::unique_ptr<Deck> deck;
    std::unique_ptr<Multiband> multiband;
    float *zones[4]{};
    float wet = 0;
    const EffectControls *controls = nullptr;
    Effect(EffectStep step, const MultibandControls *live, const EffectControls *own)
        : spec(step)
        , controls(own)
    {
        if (spec.kind == 2) {
            multiband = std::make_unique<Multiband>(spec.params, live);
            return;
        }
        deck = std::make_unique<Deck>();
        const char *eq[] = {"airDb", "presenceDb", "bodyDb", "bassDb"};
        const char *vcf[] = {"centerHz", "filterQ", "lowMix", "bandMix", "highMix", "cycleHz", "sweepOct"};
        for (int i = 0; i < (spec.kind == 0 ? 4 : 7); ++i) {
            auto *zone = spec.kind == 0 ? deck->controls.getParamZone(eq[i]) : deck->filter.getParamZone(vcf[i]);
            if (!zone)
                throw std::runtime_error("Missing effect control");
            if (i < 4)
                zones[i] = zone;
            *zone = spec.params[i];
        }
    }
    void render(Strip &strip, float *l, float *r, int count)
    {
        if (multiband) {
            multiband->render(l, r, count, spec.enabled);
            return;
        }
        // Each occurrence reads its own controls. Without them, the first live occurrence follows the strip.
        bool enabled = spec.enabled;
        if (controls) {
            for (int i = 0; i < (spec.kind == 0 ? 4 : 2); ++i)
                *zones[i] = controls->v[i].load();
            enabled = controls->v[EffectControls::Enabled].load() != 0;
        } else if (spec.live)
            for (int i = 0; i < (spec.kind == 0 ? 4 : 2); ++i)
                *zones[i] = strip.p[(spec.kind == 0 ? Air : Frequency) + i].load();
        float *input[] = {l, r};
        float *tmp[] = {deck->tmp[0], deck->tmp[1]};
        if (spec.kind == 0) {
            if (enabled) {
                deck->eq.compute(count, input, tmp);
                std::copy_n(tmp[0], count, l);
                std::copy_n(tmp[1], count, r);
            }
            return;
        }
        const float next = controls ? float(enabled) : spec.live ? strip.p[Filter].load() : float(spec.enabled);
        if (next || wet) {
            if (!wet)
                deck->vcf.instanceClear();
            deck->vcf.compute(count, input, tmp);
            for (int c = 0; c < 2; ++c)
                for (int j = 0; j < count; ++j)
                    input[c][j] += (tmp[c][j] - input[c][j]) * (wet + (next - wet) * ((j + 1.f) / count));
        }
        wet = next;
    }
};
struct Channel
{
    Deck deck;
    std::vector<Effect> program;
    float *zones[6];
    Ramp gain, level;
    bool dcBlock = false;
    double inputMul = 1, inputAdd = 0;
    double dcIn[2]{}, dcOut[2]{};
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
    void mix(Strip &s, float *l, float *r, float sum[][N], int count, float stripScale)
    {
        for (auto *channel : {l, r})
            for (int i = 0; i < count; ++i) {
                const float sample = channel[i] * inputMul + inputAdd;
                channel[i] = std::isfinite(sample) ? sample : 0;
            }
        gain.apply(l, r, amp(s.p[Gain]), count);
        if (dcBlock) {
            static const double coefficient = std::exp(-2 * M_PI * 5 / 48000.);
            float *channels[] = {l, r};
            for (int c = 0; c < 2; ++c)
                for (int i = 0; i < count; ++i) {
                    auto &sample = channels[c][i];
                    const double dry = std::isfinite(sample) ? sample : 0;
                    dcOut[c] = dry - dcIn[c] + coefficient * dcOut[c];
                    dcIn[c] = dry;
                    sample = dcOut[c];
                }
        }
        float *input[] = {l, r};
        float *dry[] = {deck.tmp[0], deck.tmp[1]}, *fx[] = {deck.filtered[0], deck.filtered[1]};
        const float next = s.p[Filter], cue = s.p[Cue];
        if (hasProgram) {
            for (auto &effect : program)
                effect.render(s, l, r, count);
            dry[0] = l;
            dry[1] = r;
        } else {
            for (int k = 0; k < 6; k++)
                *zones[k] = s.p[Air + k].load();
            deck.eq.compute(count, input, dry);
            if (next || wet) {
                if (!wet)
                    deck.vcf.instanceClear();
                deck.vcf.compute(count, dry, fx);
                for (int c = 0; c < 2; c++)
                    for (int j = 0; j < count; j++)
                        dry[c][j] += (fx[c][j] - dry[c][j]) * (wet + (next - wet) * ((j + 1.f) / count));
            }
        }
        level.apply(dry[0], dry[1], s.p[Mute] ? 0 : amp(s.p[Level]), count);
        for (int c = 0; c < 2; c++)
            for (int j = 0; j < count; j++) {
                float v = dry[c][j] * .7071067811865475f * stripScale;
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
    // SCMixer's output equalizer, generated by FaustCollision from ~mxEqChain.
    std::unique_ptr<busEq> scEq;
    MapUI scControls;
    std::vector<std::pair<float *, const std::atomic<float> *>> links;
    float tmp[2][N]{};
    void prepare(const Strip &s)
    {
        if (!s.eq)
            return;
        scEq = std::make_unique<busEq>();
        scEq->init(48000);
        scEq->buildUserInterface(&scControls);
        for (size_t i = 0; i < s.eq->keys.size(); ++i) {
            auto *zone = scControls.getParamZone(s.eq->keys[i]);
            if (!zone)
                throw std::runtime_error("Missing equalizer control " + s.eq->keys[i]);
            *zone = s.eq->values[i].load();
            links.emplace_back(zone, &s.eq->values[i]);
        }
    }
    void render(Strip &s, float *l, float *r, int count)
    {
        if (scEq) {
            for (auto &[zone, value] : links)
                *zone = value->load();
            float *input[] = {l, r}, *output[] = {tmp[0], tmp[1]};
            scEq->compute(count, input, output);
            std::copy_n(tmp[0], count, l);
            std::copy_n(tmp[1], count, r);
            level.apply(l, r, s.p[Mute] ? 0 : amp(s.p[Level]), count);
            return;
        }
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
    Channel decks[inputStrips];
    Bus bus[2];
    StereoProbe probe[inputStrips + 2];
    unsigned block = 0;
    explicit Console(Data &d)
        : data(d)
    {
        for (int i = 0; i < inputStrips; ++i) {
            decks[i].dcBlock = stripOptions[i][0] != 0;
            decks[i].gain.setLag(stripOptions[i][1]);
            decks[i].level.setLag(stripOptions[i][2]);
            decks[i].inputMul = stripOptions[i][3];
            decks[i].inputAdd = stripOptions[i][4];
            const auto &controls = data.strip[i].dynamics;
            const auto &own = data.strip[i].effects;
            size_t compressor = 0, effect = 0;
            for (int j = effectOffsets[i]; j < effectOffsets[i + 1]; ++j) {
                const MultibandControls *live = nullptr;
                const EffectControls *settings = nullptr;
                if (effectProgram[j].kind == 2 && compressor < controls.size())
                    live = controls[compressor++].get();
                else if (effectProgram[j].kind != 2 && effect < own.size())
                    settings = own[effect++].get();
                decks[i].program.emplace_back(effectProgram[j], live, settings);
            }
        }
        for (int i = 0; i < 2; ++i) {
            bus[i].level.setLag(stripOptions[inputStrips + i][2]);
            bus[i].prepare(data.strip[inputStrips + i]);
        }
    }
    void destroy() override { delete this; }
    float meterSamples[inputStrips + 2][2][N]{};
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
        for (int i = 0; i < inputStrips; i++) {
            auto l = in[2 * i], r = in[2 * i + 1];
            capture(i, l, r);
            decks[i].mix(data.strip[i], l, r, sum, count, stripScales[i]);
        }
        for (int i = 0; i < 2; i++) {
            auto l = sum[2 * i], r = sum[2 * i + 1];
            bus[i].render(data.strip[inputStrips + i], l, r, count);
            capture(inputStrips + i, l, r);
        }
        for (int c = 0; c < 4; c++)
            std::copy_n(sum[c], count, out[c]);
        filled += count;
        if (filled == N) {
            bool publish = (++block % 50 == 0) && !data.pending.load(std::memory_order_acquire);
            for (int i = 0; i < inputStrips + 2; i++)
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
