#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QtTest>

#include "TimoxVasioClient.h"

namespace {
QJsonObject fixture()
{
    QFile file(QStringLiteral(DESKTOP_FIXTURES "/timoxvasio-state.json"));
    if (!file.open(QIODevice::ReadOnly))
        qFatal("fixture absente : timoxvasio-state.json");
    return QJsonDocument::fromJson(file.readAll()).object();
}

class FakeTransport : public HttpTransport
{
public:
    QList<QUrl> urls;
    HttpReply next;
    void send(const QString &, const QUrl &url, const QByteArray &, Callback done) override
    {
        urls.append(url);
        done(next);
    }
};

QStringList endpoints(const QVariantList &list, const char *key)
{
    QStringList out;
    for (const QVariant &v : list.first().toMap().value(QLatin1String(key)).toList())
        out << v.toMap().value(QStringLiteral("endpointId")).toString();
    return out;
}
} // namespace

class TestTimoxVasio : public QObject
{
    Q_OBJECT
private slots:
    void keepsOnlyScsynthRoutes()
    {
        TimoxVasioClient client(nullptr);
        client.applyState(fixture());
        QCOMPARE(client.error(), QString());
        const QVariantList inputs = client.inputs();
        QCOMPARE(inputs.size(), 3);
        QCOMPARE(inputs[0].toMap().value("channel").toInt(), 1);
        QCOMPARE(endpoints(inputs, "sources"), QStringList{"virtual:TimoxVasio:8001@22:output:1"});
        QCOMPARE(inputs[2].toMap().value("sources").toList().first().toMap().value("gainDb").toDouble(), -6.0);

        const QVariantList outputs = client.outputs();
        QCOMPARE(outputs.size(), TimoxVasioClient::OutputChannels);
        QCOMPARE(endpoints(outputs, "destinations"),
                 QStringList({"physical:{C0E4A803-D72F-4B6E-89B1-903E90F1F71B}:output:1",
                              "physical:{C0E4A803-D72F-4B6E-89B1-903E90F1F71B}:output:5"}));
        QVERIFY(outputs[2].toMap().value("destinations").toList().first().toMap().value("mute").toBool());
        QVERIFY(outputs[3].toMap().value("destinations").toList().isEmpty());
    }

    void configuredRoutesRemainVisibleBeforeEngineStart()
    {
        TimoxVasioClient client(nullptr);
        QJsonObject state = fixture();
        QJsonObject engine = state.value(QStringLiteral("engine")).toObject();
        engine.insert(QStringLiteral("state"), QStringLiteral("stopped"));
        state.insert(QStringLiteral("engine"), engine);
        client.applyState(state);
        QVERIFY(client.error().isEmpty());
        QCOMPARE(client.inputs().size(), 3);
        QCOMPARE(client.outputs().size(), TimoxVasioClient::OutputChannels);
    }

    void storedIdentityMatchesLiveRouteButNotAnEarlierProcess()
    {
        TimoxVasioClient client(nullptr);
        QJsonObject state = fixture();
        QJsonObject active = state.value("configuredRoutes").toArray().first().toObject();
        active.insert("sourceEndpointId", "virtual:TimoxVasio:8001:output:1");
        active.insert("destinationEndpointId", "virtual:TimoxVasio:7003:input:1");
        state.insert("routes", QJsonArray{active});
        auto configured = state.value("configuredRoutes").toArray();
        QJsonObject stale = active;
        stale.insert("destinationEndpointId", "virtual:TimoxVasio:7003@old:input:9");
        configured.append(stale);
        state.insert("configuredRoutes", configured);
        client.applyState(state);
        QCOMPARE(client.inputs().size(), 3);
        QVERIFY(client.inputs().first().toMap().value("sources").toList().first().toMap().value("active").toBool());
        state.insert("virtualDrivers", QJsonArray{});
        client.applyState(state);
        QVERIFY(client.inputs().isEmpty());
        QVERIFY(endpoints(client.outputs(), "destinations").isEmpty());
    }

    void refreshUsesTheScmixerProcessId()
    {
        FakeTransport transport;
        TimoxVasioClient client(&transport);
        transport.next = HttpReply{200, QJsonDocument(fixture()).toJson(), QString()};
        client.refresh(QStringLiteral("http://127.0.0.1:52525"), 9999);
        QVERIFY(client.inputs().isEmpty());
        client.refresh(QStringLiteral("http://127.0.0.1:52525"), 7003);
        QCOMPARE(client.inputs().size(), 3);
        auto old = fixture();
        old.insert("apiVersion", "1.1");
        client.applyState(old);
        QVERIFY(client.error().contains(QStringLiteral("1.1")));
    }

    // V7 : l'onglet Routage lit le routage par le moteur (GET /api/routing), pas dans TimoxVasio.
    void refreshFromEngineReadsTheEngineRouting()
    {
        FakeTransport transport;
        TimoxVasioClient client(&transport);
        const QJsonObject body{{"processId", 7003}, {"state", fixture()}};
        transport.next = HttpReply{200, QJsonDocument(body).toJson(), QString()};
        client.refreshFromEngine(QUrl(QStringLiteral("http://127.0.0.1:8080")));
        QCOMPARE(transport.urls.last().toString(), QString("http://127.0.0.1:8080/api/routing"));
        QCOMPARE(client.inputs().size(), 3);
        QCOMPARE(client.error(), QString());

        const QJsonObject refused{
            {"error", QJsonObject{{"code", "ENGINE_NOT_READY"}, {"message", "TimoxVasio injoignable"}}}};
        transport.next = HttpReply{503, QJsonDocument(refused).toJson(), QString()};
        client.refreshFromEngine(QUrl(QStringLiteral("http://127.0.0.1:8080")));
        QCOMPARE(client.error(), QString("TimoxVasio injoignable"));
        QVERIFY(client.inputs().isEmpty());
    }

    void unreachableSetsError()
    {
        FakeTransport transport;
        TimoxVasioClient client(&transport);
        transport.next.networkError = QStringLiteral("Connection refused");
        client.refresh(QStringLiteral("http://127.0.0.1:52525"));
        QCOMPARE(transport.urls.first().toString(), QString("http://127.0.0.1:52525/api/v1/state"));
        QVERIFY(client.error().contains(QStringLiteral("Connection refused")));
        QVERIFY(client.inputs().isEmpty());

        transport.next = HttpReply{200, QJsonDocument(fixture()).toJson(), QString()};
        client.refresh(QStringLiteral("http://127.0.0.1:52525"));
        QCOMPARE(client.error(), QString());
        QCOMPARE(client.inputs().size(), 3);

        transport.next = HttpReply{200, QByteArrayLiteral("{\"apiVersion\":\"9.0\"}"), QString()};
        client.refresh(QStringLiteral("http://127.0.0.1:52525"));
        QVERIFY(client.error().contains(QStringLiteral("9.0")));
    }
};

QTEST_GUILESS_MAIN(TestTimoxVasio)
#include "tst_timoxvasio.moc"
