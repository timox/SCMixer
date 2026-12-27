#pragma once

#include <QHash>
#include <QJSValue>
#include <QJsonObject>
#include <QObject>
#include <QUrl>
#include <QUuid>
#include <QVariant>

#include <functional>

#include "ApiRoutes.h"
#include "EventChannel.h"
#include "HttpTransport.h"

// Client de l'API du moteur (seul point d'entrée de l'interface). Exposé à QML sous le nom `Api`.
//
// - `connected` indique que le premier état de /api/ws est reçu. À la connexion, GET /api/parameters charge
//   le catalogue initial ; parametersChanged publie ensuite ses changements effectifs.
//   Un échec est terminal ; une nouvelle ouverture exige une demande explicite.
// - Aucune donnée n'est conservée ici : réponses et événements sont transmis tels quels (noms de champs du
//   contrat), StateStore les applique.
class ApiClient : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool connected READ isConnected NOTIFY connectedChanged)
    Q_PROPERTY(bool connecting READ isConnecting NOTIFY connectionStatusChanged)
    Q_PROPERTY(QString connectionError READ connectionError NOTIFY connectionStatusChanged)
    Q_PROPERTY(QUrl baseUrl READ baseUrl CONSTANT)

public:
    ApiClient(const QUrl &baseUrl, HttpTransport *transport, EventChannel *channel, QObject *parent = nullptr);

    struct Result
    {
        QVariant body;
        QString code;
        QString message;
    };
    enum class Format { Json, Text };
    using Callback = std::function<void(const Result &)>;
    void request(const ApiRoutes::Operation &route, QObject *owner, Callback callback, const QVariantMap &body = {},
                 Format format = Format::Json);

    void command(const ApiRoutes::Operation &route, QObject *owner, QJSValue done, const QVariantMap &fields = {});

    bool isConnected() const { return m_connected; }
    bool isConnecting() const { return m_started && !m_connected && m_connectionError.isEmpty(); }
    QString connectionError() const { return m_connectionError; }
    QUrl baseUrl() const { return m_base; }
    // Identity of this client for the engine: subscriptions it holds (tempo detail) are released with its socket.
    QString clientId() const { return m_clientId; }
    // Last state event of a kind sent only on change (laneBeat): a view created later starts from it.
    Q_INVOKABLE QVariantMap retained(const QString &type) const { return m_retained.value(type).toVariantMap(); }

    // Ouvre le canal d’événements à la demande ; aucune nouvelle tentative automatique.
    Q_INVOKABLE void start();

    Q_INVOKABLE QString newInsertId() const;
    Q_INVOKABLE QString localPath(const QUrl &file) const { return file.toLocalFile(); }
    void patchStage(const ApiRoutes::Operation &route, const QVariantMap &changes, QObject *owner, Callback callback);
    // Requête vers une autre API en lecture seule (TimoxVasio) : même transport, réponse par `externalReceived`.
    Q_INVOKABLE void getExternal(const QUrl &url);

signals:
    void connectedChanged();
    void connectionStatusChanged();
    void parametersReceived(const QJsonObject &catalog);
    void eventReceived(const QString &type, const QJsonObject &data);
    void externalReceived(const QUrl &url, const QVariant &body, const QString &error);

private:
    struct Pending
    {
        Callback callback;
        Format format = Format::Json;
    };
    void send(const QString &method, const QString &path, const QVariantMap *body, Callback callback,
              Format format = Format::Json);
    void finish(const Pending &request, const HttpReply &reply);
    void readParameters();
    quint64 m_parameterRead = 0;
    void setConnected(bool value);
    void connectionLost(const QString &message);

    QUrl m_base;
    QString m_clientId = QUuid::createUuid().toString(QUuid::WithoutBraces);
    QHash<QString, QJsonObject> m_retained;
    HttpTransport *m_transport;
    EventChannel *m_channel;
    bool m_connected = false;
    bool m_started = false;
    bool m_channelOpen = false;
    quint64 m_nextRequestId = 0;
    QHash<quint64, Pending> m_requests;
    QString m_connectionError;
    struct StageBatch
    {
        QVariantMap fields;
        QList<Callback> listeners;
    };
    void queueStage(const QString &path, const QVariantMap &changes, Callback listener);
    void sendStage(const QString &path, StageBatch batch);
    quint64 m_connectionEpoch = 0;
    QHash<QString, StageBatch> m_stageChanges;
};
