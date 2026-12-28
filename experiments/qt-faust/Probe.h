#pragma once
#include <algorithm>
#include <array>
#include <cmath>

// Fixed 48 kHz / 64-frame experiment. See engine/sc/lane-spectrum.scd.
struct Biquad
{
    double a, b, c, d, e, x = 0, y = 0;
    double run(double v)
    {
        const double s = v + d * x + e * y;
        const double z = a * s + b * x + c * y;
        y = x;
        x = s;
        return z;
    }
};
struct StereoProbe
{
    struct Frame
    {
        double bands[31], peak, power, invalid, rms, offset, correlation, truePeak, left, right;
    };
    struct Loudness
    {
        double momentary, shortTerm;
    };
    struct Weight
    {
        Biquad shelf, hp;
        Weight()
        {
            double k = tan(M_PI * 1681.974450955533 / 48000), t = k / 0.7071752369554196,
                   h = pow(10., 3.999843853973347 / 20), b = pow(h, 0.4996667741545416), d = 1 + t + k * k;
            shelf = {(h + b * t + k * k) / d, 2 * (k * k - h) / d, (h - b * t + k * k) / d, 2 * (1 - k * k) / d,
                     (t - 1 - k * k) / d};
            k = tan(M_PI * 38.13547087602444 / 48000);
            t = k / 0.5003270373238773;
            d = 1 + t + k * k;
            hp = {1, -2, 1, 2 * (1 - k * k) / d, (t - 1 - k * k) / d};
        }
        double power(double v)
        {
            double y = hp.run(shelf.run(v));
            return y * y;
        }
    } weight[2];
    // Arrays by coefficient so adjacent third-octaves can run in SIMD.
    struct Bank
    {
        double a[32]{}, b[32]{}, c[32]{}, x[32]{}, y[32]{}, u[32]{}, v[32]{}, z[32]{}, w[32]{};
        double g, d, e;
        Bank()
        {
            for (int i = 0; i < 31; i++) {
                double p = 2 * M_PI * 1000 * exp2((i - 17) / 3.) / 48000, k = 1 / tan(p * 0.2316 / 2);
                a[i] = 1 / (1 + k);
                b[i] = 2 * k * cos(p) * a[i];
                c[i] = (1 - k) * a[i];
            }
            double k = 1 / tan(M_PI * 8 / 48000);
            g = 1 / (1 + sqrt(2.) * k + k * k);
            d = 2 * (k * k - 1) * g;
            e = (sqrt(2.) * k - 1 - k * k) * g;
        }
        void feed(double mid, double *sample)
        {
            for (int i = 0; i < 32; i++) {
                double s = mid + b[i] * x[i] + c[i] * y[i], p = a[i] * (s - y[i]);
                y[i] = x[i];
                x[i] = s;
                double t = p + b[i] * u[i] + c[i] * v[i], q = a[i] * (t - v[i]);
                v[i] = u[i];
                u[i] = t;
                double r = q * q + d * z[i] + e * w[i];
                if (sample && i < 31)
                    sample[i] = sqrt(std::max(0., g * (r + 2 * z[i] + w[i])));
                w[i] = z[i];
                z[i] = r;
            }
        }
    } bank;
    float history[2][15]{}, coeff[3][16]{};
    StereoProbe()
    {
        for (int p = 0; p < 3; p++) {
            double sum = 0;
            for (int i = 0; i < 16; i++) {
                double x = (i - 7 - 0.25 * (p + 1)) * M_PI;
                sum += coeff[p][15 - i] = sin(x) / x * (.5 + .5 * cos(x / 8));
            }
            for (auto &c : coeff[p])
                c /= sum;
        }
    }
    double peak = 0, tp = 0, invalid = 0;
    using Stats = std::array<double, 6>;
    Stats previous{}, ring[300]{}, total{};
    // The three-second energy history belongs only to consumers that request it.
    struct LoudnessHistory
    {
        double ring[2250]{}, sum = 0;
    };
    unsigned block = 0;
    double process(const float *left, const float *right, Frame *frame)
    {
        float buf[2][79];
        const float *src[] = {left, right};
        for (int h = 0; h < 2; h++) {
            std::copy_n(history[h], 15, buf[h]);
            for (int j = 0; j < 64; j++) {
                float v = src[h][j];
                if (!std::isfinite(v) || std::fpclassify(v) == FP_SUBNORMAL) {
                    invalid = 1;
                    v = 0;
                }
                buf[h][15 + j] = v;
                peak = std::max(peak, std::abs(double(v)));
            }
            std::copy_n(buf[h] + 64, 15, history[h]);
            for (auto &phase : coeff) {
                float interp[64]{};
                for (int i = 0; i < 16; i++)
                    for (int j = 0; j < 64; j++)
                        interp[j] += phase[i] * buf[h][j + i];
                for (float x : interp)
                    tp = std::max(tp, std::abs(double(x)));
            }
        }
        Stats now{};
        for (int j = 0; j < 64; j++) {
            double l = buf[0][j + 15], r = buf[1][j + 15];
            bank.feed((l + r) * .5, j == 0 && frame ? frame->bands : nullptr);
            Stats s = {l * l, r * r, l, r, l * r, weight[0].power(l) + weight[1].power(r)};
            // SC A2K samples the running sum on the first frame of the block.
            Stats &dest = j == 0 ? previous : now;
            for (int k = 0; k < 6; k++)
                dest[k] += s[k] / 64;
        }
        auto &last = ring[block % 300];
        for (int k = 0; k < 6; k++)
            total[k] += previous[k] - last[k];
        const double power = previous[5];
        last = previous;
        previous = now;
        ++block;
        if (frame) {
            double l = total[2] / 300, r = total[3] / 300;
            frame->left = sqrt(std::max(0., total[0] / 300 - l * l));
            frame->right = sqrt(std::max(0., total[1] / 300 - r * r));
            double norm = frame->left * frame->right;
            frame->correlation = norm > 0 ? std::clamp((total[4] / 300 - l * r) / norm, -1., 1.) : -2.;
            frame->offset = std::max(std::abs(l), std::abs(r));
            frame->rms = sqrt(std::max(0., (total[0] + total[1]) / 600));
            frame->power = total[5] / 300;
            frame->invalid = invalid;
            frame->peak = peak;
            frame->truePeak = std::max(tp, peak);
            peak = tp = invalid = 0;
        }
        return power;
    }
    // A loudness reader owns one history for the lifetime of this probe and feeds every block.
    void process(const float *left, const float *right, Frame *frame, LoudnessHistory &history, Loudness *loud)
    {
        const double power = process(left, right, frame);
        auto &old = history.ring[(block - 1) % 2250];
        history.sum += power - old;
        old = power;
        if (loud)
            *loud = {total[5] / 300, history.sum / 2250};
    }
};
