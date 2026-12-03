#include "Benches.h"
#include "Presets.h"
#include "FakeApiTransport.h"
#include <QFile>
#include <QJsonDocument>
#include <QtTest>

class TestResources : public QObject {
    Q_OBJECT
private slots:
    void presetsIgnoreStaleListsAndReportFailedSaves()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        QSignalSpy saved(&presets, &Presets::saved);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        const int oldRead = transport.requests.size() - 1;
        const auto ticket = presets.save("Soirée");
        QCOMPARE(transport.requests.last().method, QString("POST"));
        transport.reply(oldRead + 1, 201, R"({"id":"p1"})");
        QCOMPARE(saved.size(), 1);
        QCOMPARE(saved.first().first().toULongLong(), ticket);
        transport.reply(oldRead + 2, 200, R"([{"id":"p1"}])");
        transport.reply(oldRead, 200, "[]");
        QCOMPARE(presets.list().size(), 1);
        presets.save("Essai");
        transport.reply(oldRead + 3, 409, R"({"error":{"code":"BUSY","message":"Refus"}})");
        QCOMPARE(saved.size(), 1);
        QCOMPARE(presets.error(), QString("Refus"));
        presets.remove("p1");
        QCOMPARE(transport.requests.last().method, QString("DELETE"));
        transport.reply(oldRead + 4, 204, {});
        transport.reply(oldRead + 5, 200, "[]");
        QVERIFY(presets.list().isEmpty());
    }

    void benchUsesConfirmedValuesAndKeepsPendingEdits()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        StateStore store;
        QFile file(QStringLiteral(DESKTOP_FIXTURES "/parameters.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        store.applyParameters(QJsonDocument::fromJson(file.readAll()).object());
        store.applyState({{"engine", QJsonObject{{"status", "running"}}}});
        Benches benches(&api, &store);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QCOMPARE(transport.requests.last().url.path(), QString("/api/benches/eq"));
        transport.reply(transport.requests.size() - 1, 200, R"({"running":false})");
        benches.startEq();
        const auto start = transport.requests.last();
        QCOMPARE(start.method, QString("POST"));
        QCOMPARE(start.url.path(), QString("/api/benches/eq/start"));
        const auto defaults = QJsonDocument::fromJson(start.body).object();
        QCOMPARE(defaults["method"].toString(), QString("threeBand"));
        QCOMPARE(defaults["parameters"].toObject()["low"].toDouble(), 0.5);
        QVERIFY(!benches.eqState().value("running").toBool());
        const QByteArray initial = R"({"running":true,"method":"threeBand","parameters":{"low":0.5,"mid":0.5,"high":0.5}})";
        transport.reply(transport.requests.size() - 1, 200, initial);
        benches.setEq("low", 0.2);
        int current = transport.requests.size() - 1;
        benches.setEq("mid", 0.7);
        benches.setEq("high", 0.8);
        QCOMPARE(transport.requests.size(), current + 1);
        transport.reply(current, 400, R"({"error":{"code":"VALIDATION","message":"Refus"}})");
        QCOMPARE(transport.requests.size(), current + 2);
        const auto params = QJsonDocument::fromJson(transport.requests.last().body).object()["parameters"].toObject();
        QCOMPARE(params["low"].toDouble(), 0.5);
        QCOMPARE(params["mid"].toDouble(), 0.7);
        QCOMPARE(params["high"].toDouble(), 0.8);
        benches.stopEq();
        transport.reply(++current, 200, initial);
        QCOMPARE(transport.requests.last().url.path(), QString("/api/benches/eq/stop"));
        emit channel.disconnected();
        transport.reply(++current, 200, initial);
        QVERIFY(benches.eqState().isEmpty());
    }
};
QTEST_GUILESS_MAIN(TestResources)
#include "tst_resources.moc"
