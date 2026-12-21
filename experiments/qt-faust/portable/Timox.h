#pragma once
#include "Audio.h"
#include "Journal.h"
#include "Routing.h"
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
    const Routing &routing;
    QLabel *status = new QLabel;
    QNetworkAccessManager net;
    QUrl wsUrl{"ws://127.0.0.1:52525/api/v1/ws?events=client.routing.changed"};
    QUrl stateUrl{"http://127.0.0.1:52525/api/v1/state"};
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
    Timox(Data &d, const Routing &r)
        : data(d)
        , routing(r)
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
            const int first = routing.channel(i);
            if (!first)
                continue;
            QJsonArray pair{first, first + 1};
            if (i < 4) {
                auto id = QString("deck-%1").arg(i + 1);
                sources.append(QJsonObject{{"id", id},
                                           {"name", QString("Platine %1").arg(i + 1)},
                                           {"inputChannels", pair},
                                           {"gain", amp(p[Gain]) * amp(p[Level])},
                                           {"mute", bool(p[Mute].load())}});
                if (routing.first[4])
                    routes.append(QJsonObject{{"sourceId", id}, {"outputId", "master"}, {"gain", 1}});
                if (routing.first[5])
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
    void attach()
    {
        ++generation;
        status->show();
        FILETIME created{}, exited{}, kernel{}, user{};
        if (!GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user)) {
            show(QString("client.routing.publish impossible · GetProcessTimes %1").arg(GetLastError()));
            return;
        }
        start = QString::number((quint64(created.dwHighDateTime) << 32) | created.dwLowDateTime);
        active = true;
        show("Connexion WebSocket /api/v1/ws · vasio.api.v1…");
        socket.open(wsUrl, handshake());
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
        journal("WS envoyé · " + QString::fromUtf8(bytes));
        QTimer::singleShot(100, this, [this, token] {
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
                if (!routing.channel(i))
                    continue;
                int ch = routing.channel(i) + j;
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
        // Same contract as TimoxVasioClient: check bus IDs and ordered channels,
        // independently of the order of the rows in the snapshot.
        const auto expected = report();
        for (auto item : state["clientRoutings"].toArray()) {
            auto row = item.toObject();
            if (!matches({row}))
                continue;
            auto mapped = [&](QString section, QString key) {
                auto wanted = expected[section].toArray(), actual = row[section].toArray();
                if (wanted.size() != actual.size())
                    return false;
                for (auto entry : wanted) {
                    bool found = false;
                    auto port = entry.toObject();
                    for (auto candidate : actual) {
                        auto peer = candidate.toObject();
                        if (peer["id"] == port["id"] && peer[key] == port[key])
                            found = true;
                    }
                    if (!found)
                        return false;
                }
                return true;
            };
            if (!mapped("sources", "inputChannels") || !mapped("outputs", "outputChannels"))
                return "Affectations ASIO différentes de la publication.";
            return {};
        }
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
        QNetworkRequest req(stateUrl);
        req.setTransferTimeout(4000);
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
        journal(QString("GET %1 · %2")
                    .arg(req.url().toString(),
                         verify ? QString("vérification révision %1").arg(revision) : QString("état du pilote")));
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
            journal(QString("GET /api/v1/state · HTTP %1")
                        .arg(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()));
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
                     + QString(" · SCMixer DJ · PID %1 · %4 entrées et %3 sorties ouvertes · publication %2 confirmée")
                           .arg(pid)
                           .arg(revision)
                           .arg(routing.count())
                           .arg(routing.count(true)));
                return;
            }
        });
    }
};
