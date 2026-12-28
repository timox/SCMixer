#define NOMINMAX
#define _USE_MATH_DEFINES
#include <windows.h>
#include "Deck.h"
#include "Probe.h"
#include <cstdio>
#include <memory>
#include <stdexcept>
#include <string>

constexpr int framesPerPeriod = 256;
constexpr int length = 196608;
static float samples[1024][8], result[length][4];

static double cpu()
{
    FILETIME start, end, kernel, user;
    if (!GetThreadTimes(GetCurrentThread(), &start, &end, &kernel, &user))
        throw std::runtime_error("GetThreadTimes");
    auto ticks = [](FILETIME t) {
        return (static_cast<unsigned long long>(t.dwHighDateTime) << 32) + t.dwLowDateTime;
    };
    return (ticks(kernel) + ticks(user)) * 1e-7;
}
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
struct Engine
{
    Deck decks[4];
    StereoProbe meters[6];
    StereoProbe::LoudnessHistory loudness[6];
    struct Output
    {
        Biquad eq[3] = {shelf(200, .5, false), peak(1000, .7), shelf(8000, .5, true)};
    } outputs[4];
    StereoProbe::Frame spectrum[6][128]{};
    StereoProbe::Loudness energy[6][96]{};
    int block = 0;
    void meter(int i, float *l, float *r)
    {
        meters[i].process(l, r, block % 50 ? nullptr : &spectrum[i][block / 50],
                          loudness[i], block % 75 ? nullptr : &energy[i][block / 75]);
    }
    void render(int offset, bool buses, bool filters)
    {
        float input[8][N], mix[4][N] = {}, sends[4][4][N] = {};
        for (int c = 0; c < 8; c++)
            for (int j = 0; j < N; j++)
                input[c][j] = samples[offset % 1024 + j][c];
        for (int i = 0; i < 4; i++) {
            float *pair[] = {input[2 * i], input[2 * i + 1]};
            meter(i, pair[0], pair[1]);
            decks[i].enabled = filters;
            decks[i].cue = i == 0;
            decks[i].render(pair, buses ? sends[i] : mix);
        }
        if (buses)
            for (int i = 0; i < 4; i++)
                for (int ch = 0; ch < 4; ch++)
                    for (int j = 0; j < N; j++)
                        mix[ch][j] += sends[i][ch][j];
        for (int ch = 0; ch < 4; ch++)
            for (int j = 0; j < N; j++) {
                float v = mix[ch][j];
                for (auto &eq : outputs[ch].eq)
                    v = eq.run(v);
                mix[ch][j] = v;
                if (offset >= length)
                    result[offset - length + j][ch] = v;
            }
        for (int ch = 0; ch < 4; ch += 2)
            meter(4 + ch / 2, mix[ch], mix[ch + 1]);
        ++block;
    }
};
int main(int argc, char **argv)
{
    if (argc != 4)
        return 2;
    FILE *f = fopen("input.f32", "rb");
    if (!f || fread(samples, sizeof(samples), 1, f) != 1)
        return 3;
    fclose(f);
    auto engine = std::make_unique<Engine>();
    const bool buses = std::string(argv[1]) == "bus", filters = std::string(argv[2]) == "vcf";
    double start = cpu();
    for (int k = 0; k < 2 * length; k += framesPerPeriod)
        for (int j = 0; j < framesPerPeriod; j += N)
            engine->render(k + j, buses, filters);
    double seconds = cpu() - start;
    f = fopen(argv[3], "wb");
    if (!f || fwrite(result, sizeof(result), 1, f) != 1 || fclose(f))
        return 4;
    f = fopen("meters.bin", "wb");
    if (!f)
        return 5;
    for (int i = 0; i < 6; i++) {
        for (int k = 0; k < 123; k++) {
            const auto &s = engine->spectrum[i][k];
            if (k > 64 && (!(s.levels[0] > 0) || !(s.levels[1] > 0) || s.invalid))
                return 6;
            if (fwrite(&s, sizeof(s), 1, f) != 1)
                return 7;
        }
        if (fwrite(engine->energy[i], sizeof(engine->energy[i]), 1, f) != 1)
            return 8;
    }
    if (fclose(f))
        return 9;
    printf("%.8f\n", seconds);
}
