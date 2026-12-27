#include "ApiClient.h"

#include <QJsonDocument>
#include <QJsonParseError>
#include <QUuid>
#include <QPointer>

#include <utility>

ApiClient::ApiClient(const QUrl &baseUrl, HttpTransport *transport, EventChannel *channel, QObject *parent)
    : QObject(parent)
    , m_base(baseUrl)
    , m_transport(transport)
    , m_channel(channel)
{
    connect(m_channel, &EventChannel::connected, this, [this]() {
        m_channelOpen = true;
        m_connectionError.clear();
        readParameters();
    });
    connect(m_channel, &EventChannel::failed, this, &ApiClient::connectionLost);
    connect(m_channel, &EventChannel::disconnected, this,
            [this]() { connectionLost(tr("Connexion au service interrompue.")); });
    connect(m_channel, &EventChannel::textReceived, this, [this](const QString &text) {
        const QJsonDocument doc = QJsonDocument::fromJson(text.toUtf8());
        const QJsonObject event = doc.object();
        const QString type = event.value(QStringLiteral("type")).toString();
        if (!doc.isObject() || type.isEmpty() || !event.value(QStringLiteral("data")).isObject())
            return;
        if (m_started && !m_channelOpen)
            return;
        const auto data = event.value(QStringLiteral("data")).toObject();
        if (type == QStringLiteral("parametersChanged")) {
            ++m_parameterRead; // A late initial GET must not replace this newer catalogue.
            emit parametersReceived(data);
        }
        // The tempo state arrives only when it changes: kept for the views created after it.
        if (type == QStringLiteral("laneBeat"))
            m_retained.insert(type, data);
        // Moteur arrêté ou redémarré : son horloge n'existe plus.
        if (type == QStringLiteral("engineStateChanged")
            && data.value(QStringLiteral("status")) != QStringLiteral("running"))
            m_retained.remove(QStringLiteral("laneBeat"));
        emit eventReceived(type, data);
        if (m_channelOpen && type == QStringLiteral("stateChanged"))
            setConnected(true);
    });
}

void ApiClient::start()
{
    if (isConnected() || isConnecting())
        return;
    m_started = true;
    m_connectionError.clear();
    emit connectionStatusChanged();
    QUrl ws = m_base;
    ws.setScheme(m_base.scheme() == QStringLiteral("https") ? QStringLiteral("wss") : QStringLiteral("ws"));
    ws.setPath(QStringLiteral("/api/ws"));
    ws.setQuery(QStringLiteral("client=") + m_clientId);
    m_channel->open(ws);
}

void ApiClient::setConnected(bool value)
{
    if (m_connected == value)
        return;
    m_connected = value;
    emit connectedChanged();
    emit connectionStatusChanged();
}

void ApiClient::connectionLost(const QString &message)
{
    // Qt can report a failed socket, then its closure. Finish the same operation once.
    if (!m_connectionError.isEmpty())
        return;
    m_connectionError = message;
    ++m_connectionEpoch;
    m_channelOpen = false;
    m_retained.clear();
    const auto cancelled = std::exchange(m_requests, {});
    const auto queued = std::exchange(m_stageChanges, {});
    const bool wasConnected = m_connected;
    setConnected(false);
    if (!wasConnected)
        emit connectionStatusChanged();
    const Result lost{{}, QStringLiteral("CONNECTION_LOST"), m_connectionError};
    for (const auto &request : cancelled)
        request.callback(lost);
    for (const auto &batch : queued)
        for (const auto &listener : batch.listeners)
            listener(lost);
}

QString ApiClient::newInsertId() const
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}
void ApiClient::readParameters()
{
    request(ApiRoutes::getParameters(), this, [this, revision = ++m_parameterRead](const Result &result) {
        if (revision == m_parameterRead && result.code.isEmpty()
            && result.body.metaType().id() == QMetaType::QVariantMap)
            emit parametersReceived(QJsonObject::fromVariantMap(result.body.toMap()));
    });
}

void ApiClient::patchStage(const ApiRoutes::Operation &route, const QVariantMap &changes, QObject *owner,
                           Callback callback)
{
    Q_ASSERT(route.method == "PATCH" && owner && callback);
    queueStage(route.path, changes,
               [guard = QPointer<QObject>(owner), callback = std::move(callback)](const Result &result) {
                   if (guard)
                       callback(result);
               });
}

