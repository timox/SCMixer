#pragma once

#include <QHash>
#include <QJSValue>
#include <QJsonObject>
#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVariant>

#include <functional>

#include "ApiRoutes.h"
#include "EventChannel.h"
#include "HttpTransport.h"

// Client de l'API du moteur (seul point d'entrée de l'interface). Exposé à QML sous le nom `Api`.
//
// - `connected` indique que le premier état de /api/ws est reçu. À chaque (re)connexion, l’état et le catalogue
//   des paramètres sont relus (GET /api/state, GET /api/parameters). Sans connexion, nouvel essai toutes
//   les 2 s.
// - `put` regroupe les requêtes par chemin : une seule en vol, la plus récente remplace celle en attente.
// - Aucune donnée n'est conservée ici : réponses et événements sont transmis tels quels (noms de champs du
//   contrat), StateStore les applique.
class ApiClient : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool connected READ isConnected NOTIFY connectedChanged)
    Q_PROPERTY(QUrl baseUrl READ baseUrl CONSTANT)

public:
    static constexpr int ReconnectMs = 2000;

    ApiClient(const QUrl &baseUrl, HttpTransport *transport, EventChannel *channel, QObject *parent = nullptr);

    struct Result {
        QVariant body;
        QString code;
        QString message;
    };
    enum class Format { Json, Text };
    using Callback = std::function<void(const Result &)>;
    void request(const ApiRoutes::Operation &route, QObject *owner, Callback callback, const QVariantMap &body = {}, Format format = Format::Json);

    void command(const ApiRoutes::Operation &route, QObject *owner, QJSValue done, const QVariantMap &fields = {});

    bool isConnected() const { return m_connected; }
    QUrl baseUrl() const { return m_base; }

    // Ouvre le canal d'événements (la reconnexion est ensuite automatique).
    Q_INVOKABLE void start();

    Q_INVOKABLE void get(const QString &path);
    Q_INVOKABLE void getLatest(const QString &path);
    Q_INVOKABLE QString newInsertId() const;
    Q_INVOKABLE QString localPath(const QUrl &file) const { return file.toLocalFile(); }
    Q_INVOKABLE void put(const QString &path, const QVariantMap &body);
    // Édition partielle d’un étage : conserve la dernière valeur de chaque champ en attente.
    Q_INVOKABLE void patchStage(const QString &path, const QVariantMap &changes);
    void patchStage(const ApiRoutes::Operation &route, const QVariantMap &changes, QObject *owner, Callback callback);
    Q_INVOKABLE void post(const QString &path, const QVariantMap &body = {});
    Q_INVOKABLE void patch(const QString &path, const QVariantMap &body);
    Q_INVOKABLE void del(const QString &path);

    // Requête vers une autre API en lecture seule (TimoxVasio) : même transport, réponse par `externalReceived`.
    Q_INVOKABLE void getExternal(const QUrl &url);

signals:
    void connectedChanged();
    // Compatibilité pendant la migration des vues vers request().
    void responseReceived(const QString &method, const QString &path, const QVariant &body);
    void requestFailed(const QString &method, const QString &path, const QString &code, const QString &message);
    void eventReceived(const QString &type, const QJsonObject &data);
    void externalReceived(const QUrl &url, const QVariant &body, const QString &error);

private:
    struct Pending {
        QString method;
        QString path;
        Callback callback;
        Format format = Format::Json;
    };
    void send(const QString &method, const QString &path, const QVariantMap *body, Callback callback = {}, Format format = Format::Json);
    void finish(const Pending &request, const HttpReply &reply);
    void setConnected(bool value);

    QUrl m_base;
    HttpTransport *m_transport;
    EventChannel *m_channel;
    bool m_connected = false;
    bool m_started = false;
    bool m_channelOpen = false;
    quint64 m_nextRequestId = 0;
    QHash<quint64, Pending> m_requests;
    QTimer m_reconnect;
    struct StageBatch {
        QVariantMap fields;
        QList<Callback> listeners;
        bool legacy = false;
    };
    void queueStage(const QString &path, const QVariantMap &changes, Callback listener);
    void sendStage(const QString &path, StageBatch batch);
    quint64 m_connectionEpoch = 0;
    QHash<QString, StageBatch> m_stageChanges;
    QHash<QString, bool> m_putInFlight;
    QHash<QString, QVariantMap> m_putPending;
};
