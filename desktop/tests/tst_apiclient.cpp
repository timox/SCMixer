#include <QHostAddress>
#include <QJsonDocument>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTcpSocket>
#include <QUuid>
#include <QtTest>

#include "ApiClient.h"
#include "StateStore.h"
#include "ProcessingResources.h"

#include "FakeApiTransport.h"

class TestApiClient : public QObject
{
    Q_OBJECT

private slots:
    void scopedStageWritesCoalesceByFieldAndReportOnlyToTheirOwners()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        const auto route = ApiRoutes::patchSourcesByIdProcessingByStage("src-1", "eq");
        QList<QString> replies;
        auto receive = [&](const ApiClient::Result &result) {
            replies.append(result.code);
        };
        api.patchStage(route, {{"low", 1}}, this, receive);
        api.patchStage(route, {{"mid", 2}}, this, receive);
        {
            QObject transient;
            api.patchStage(route, {{"mid", 3}}, &transient, receive);
        }
        api.patchStage(route, {{"high", 4}}, this, receive);
        QCOMPARE(transport.requests.size(), 1);
        transport.reply(0, 400, R"({"error":{"code":"INVALID"}})");
        QCOMPARE(replies, QStringList{"INVALID"});
        QCOMPARE(transport.requests.size(), 2);
        const QJsonObject expected{{"mid", 3}, {"high", 4}};
        QCOMPARE(QJsonDocument::fromJson(transport.requests[1].body).object(), expected);
        transport.reply(1, 200, "{}");
        QCOMPARE(replies.size(), 3);
        api.patchStage(route, {{"low", 5}}, this, receive);
        api.patchStage(route, {{"mid", 6}}, this, receive);
        emit channel.disconnected();
        QCOMPARE(replies.count("CONNECTION_LOST"), 2);
        transport.reply(2, 200, "{}");
        QCOMPARE(transport.requests.size(), 3);
    }

    void scopedRequestsReplyOnlyToTheirOwner()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1:3100"), &transport, &channel);
        QList<QString> replies;
        const auto route = ApiRoutes::getBenchesEq();
        api.request(route, this, [&](const auto &r) { replies.append(r.body.toMap().value("key").toString()); });
        api.request(route, this, [&](const auto &r) { replies.append(r.code); });
        transport.reply(1, 409, R"({"error":{"code":"BUSY"}})");
        transport.reply(0, 200, R"({"key":"first"})");
        QCOMPARE(replies, QStringList({"BUSY", "first"}));

        {
            QObject transient;
            api.request(ApiRoutes::getSourcesById("a/b %"), &transient, [&](const auto &) { QFAIL("Vue détruite"); });
        }
        QCOMPARE(transport.requests.last().url.toEncoded(),
                 QByteArray("http://127.0.0.1:3100/api/sources/a%2Fb%20%25"));
        transport.reply(2, 200, "{}");
        api.request(route, this, [&](const auto &r) { replies.append(r.code); });
        emit channel.disconnected();
        QCOMPARE(replies.last(), QString("CONNECTION_LOST"));
        transport.reply(3, 200, "{}");
        QCOMPARE(replies.size(), 3);
    }

    void typedRepliesPreserveErrorsAndPayloads()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1:3100"), &transport, &channel);
        ApiClient::Result last;
        auto receive = [&last](const auto &result) {
            last = result;
        };
        api.request(ApiRoutes::patchOutputsByOutputByStage("master", "compressor"), this, receive,
                    {{"model", "FaustRMS"}});
        transport.reply(0, 409, R"({"error":{"code":"MODEL_UNAVAILABLE","message":"Modèle indisponible."}})");
        QCOMPARE(last.code, "MODEL_UNAVAILABLE");
        QCOMPARE(last.message, "Modèle indisponible.");
        api.request(ApiRoutes::deleteSourcesById("src-1"), this, receive);
        transport.reply(1, 204, "");
        QVERIFY(last.code.isEmpty());
        api.request(ApiRoutes::getPresets(), this, receive);
        transport.reply(2, 200, R"([{"id":"preset-1"}])");
        QCOMPARE(last.body.toList().size(), 1);
        api.request(ApiRoutes::getState(), this, receive);
        transport.requests.last().done(HttpReply{});
        QCOMPARE(last.code, "NETWORK");
    }

    void catalogEventSupersedesInitialReadWithoutNewRequest()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        StateStore store;
        store.attach(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{"engine":{"status":"starting"}}})");
        QCOMPARE(store.engine().value("status"), "starting");
        emit channel.textReceived(R"({"type":"engineStateChanged","data":{}})");
        QCOMPARE(transport.requests.size(), 1);
        emit channel.textReceived(R"({"type":"parametersChanged","data":{"revision":2}})");
        QCOMPARE(transport.requests.size(), 1);
        transport.reply(0, 200, R"({"revision":1})");
        QCOMPARE(store.parameters().value("revision").toInt(), 2);
    }

    void reconnectsOnlyOnExplicitRequest()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1:3100"), &transport, &channel);
        QSignalSpy changed(&api, &ApiClient::connectedChanged);
        api.start();
        QCOMPARE(channel.opened.size(), 1);
        // The socket carries the client identity: the engine releases its subscriptions when it closes.
        QCOMPARE(channel.opened[0].toString(), QString("ws://127.0.0.1:3100/api/ws?client=") + api.clientId());
        QVERIFY(!QUuid::fromString(api.clientId()).isNull());
        QVERIFY(!api.isConnected());
        QVERIFY(api.isConnecting());

        emit channel.connected();
        QVERIFY(!api.isConnected());
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QVERIFY(api.isConnected());
        QCOMPARE(transport.requests.size(), 1);
        QCOMPARE(transport.requests[0].url.path(), QString("/api/parameters"));
        // The tempo state, sent only on change, is kept for views created later on this connection.
        emit channel.textReceived(R"({"type":"laneBeat","data":{"mode":"metronome","bpm":96}})");
        QCOMPARE(api.retained("laneBeat").value("bpm").toInt(), 96);

        emit channel.disconnected();
        QVERIFY(!api.isConnected());
        QVERIFY(api.retained("laneBeat").isEmpty());
        QCOMPARE(changed.size(), 2);
        QVERIFY(!api.isConnecting());
        QVERIFY(!api.connectionError().isEmpty());
        QTest::qWait(2100); // Longer than the former retry interval: no opening without a new request.
        QCOMPARE(channel.opened.size(), 1);
        api.start();
        QCOMPARE(channel.opened.size(), 2);
        QVERIFY(api.isConnecting());
        QVERIFY(api.connectionError().isEmpty());
        emit channel.connected();
        QCOMPARE(transport.requests.size(), 2);
        QCOMPARE(transport.requests[1].url.path(), QString("/api/parameters"));
    }

    void failedOpeningReportsCauseWithoutConnecting()
    {
        // A real HTTP rejection of the WebSocket handshake, before the state stream exists.
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        connect(&server, &QTcpServer::newConnection, this, [&] {
            auto *peer = server.nextPendingConnection();
            peer->write("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            peer->disconnectFromHost();
        });
        FakeTransport transport;
        WebSocketChannel channel;
        ApiClient api(QUrl(QStringLiteral("http://127.0.0.1:%1").arg(server.serverPort())), &transport, &channel);
        QSignalSpy failure(&channel, &EventChannel::failed);
        api.start();
        QTRY_COMPARE(failure.size(), 1);
        QCOMPARE(api.connectionError(), failure.first().first().toString());
        QVERIFY(!api.connectionError().isEmpty());
        QVERIFY(!api.isConnected());
        QVERIFY(!api.isConnecting());
        QVERIFY(transport.requests.isEmpty());
    }

    void retainedTempoEndsWithTheEngine()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1:3100"), &transport, &channel);
        api.start();
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        emit channel.textReceived(R"({"type":"laneBeat","data":{"mode":"metronome","bpm":96}})");
        QCOMPARE(api.retained("laneBeat").value("bpm").toInt(), 96);
        // Engine stopped while the socket stays open: its clock no longer exists.
        emit channel.textReceived(R"({"type":"engineStateChanged","data":{"status":"stopped"}})");
        QVERIFY(api.retained("laneBeat").isEmpty());
    }

    void orderedSnapshotAndReconnectDiscardStaleReplies()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1:3100"), &transport, &channel);
        StateStore store;
        ProcessingTarget master(&api, "master", false, this);
        store.attach(&api);
        api.start();
        emit channel.connected(); // GET catalogue (0) ; état par WebSocket
        master.setFirstChannel(3);
        QCOMPARE(transport.requests.size(), 1);
        emit channel.textReceived(R"({"type":"stateChanged","data":{"outputs":{"master":{"mix":{"volume":1}}}}})");
        emit channel.textReceived(R"({"type":"stateChanged","data":{"outputs":{"master":{"mix":{"volume":0.2}}}}})");
        auto volume = [&store]() {
            return store.master().value("mix").toMap().value("volume").toDouble();
        };
        QCOMPARE(volume(), 0.2);
        transport.reply(0, 200, R"({"catalogue":true})");
        QVERIFY(store.parameters().value("catalogue").toBool());

        master.setField("mix", "volume", 0.4);
        transport.reply(1, 200, R"({"mix":{"volume":0.4}})");
        QCOMPARE(volume(), 0.2); // confirmation HTTP antérieure au dernier événement
        master.setField("mix", "volume", 0.3);
        master.setField("mix", "volume", 0.1);
        master.setFirstChannel(3);
        master.setFirstChannel(5);
        QCOMPARE(transport.requests.size(), 4);
        emit channel.disconnected();
        api.start();
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{"outputs":{"master":{"mix":{"volume":0.9}}}}})");
        master.setField("mix", "volume", 0.7);
        master.setField("mix", "volume", 0.6);
        QCOMPARE(transport.requests.size(), 6);
        transport.reply(2, 200, R"({"mix":{"volume":0.3}})");
        transport.reply(3, 200, R"({"firstChannel":3})");
        QCOMPARE(volume(), 0.9);
        QCOMPARE(transport.requests.size(), 6);
        QVERIFY(!store.outputChannels().contains("master"));
        transport.reply(5, 200, R"({"mix":{"volume":0.7}})");
        QCOMPARE(transport.requests.size(), 7);
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().value("volume").toDouble(), 0.6);
    }

    void eventsAreDecoded()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1:3100"), &transport, &channel);
        QSignalSpy events(&api, &ApiClient::eventReceived);
        emit channel.textReceived(R"({"type":"sourceMeter","data":{"sourceId":"src-2","peakDb":-6,"rmsDb":-12}})");
        emit channel.textReceived("pas du JSON");
        QCOMPARE(events.size(), 1);
        QCOMPARE(events[0][0].toString(), QString("sourceMeter"));
        QCOMPARE(events[0][1].toJsonObject().value("peakDb").toDouble(), -6.0);
    }
};

QTEST_GUILESS_MAIN(TestApiClient)
#include "tst_apiclient.moc"
