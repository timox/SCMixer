#include "CurveMath.h"

#include <algorithm>
#include <cmath>
#include <complex>
#include <functional>
#include <limits>
#include <optional>

namespace {
using Complex = std::complex<double>;
const double kPi = 3.14159265358979323846;
const double kFloorDb = -120.0;
const double kMinHz = 20.0;
const double kMaxHz = 20000.0;
// Q d'un filtre de Butterworth du 2e ordre : LPF et HPF de SuperCollider.
const double kButterworthQ = 0.70710678118654752440;

enum class FilterKind { Biquad, Moog, Unknown };

struct FilterResponseModel {
    FilterKind kind = FilterKind::Unknown;
    int sections = 0;
    QString minHzControl;
    bool squareRootQ = false;
    std::optional<double> fixedQ;
};

FilterResponseModel filterModel(const QVariantMap &stage)
{
    const QVariantMap response = stage.value(QStringLiteral("response")).toMap();
    const QString kind = response.value(QStringLiteral("kind")).toString();
    const QString minHzControl = response.value(QStringLiteral("minHzControl")).toString();
    if (!minHzControl.isEmpty()) {
        bool ok = false;
        const double floor = stage.value(minHzControl).toDouble(&ok);
        if (!ok || !std::isfinite(floor))
            return {};
    }
    if (kind == QStringLiteral("moog"))
        return {FilterKind::Moog, 0, minHzControl};
    const double sections = response.value(QStringLiteral("sections")).toDouble();
    const QString qTransform = response.value(QStringLiteral("qTransform")).toString();
    std::optional<double> fixedQ;
    if (response.contains(QStringLiteral("fixedQ"))) {
        const double q = response.value(QStringLiteral("fixedQ")).toDouble();
        if (!std::isfinite(q) || q <= 0.0 || !qTransform.isEmpty())
            return {};
        fixedQ = q;
    }
    if (kind == QStringLiteral("biquad") && (sections == 1 || sections == 2)
        && (qTransform.isEmpty() || qTransform == QStringLiteral("sqrt")))
        return {FilterKind::Biquad, static_cast<int>(sections), minHzControl, !qTransform.isEmpty(), fixedQ};
    return {};
}

double toDb(double magnitude) { return magnitude > 0 ? std::max(kFloorDb, 20.0 * std::log10(magnitude)) : kFloorDb; }
double num(const QVariantMap &map, const char *key, double fallback = 0.0)
{
    return map.value(QLatin1String(key), fallback).toDouble();
}

// Coefficients d'un biquad (Audio EQ Cookbook de R. Bristow-Johnson, repris par BEQSuite.sc).
struct Biquad {
    double b0, b1, b2, a0, a1, a2;
    Complex at(double hz, double sampleRate) const
    {
        const Complex z1 = std::polar(1.0, -2.0 * kPi * hz / sampleRate);
        const Complex z2 = z1 * z1;
        return (b0 + b1 * z1 + b2 * z2) / (a0 + a1 * z1 + a2 * z2);
    }
};

Biquad passFilter(bool highPass, double cutoff, double q, double sampleRate)
{
    const double w0 = 2.0 * kPi * cutoff / sampleRate;
    const double cosW0 = std::cos(w0);
    const double alpha = std::sin(w0) / (2.0 * q);
    const double b0 = highPass ? (1.0 + cosW0) / 2.0 : (1.0 - cosW0) / 2.0;
    return {b0, highPass ? -(1.0 + cosW0) : (1.0 - cosW0), b0, 1.0 + alpha, -2.0 * cosW0, 1.0 - alpha};
}

// BPeakEQ : cloche, rq = largeur relative.
Biquad peak(double freq, double rq, double db, double sampleRate)
{
    const double a = std::pow(10.0, db / 40.0);
    const double w0 = 2.0 * kPi * freq / sampleRate;
    const double alpha = std::sin(w0) * 0.5 * rq;
    return {1.0 + alpha * a, -2.0 * std::cos(w0), 1.0 - alpha * a, 1.0 + alpha / a, -2.0 * std::cos(w0), 1.0 - alpha / a};
}

enum class BandShape { Bell, Notch, BandPass };

Biquad parametricBand(BandShape shape, double freq, double bandwidth, double db, double sampleRate)
{
    const double w0 = 2.0 * kPi * freq / sampleRate;
    const double sine = std::sin(w0);
    const double rq = 2.0 * std::sinh(std::log(2.0) * 0.5 * bandwidth * w0 / sine);
    if (shape == BandShape::Bell)
        return peak(freq, rq, db, sampleRate);
    const double alpha = sine * 0.5 * rq;
    const double b1 = -2.0 * std::cos(w0);
    if (shape == BandShape::BandPass)
        return {alpha, 0.0, -alpha, 1.0 + alpha, b1, 1.0 - alpha};
    return {1.0, b1, 1.0, 1.0 + alpha, b1, 1.0 - alpha};
}

// BLowShelf et BHiShelf : plateau, rs = inverse de la pente S du Cookbook.
Biquad shelf(bool high, double freq, double rs, double db, double sampleRate)
{
    const double a = std::pow(10.0, db / 40.0);
    const double w0 = 2.0 * kPi * freq / sampleRate;
    const double cosW0 = std::cos(w0);
    const double alpha = std::sin(w0) * 0.5 * std::sqrt(std::max(0.0, (a + 1.0 / a) * (rs - 1.0) + 2.0));
    const double k = 2.0 * std::sqrt(a) * alpha;
    const double s = high ? -1.0 : 1.0;
    return {a * ((a + 1) - s * (a - 1) * cosW0 + k),
            s * 2 * a * ((a - 1) - s * (a + 1) * cosW0),
            a * ((a + 1) - s * (a - 1) * cosW0 - k),
            (a + 1) + s * (a - 1) * cosW0 + k,
            -s * 2 * ((a - 1) + s * (a + 1) * cosW0),
            (a + 1) + s * (a - 1) * cosW0 - k};
}

// MoogFF : quatre pôles avec rétroaction de résonance k (0..4). Approximation analogique
// H(s) = 1 / ((1 + s/wc)^4 + k), évaluée en s = j·2πf.
double moogMagnitude(double cutoff, double k, double hz)
{
    const Complex s(0.0, hz / cutoff);
    const Complex stage = 1.0 + s;
    return std::abs((1.0 + k) / (stage * stage * stage * stage + k));
}

double cutoffHz(const QVariantMap &stage, const FilterResponseModel &model)
{
    if (model.kind == FilterKind::Unknown)
        return std::numeric_limits<double>::quiet_NaN();
    const double minHz = num(stage, "minHz", kMinHz);
    const double maxHz = num(stage, "maxHz", kMaxHz);
    const double hz = minHz * std::pow(maxHz / minHz, num(stage, "freq"));
    return model.minHzControl.isEmpty() ? hz : std::max(hz, stage.value(model.minHzControl).toDouble());
}

double stageDb(const QVariantMap &stage, const FilterResponseModel &model, bool highPass, double hz, double sampleRate)
{
    if (!stage.value(QStringLiteral("enabled")).toBool()
        || (stage.contains(QStringLiteral("inserted")) && !stage.value(QStringLiteral("inserted")).toBool()))
        return 0.0;
    if (model.kind == FilterKind::Unknown)
        return std::numeric_limits<double>::quiet_NaN();

    const double cutoff = cutoffHz(stage, model);
    double magnitude;
    if (model.kind == FilterKind::Moog) {
        // Le gain de MoogFF n'est pas normalisé dans SuperCollider : le niveau de passage baisse avec k.
        const double k = num(stage, "gain");
        magnitude = moogMagnitude(cutoff, k, hz) / (1.0 + k);
    } else {
        const double q = model.fixedQ.value_or(num(stage, "q", 1.0));
        const double sectionQ = model.squareRootQ ? std::sqrt(q) : q;
        magnitude = std::abs(passFilter(highPass, cutoff, sectionQ, sampleRate).at(hz, sampleRate));
        if (model.sections == 2)
            magnitude *= magnitude;
    }
    return toDb(magnitude * num(stage, "mul", 1.0));
}

double logHz(int i, int points) { return kMinHz * std::pow(kMaxHz / kMinHz, double(i) / (points - 1)); }

// Liste de `points` fréquences log de 20 Hz à 20 kHz ; `row(hz)` donne les champs autres que hz.
QVariantList frequencyCurve(double sampleRate, int points, const std::function<QVariantMap(double)> &row)
{
    QVariantList curve;
    if (sampleRate <= 0 || points < 2)
        return curve;
    curve.reserve(points);
    for (int i = 0; i < points; ++i) {
        const double hz = logHz(i, points);
        QVariantMap entry = row(hz);
        entry.insert(QStringLiteral("hz"), hz);
        curve.append(entry);
    }
    return curve;
}

// Courbe entrée -> sortie de `points` valeurs régulières entre lo et hi.
QVariantList transferCurve(double lo, double hi, int points, const char *inKey, const char *outKey,
                           const std::function<double(double)> &out)
{
    QVariantList curve;
    if (points < 2 || hi <= lo)
        return curve;
    curve.reserve(points);
    for (int i = 0; i < points; ++i) {
        const double in = lo + (hi - lo) * double(i) / (points - 1);
        curve.append(QVariantMap{{QLatin1String(inKey), in}, {QLatin1String(outKey), out(in)}});
    }
    return curve;
}
}

