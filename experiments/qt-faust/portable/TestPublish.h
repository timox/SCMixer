#pragma once
#include "Timox.h"
#include <QWebSocketServer>
#include <QTcpServer>
#include <QTcpSocket>
#include <QEventLoop>

// Local, ephemeral listeners. Never publish synthetic ports to a real engine.
inline bool testPublish(Timox &t, QJsonArray inputs, QJsonArray outputs)
{
    QWebSocketServer ws("Test", QWebSocketServer::NonSecureMode);
    ws.setSupportedSubprotocols({"vasio.api.v1"});
    QTcpServer http;
    if (!ws.listen(QHostAddress::LocalHost, 0) || !http.listen(QHostAddress::LocalHost, 0))
        return false;
    t.wsUrl.setPort(ws.serverPort());
    t.stateUrl.setPort(http.serverPort());
    QEventLoop loop;
    int posts = 0, reads = 0;
    bool explicitRead = false;
    QJsonObject report;
    QObject::connect(&ws, &QWebSocketServer::newConnection, &loop, [&] {
        auto peer = ws.nextPendingConnection();
        peer->setParent(&ws);
        QObject::connect(peer, &QWebSocket::textMessageReceived, &loop, [&, peer](const QString &text) {
            ++posts;
            auto msg = QJsonDocument::fromJson(text.toUtf8()).object();
            if (peer->subprotocol() == "vasio.api.v1" && !msg.contains("id")
                && msg["command"] == "client.routing.publish")
                report = msg["payload"].toObject();
            // An event describes the registry, not an acknowledgement.
            peer->sendTextMessage(QString::fromUtf8(QJsonDocument(QJsonObject{
                {"event", "client.routing.changed"},
                {"payload", QJsonObject{{"clientRoutings", QJsonArray{report}}}}})
                .toJson(QJsonDocument::Compact)));
            QTimer::singleShot(300, &loop, [&] {
                if (posts != 1 || reads != 0 || !t.status->text().contains("état non vérifié")) {
                    loop.quit();
                    return;
                }
                explicitRead = true;
                t.read(true); // The only GET: explicit request.
            });
        });
    });
    QObject::connect(&http, &QTcpServer::newConnection, &loop, [&] {
        auto peer = http.nextPendingConnection();
        QObject::connect(peer, &QTcpSocket::readyRead, &loop, [&, peer] {
            if (!peer->canReadLine())
                return;
            if (!peer->peek(peer->bytesAvailable()).contains("\r\n\r\n"))
                return;
            if (!peer->readAll().startsWith("GET /api/v1/state ") || report.isEmpty()) {
                loop.quit();
                return;
            }
            ++reads;
            QJsonObject client{
                {"pid", t.pid}, {"processStart", t.start}, {"inputChannels", inputs}, {"outputChannels", outputs}};
            QJsonObject state{
                {"apiVersion", "2.0"},
                {"engine", QJsonObject{{"state", "running"}, {"sampleRate", 48000}, {"bufferFrames", 480}}},
                {"virtualDrivers", QJsonArray{QJsonObject{{"id", "TimoxVasio"}, {"clients", QJsonArray{client}}}}},
                {"clientRoutings", QJsonArray{report}}};
            auto body = QJsonDocument(state).toJson();
            peer->write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "
                        + QByteArray::number(body.size()) + "\r\n\r\n" + body);
            peer->disconnectFromHost();
        });
    });
    QObject::connect(&t.net, &QNetworkAccessManager::finished, &loop, &QEventLoop::quit, Qt::QueuedConnection);
    QTimer::singleShot(5000, &loop, &QEventLoop::quit);
    t.attach();
    loop.exec();
    bool ok = explicitRead && posts == 1 && reads == 1 && !report.contains("manageInputs") && report == t.report()
        && t.status->text().contains("confirmée");
    t.reset();
    return ok;
}
