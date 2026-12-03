#include <QtTest>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <cmath>

#include "CurveMath.h"

namespace {
const double kSampleRate = 48000.0;

// freq normalisé donnant `hz` entre 20 Hz et 20 kHz.
double normalized(double hz) { return std::log(hz / 20.0) / std::log(1000.0); }

QVariantMap biquad(int sections = 1)
{
    return {{"kind", "biquad"}, {"sections", sections}};
}

QVariantMap highPass(const QString &model, double hz, const QVariantMap &response = biquad())
{
    return {{"enabled", true}, {"model", model}, {"freq", normalized(hz)}, {"minHz", 20}, {"maxHz", 20000},
            {"q", 1.0 / std::sqrt(2.0)}, {"mul", 1}, {"add", 0}, {"floorHz", 40}, {"response", response}};
}

QVariantMap disabledLowPass()
{
    return {{"enabled", false}, {"model", "BLowPass"}, {"freq", 1}, {"minHz", 20}, {"maxHz", 20000},
            {"q", 1}, {"gain", 2}, {"mul", 1}, {"response", biquad()}};
}
}

// Adaptateurs de test : conservent les cas numériques écrits pour le calcul Qt historique.
class TestEvaluator : public CurveMath {
public:
    QVariantList filterResponse(const QVariantMap &hp, const QVariantMap &lp, double sampleRate, int points) { return evaluate("filterResponse", {hp, lp, sampleRate, points}).toList(); }
    QVariantList eqResponse(const QVariantMap &eq, double sampleRate, int points) { return evaluate("eqResponse", {eq, sampleRate, points}).toList(); }
    QVariantList crossoverResponse(const QVariantMap &crossover, double sampleRate, int points) { return evaluate("crossoverResponse", {crossover, sampleRate, points}).toList(); }
    QVariantList highPassResponse(const QVariantMap &stage, double sampleRate, int points) { return evaluate("highPassResponse", {stage, sampleRate, points}).toList(); }
    QVariantList compressorCurve(const QVariantMap &comp, double minDb, double maxDb, int points) { return evaluate("compressorCurve", {comp, minDb, maxDb, points}).toList(); }
    QVariantList limiterCurve(const QVariantMap &stage, double minDb, double maxDb, int points) { return evaluate("limiterCurve", {stage, minDb, maxDb, points}).toList(); }
    QVariantList clipperCurve(const QVariantMap &stage, double minIn, double maxIn, int points) { return evaluate("clipperCurve", {stage, minIn, maxIn, points}).toList(); }
    double cutoffHz(const QVariantMap &stage) { return evaluate("cutoffHz", {stage}).toDouble(); }
    double eqBandDb(const QVariantMap &eq, const QString &band) { return evaluate("eqBandDb", {eq, band}).toDouble(); }
    double stageDb(const QVariantMap &stage, bool highPass, double hz, double sampleRate) { return evaluate("stageDb", {stage, highPass, hz, sampleRate}).toDouble(); }
};

