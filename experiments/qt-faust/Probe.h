#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <stdexcept>
#include <vector>

// 64-frame measurements at the host rate (48 kHz by default). See engine/sc/lane-spectrum.scd.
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
    // C++17: do not depend on the platform-specific M_PI macro.
    static constexpr double pi = 3.14159265358979323846;
    // The portable graph accepts at most sixteen channels per lane.
    static constexpr int maxChannels = 16;
    struct Frame
    {
        double bands[31], peak, power, invalid, rms, offset, correlation, truePeak;
        double levels[maxChannels]{};
        int channels = 2;
    };
    struct Loudness
    {
        double momentary, shortTerm;
    };
    struct Weight
    {
        Biquad shelf, hp;
        explicit Weight(int rate)
        {
            if (rate <= 2 * 1681.974450955533) {
                shelf = hp = {1, 0, 0, 0, 0};
                return;
            }
            double k = tan(pi * 1681.974450955533 / rate), t = k / 0.7071752369554196,
                   h = pow(10., 3.999843853973347 / 20), b = pow(h, 0.4996667741545416), d = 1 + t + k * k;
            shelf = {(h + b * t + k * k) / d, 2 * (k * k - h) / d, (h - b * t + k * k) / d, 2 * (1 - k * k) / d,
                     (t - 1 - k * k) / d};
            k = tan(pi * 38.13547087602444 / rate);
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
        explicit Bank(int rate)
        {
            for (int i = 0; i < 31; i++) {
                double p = 2 * pi * 1000 * exp2((i - 17) / 3.) / rate, k = 1 / tan(p * 0.2316 / 2);
                if (p >= pi)
                    continue; // This band is outside the host Nyquist range.
                a[i] = 1 / (1 + k);
                b[i] = 2 * k * cos(p) * a[i];
                c[i] = (1 - k) * a[i];
            }
            if (rate <= 16) {
                g = d = e = 0;
                return;
            }
            double k = 1 / tan(pi * 8 / rate);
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
    explicit StereoProbe(int channels = 2, int sampleRate = 48000)
        : weight{Weight(sampleRate), Weight(sampleRate)}
        , bank(sampleRate > 0 ? sampleRate : throw std::invalid_argument("Fréquence de sonde invalide"))
        , width(channels)
        , window(std::max(1, int(std::round(sampleRate / 160.)))) // 400 ms, nearest complete block
        , rate(sampleRate)
        , stride(2 * channels + (channels == 2) + (channels <= 2))
    {
        if (width < 1 || width > maxChannels)
            throw std::invalid_argument("Largeur de sonde invalide");
        ring.resize(size_t(window) * stride);
        for (int p = 0; p < 3; p++) {
            double sum = 0;
            for (int i = 0; i < 16; i++) {
                double x = (i - 7 - 0.25 * (p + 1)) * pi;
                sum += coeff[p][15 - i] = sin(x) / x * (.5 + .5 * cos(x / 8));
            }
            for (auto &c : coeff[p])
                c /= sum;
        }
    }
    double peak = 0, tp = 0, invalid = 0;
    const int width, window, rate, stride;
    using Stats = std::array<double, 2 * maxChannels + 2>;
    Stats previous{}, total{};
    std::vector<double> ring;
    // The three-second energy history belongs only to consumers that request it.
    struct LoudnessHistory
    {
        double ring[2250]{}, sum = 0;
    };
    unsigned long long block = 0;
    // Clear observations on reconnection without allocating or recomputing coefficients.
    void reset()
    {
        block = 0;
        previous = total = {};
        peak = tp = invalid = 0;
        std::fill(ring.begin(), ring.end(), 0.);
        for (auto &side : history)
            std::fill_n(side, 15, 0.f);
        for (auto *state : {bank.x, bank.y, bank.u, bank.v, bank.z, bank.w})
            std::fill_n(state, 32, 0.);
        for (auto &side : weight) {
            side.shelf.x = side.shelf.y = 0;
            side.hp.x = side.hp.y = 0;
        }
    }
    template<int FixedWidth> double processWidth(const float *const *src, Frame *frame)
    {
        const int channels = FixedWidth ? FixedWidth : width;
        const int fields = 2 * channels + (channels == 2) + (channels <= 2);
        float buf[FixedWidth ? FixedWidth : maxChannels][79];
        const bool interSample = channels <= 2;
        for (int h = 0; h < channels; h++) {
            if (interSample)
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
            if (!interSample)
                continue;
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
            // SC A2K samples the running sum on the first frame of the block.
            Stats &dest = j == 0 ? previous : now;
            double mid = buf[0][j + 15];
            for (int c = 0; c < channels; ++c) {
                const double x = buf[c][j + 15];
                if (c)
                    mid += x;
                dest[c] += (x * x) / 64;
                dest[channels + c] += x / 64;
            }
            bank.feed(mid / channels, j == 0 && frame ? frame->bands : nullptr);
            if (channels == 2) {
                const double l = buf[0][j + 15], r = buf[1][j + 15];
                dest[4] += (l * r) / 64;
                dest[5] += (weight[0].power(l) + weight[1].power(r)) / 64;
            } else if (channels == 1) {
                dest[2] += weight[0].power(mid) / 64;
            }
        }
        auto *last = ring.data() + (block % window) * fields;
        for (int k = 0; k < fields; k++) {
            total[k] += previous[k] - last[k];
            last[k] = previous[k];
        }
        const double power = interSample ? previous[fields - 1] : -1;
        previous = now;
        ++block;
        if (frame) {
            frame->channels = channels;
            double energy = 0;
            frame->offset = 0;
            for (int c = 0; c < channels; ++c) {
                const double mean = total[channels + c] / window;
                energy += total[c];
                frame->levels[c] = sqrt(std::max(0., total[c] / window - (channels == 2 ? mean * mean : 0.)));
                frame->offset = std::max(frame->offset, std::abs(mean));
            }
            frame->correlation = -2.;
            if (channels == 2) {
                const double norm = frame->levels[0] * frame->levels[1];
                if (norm > 0)
                    frame->correlation
                        = std::clamp((total[4] / window - (total[2] / window) * (total[3] / window)) / norm, -1., 1.);
            }
            frame->rms = sqrt(std::max(0., energy / (window * channels)));
            frame->power = interSample && rate > 2 * 1681.974450955533 ? total[fields - 1] / window : -1;
            frame->invalid = invalid;
            frame->peak = peak;
            frame->truePeak = interSample ? std::max(tp, peak) : -1;
            peak = tp = invalid = 0;
        }
        return power;
    }
    double process(const float *const *src, Frame *frame)
    {
        return width == 2 ? processWidth<2>(src, frame) : processWidth<0>(src, frame);
    }
    double process(const float *left, const float *right, Frame *frame)
    {
        const float *src[]{left, right};
        return process(src, frame);
    }
    size_t bytes() const { return sizeof(*this) + ring.capacity() * sizeof(double); }
    // The standalone 48 kHz loudness reader owns a three-second history and feeds every block.
    void process(const float *left, const float *right, Frame *frame, LoudnessHistory &history, Loudness *loud)
    {
        const double power = process(left, right, frame);
        if (rate != 48000) {
            if (loud)
                *loud = {-1, -1};
            return;
        }
        auto &old = history.ring[(block - 1) % 2250];
        history.sum += power - old;
        old = power;
        if (loud)
            *loud = {total[stride - 1] / window, history.sum / 2250};
    }
};
