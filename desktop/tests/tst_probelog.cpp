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
