#include "ProbeLog.h"
#include <QtTest>
class TestProbeLog : public QObject
{
    Q_OBJECT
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
