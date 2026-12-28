#include "Probe.h"
#include <jack/jack.h>
#include <chrono>
#include <thread>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <string>
static jack_nframes_t period;
#ifdef TRANSLATED
#include "Deck.h"
static Deck decks[4];
#else
constexpr int N = 64;
#endif
// Static RBJ sections used by this fixture. No modulation or isolated output bands.
Biquad peak(double hz, double bw)
{
    double w = 2 * M_PI * hz / 48000, al = sin(w) * sinh(log(2.) * .5 * bw * w / sin(w)), b = 2 * cos(w) / (1 + al),
           c = (1 - al) / (1 + al);
    return {1, -b, c, b, -c};
}
Biquad shelf(double hz, double rs, bool high, double db = 0)
{
    double w = 2 * M_PI * hz / 48000, A = pow(10., db / 40), p = A + 1, m = A - 1, c = cos(w) * (high ? -1 : 1),
           sign = high ? -1 : 1;
    double t = sqrt(A) * sin(w) * sqrt((A + 1 / A) * (rs - 1) + 2), d = p + m * c + t;
    return {A * (p - m * c + t) / d, 2 * sign * A * (m - p * c) / d, A * (p - m * c - t) / d,
            2 * sign * (m + p * c) / d, -(p + m * c - t) / d};
}
Biquad vcf()
{
    double w = 2 * M_PI * 1000 / 48000, al = sin(w) / (2 * .707), a = (1 - cos(w)) * .5 / (1 + al);
    return {a, 2 * a, a, 2 * cos(w) / (1 + al), (al - 1) / (1 + al)};
}
struct Strip
{
    Biquad eq[4] = {shelf(250, 1, false), peak(350, 0.76666667), peak(2000, 0.76666667), shelf(2500, 1, true)};
    Biquad filter = vcf();
} inputs[8];
struct Output
{
    Biquad eq[3] = {shelf(200, .5, false), peak(1000, .7), shelf(8000, .5, true)};
} outputs[4];
static bool analyze = true, active = false;
static jack_port_t *in[8], *out[4];
static StereoProbe probes[6];
static StereoProbe::LoudnessHistory loudness[6];
static StereoProbe::Frame frames[6][256];
static StereoProbe::Loudness averages[6][192];
static unsigned block;
static std::atomic<bool> failed = false;
using Clock = std::chrono::steady_clock;
static long long times[16384];
static void probe(int id, const float *l, const float *r)
{
    if (analyze)
        probes[id].process(l, r, block % 50 ? nullptr : &frames[id][block / 50],
                           loudness[id], block % 75 ? nullptr : &averages[id][block / 75]);
}
static int process(jack_nframes_t n, void *)
{
    if (n != period || block + n / N > 12800) {
        failed = true;
        return 1;
    }
    float *src[8], *dst[4];
    for (int i = 0; i < 8; i++)
        src[i] = (float *)jack_port_get_buffer(in[i], n);
    for (int i = 0; i < 4; i++)
        dst[i] = (float *)jack_port_get_buffer(out[i], n);
    for (unsigned off = 0; off < n; off += N, ++block) {
        auto start = Clock::now();
        float sum[4][N] = {};
        for (int i = 0; i < 4; i++) {
            float *pair[] = {src[2 * i] + off, src[2 * i + 1] + off};
            probe(i, pair[0], pair[1]);
#ifdef TRANSLATED
            decks[i].render(pair, sum);
#else
            for (int ch = 0; ch < 2; ch++) {
                auto &s = inputs[2 * i + ch];
                for (int j = 0; j < N; j++) {
                    float v = pair[ch][j];
                    for (auto &section : s.eq)
                        v = section.run(v);
                    if (active)
                        v = s.filter.run(v);
                    float y = v * .7071067811865475f;
                    sum[ch][j] += y;
                    if (i == 0)
                        sum[ch + 2][j] = y;
                }
            }
#endif
        }
        for (int ch = 0; ch < 4; ch++)
            for (int j = 0; j < N; j++) {
                float v = sum[ch][j];
                for (auto &section : outputs[ch].eq)
                    v = section.run(v);
                dst[ch][off + j] = v;
            }
        for (int ch = 0; ch < 4; ch += 2)
            probe(4 + ch / 2, dst[ch] + off, dst[ch + 1] + off);
        times[block] = std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now() - start).count();
    }
    return 0;
}
int main(int argc, char **argv)
{
    if (argc != 2
        || !(std::string(argv[1]) == "flat" || std::string(argv[1]) == "vcf" || std::string(argv[1]) == "off"
             || std::string(argv[1]) == "boost")) {
        fprintf(stderr, "expected flat, vcf, off or boost\n");
        return 2;
    }
    analyze = strcmp(argv[1], "off") != 0;
    active = !strcmp(argv[1], "vcf");
#ifdef TRANSLATED
    for (auto &d : decks)
        d.enabled = active;
    decks[0].cue = true;
    if (!strcmp(argv[1], "boost"))
        decks[0].controls.setParamValue("bassDb", 6);
#else
    if (!strcmp(argv[1], "boost"))
        for (int i = 0; i < 2; i++)
            inputs[i].eq[0] = shelf(250, 1, false, 6);
#endif
    auto c = jack_client_open("MixBench", jack_options_t(JackNoStartServer | JackUseExactName), nullptr);
    if (!c || jack_get_sample_rate(c) != 48000 || ((period = jack_get_buffer_size(c)) != 256 && period != 1024)) {
        fprintf(stderr, "need JACK 48000 / 256 or 1024\n");
        return 1;
    }
    for (int i = 0; i < 12; i++) {
        auto p = jack_port_register(c, ((i < 8 ? "in_" : "out_") + std::to_string((i % 8) + 1)).c_str(),
                                    JACK_DEFAULT_AUDIO_TYPE, i < 8 ? JackPortIsInput : JackPortIsOutput, 0);
        if (!p) {
            fprintf(stderr, "missing JACK port\n");
            return 1;
        }
        (i < 8 ? in[i] : out[i - 8]) = p;
    }
    if (jack_set_process_callback(c, process, nullptr) || jack_activate(c)) {
        fprintf(stderr, "JACK activation failed\n");
        return 1;
    }
    puts("ready");
    fflush(stdout);
    std::this_thread::sleep_for(std::chrono::milliseconds(8900));
    jack_deactivate(c);
    jack_client_close(c);
    if (failed || block < 6100) {
        fprintf(stderr, "invalid period or short run %u\n", block);
        return 1;
    }
    auto first = times + 3400, end = times + 6000;
    std::sort(first, end);
    fprintf(stderr, "p99_ns=%lld max_ns=%lld\n", first[2573], end[-1]);
    if (analyze)
        for (int i = 0; i < 6; i++)
            for (int k = 68; k < 120; k++) {
                auto &f = frames[i][k];
                for (double x : f.bands)
                    printf("%.10g ", x);
                printf("%.10g %.10g %.0f %.10g %.10g %.10g %.10g %.10g %.10g %.10g %.10g\n", f.peak, f.power, f.invalid,
                       f.rms, f.offset, f.correlation, f.truePeak, f.levels[0], f.levels[1], averages[i][k * 50 / 75].momentary,
                       averages[i][k * 50 / 75].shortTerm);
            }
}