double CurveMath::cutoffHz(const QVariantMap &stage) const
{
    return ::cutoffHz(stage, filterModel(stage));
}

double CurveMath::eqBandDb(const QVariantMap &eq, const QString &band) const
{
    return (eq.value(band).toDouble() * 2.0 - 1.0) * num(eq, "rangeDb", 12.0);
}

double CurveMath::stageDb(const QVariantMap &stage, bool highPass, double hz, double sampleRate) const
{
    return ::stageDb(stage, filterModel(stage), highPass, hz, sampleRate);
}

QVariantList CurveMath::filterResponse(const QVariantMap &hp, const QVariantMap &lp, double sampleRate, int points) const
{
    const FilterResponseModel hpModel = filterModel(hp);
    const FilterResponseModel lpModel = filterModel(lp);
    return frequencyCurve(sampleRate, points, [&](double hz) {
        const double hpDb = ::stageDb(hp, hpModel, true, hz, sampleRate);
        const double lpDb = ::stageDb(lp, lpModel, false, hz, sampleRate);
        QVariantMap row;
        if (std::isfinite(hpDb))
            row.insert(QStringLiteral("hpDb"), hpDb);
        if (std::isfinite(lpDb))
            row.insert(QStringLiteral("lpDb"), lpDb);
        if (std::isfinite(hpDb) && std::isfinite(lpDb))
            row.insert(QStringLiteral("db"), std::max(kFloorDb, hpDb + lpDb));
        return row;
    });
}

