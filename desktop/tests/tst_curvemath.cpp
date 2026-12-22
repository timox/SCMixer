#include <QtTest>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <cmath>

#include "CurveMath.h"

class TestEvaluator : public CurveMath
{
public:
    QVariantList compressorCurve(const QVariantMap &comp, double minDb, double maxDb, int points)
    {
        return evaluate("compressorCurve", {comp, minDb, maxDb, points}).toList();
    }
    QVariantList limiterCurve(const QVariantMap &stage, double minDb, double maxDb, int points)
    {
        return evaluate("limiterCurve", {stage, minDb, maxDb, points}).toList();
    }
    QVariantList clipperCurve(const QVariantMap &stage, double minIn, double maxIn, int points)
    {
        return evaluate("clipperCurve", {stage, minIn, maxIn, points}).toList();
    }
};

class TestCurveMath : public QObject
{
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
            const auto method = entry.value("method").toString();
            if (method != "compressorCurve" && method != "limiterCurve" && method != "clipperCurve"
                && method != "crossoverResponse")
                continue;
            const auto expected = entry.value("expected").toArray();
            const auto actual = preview.evaluate(method, entry.value("args").toArray().toVariantList()).toList();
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

    void compressorStaticCurve()
    {
        TestEvaluator math;
        const QVariantMap comp{
            {"thresholdDb", -20}, {"slopeBelow", 1}, {"slopeAbove", 0.25}, {"mul", 1}, {"bypass", false}};
        const QVariantList curve = math.compressorCurve(comp, -80, 0, 81);
        QCOMPARE(curve.size(), 81);
        QCOMPARE(curve.first().toMap().value("inDb").toDouble(), -80.0);
        QCOMPARE(curve.last().toMap().value("inDb").toDouble(), 0.0);
        QVERIFY(std::abs(curve.last().toMap().value("outDb").toDouble() + 15.0) < 0.01);
        QVERIFY(std::abs(curve[40].toMap().value("outDb").toDouble() + 40.0) < 0.01);

        QVariantMap makeup = comp;
        makeup["mul"] = 2;
        QVERIFY(std::abs(math.compressorCurve(makeup, -80, 0, 81).last().toMap().value("outDb").toDouble()
                         - (-15.0 + 20 * std::log10(2.0)))
                < 1e-9);
        // Contourné : Select.ar renvoie l'entrée, sans le mul du compresseur.
        makeup["bypass"] = true;
        for (const QVariant &p : math.compressorCurve(makeup, -60, 6, 34))
            QCOMPARE(p.toMap().value("outDb").toDouble(), p.toMap().value("inDb").toDouble());
        QVERIFY(math.compressorCurve(comp, 0, -80, 81).isEmpty());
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
