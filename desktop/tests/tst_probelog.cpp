#include <cmath>
#include "ProbeLog.h"
#include <QtTest>
class TestProbeLog : public QObject
{
    Q_OBJECT
    static QUrl fixture(const QString &path, int delay = 0)
    {
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly))
            return {};
        QDataStream out(&f);
        out.setByteOrder(QDataStream::LittleEndian);
        out.setFloatingPointPrecision(QDataStream::SinglePrecision);
        f.write("RIFF");
        out << quint32(32036);
        f.write("WAVEfmt ");
        out << quint32(16) << quint16(3) << quint16(1) << quint32(8000) << quint32(32000) << quint16(4) << quint16(32);
        f.write("data");
        out << quint32(32000);
        for (int i = 0; i < 8000; ++i) {
            const auto t = (i - delay) * 6.283185307179586 / 8000;
            out << float(delay == 0 ? .5 * std::sin(300 * t) + .005 * std::sin(600 * t) : (i - delay == 100 ? .8 : 0));
        }
        return QUrl::fromLocalFile(path);
    }
private slots:
    void delayedCopy()
    {
        QTemporaryDir tmp;
        auto dest = QUrl::fromLocalFile(tmp.filePath("diff.wav"));
        QVariantMap o{{"a", fixture(tmp.filePath("a.wav"), 1)},
                      {"b", fixture(tmp.filePath("b.wav"), 26)},
                      {"channel", 1},
                      {"channelB", 1},
                      {"limit", 10},
                      {"dest", dest}};
        auto result = ProbeLog::wave(o);
        QVERIFY2(result.contains("25 échantillons"), qPrintable(result));
        QVERIFY(result.contains("crête −∞"));
        QCOMPARE(QFileInfo(dest.toLocalFile()).size(), 44 + 4 * (8000 - 25));
        QVERIFY(ProbeLog::wave(o).contains("Export impossible"));
        o["limit"] = 0;
        QVERIFY(ProbeLog::wave(o).contains("retard estimé de B 0 échantillons"));
    }
    void wave()
    {
        QTemporaryDir tmp;
        QVariantMap o{{"a", fixture(tmp.filePath("sine.wav"))}, {"channel", 1}, {"first", 300}};
        ProbeLog log;
        log.analyzeWave(o);
        QTRY_VERIFY(!log.busy());
        QVERIFY2(log.reportText().contains("THD H2–H10 1 %"), qPrintable(log.reportText()));
        o["channel"] = 2;
        QVERIFY(ProbeLog::wave(o).contains("invalide"));
        o["channel"] = 1;
        o["ms"] = 1;
        QVERIFY(ProbeLog::wave(o).contains("seconde"));
    }