QVariantList CurveMath::eqResponse(const QVariantMap &eq, double sampleRate, int points) const
{
    if (sampleRate <= 0)
        return {};
    // Les trois filtres restent en série en mode normal; Mute/Solo bascule sur les bandes LR4 parallèles.
    const Biquad lowFilter = shelf(false, num(eq, "lowFreq"), num(eq, "lowRs", 1.0), eqBandDb(eq, QStringLiteral("low")), sampleRate);
    const Biquad midFilter = peak(num(eq, "midFreq"), num(eq, "midRq", 1.0), eqBandDb(eq, QStringLiteral("mid")), sampleRate);
    const Biquad highFilter = shelf(true, num(eq, "highFreq"), num(eq, "highRs", 1.0), eqBandDb(eq, QStringLiteral("high")), sampleRate);
    const double lowMul = num(eq, "lowMul", 1.0), midMul = num(eq, "midMul", 1.0), highMul = num(eq, "highMul", 1.0);
    const bool lowMute = eq.value(QStringLiteral("lowMute")).toBool();
    const bool midMute = eq.value(QStringLiteral("midMute")).toBool();
    const bool highMute = eq.value(QStringLiteral("highMute")).toBool();
    const bool lowSolo = eq.value(QStringLiteral("lowSolo")).toBool();
    const bool midSolo = eq.value(QStringLiteral("midSolo")).toBool();
    const bool highSolo = eq.value(QStringLiteral("highSolo")).toBool();
    const bool anySolo = lowSolo || midSolo || highSolo;
    const bool isolation = lowMute || midMute || highMute || anySolo;
    const double lowMidHz = num(eq, "lowMidFreq", 250.0);
    const double midHighHz = num(eq, "midHighFreq", 4000.0);
    const Biquad lowMidLp = passFilter(false, lowMidHz, kButterworthQ, sampleRate);
    const Biquad lowMidHp = passFilter(true, lowMidHz, kButterworthQ, sampleRate);
    const Biquad midHighLp = passFilter(false, midHighHz, kButterworthQ, sampleRate);
    const Biquad midHighHp = passFilter(true, midHighHz, kButterworthQ, sampleRate);
    QList<QPair<QString, Biquad>> extraBands;
    for (int i = 1; ; ++i) {
        const QString band = QStringLiteral("band%1").arg(i);
        const QString enabled = band + QStringLiteral("Enabled");
        if (!eq.contains(enabled))
            break;
        if (eq.value(enabled).toBool()) {
            const double freq = std::min(eq.value(band + QStringLiteral("Freq")).toDouble(), sampleRate * 0.45);
            const auto shape = eq.value(band + QStringLiteral("BandPass")).toBool() ? BandShape::BandPass
                : eq.value(band + QStringLiteral("Notch")).toBool() ? BandShape::Notch : BandShape::Bell;
            extraBands.append({band, parametricBand(shape, freq, eq.value(band + QStringLiteral("Bandwidth")).toDouble(),
                eq.value(band + QStringLiteral("Gain")).toDouble(), sampleRate)});
        }
    }
    return frequencyCurve(sampleRate, points, [&](double hz) {
        Complex low = lowFilter.at(hz, sampleRate) * lowMul;
        Complex mid = midFilter.at(hz, sampleRate) * midMul;
        Complex high = highFilter.at(hz, sampleRate) * highMul;
        if (isolation) {
            low *= lowMidLp.at(hz, sampleRate) * lowMidLp.at(hz, sampleRate);
            mid *= lowMidHp.at(hz, sampleRate) * lowMidHp.at(hz, sampleRate)
                   * midHighLp.at(hz, sampleRate) * midHighLp.at(hz, sampleRate);
            high *= midHighHp.at(hz, sampleRate) * midHighHp.at(hz, sampleRate);
            if (lowMute || (anySolo && !lowSolo)) low = {};
            if (midMute || (anySolo && !midSolo)) mid = {};
            if (highMute || (anySolo && !highSolo)) high = {};
        }
        const double l = toDb(std::abs(low));
        const double m = toDb(std::abs(mid));
        const double h = toDb(std::abs(high));
        Complex total = isolation ? low + mid + high : low * mid * high;
        QVariantMap row{{QStringLiteral("low"), l}, {QStringLiteral("mid"), m}, {QStringLiteral("high"), h}};
        for (const auto &[band, filter] : extraBands) {
            const Complex response = filter.at(hz, sampleRate);
            row.insert(band, toDb(std::abs(response)));
            total *= response;
        }
        row.insert(QStringLiteral("db"), toDb(std::abs(total)));
        return row;
    });
}