void ApiClient::queueStage(const QString &path, const QVariantMap &changes, Callback listener)
{
    if (changes.isEmpty())
        return;
    const bool running = m_stageChanges.contains(path);
    auto &next = m_stageChanges[path];
    next.fields.insert(changes);
    next.listeners.append(std::move(listener));
    if (!running)
        sendStage(path, std::exchange(next, {}));
}

void ApiClient::sendStage(const QString &path, StageBatch batch)
{
    const auto body = batch.fields;
    send("PATCH", path, &body, [this, path, epoch = m_connectionEpoch, batch = std::move(batch)](const Result &result) {
        for (const auto &listener : batch.listeners)
            listener(result);
        if (epoch != m_connectionEpoch)
            return;
        const auto next = m_stageChanges.take(path);
        if (!next.fields.isEmpty()) {
            m_stageChanges.insert(path, {});
            sendStage(path, next);
        }
    });
}

void ApiClient::request(const ApiRoutes::Operation &route, QObject *owner, Callback callback, const QVariantMap &body,
                        Format format)
{
    Q_ASSERT(owner && callback);
    send(
        route.method, route.path,
        route.method == "GET" || (route.method == "DELETE" && body.isEmpty()) ? nullptr : &body,
        [guard = QPointer<QObject>(owner), callback = std::move(callback)](const Result &result) {
            if (guard)
                callback(result);
        },
        format);
}

void ApiClient::command(const ApiRoutes::Operation &route, QObject *owner, QJSValue done, const QVariantMap &fields)
{
    if (!owner || !done.isCallable())
        return;
    request(
        route, owner,
        [done = std::move(done)](const ApiClient::Result &result) {
            done.call({result.code.isEmpty(), result.message});
        },
        fields);
}

void ApiClient::send(const QString &method, const QString &path, const QVariantMap *body, Callback callback,
                     Format format)
{
    if (m_started && !m_connected && method != QStringLiteral("GET")) {
        HttpReply reply;
        reply.status = 409;
        reply.body
            = R"({"error":{"code":"NOT_CONNECTED","message":"L’API n’est pas synchronisée. Reconnecter si la connexion a échoué."}})";
        finish({std::move(callback), format}, reply);
        return;
    }
    QUrl url = m_base;
    const int query = path.indexOf(QLatin1Char('?'));
    url.setPath(query < 0 ? path : path.left(query), QUrl::TolerantMode);
    if (query >= 0)
        url.setQuery(path.mid(query + 1));
    const QByteArray payload
        = body ? QJsonDocument(QJsonObject::fromVariantMap(*body)).toJson(QJsonDocument::Compact) : QByteArray();
    const quint64 id = ++m_nextRequestId;
    m_requests.insert(id, {std::move(callback), format});
    m_transport->send(method, url, payload, [this, id](const HttpReply &reply) {
        const Pending pending = m_requests.take(id);
        if (pending.callback)
            finish(pending, reply);
    });
}

void ApiClient::finish(const Pending &pending, const HttpReply &reply)
{
    Result result;
    if (reply.status == 0) {
        result.code = QStringLiteral("NETWORK");
        result.message = reply.networkError.isEmpty() ? QStringLiteral("API injoignable.") : reply.networkError;
    } else if (pending.format == Format::Text && reply.status < 400) {
        result.body = QString::fromUtf8(reply.body);
    } else {
        QJsonParseError parseError{};
        const QJsonDocument doc
            = reply.body.isEmpty() ? QJsonDocument() : QJsonDocument::fromJson(reply.body, &parseError);
        if (reply.status >= 400) {
            const QJsonObject error = doc.object().value(QStringLiteral("error")).toObject();
            result.code = error.value(QStringLiteral("code")).toString(QStringLiteral("HTTP_%1").arg(reply.status));
            result.message = error.value(QStringLiteral("message")).toString(QString::fromUtf8(reply.body));
        } else if (!reply.body.isEmpty() && parseError.error != QJsonParseError::NoError) {
            result.code = QStringLiteral("INVALID_RESPONSE");
            result.message = parseError.errorString();
        } else {
            result.body = doc.toVariant();
        }
    }
    pending.callback(result);
}

void ApiClient::getExternal(const QUrl &url)
{
    m_transport->send(QStringLiteral("GET"), url, QByteArray(), [this, url](const HttpReply &reply) {
        if (reply.status == 0 || reply.status >= 400) {
            emit externalReceived(url, QVariant(),
                                  reply.status == 0 ? reply.networkError : QStringLiteral("HTTP %1").arg(reply.status));
            return;
        }
        emit externalReceived(url, QJsonDocument::fromJson(reply.body).toVariant(), QString());
    });
}