private slots:
    void filtersAndCloses()
    {
        QTemporaryDir tmp;
        const auto url = QUrl::fromLocalFile(tmp.filePath("test.jsonl"));
        ProbeLog log;
        const QVariantMap points{{"lane@entry#3:2", "Voie 3–4"}};
        QVERIFY(log.start(url, 0, points, {}));
        log.receive("laneSpectrum", {{"point", "other"}});
        log.receive("laneSpectrum", {{"point", "lane@entry#3:2"}, {"peakDb", 0.5}});
        log.finish("stop");
        QVERIFY(!log.start(url, 0, points, {}));
        QFile f(url.toLocalFile());
        QVERIFY(f.open(QIODevice::ReadOnly));
        QCOMPARE(QJsonDocument::fromJson(f.readLine()).object()["format"].toString(), QString("scmixer.probes.v1"));
        QCOMPARE(QJsonDocument::fromJson(f.readLine()).object()["data"].toObject()["peakDb"].toDouble(), 0.5);
        QCOMPARE(QJsonDocument::fromJson(f.readLine()).object()["frames"].toInt(), 1);
        QVERIFY(f.atEnd());
    }
    void intervals()
    {
        QTemporaryDir tmp;
        const auto path = tmp.filePath("ranges.jsonl");
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(R"({"format":"scmixer.probes.v1","points":{"p":{}}}
{"ms":0,"type":"laneSpectrum","data":{"point":"p","peakDb":-3}}
{"ms":100,"type":"laneSpectrum","data":{"point":"p","peakDb":1}}
{"ms":200,"type":"laneSpectrum","data":{"point":"p","peakDb":2}}
{"ms":201,"type":"laneGainReduction","data":{"target":"stageA","band":1,"reductionDb":3}}
{"ms":202,"type":"laneGainReduction","data":{"target":"stageB","band":1,"reductionDb":2}}
{"ms":220,"end":"test","frames":3}
)");
        f.close();
        QVERIFY(ProbeLog::summarize(path, 0.1, 0.2).contains("CLIP 1 / 1"));
        ProbeLog log;
        log.analyze(QUrl::fromLocalFile(path), 0, -1);
        QTRY_VERIFY(!log.busy());
        QVERIFY(log.reportText().contains("CLIP 2 / 3"));
        QVERIFY(log.reportText().contains("stageA / 1"));
        QVERIFY(log.reportText().contains("stageB / 1"));
    }
    void quality()
    {
        QTemporaryDir tmp;
        const auto path = tmp.filePath("quality.jsonl");
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("{\"format\":\"scmixer.probes.v1\",\"points\":{\"mix@z#1:2\":{\"lane\":\"Platines\",\"order\":1,"
                "\"position\":\"EQ\"},\"mix@a#1:2\":{\"lane\":\"Platines\",\"order\":3,\"position\":\"Volume\"},\"mix@"
                "b#3:2\":{\"order\":2},\"cue@entry\":{\"order\":0}}}\n"
                "{\"ms\":0,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@a#1:2\",\"peakDb\":-3}}\n"
                "{\"ms\":80,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@z#1:2\",\"peakDb\":-4,\"rmsDb\":-13}}\n"
                "{\"ms\":90,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@b#3:2\",\"peakDb\":-12}}\n"
                "{\"ms\":100,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@a#1:2\",\"peakDb\":1,\"truePeakDbtp\":"
                "1.5,\"rmsDb\":-8}}\n"
                "{\"ms\":200,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@a#1:2\",\"peakDb\":2,\"correlation\":-"
                "0.6,\"invalidSignal\":true}}\n"
                "{\"ms\":250,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@a#1:2\",\"peakDb\":-2,"
                "\"invalidSignal\":true}}\n"
                "{\"ms\":260,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@z#1:2\",\"peakDb\":0}}\n"
                "{\"ms\":280,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@a#1:2\",\"peakDb\":1}}\n"
                "{\"ms\":300,\"type\":\"lanes.changed\",\"data\":{\"laneId\":\"mix\"}}\n"
                "{\"ms\":310,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@a#1:2\",\"peakDb\":-7}}\n"
                "{\"ms\":320,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@z#1:2\",\"peakDb\":-3}}\n"
                "{\"ms\":330,\"type\":\"laneSpectrum\",\"data\":{\"point\":\"mix@a#1:2\",\"peakDb\":0}}\n"
                "{\"ms\":350,\"end\":\"test\",\"frames\":11}\n");
        f.close();
        const auto report = ProbeLog::summarize(path, 0, -1);
        QVERIFY2(report.contains("100 ms · CLIP 1.00 dBFS / TP estimé 1.50 dBTP · Platines · après 3 · Volume"),
                 qPrintable(report));
        QVERIFY(report.contains("Amont à 80 ms · -4.00 → 1.00 dBFS"));
        QVERIFY(!report.contains("Amont à 90 ms"));
        QVERIFY(report.contains("Écart RMS aval − amont · 5.00 à 5.00 dB"));
        QVERIFY(report.contains("CLIP déjà observé en amont"));
        QVERIFY(report.contains("200 ms · Corrélation"));
        QCOMPARE(report.count("Signal invalide ·"), 1);
        QVERIFY(report.contains("Crête indisponible"));
        QVERIFY(report.contains("Comparaison indisponible"));
        const auto late = ProbeLog::summarize(path, 0.31, -1);
        QVERIFY(late.contains("Chaîne modifiée"));
        QVERIFY(!late.contains("Amont à"));
        QVERIFY(ProbeLog::summarize(path, 0, 0.1).contains("Aucune alerte observée"));
    }
    void changedWidth()
    {
        QTemporaryDir tmp;
        ProbeLog log;
        const auto path = tmp.filePath("width.jsonl");
        const QVariantMap before{{"measuredWidth", 2}, {"order", 0}, {"io", "Entrées 9–10"}};
        QVariantMap after = before;
        after["order"] = 1;
        QVERIFY(log.start(QUrl::fromLocalFile(path), 0, {{"mix@entry", before}, {"mix@fx", after}}, {}));
        log.receive("laneSpectrum", {{"point", "mix@fx"}, {"peakDb", -2}});
        log.receive("laneSpectrum",
                    {{"point", "mix@entry"}, {"peakDb", -3}, {"channelRmsDb", QJsonArray{-4, -6, -8, -9}}});
        log.receive("laneSpectrum", {{"point", "mix@fx"}, {"peakDb", 0}});
        log.finish("stop");
        const auto report = ProbeLog::summarize(path, 0, -1);
        QVERIFY2(report.contains("2 canaux attendus, 4 reçus"), qPrintable(report));
        QVERIFY(report.contains("Entrées 9–10"));
        QVERIFY(!report.contains("Amont à"));
    }
    void timed()
    {
        QTemporaryDir tmp;
        ProbeLog log;
        QVERIFY(log.start(QUrl::fromLocalFile(tmp.filePath("one.jsonl")), 1, {{"a", "a"}}, {}));
        QTRY_VERIFY(!log.active());
    }
};
QTEST_GUILESS_MAIN(TestProbeLog)
#include "tst_probelog.moc"
