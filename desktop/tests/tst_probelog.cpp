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