QVariantList CurveMath::crossoverResponse(const QVariantMap &crossover, double sampleRate, int points) const
{
    if (sampleRate <= 0)
        return {};
    // sc/source-defs.scd (\dyn) : grave = LPF² à lowMidFreq ; médium = HPF² à lowMidFreq puis LPF² à
    // midHighFreq ; aigu = HPF² à midHighFreq. Chaque UGen a son mul (cellules <cascade><1|2>Mul).
    const double lowMid = num(crossover, "lowMidFreq");
    const double midHigh = num(crossover, "midHighFreq");
    const Biquad lpLowMid = passFilter(false, lowMid, kButterworthQ, sampleRate);
    const Biquad hpLowMid = passFilter(true, lowMid, kButterworthQ, sampleRate);
    const Biquad lpMidHigh = passFilter(false, midHigh, kButterworthQ, sampleRate);
    const Biquad hpMidHigh = passFilter(true, midHigh, kButterworthQ, sampleRate);
    auto cells = [&](const char *cascade) {
        const QString name = QLatin1String(cascade);
        return crossover.value(name + QStringLiteral("1Mul"), 1.0).toDouble()
               * crossover.value(name + QStringLiteral("2Mul"), 1.0).toDouble();
    };
    const double lowGain = cells("lowLp");
    const double midGain = cells("midHp") * cells("midLp");
    const double highGain = cells("highHp");
    return frequencyCurve(sampleRate, points, [&](double hz) {
        const Complex lp1 = lpLowMid.at(hz, sampleRate), hp1 = hpLowMid.at(hz, sampleRate);
        const Complex lp2 = lpMidHigh.at(hz, sampleRate), hp2 = hpMidHigh.at(hz, sampleRate);
        const Complex low = lp1 * lp1 * lowGain;
        const Complex mid = hp1 * hp1 * lp2 * lp2 * midGain;
        const Complex high = hp2 * hp2 * highGain;
        return QVariantMap{{QStringLiteral("low"), toDb(std::abs(low))}, {QStringLiteral("mid"), toDb(std::abs(mid))},
                           {QStringLiteral("high"), toDb(std::abs(high))}, {QStringLiteral("sum"), toDb(std::abs(low + mid + high))}};
    });
}