class TestCurveMath : public QObject {
    Q_OBJECT

private slots:
    void referenceBeforePort()
    {
        QFile file(QStringLiteral(DESKTOP_SOURCES "/../engine/tests/fixtures/curve-reference.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto cases = QJsonDocument::fromJson(file.readAll()).array();
        QCOMPARE(cases.size(), 15);
        CurveMath preview;
        for (const auto &item : cases) {
            const auto entry = item.toObject();
            const auto expected = entry.value("expected").toArray();
            const auto actual = preview.evaluate(entry.value("method").toString(), entry.value("args").toArray().toVariantList()).toList();
            QCOMPARE(actual.size(), expected.size());
            for (qsizetype i = 0; i < actual.size(); ++i) {
                const auto row = actual.at(i).toMap();
                const auto reference = expected.at(i).toObject();
                QCOMPARE(row.keys(), reference.keys());
                for (auto it = reference.begin(); it != reference.end(); ++it)
                    QVERIFY2(std::abs(row.value(it.key()).toDouble() - it.value().toDouble()) < 1e-6,
                             qPrintable(entry.value("label").toString() + " / " + it.key()));
            }
        }
    }

    void highPassSecondOrder()
    {
        TestEvaluator math;
        const QVariantMap hp = highPass("BHiPass", 1000);
        QCOMPARE(math.cutoffHz(hp), 1000.0);
        QVERIFY(std::abs(math.stageDb(hp, true, 1000, kSampleRate) + 3.0) < 0.5);
        QVERIFY(math.stageDb(hp, true, 100, kSampleRate) < -20.0);
        QVERIFY(std::abs(math.stageDb(hp, true, 15000, kSampleRate)) < 0.5);
    }

    void nativePassFiltersMatchButterworthAtSteadyState()
    {
        TestEvaluator math;
        auto response = biquad();
        response["fixedQ"] = std::sqrt(0.5);
        auto stage = highPass("arbitrary-id", 6400, response);
        stage["q"] = 6.0; // Une valeur conservée pour un autre modèle doit être ignorée.
        for (const double sampleRate : {44100.0, 48000.0, 96000.0}) {
            for (const double hz : {500.0, 6400.0, 14000.0}) {
                // Butterworth bilinéaire : tan(pi*f/fs), comme LPF_next et HPF_next de scsynth.
                const double pi = std::acos(-1.0);
                const double ratio = std::tan(pi * hz / sampleRate) / std::tan(pi * 6400 / sampleRate);
                const double lpDb = -10.0 * std::log10(1.0 + std::pow(ratio, 4));
                const double hpDb = -10.0 * std::log10(1.0 + std::pow(ratio, -4));
                QVERIFY(std::abs(math.stageDb(stage, false, hz, sampleRate) - lpDb) < 1e-8);
                QVERIFY(std::abs(math.stageDb(stage, true, hz, sampleRate) - hpDb) < 1e-8);
            }
        }
        response["fixedQ"] = 0;
        stage["response"] = response;
        QVERIFY(std::isnan(math.stageDb(stage, true, 6400, kSampleRate)));
    }

    void fourthOrderDoublesSlope()
    {
        TestEvaluator math;
        const double second = math.stageDb(highPass("BHiPass", 1000), true, 100, kSampleRate);
        const double fourth = math.stageDb(highPass("BHiPass4", 1000, biquad(2)), true, 100, kSampleRate);
        QVERIFY(std::abs(fourth - 2 * second) < 0.1);
    }

    void fourthOrderMatchesMeasuredResponse()
    {
        TestEvaluator math;
        auto specification = biquad(2);
        specification["qTransform"] = "sqrt";
        auto hp = highPass("BHiPass4", 1000, specification);
        hp["q"] = 2.0;
        // Impulsion rendue par scsynth 3.14.1 hors ligne, coupure 1 kHz, Q = 2.
        QVERIFY(std::abs(math.stageDb(hp, true, 500, kSampleRate) - (-20.87)) < 0.02);
        QVERIFY(std::abs(math.stageDb(hp, true, 1000, kSampleRate) - 6.02) < 0.02);
        auto lp = hp;
        lp["model"] = "BLowPass4";
        QVERIFY(std::abs(math.stageDb(lp, false, 1000, kSampleRate) - 6.02) < 0.02);
        QVERIFY(std::abs(math.stageDb(lp, false, 2000, kSampleRate) - (-21.00)) < 0.02);
    }

    void disabledIsFlat()
    {
        TestEvaluator math;
        QVariantMap hp = highPass("BHiPass", 1000);
        hp["enabled"] = false;
        const QVariantList curve = math.filterResponse(hp, disabledLowPass(), kSampleRate, 32);
        QCOMPARE(curve.size(), 32);
        for (const QVariant &p : curve)
            QCOMPARE(p.toMap().value("db").toDouble(), 0.0);
    }

    void responseSpansAudioRangeLogarithmically()
    {
        TestEvaluator math;
        const QVariantList curve = math.filterResponse(highPass("BHiPass", 1000), disabledLowPass(), kSampleRate, 64);
        QCOMPARE(curve.size(), 64);
        QVERIFY(std::abs(curve.first().toMap().value("hz").toDouble() - 20.0) < 1e-9);
        QVERIFY(std::abs(curve.last().toMap().value("hz").toDouble() - 20000.0) < 1e-6);
        for (int i = 1; i < curve.size(); ++i)
            QVERIFY(curve[i].toMap().value("hz").toDouble() > curve[i - 1].toMap().value("hz").toDouble());
        QVERIFY(math.filterResponse(highPass("BHiPass", 1000), disabledLowPass(), 0, 64).isEmpty());
        QVERIFY(math.filterResponse(highPass("BHiPass", 1000), disabledLowPass(), kSampleRate, 1).isEmpty());
    }

    void rhpfFloorAndMoogResonance()
    {
        TestEvaluator math;
        QVariantMap specification = biquad();
        specification["minHzControl"] = "floorHz";
        const QVariantMap rhpf = highPass("RHPF", 25, specification);
        QCOMPARE(math.cutoffHz(rhpf), 40.0);
        const QVariantMap moog{{"enabled", true}, {"model", "MoogFF"}, {"freq", normalized(1000)}, {"minHz", 20},
                               {"maxHz", 20000}, {"q", 1}, {"gain", 3.5}, {"mul", 1},
                               {"response", QVariantMap{{"kind", "moog"}}}};
        // Résonance : bosse près de la coupure, puis atténuation forte au-delà.
        QVERIFY(math.stageDb(moog, false, 1000, kSampleRate) > math.stageDb(moog, false, 200, kSampleRate));
        QVERIFY(math.stageDb(moog, false, 10000, kSampleRate) < -30.0);
    }

    void compressorStaticCurve()
    {
        TestEvaluator math;
        const QVariantMap comp{{"thresholdDb", -20}, {"slopeBelow", 1}, {"slopeAbove", 0.25}, {"mul", 1}, {"bypass", false}};
        const QVariantList curve = math.compressorCurve(comp, -80, 0, 81);
        QCOMPARE(curve.size(), 81);
        QCOMPARE(curve.first().toMap().value("inDb").toDouble(), -80.0);
        QCOMPARE(curve.last().toMap().value("inDb").toDouble(), 0.0);
        QVERIFY(std::abs(curve.last().toMap().value("outDb").toDouble() + 15.0) < 0.01);
        QVERIFY(std::abs(curve[40].toMap().value("outDb").toDouble() + 40.0) < 0.01);

        QVariantMap makeup = comp;
        makeup["mul"] = 2;
        QVERIFY(std::abs(math.compressorCurve(makeup, -80, 0, 81).last().toMap().value("outDb").toDouble()
                         - (-15.0 + 20 * std::log10(2.0))) < 1e-9);
        // Contourné : Select.ar renvoie l'entrée, sans le mul du compresseur.
        makeup["bypass"] = true;
        for (const QVariant &p : math.compressorCurve(makeup, -60, 6, 34))
            QCOMPARE(p.toMap().value("outDb").toDouble(), p.toMap().value("inDb").toDouble());
        QVERIFY(math.compressorCurve(comp, 0, -80, 81).isEmpty());
    }

    void filterResponseSplitsStages()
    {
        TestEvaluator math;
        QVariantMap lp = disabledLowPass();
        lp["enabled"] = true;
        lp["freq"] = normalized(5000);
        for (const QVariant &p : math.filterResponse(highPass("BHiPass", 100), lp, kSampleRate, 48)) {
            const QVariantMap m = p.toMap();
            QVERIFY(std::abs(m.value("db").toDouble() - m.value("hpDb").toDouble() - m.value("lpDb").toDouble()) < 1e-9);
        }
    }

    void filterResponseUsesMetadataAfterRename()
    {
        TestEvaluator math;
        const auto oldId = highPass("BHiPass4", 1000, biquad(2));
        const auto newId = highPass("Renamed", 1000, biquad(2));
        QCOMPARE(math.filterResponse(oldId, disabledLowPass(), kSampleRate, 32),
                 math.filterResponse(newId, disabledLowPass(), kSampleRate, 32));
        const auto misleadingId = highPass("BHiPass4", 1000, biquad(1));
        QVERIFY(math.stageDb(misleadingId, true, 100, kSampleRate) > math.stageDb(newId, true, 100, kSampleRate));
    }

    void unknownActiveFilterOmitsItsGainAndCombinedCurve()
    {
        TestEvaluator math;
        auto lp = disabledLowPass();
        lp["enabled"] = true;
        lp["freq"] = normalized(5000);
        const QVariantMap unsupported{{"kind", "futureModel"}};
        for (const auto &response : {QVariantMap{}, unsupported, biquad(3)}) {
            auto hp = highPass("Unknown4", 100, response);
            QVERIFY(std::isnan(math.cutoffHz(hp)));
            for (const auto &point : math.filterResponse(hp, lp, kSampleRate, 16)) {
                const auto row = point.toMap();
                QVERIFY(!row.contains("hpDb"));
                QVERIFY(!row.contains("db"));
                QVERIFY(row.contains("lpDb"));
            }
            hp["inserted"] = false;
            const auto bypassed = math.filterResponse(hp, lp, kSampleRate, 16).first().toMap();
            QCOMPARE(bypassed.value("hpDb").toDouble(), 0.0);
            QCOMPARE(bypassed.value("db"), bypassed.value("lpDb"));
        }
    }

    void eqNeutralIsFlat()
    {
        TestEvaluator math;
        const QVariantMap eq{{"low", 0.5}, {"mid", 0.5}, {"high", 0.5}, {"rangeDb", 12}, {"lowFreq", 200}, {"lowRs", 1},
                             {"midFreq", 1000}, {"midRq", 1}, {"highFreq", 8000}, {"highRs", 1},
                             {"lowMul", 1}, {"midMul", 1}, {"highMul", 1}};
        const QVariantList curve = math.eqResponse(eq, kSampleRate, 64);
        QCOMPARE(curve.size(), 64);
        for (const QVariant &p : curve)
            QVERIFY(std::abs(p.toMap().value("db").toDouble()) < 1e-6);
        QVERIFY(math.eqResponse(eq, 0, 64).isEmpty());
    }

    void extraNotchRejectsItsCentreAndRemainsFlatFarAway()
    {
        TestEvaluator math;
        const double centre = 20 * std::pow(1000.0, 0.5);
        const QVariantMap eq{{"low", 0.5}, {"mid", 0.5}, {"high", 0.5},
                             {"lowFreq", 80}, {"midFreq", 1000}, {"highFreq", 8000},
                             {"band1Enabled", true}, {"band1Notch", true},
                             {"band1Freq", centre}, {"band1Bandwidth", 0.5}, {"band1Gain", 0}};
        const QVariantList curve = math.eqResponse(eq, kSampleRate, 101);
        QVERIFY(curve[50].toMap().value("db").toDouble() < -100);
        QVERIFY(std::abs(curve.first().toMap().value("db").toDouble()) < 0.1);
        QVERIFY(std::abs(curve.last().toMap().value("db").toDouble()) < 0.1);
    }

    void eqBandPassMatchesNativeBpfAndCascades()
    {
        TestEvaluator math;
        const double pi = std::acos(-1.0);
        const double centre = 20 * std::pow(1000.0, 0.5);
        QVariantMap eq{{"low", 0.5}, {"mid", 0.5}, {"high", 0.5}, {"lowFreq", 80}, {"midFreq", 1000}, {"highFreq", 8000},
                       {"band1Enabled", true}, {"band1BandPass", true}, {"band1Freq", centre},
                       {"band1Bandwidth", 0.5}, {"band1Gain", 12}};
        const auto band = math.eqResponse(eq, kSampleRate, 101);
        QVERIFY(std::abs(band[50].toMap().value("band1").toDouble()) < 1e-8);
        QVERIFY(band.first().toMap().value("db").toDouble() < -30);
        QVERIFY(band.last().toMap().value("db").toDouble() < -30);

        eq["band2Enabled"] = true;
        eq["band2BandPass"] = true;
        eq["band2Freq"] = 20000;
        eq["band2Bandwidth"] = 4;
        const double sampleRate = 44100;
        const double w = 2 * pi * std::min(20000., sampleRate * 0.45) / sampleRate;
        const double rqBell = 2 * std::sinh(std::log(2.) * 2 * w / std::sin(w));
        const double rqBpf = 2 * std::atan(std::sin(w) * rqBell / 2) / w;
        const double c = 1 / std::tan(w * rqBpf / 2);
        // Module de la récurrence BPF_next de scsynth, sous forme trigonométrique.
        for (const auto &point : math.eqResponse(eq, sampleRate, 101)) {
            const auto row = point.toMap();
            const double x = 2 * pi * row.value("hz").toDouble() / sampleRate;
            const double expected = -10 * std::log10(1 + std::pow(c * (std::cos(x) - std::cos(w)) / std::sin(x), 2));
            QVERIFY(std::abs(row.value("band2").toDouble() - expected) < 1e-7);
            QVERIFY(std::abs(row.value("db").toDouble() - row.value("band1").toDouble() - expected) < 1e-7);
        }
    }

    void eqBandsReachTheirGain()
    {
        TestEvaluator math;
        // low = 0.75 : (0.75 * 2 - 1) * 12 = +6 dB ; mid = 0 : -12 dB ; high = 0.5 : 0 dB.
        const QVariantMap eq{{"low", 0.75}, {"mid", 0.0}, {"high", 0.5}, {"rangeDb", 12}, {"lowFreq", 200}, {"lowRs", 1},
                             {"midFreq", 1000}, {"midRq", 0.5}, {"highFreq", 8000}, {"highRs", 1},
                             {"lowMul", 1}, {"midMul", 1}, {"highMul", 1}};
        QCOMPARE(math.eqBandDb(eq, "low"), 6.0);
        QCOMPARE(math.eqBandDb(eq, "mid"), -12.0);
        const QVariantList curve = math.eqResponse(eq, kSampleRate, 301);
        double atLow = 0, atHigh = 0, deepest = 0, deepestHz = 0;
        for (const QVariant &p : curve) {
            const QVariantMap m = p.toMap();
            const double hz = m.value("hz").toDouble();
            if (hz < 25) atLow = m.value("low").toDouble();
            if (hz > 19000) atHigh = m.value("low").toDouble();
            if (m.value("mid").toDouble() < deepest) { deepest = m.value("mid").toDouble(); deepestHz = hz; }
        }
        QVERIFY2(std::abs(atLow - 6.0) < 0.3, qPrintable(QString::number(atLow)));
        QVERIFY(std::abs(atHigh) < 0.3);
        QVERIFY(std::abs(deepest + 12.0) < 0.3);
        QVERIFY(deepestHz > 900 && deepestHz < 1100);
    }

    void eqMuteSoloCurvesIsolateBands()
    {
        TestEvaluator math;
        QVariantMap eq{{"low", 0.5}, {"mid", 0.5}, {"high", 0.5}, {"rangeDb", 12},
                       {"lowFreq", 200}, {"lowRs", 1}, {"midFreq", 1000}, {"midRq", 1},
                       {"highFreq", 8000}, {"highRs", 1}, {"lowMul", 1}, {"midMul", 1}, {"highMul", 1},
                       {"lowMidFreq", 250}, {"midHighFreq", 4000}};
        auto nearest = [&](const QVariantList &curve, double hz) {
            auto best = curve.first().toMap();
            for (const QVariant &point : curve) {
                const auto candidate = point.toMap();
                if (std::abs(candidate.value("hz").toDouble() - hz) < std::abs(best.value("hz").toDouble() - hz))
                    best = candidate;
            }
            return best;
        };

        eq["lowMute"] = true;
        auto lowMuted = nearest(math.eqResponse(eq, kSampleRate, 2001), 1000);
        QVERIFY(lowMuted.value("low").toDouble() <= -100.0);
        QVERIFY(std::abs(lowMuted.value("db").toDouble()) < 1.0);

        eq.remove("lowMute");
        eq["midSolo"] = true;
        const auto midSolo = nearest(math.eqResponse(eq, kSampleRate, 2001), 1000);
        QVERIFY(midSolo.value("low").toDouble() <= -100.0);
        QVERIFY(std::abs(midSolo.value("mid").toDouble()) < 1.0);
        QVERIFY(midSolo.value("high").toDouble() <= -100.0);
        QVERIFY(std::abs(midSolo.value("db").toDouble()) < 1.0);
    }

    void crossoverSumsFlat()
    {
        TestEvaluator math;
        const QVariantMap crossover{{"lowMidFreq", 250}, {"midHighFreq", 4000}};
        const QVariantList curve = math.crossoverResponse(crossover, kSampleRate, 128);
        QCOMPARE(curve.size(), 128);
        for (const QVariant &p : curve)
            QVERIFY2(std::abs(p.toMap().value("sum").toDouble()) < 1e-6, qPrintable(p.toMap().value("hz").toString()));
        QVariantMap cells = crossover;
        cells["lowLp1Mul"] = 0.5;
        const double half = math.crossoverResponse(cells, kSampleRate, 2).first().toMap().value("low").toDouble();
        const double full = curve.first().toMap().value("low").toDouble();
        QVERIFY(std::abs(half - full + 20 * std::log10(2.0)) < 1e-6);
    }

    void outputHighPass()
    {
        TestEvaluator math;
        QVariantMap stage{{"enabled", true}, {"hz", 100}, {"mul", 1}, {"add", 0}};
        double at100 = 1, at20 = 0;
        for (const QVariant &p : math.highPassResponse(stage, kSampleRate, 301)) {
            const QVariantMap m = p.toMap();
            if (std::abs(m.value("hz").toDouble() - 100) < 2.5) at100 = m.value("db").toDouble();
            if (m.value("hz").toDouble() < 21) at20 = m.value("db").toDouble();
        }
        QVERIFY2(std::abs(at100 + 3.0) < 0.5, qPrintable(QString::number(at100)));
        QVERIFY(at20 < -20);
        stage["enabled"] = false;
        for (const QVariant &p : math.highPassResponse(stage, kSampleRate, 16))
            QCOMPARE(p.toMap().value("db").toDouble(), 0.0);
    }

    void limiterAndClipper()
    {
        TestEvaluator math;
        QVariantMap limiter{{"enabled", true}, {"ceilingDb", -1}};
        const QVariantList lim = math.limiterCurve(limiter, -60, 12, 73);
        QCOMPARE(lim.last().toMap().value("outDb").toDouble(), -1.0);
        QCOMPARE(lim.first().toMap().value("outDb").toDouble(), -60.0);
        limiter["enabled"] = false;
        QCOMPARE(math.limiterCurve(limiter, -60, 12, 73).last().toMap().value("outDb").toDouble(), 12.0);

        QVariantMap clipper{{"enabled", true}, {"lo", -0.5}, {"hi", 0.8}};
        const QVariantList clip = math.clipperCurve(clipper, -2, 2, 41);
        QCOMPARE(clip.first().toMap().value("out").toDouble(), -0.5);
        QCOMPARE(clip.last().toMap().value("out").toDouble(), 0.8);
        QCOMPARE(clip[20].toMap().value("out").toDouble(), 0.0);
        clipper["enabled"] = false;
        QCOMPARE(math.clipperCurve(clipper, -2, 2, 41).last().toMap().value("out").toDouble(), 2.0);
    }
};

QTEST_GUILESS_MAIN(TestCurveMath)
#include "tst_curvemath.moc"
