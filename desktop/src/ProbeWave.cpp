#include "ProbeLog.h"
#include <QDataStream>
#include <limits>
#include <QFileInfo>
#include <QtEndian>
#include <cmath>
#include <complex>
#include <numeric>
#include <set>
#include <vector>

namespace {
using Samples = std::vector<double>;
constexpr double tau = 6.283185307179586;
QString db(double x)
{
    return x > 0 ? QString::number(20 * std::log10(x), 'f', 2) : QStringLiteral("−∞");
}

QString window(const QString &path, int channel, int ms, Samples &samples)
{
    QFile file(path);
    if (!QFileInfo(path).isFile() || !file.open(QIODevice::ReadOnly))
        return "Lecture WAV impossible.";
    auto h = file.read(12);
    if (h.size() != 12 || !h.startsWith("RIFF") || !h.endsWith("WAVE"))
        return "WAV RIFF requis.";
    auto end = 8LL + qFromLittleEndian<quint32>(h.constData() + 4);
    if (end > file.size())
        return "RIFF tronqué.";
    int format = 0, channels = 0, rate = 0, bits = 0, stride = 0;
    for (int chunk = 0; chunk < 4096 && file.pos() + 8 <= end; ++chunk) {
        const auto header = file.read(8);
        if (header.size() != 8)
            break;
        const auto size = qFromLittleEndian<quint32>(header.constData() + 4);
        const auto start = file.pos();
        if (start + size > end)
            break;
        if (header.startsWith("fmt ") && size >= 16) {
            const auto fmt = file.read(16);
            if (fmt.size() != 16)
                break;
            const auto *p = fmt.constData();
            format = qFromLittleEndian<quint16>(p);
            channels = qFromLittleEndian<quint16>(p + 2);
            rate = qFromLittleEndian<quint32>(p + 4);
            stride = qFromLittleEndian<quint16>(p + 12);
            bits = qFromLittleEndian<quint16>(p + 14);
        } else if (header.startsWith("data")) {
            if (!((format == 1 && (bits == 16 || bits == 24)) || (format == 3 && bits == 32)) || rate < 1000
                || rate > 384000 || channels < 1 || stride != channels * (bits / 8))
                return "WAV PCM 16/24 ou flottant 32 requis (1 à 384 kHz).";
            if (channel < 1 || channel > channels || ms < 0)
                return "Canal ou départ invalide.";
            const auto offset = qint64(ms) * rate / 1000 * stride;
            if (offset + qint64(rate) * stride > size || !file.seek(start + offset))
                return "Une seconde complète est nécessaire.";
            for (int i = 0; i < rate;) {
                const int frames = std::min(rate - i, std::max(1, 65536 / stride));
                const auto block = file.read(frames * stride);
                if (block.size() != frames * stride)
                    break;
                for (int j = 0; j < frames; ++j) {
                    auto p = block.constData() + j * stride + (channel - 1) * (bits / 8);
                    double v = 0;
                    if (bits == 16)
                        v = qFromLittleEndian<qint16>(p) / 32768.;
                    else if (bits == 24)
                        v = (qFromLittleEndian<qint16>(p + 1) * 256 + quint8(*p)) / 8388608.;
                    else
                        v = qFromLittleEndian<float>(p);
                    if (!std::isfinite(v))
                        return QString("Échantillon invalide à +%1 trames.").arg(i + j);
                    samples.push_back(v);
                }
                i += frames;
                if (i == rate)
                    return {};
            }
            break;
        }
        if (!file.seek(start + size + (size % 2)))
            break;
    }
    return "Structure WAV invalide ou non prise en charge.";
}

// Projection cohérente sur exactement une seconde, fréquences entières.
double amplitude(const Samples &s, int hz)
{
    const auto step = std::polar(1., tau * hz / s.size());
    std::complex<double> phase = 1., sum = 0.;
    for (double x : s) {
        sum += x * phase;
        phase *= step;
    }
    return 2 * std::abs(sum) / s.size();
}
QString tones(const Samples &s, int a, int b, double acPower)
{
    const int rate = int(s.size());
    if (!a && !b)
        return {};
    if (a <= 0 || b < 0 || a == b || std::max(a, b) >= (rate + 1) / 2)
        return "Fréquences distinctes sous Nyquist requises.";
    const double level = amplitude(s, a), other = b ? amplitude(s, b) : 0;
    if (level < 1e-10 || (b && other < 1e-10))
        return "Référence absente ou sous −200 dBFS.";
    std::set<int> products, folded;
    if (b) {
        for (int f : {a + b, std::abs(a - b), std::abs(2 * a - b), std::abs(2 * b - a), 2 * a + b, 2 * b + a})
            if (f != a && f != b && 2 * f < rate)
                products.insert(f);
    } else {
        for (int i = 2; i <= 10; ++i) {
            const int f = i * a;
            if (2 * f < rate)
                products.insert(f);
            else {
                int k = std::min(f % rate, rate - f % rate);
                if (k && 2 * k < rate && k != a && !products.count(k))
                    folded.insert(k);
            }
        }
    }
    auto ratio = [&](const std::set<int> &bins) {
        if (bins.empty())
            return QStringLiteral("—");
        double power = 0;
        for (int f : bins) {
            double v = amplitude(s, f);
            power += v * v;
        }
        return QString::number(100 * std::sqrt(power) / std::hypot(level, other), 'g', 5) + " %";
    };
    if (b)
        return QString("Produits IMD (%1 et %2 Hz) · %3").arg(a).arg(b).arg(ratio(products));
    return QString("Référence %1 Hz · THD H2–H10 %2 · THD+N %3 %\nRaies de repliement possibles · %4")
        .arg(a)
        .arg(ratio(products))
        .arg(100 * std::sqrt(std::max(0., 2 * acPower - level * level)) / level, 0, 'g', 5)
        .arg(ratio(folded));
}
using Spectrum = std::vector<std::complex<double>>;
void transform(Spectrum &v, bool inverse)
{
    const int n = int(v.size());
    for (int i = 1, j = 0; i < n; ++i) {
        int bit = n / 2;
        for (; j & bit; bit >>= 1)
            j ^= bit;
        j ^= bit;
        if (i < j)
            std::swap(v[i], v[j]);
    }
    for (int length = 2; length <= n; length *= 2) {
        auto step = std::polar(1., (inverse ? tau : -tau) / length);
        for (int i = 0; i < n; i += length) {
            std::complex<double> w = 1;
            for (int j = 0; j < length / 2; ++j) {
                auto a = v[i + j], b = w * v[i + j + length / 2];
                v[i + j] = a + b;
                v[i + j + length / 2] = a - b;
                w *= step;
            }
        }
    }
    if (inverse)
        for (auto &x : v)
            x /= n;
}
Spectrum spectrum(const Samples &s, bool hann)
{
    int n = 1;
    for (; n < 2 * int(s.size()); n *= 2) { }
    Spectrum v(n);
    const auto mean = std::accumulate(s.begin(), s.end(), 0.) / s.size();
    for (size_t i = 0; i < s.size(); ++i)
        v[i] = (s[i] - mean) * (hann ? .5 - .5 * std::cos(tau * i / s.size()) : 1.);
    transform(v, false);
    return v;
}
QString bands(const Samples &s)
{
    const auto v = spectrum(s, true);
    double infra = 0, ultra = 0, total = 0;
    int peak = 0;
    for (int i = 1; i <= int(v.size() / 2); ++i) {
        const auto hz = double(i) * s.size() / v.size();
        double power = std::norm(v[i]) * (i == int(v.size() / 2) ? 1 : 2);
        total += power;
        if (hz < 20)
            infra += power;
        if (hz > 20000)
            ultra += power;
        if (!peak || std::norm(v[i]) > std::norm(v[peak]))
            peak = i;
    }
    if (total == 0)
        return "Spectre sans composante alternative.";
    return QString("Maximum spectral %1 Hz · < 20 Hz %2 % · > 20 kHz %3")
        .arg(double(peak) * s.size() / v.size(), 0, 'f', 1)
        .arg(100 * infra / total, 0, 'g', 4)
        .arg(s.size() > 40000 ? QString::number(100 * ultra / total, 'g', 4) + " %" : "—");
}
QString saveDifference(const QString &path, const Samples &diff, int rate)
{
    QFile file(path);
    if (!file.open(QIODevice::NewOnly | QIODevice::WriteOnly))
        return "Export impossible · " + file.errorString();
    QDataStream out(&file);
    out.setByteOrder(QDataStream::LittleEndian);
    out.setFloatingPointPrecision(QDataStream::SinglePrecision);
    const quint32 bytes = quint32(diff.size() * 4);
    out.writeRawData("RIFF", 4);
    out << quint32(36 + bytes);
    out.writeRawData("WAVEfmt ", 8);
    out << quint32(16) << quint16(3) << quint16(1) << quint32(rate) << quint32(rate * 4) << quint16(4) << quint16(32);
    out.writeRawData("data", 4);
    out << bytes;
    for (double x : diff)
        out << float(x);
    if (out.status() != QDataStream::Ok || !file.flush())
        return "Échec de l’écriture · fichier incomplet.";
    return "Différence WAV flottant · " + path;
}
QString compare(const Samples &a, const QVariantMap &o)
{
    Samples b;
    const auto path = o["b"].toUrl().toLocalFile();
    int channel = o["channelB"].toInt(), limit = o["limit"].toInt();
    auto err = window(path, channel, o["ms"].toInt(), b);
    if (!err.isEmpty())
        return "B · " + err;
    if (a.size() != b.size())
        return "Même fréquence d’échantillonnage requise.";
    if (limit < 0 || limit > 500)
        return "Recherche entre 0 et 500 ms requise.";
    int rate = int(a.size()), radius = rate * limit / 1000;
    auto x = spectrum(a, false), y = spectrum(b, false);
    for (size_t i = 0; i < x.size(); ++i)
        x[i] = std::conj(x[i]) * y[i];
    transform(x, true);
    int lag = 0;
    auto cross = [&](int i) {
        return x[i < 0 ? int(x.size()) + i : i].real();
    };
    for (int i = -radius; i <= radius; ++i)
        if (std::abs(cross(i)) > std::abs(cross(lag)))
            lag = i;
    const auto n = rate - std::abs(lag);
    const auto left = a.begin() + std::max(0, -lag), right = b.cbegin() + std::max(0, lag);
    double aa = std::inner_product(left, left + n, left, 0.), bb = std::inner_product(right, right + n, right, 0.);
    if (aa == 0 || bb == 0)
        return "Comparaison indéterminée · silence.";
    double ab = std::inner_product(left, left + n, right, 0.);
    double gain = o["match"].toBool() ? std::sqrt(bb / aa) : 1.;
    Samples diff(n);
    double peak = 0;
    for (int i = 0; i < n; ++i) {
        diff[i] = right[i] - gain * left[i];
        peak = std::max(peak, std::abs(diff[i]));
    }
    const double residual = std::inner_product(diff.begin(), diff.end(), diff.begin(), 0.);
    QStringList lines{QString("B · %1 · canal %2").arg(path).arg(channel),
                      QString("Recherche ±%1 ms · retard estimé de B %2 échantillons (%3 ms)")
                          .arg(limit)
                          .arg(lag)
                          .arg(lag * 1000. / rate),
                      QString("Similarité signée après alignement %1 · RMS B/A %2 dB")
                          .arg(ab / std::sqrt(aa * bb))
                          .arg(db(std::sqrt(bb / aa))),
                      QString("Gain appliqué à A %1 dB · B − A ajusté · RMS %2 dBFS · crête %3 dBFS")
                          .arg(db(gain), db(std::sqrt(residual / n)), db(peak)),
                      "Estimation ambiguë sur signaux périodiques ou indépendants."};
    if (radius && std::abs(lag) == radius)
        lines << "Maximum à la limite de recherche.";
    const auto dest = o["dest"].toUrl().toLocalFile();
    if (!dest.isEmpty())
        lines << (peak > std::numeric_limits<float>::max() ? QString("Hors plage flottante.")
                                                           : saveDifference(dest, diff, rate));
    return lines.join('\n');
}
} // namespace
QString ProbeLog::wave(const QVariantMap &o)
{
    Samples s;
    const auto path = o["a"].toUrl().toLocalFile();
    int channel = o["channel"].toInt(), ms = o["ms"].toInt();
    const auto err = window(path, channel, ms, s);
    if (!err.isEmpty())
        return err;
    int clips = 0, zeros = 0, longest = 0, at = 0;
    double jump = 0;
    for (int i = 0; i < int(s.size()); ++i) {
        clips += std::abs(s[i]) >= 1;
        zeros = s[i] == 0 ? zeros + 1 : 0;
        longest = std::max(longest, zeros);
        if (i && std::abs(s[i] - s[i - 1]) > jump) {
            jump = std::abs(s[i] - s[i - 1]);
            at = i;
        }
    }
    const auto [low, high] = std::minmax_element(s.begin(), s.end());
    double dc = std::accumulate(s.begin(), s.end(), 0.) / s.size();
    double power = std::inner_product(s.begin(), s.end(), s.begin(), 0.) / s.size();
    QStringList out{
        path,
        QString("Canal %1 · %2 Hz · départ %3 ms · 1 s").arg(channel).arg(s.size()).arg(ms),
        QString("CLIP (|x| ≥ 1) · %1 échantillons · min %2 · max %3 · DC %4").arg(clips).arg(*low).arg(*high).arg(dc),
        QString("RMS %1 dBFS · silence numérique maximal %2 ms\nÉcart maximal entre échantillons %3 à +%4 ms")
            .arg(db(std::sqrt(power)))
            .arg(1000. * longest / s.size())
            .arg(jump)
            .arg(1000. * at / s.size()),
        QString("50 Hz %1 dBFS · 60 Hz %2 dBFS (amplitude crête)").arg(db(amplitude(s, 50)), db(amplitude(s, 60))),
        tones(s, o["first"].toInt(), o["second"].toInt(), power - dc * dc)};
    out << bands(s);
    if (!o["b"].toUrl().isEmpty())
        out << compare(s, o);
    return out.join('\n');
}