QVariantList CurveMath::highPassResponse(const QVariantMap &stage, double sampleRate, int points) const
{
    if (sampleRate <= 0)
        return {};
    // sc/graph.scd : sig + (HPF.ar(sig, hz, mul, add) - sig) * enabled.
    const bool enabled = stage.value(QStringLiteral("enabled")).toBool();
    const Biquad filter = passFilter(true, num(stage, "hz"), kButterworthQ, sampleRate);
    const double mul = num(stage, "mul", 1.0);
    return frequencyCurve(sampleRate, points, [&](double hz) {
        return QVariantMap{{QStringLiteral("db"), enabled ? toDb(std::abs(filter.at(hz, sampleRate)) * mul) : 0.0}};
    });
}

QVariantList CurveMath::compressorCurve(const QVariantMap &comp, double minDb, double maxDb, int points) const
{
    const double threshold = num(comp, "thresholdDb");
    const double below = num(comp, "slopeBelow", 1.0);
    const double above = num(comp, "slopeAbove", 1.0);
    const double makeup = toDb(num(comp, "mul", 1.0));
    // Contourné : Select.ar renvoie l'entrée telle quelle, sans le mul du compresseur.
    const bool bypass = comp.value(QStringLiteral("bypass")).toBool();
    return transferCurve(minDb, maxDb, points, "inDb", "outDb", [&](double in) {
        if (bypass)
            return in;
        return threshold + (in - threshold) * (in <= threshold ? below : above) + makeup;
    });
}

QVariantList CurveMath::limiterCurve(const QVariantMap &stage, double minDb, double maxDb, int points) const
{
    const bool enabled = stage.value(QStringLiteral("enabled")).toBool();
    const double ceiling = num(stage, "ceilingDb");
    return transferCurve(minDb, maxDb, points, "inDb", "outDb", [&](double in) {
        return enabled ? std::min(in, ceiling) : in;
    });
}

QVariantList CurveMath::clipperCurve(const QVariantMap &stage, double minIn, double maxIn, int points) const
{
    const bool enabled = stage.value(QStringLiteral("enabled")).toBool();
    const double lo = num(stage, "lo", -1.0);
    const double hi = num(stage, "hi", 1.0);
    return transferCurve(minIn, maxIn, points, "in", "out", [&](double in) {
        return enabled ? std::clamp(in, std::min(lo, hi), std::max(lo, hi)) : in;
    });
}
