#pragma once
#include "Audio.h"
#include "Journal.h"
#include "Profile.h"
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkProxy>
#include <QWebSocket>
#include <QWebSocketHandshakeOptions>
#include <QJsonObject>
#include <QLabel>
#include <QTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QCoreApplication>

struct Timox : QObject
{
    Data &data;
    QLabel *status = new QLabel;
    QNetworkAccessManager net;
    QWebSocket socket;
    QTimer change;
    int generation = 0, revision = 0;
    bool active = false, pending = false;
    QString start, description;
    const int pid = int(GetCurrentProcessId());
    const QString clientId = QString("scmixer-dj-%1").arg(pid);

    void show(QString s)
    {
        status->setText(s);
        journal("TimoxVasio · " + s);
    }
    explicit Timox(Data &d)
        : data(d)
    {
        status->setWordWrap(true);
        status->setTextFormat(Qt::PlainText);
        status->hide();
        net.setProxy(QNetworkProxy::NoProxy);
        socket.setProxy(QNetworkProxy::NoProxy);
        change.setSingleShot(true);
        connect(&change, &QTimer::timeout, this, [this] {
            if (active && socket.state() == QAbstractSocket::ConnectedState)
                publish();
        });
        connect(&socket, &QWebSocket::connected, this, [this] {
            if (active)
                publish();
        });
        connect(&socket, &QWebSocket::textMessageReceived, this, [this](const QString &text) {
            if (!active || !pending)
                return;
            const auto msg = QJsonDocument::fromJson(text.toUtf8()).object();
            // The event only carries accepted routes. A refusal also advances
            // the revision, but its reason is only available in GET /state.
            if (msg["event"] == "client.routing.changed")
                read(true);
        });
        connect(&socket, &QWebSocket::disconnected, this, [this] {
            if (active)
                show("Publication déconnectée. Cliquez sur Vérifier TimoxVasio.");
        });
        connect(&socket, &QWebSocket::errorOccurred, this, [this](QAbstractSocket::SocketError) {
            if (active)
                show("WebSocket indisponible · " + socket.errorString());
        });
    }
    void reset()
    {
        active = pending = false;
        ++generation;
        change.stop();
        socket.abort();
        start.clear();
        description.clear();
        status->clear();
        status->hide();
    }
    void edited()
    {
        if (active)
            change.start(300);
    }
    QJsonObject report() const
    {
        QJsonArray sources, outputs, routes;
        for (int i = 0; i < 6; i++) {
            auto &p = data.strip[i].p;
            auto amp = [](float v) {
                return v <= -60 ? 0. : pow(10., v / 20.);
            };
            QJsonArray pair{firstChannel[i], firstChannel[i] + 1};
            if (i < 4) {
                auto id = QString("deck-%1").arg(i + 1);
                sources.append(QJsonObject{{"id", id},
                                           {"name", QString("Platine %1").arg(i + 1)},
                                           {"inputChannels", pair},
                                           {"gain", amp(p[Gain]) * amp(p[Level])},
                                           {"mute", bool(p[Mute].load())}});
                routes.append(QJsonObject{{"sourceId", id}, {"outputId", "master"}, {"gain", 1}});
                routes.append(QJsonObject{{"sourceId", id}, {"outputId", "cue"}, {"gain", double(p[Cue].load())}});
            } else
                outputs.append(QJsonObject{{"id", i == 4 ? "master" : "cue"},
                                           {"name", i == 4 ? "Master" : "Cue"},
                                           {"outputChannels", pair},
                                           {"gain", p[Mute] ? 0. : amp(p[Level])}});
        }
        return {{"clientId", clientId},
                {"processId", pid},
                {"processStart", start},
                {"processName", QFileInfo(QCoreApplication::applicationFilePath()).fileName()},
                {"displayName", "SCMixer DJ · Mixxx"},
                {"revision", revision},
                {"sources", sources},
                {"outputs", outputs},
                {"routes", routes}};
    }
    void publish()
    {
        pending = false;
        ++revision;
        const auto token = ++generation;
        auto bytes = QJsonDocument(QJsonObject{{"command", "client.routing.publish"}, {"payload", report()}})
                         .toJson(QJsonDocument::Compact);
        if (socket.sendTextMessage(QString::fromUtf8(bytes)) <= 0) {
            show("Publication impossible · " + socket.errorString());
            return;
        }
        journal(QString("client.routing.publish · révision %1 · processStart %2").arg(revision).arg(start));
        QTimer::singleShot(400, this, [this, token] {
            if (active && token == generation) {
                pending = true;
                read(true);
            }
        });
    }
    QString inspect(QJsonObject state, bool verify)
    {
        auto engine = state["engine"].toObject();
        auto physical = engine["physicalDriverId"].toString();
        for (auto item : state["physicalDrivers"].toArray()) {
            auto d = item.toObject();
            if (d["id"] == physical)
                physical = d["name"].toString(physical);
        }
        auto number = [](QJsonValue v) {
            return v.isDouble() ? QString::number(v.toDouble()) : QString("—");
        };
        description = QString("%1 · %2 · %3 Hz · tampon %4")
                          .arg(physical.isEmpty() ? "Pilote physique non renseigné" : physical,
                               engine["state"].toString("état inconnu"), number(engine["sampleRate"]),
                               number(engine["bufferFrames"]));
        auto error = engine["lastError"];
        QString detail = error.toString(error.toObject()["message"].toString());
        if (!detail.isEmpty())
            description += " · " + detail;
        if (!active)
            return {};
        QJsonObject client;
        for (auto item : state["virtualDrivers"].toArray()) {
            auto v = item.toObject();
            if (v["id"] != "TimoxVasio")
                continue;
            for (auto entry : v["clients"].toArray())
                if (entry.toObject()["pid"].toInt() == pid)
                    client = entry.toObject();
        }
        if (client.isEmpty())
            return QString("PID %1 absent des clients TimoxVasio.").arg(pid);
        auto stamp = client["processStart"].toString();
        if (stamp.isEmpty() || (!start.isEmpty() && stamp != start))
            return "Instance du client ASIO non confirmée.";
        start = stamp;
        QStringList missing;
        for (int i = 0; i < 6; i++)
            for (int j = 0; j < 2; j++) {
                int ch = firstChannel[i] + j;
                if (!client[i < 4 ? "inputChannels" : "outputChannels"].toArray().contains(ch))
                    missing << (i < 4 ? "In " : "Out ") + QString::number(ch);
            }
        if (!missing.isEmpty())
            return "Canaux fermés · " + missing.join(", ");
        if (!verify)
            return {};
        for (auto item : state["clientRoutingErrors"].toArray()) {
            if (matches({item.toObject()})) {
                pending = false;
                auto failure = item.toObject()["error"].toObject();
                return QString("Publication refusée · %1 · %2")
                    .arg(failure["code"].toString(), failure["message"].toString());
            }
        }
        if (matches(state["clientRoutings"].toArray()))
            return {};
        return QString("Révision %1 absente de clientRoutings.").arg(revision);
    }
    static QWebSocketHandshakeOptions handshake()
    {
        QWebSocketHandshakeOptions options;
        options.setSubprotocols({"vasio.api.v1"});
        return options;
    }
    bool matches(QJsonArray reports) const
    {
        for (auto item : reports) {
            auto r = item.toObject();
            if (r["clientId"] == clientId && r["processId"].toInt() == pid && r["processStart"] == start
                && r["revision"].toInt() == revision)
                return true;
        }
        return false;
    }
    void read(bool verify = false)
    {
        status->show();
        int token = ++generation;
        QNetworkRequest req(QUrl("http://127.0.0.1:52525/api/v1/state"));
        req.setTransferTimeout(4000);
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
        auto reply = net.get(req);
        if (!verify)
            show("Lecture de l’état TimoxVasio…");
        connect(reply, &QNetworkReply::finished, this, [this, reply, token, verify] {
            reply->deleteLater();
            if (token != generation)
                return;
            if (reply->error() != QNetworkReply::NoError) {
                show("GET /api/v1/state · 127.0.0.1:52525 · " + reply->errorString());
                return;
            }
            auto obj = QJsonDocument::fromJson(reply->readAll()).object();
            if (obj["apiVersion"] != "2.0" || !obj["engine"].isObject()) {
                show("État TimoxVasio invalide · API 2.0 attendue.");
                return;
            }
            auto error = inspect(obj, verify);
            if (!error.isEmpty()) {
                show(description + " · " + error + " Vérifiez TimoxVasio puis réessayez.");
                return;
            }
            if (!active) {
                show(description);
                return;
            }
            if (verify) {
                pending = false;
                show(description
                     + QString(" · SCMixer DJ · PID %1 · 8 entrées et 4 sorties ouvertes · publication %2 confirmée")
                           .arg(pid)
                           .arg(revision));
                return;
            }
            show(description + " · Publication du routage…");
            if (socket.state() == QAbstractSocket::ConnectedState)
                publish();
            else if (socket.state() == QAbstractSocket::UnconnectedState)
                socket.open(QUrl("ws://127.0.0.1:52525/api/v1/ws?events=client.routing.changed"), handshake());
        });
    }
};
