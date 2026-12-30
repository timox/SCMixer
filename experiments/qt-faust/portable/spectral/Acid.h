// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <fftw3.h>
#include <memory>
#include <stdexcept>
#ifdef SCMIXER_SC_PLUGIN
#include <SC_Complex.h>
#include <SC_RGen.h>
#else
#include "sc/SC_Complex.h"
#include "sc/SC_RGen.h"
#endif

// The portable audio module is a single translation unit, including on MinGW.
#pragma push_macro("RESTRICT")
#undef RESTRICT
extern "C" {
#define PFFFT_STATIC_DEFINE
#define PFFFT_COMMON_NO_DOUBLE
#include "pffft/pffft.c"
#include "pffft/pffft_common.c"
}

#pragma pop_macro("RESTRICT")
namespace acid {
constexpr int N = 1024, H = N / 2, B = 64, R = 82, K = H - 1;
enum Effect { Brume, Banquise, Peigne, Portail, Silhouette, Eclats };
struct Lane
{
    alignas(64) float history[N]{}, ola[N]{};
    Fxfreeze freeze;
    float *hold;
    float target[K], source[K];
};
// SuperCollider 3.13 (Linux) plans a real, in-place FFT with FFTW_ESTIMATE.
// Phase lookup after a magnitude smear amplifies even one-ulp bin differences.
// Plan exactly once outside compute. Execution uses each instance's aligned frame.
struct AnalysisPlan
{
    fftwf_plan plan;
    AnalysisPlan()
    {
        alignas(64) float buffer[N + 2]{};
        plan = fftwf_plan_dft_r2c_1d(N, buffer, reinterpret_cast<fftwf_complex *>(buffer), FFTW_ESTIMATE);
        if (!plan)
            throw std::runtime_error("FFTW setup");
    }
    AnalysisPlan(const AnalysisPlan &) = delete;
    ~AnalysisPlan() { fftwf_destroy_plan(plan); }
    static fftwf_plan get()
    {
        static const AnalysisPlan shared;
        return shared.plan;
    }
};
struct AcidEngine
{
    const Effect effect;
    std::unique_ptr<PFFFT_Setup, decltype(&pffft_destroy_setup)> fft{pffft_new_setup(N, PFFFT_REAL),
                                                                     pffft_destroy_setup};
    const fftwf_plan analysis = AnalysisPlan::get();
    Lane lane[2];
    alignas(64) float win[N], bins[N], scratch[N];
    alignas(64) float frame[N + 2];
    float mag[K + 2 * R]{}, smooth[K + 2 * R], angle[K], wet[2][B];
    float spectrum[K + 3]{}, filtered[K + 2], real[K], imag[K], dest[K], reOut[K], imOut[K];
    float indices[K], swaps[K], draws[K], picks[K];
    int pos = 0;
    bool started = false, trigger = false, wasHigh = false;
    Fxcontrol control;
    Fxsmear smear;
    Fxpost post;
    Fxcomb comb;
    Fxpeaks peaks;
    Fxshift shift;
    RGen rng;
    Fxswaps swapPositions;
    Fxscramble scramble;
    Fxroute route;
    float *params[11], *width, *teeth, *motion, *opening, *stretch, *offset, *threshold, *distance, *wipe;
    float radius, u, v, w;
    void clear()
    {
        pos = 0;
        started = trigger = wasHigh = false;
        for (auto &c : lane) {
            std::fill_n(c.history, N, 0.f);
            std::fill_n(c.ola, N, 0.f);
            c.freeze.instanceClear();
        }
        control.instanceClear();
        post.instanceClear();
        // Replay the seed used by the SC comparison harness.
        rng.init(7213);
    }
    explicit AcidEngine(Effect id, int sampleRate)
        : effect(id)
    {
        if (!fft)
            throw std::runtime_error("PFFFT setup");
        MapUI ui;
        for (auto &c : lane) {
            MapUI controls;
            c.freeze.init(sampleRate);
            c.freeze.buildUserInterface(&controls);
            c.hold = controls.getParamZone("hold");
            if (!c.hold)
                throw std::runtime_error("hold");
        }
        for (dsp *fx :
             std::array<dsp *, 9>{&control, &smear, &post, &comb, &peaks, &shift, &swapPositions, &scramble, &route}) {
            fx->init(sampleRate);
            fx->buildUserInterface(&ui);
        }
        auto zone = [&](const char *key) {
            auto p = ui.getParamZone(key);
            if (!p)
                throw std::runtime_error(key);
            return p;
        };
        int i = 0;
        for (auto name :
             {"bpm", "sync", "a", "b", "c", "d", "drive", "niveau", "hostBpm", "hostPhase", "hostPositioned"})
            params[i++] = zone(name);
        *zone("mode") = id;
        width = zone("radius");
        teeth = zone("teeth");
        motion = zone("motion");
        opening = zone("opening");
        stretch = zone("stretch");
        offset = zone("offset");
        threshold = zone("threshold");
        distance = zone("distance");
        wipe = zone("wipe");
        // SC_fftlib.cpp promotes its float pi constant to double before sin.
        for (int j = 0; j < N; j++)
            win[j] = float(std::sin(double(3.1415926535898f) * j / N));
        for (int j = 0; j < K; j++)
            indices[j] = float(j);
    }
    // DC and Nyquist are packed in slots 0 and 1 of the PFFFT real transform.
    // Present signed endpoints and magnitudes in ascending order to FAUST.
    void polar()
    {
        spectrum[0] = bins[0];
        spectrum[K + 1] = bins[1];
        for (int j = 0; j < K; j++) {
            auto p = Complex(bins[2 * j + 2], bins[2 * j + 3]).ToPolarApx();
            spectrum[1 + j] = p.mag;
            angle[j] = p.phase;
        }
    }
    void apply(dsp &fx)
    {
        float *a = spectrum, *b = filtered;
        fx.compute(K + 2, &a, &b);
        std::copy_n(filtered, K + 2, spectrum);
    }
    void blur()
    {
        std::copy_n(spectrum + 1, K, mag + R);
        float *a = mag, *b = smooth;
        *width = radius;
        smear.instanceClear();
        smear.compute(K + 2 * R, &a, &b);
        std::copy_n(smooth + 2 * R, K, spectrum + 1);
    }
    void cartesian()
    {
        bins[0] = spectrum[0];
        bins[1] = spectrum[K + 1];
        for (int j = 0; j < K; j++) {
            auto z = Polar(spectrum[j + 1], angle[j]).ToComplexApx();
            bins[2 * j + 2] = z.real;
            bins[2 * j + 3] = z.imag;
        }
    }
    void moveBins(float ratio, float displacement)
    {
        for (int j = 0; j < K; j++) {
            real[j] = bins[2 * j + 2];
            imag[j] = bins[2 * j + 3];
        }
        *stretch = ratio;
        *offset = displacement;
        float *in[] = {real, imag}, *out[] = {dest, reOut, imOut};
        shift.instanceClear();
        shift.compute(K, in, out);
        std::fill_n(bins + 2, N - 2, 0.f);
        for (int j = 0; j < K; j++) {
            int i = int(dest[j]);
            if (unsigned(i) < K) {
                bins[2 * i + 2] = reOut[j];
                bins[2 * i + 3] = imOut[j];
            }
        }
    }
    void redistribute(Lane &c)
    {
        if (!started || trigger) {
            *distance = w;
            std::copy_n(indices, K, c.target);
            float *first[] = {indices, draws}, *second[] = {c.target, draws};
            float *a = swaps, *b = c.source;
            for (float &x : draws)
                x = rng.frand();
            swapPositions.compute(K, first, &a);
            for (int j = 0; j < K; j++)
                std::swap(c.target[j], c.target[int(swaps[j])]);
            for (float &x : draws)
                x = rng.frand();
            scramble.compute(K, second, &b);
        }
        *wipe = v;
        float *in[] = {indices, c.target, c.source}, *out = picks;
        route.compute(K, in, &out);
        std::copy_n(bins, N, scratch);
        for (int j = 0; j < K; j++) {
            int to = int(c.target[j]), from = int(picks[j]);
            bins[2 * to + 2] = scratch[2 * from + 2];
            bins[2 * to + 3] = scratch[2 * from + 3];
        }
    }
    void spectral(Lane &c)
    {
        for (int j = 0; j < N; j++)
            frame[j] = c.history[j] * win[j];
        fftwf_execute_dft_r2c(analysis, frame, reinterpret_cast<fftwf_complex *>(frame));
        std::copy_n(frame, N, bins);
        bins[1] = frame[N]; // Repack Nyquist for the PFFFT inverse.
        switch (effect) {
        case Brume:
            polar();
            blur();
            cartesian();
            break;
        case Banquise:
            polar();
            *c.hold = started && u > 0;
            apply(c.freeze);
            blur();
            cartesian();
            break;
        case Peigne:
            polar();
            blur();
            *teeth = u;
            *motion = v;
            *opening = w;
            comb.instanceClear();
            apply(comb);
            cartesian();
            break;
        case Portail:
            moveBins(u, v);
            break;
        case Silhouette: {
            polar();
            *threshold = u;
            float *in[] = {spectrum, spectrum + 1}, *out = filtered;
            peaks.instanceClear();
            peaks.compute(K + 2, in, &out);
            std::copy_n(filtered, K + 2, spectrum);
            blur();
            cartesian();
            moveBins(1, v);
            break;
        }
        case Eclats:
            redistribute(c);
            polar();
            blur();
            cartesian();
            break;
        }
        pffft_transform_ordered(fft.get(), bins, frame, scratch, PFFFT_BACKWARD);
        for (int j = 0; j < H; j++) {
            c.history[j] = c.history[H + j];
            c.ola[j] = c.ola[H + j] + frame[j] * win[j] / N;
            c.ola[H + j] = frame[H + j] * win[H + j] / N;
        }
    }
    void process(const float *in, const float *ctl, float *out)
    {
        for (int i = 0; i < 11; i++)
            *params[i] = ctl[i];
        float *r[] = {&radius, &u, &v, &w};
        control.compute(1, nullptr, r);
        if (effect == Eclats) {
            trigger |= (u > 0 && !wasHigh);
            wasHigh = u > 0;
        }
        for (int ch = 0; ch < 2; ch++) {
            auto &c = lane[ch];
            for (int j = 0; j < B; j++)
                c.history[H + pos + j] = in[2 * j + ch];
            if (pos + B == H)
                spectral(c);
            // SC FFT_UGens.cpp:209,278. Emit the first block on the FFT tick.
            if (pos + B == H || started)
                std::copy_n(c.ola + (pos + B) % H, B, wet[ch]);
            else
                std::fill_n(wet[ch], B, 0.f);
        }
        pos = (pos + B) % H;
        // PV_BinScramble_next keeps any pending trigger on initial allocation.
        if (pos == 0) {
            if (started)
                trigger = false;
            started = true;
        }
        float rendered[2][B];
        float *w[] = {wet[0], wet[1]}, *y[] = {rendered[0], rendered[1]};
        post.compute(B, w, y);
        for (int j = 0; j < B; j++)
            for (int ch = 0; ch < 2; ch++)
                out[2 * j + ch] = rendered[ch][j];
    }
};

// The host may split a callback at any sample (including a bypass fade).
// Capture the buses at the beginning of each SC block, and emit the last
// completed block. This costs exactly B samples even on aligned callbacks.
template<class Buses, Effect effect> class Stereo final : public Buses
{
    std::unique_ptr<AcidEngine> engine;
    float input[B * 2], output[B * 2]{}, controls[11];
    int cursor = 0;

public:
    int getNumInputs() override { return 2 + Buses::getNumInputs(); }
    int getNumOutputs() override { return 2; }
    Stereo *clone() override { return new Stereo; }
    void instanceInit(int rate) override
    {
        engine = std::make_unique<AcidEngine>(effect, rate);
        Buses::instanceInit(rate);
    }
    void instanceClear() override
    {
        Buses::instanceClear();
        engine->clear();
        cursor = 0;
        std::fill_n(output, 2 * B, 0.f);
    }
    void compute(int count, float **in, float **out) override
    {
        // Run optional Faust LFOs at audio rate, including across partial blocks.
        float values[11][B];
        float *buses[11];
        for (int i = 0; i < 11; ++i)
            buses[i] = values[i];
        for (int start = 0; start < count;) {
            const int size = std::min(B - cursor, count - start);
            float *key = Buses::getNumInputs() ? in[2] + start : nullptr;
            Buses::compute(size, &key, buses);
            if (!cursor)
                for (int i = 0; i < 11; ++i)
                    controls[i] = values[i][0];
            for (int i = 0; i < size; ++i)
                for (int ch = 0; ch < 2; ++ch) {
                    input[2 * (cursor + i) + ch] = in[ch][start + i];
                    out[ch][start + i] = output[2 * (cursor + i) + ch];
                }
            cursor += size;
            start += size;
            if (cursor == B) {
                engine->process(input, controls, output);
                cursor = 0;
            }
        }
    }
};
} // namespace acid
