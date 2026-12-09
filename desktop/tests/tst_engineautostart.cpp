#include <QtTest>

#include "EngineAutoStart.h"

class TestEngineAutoStart : public QObject
{
    Q_OBJECT

private slots:
    void startsOnceWhenStopped()
    {
        int requests = 0;
        EngineAutoStart autoStart([&](auto done) {
            ++requests;
            done(QString());
        });
        autoStart.observe(QString());
        QCOMPARE(requests, 0);
        autoStart.observe(QStringLiteral("stopped"));
        autoStart.observe(QStringLiteral("stopped"));
        autoStart.observe(QStringLiteral("running"));
        autoStart.observe(QStringLiteral("stopped"));
        QCOMPARE(requests, 1);
    }

    void leavesRunningTransitionalOrFailedEngines_data()
    {
        QTest::addColumn<QString>("status");
        for (const char *status : {"running", "starting", "waitingTimox", "restoring", "stopping", "failed"})
            QTest::newRow(status) << QString::fromLatin1(status);
    }
    void leavesRunningTransitionalOrFailedEngines()
    {
        QFETCH(QString, status);
        int requests = 0;
        EngineAutoStart autoStart([&](auto) { ++requests; });
        autoStart.observe(status);
        autoStart.observe(QStringLiteral("stopped"));
        QCOMPARE(requests, 0);
        QVERIFY(autoStart.decided());
    }

    void reportsFailure()
    {
        EngineAutoStart autoStart([](auto done) { done(QStringLiteral("TimoxVasio n'est pas prêt")); });
        QSignalSpy spy(&autoStart, &EngineAutoStart::failed);
        autoStart.observe(QStringLiteral("stopped"));
        QCOMPARE(spy.count(), 1);
        QCOMPARE(spy.first().first().toString(), QStringLiteral("TimoxVasio n'est pas prêt"));
    }
};

QTEST_GUILESS_MAIN(TestEngineAutoStart)
#include "tst_engineautostart.moc"
