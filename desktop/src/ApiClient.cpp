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
    m_reconnect.setSingleShot(true);
    m_reconnect.setInterval(ReconnectMs);
    connect(&m_reconnect, &QTimer::timeout, this, &ApiClient::start);

    connect(m_channel, &EventChannel::connected, this, [this]() {
        m_reconnect.stop();
        m_channelOpen = true;
        get(QStringLiteral("/api/state"));
        get(QStringLiteral("/api/parameters"));
    });
    connect(m_channel, &EventChannel::disconnected, this, [this]() {
        ++m_connectionEpoch;
        m_channelOpen = false;
        const auto cancelled = std::exchange(m_requests, {});
        const auto queued = std::exchange(m_stageChanges, {});
        m_putPending.clear();
        m_putInFlight.clear();
        setConnected(false);
        const Result lost{{}, QStringLiteral("CONNECTION_LOST"),
                          QStringLiteral("Connexion interrompue. Vérifier l’état après reconnexion.")};
        for (const auto &request : cancelled) {
            if (request.callback)
                request.callback(lost);
            else
                emit requestFailed(request.method, request.path, lost.code, lost.message);
        }
        for (const auto &batch : queued)
            for (const auto &listener : batch.listeners)
                listener(lost);
        if (!m_reconnect.isActive())
            m_reconnect.start();
    });
    connect(m_channel, &EventChannel::textReceived, this, [this](const QString &text) {
        const QJsonDocument doc = QJsonDocument::fromJson(text.toUtf8());
        const QJsonObject event = doc.object();
        const QString type = event.value(QStringLiteral("type")).toString();
        if (!doc.isObject() || type.isEmpty() || !event.value(QStringLiteral("data")).isObject())
            return;
        if (m_started && !m_channelOpen)
            return;
        if (type == QStringLiteral("engineStateChanged"))
            get(QStringLiteral("/api/parameters"));
        emit eventReceived(type, event.value(QStringLiteral("data")).toObject());
        if (m_channelOpen && type == QStringLiteral("stateChanged"))
            setConnected(true);
    });
}

void ApiClient::start()
{
    m_started = true;
    QUrl ws = m_base;
    ws.setScheme(m_base.scheme() == QStringLiteral("https") ? QStringLiteral("wss") : QStringLiteral("ws"));
    ws.setPath(QStringLiteral("/api/ws"));
    m_channel->open(ws);
}

void ApiClient::setConnected(bool value)
{
    if (m_connected == value)
        return;
    m_connected = value;
    emit connectedChanged();
}

void ApiClient::get(const QString &path) { send(QStringLiteral("GET"), path, nullptr); }
QString ApiClient::newInsertId() const { return QUuid::createUuid().toString(QUuid::WithoutBraces); }
void ApiClient::getLatest(const QString &path)
{
    for (auto it = m_requests.begin(); it != m_requests.end();) {
        if (!it->callback && it->method == "GET" && it->path == path)
            it = m_requests.erase(it);
        else
            ++it;
    }
    get(path);
}
void ApiClient::post(const QString &path, const QVariantMap &body) { send(QStringLiteral("POST"), path, &body); }
void ApiClient::patch(const QString &path, const QVariantMap &body) { send(QStringLiteral("PATCH"), path, &body); }
void ApiClient::del(const QString &path) { send(QStringLiteral("DELETE"), path, nullptr); }

void ApiClient::patchStage(const QString &path, const QVariantMap &changes)
{
    queueStage(path, changes, {});
}

void ApiClient::patchStage(const ApiRoutes::Operation &route, const QVariantMap &changes, QObject *owner, Callback callback)
{
    Q_ASSERT(route.method == "PATCH" && owner && callback);
    queueStage(route.path, changes, [guard = QPointer<QObject>(owner), callback = std::move(callback)](const Result &result) {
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
    if (listener)
        next.listeners.append(std::move(listener));
    else
        next.legacy = true;
    if (!running)
        sendStage(path, std::exchange(next, {}));
}

void ApiClient::sendStage(const QString &path, StageBatch batch)
{
    const auto body = batch.fields;
    send("PATCH", path, &body, [this, path, epoch = m_connectionEpoch, batch = std::move(batch)](const Result &result) {
        if (batch.legacy) {
            if (result.code.isEmpty())
                emit responseReceived("PATCH", path, result.body);
            else
                emit requestFailed("PATCH", path, result.code, result.message);
        }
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

void ApiClient::put(const QString &path, const QVariantMap &body)
{
    if (m_putInFlight.value(path)) {
        m_putPending.insert(path, body);
        return;
    }
    m_putInFlight.insert(path, true);
    send(QStringLiteral("PUT"), path, &body);
}

void ApiClient::request(const ApiRoutes::Operation &route, QObject *owner, Callback callback, const QVariantMap &body, Format format)
{
    Q_ASSERT(owner && callback);
    send(route.method, route.path, route.method == "GET" || route.method == "DELETE" ? nullptr : &body,
         [guard = QPointer<QObject>(owner), callback = std::move(callback)](const Result &result) {
             if (guard)
                 callback(result);
         }, format);
}


void ApiClient::command(const ApiRoutes::Operation &route, QObject *owner, QJSValue done, const QVariantMap &fields)
{
    if (!owner || !done.isCallable())
        return;
    request(route, owner, [done = std::move(done)](const ApiClient::Result &result) {
        done.call({result.code.isEmpty(), result.message});
    }, fields);
}

void ApiClient::send(const QString &method, const QString &path, const QVariantMap *body, Callback callback, Format format)
{
    if (m_started && !m_connected && method != QStringLiteral("GET")) {
        HttpReply reply;
        reply.status = 409;
        reply.body = R"({"error":{"code":"NOT_CONNECTED","message":"Attendre la synchronisation avec le moteur."}})";
        finish({method, path, std::move(callback)}, reply);
        return;
    }
    QUrl url = m_base;
    const int query = path.indexOf(QLatin1Char('?'));
    url.setPath(query < 0 ? path : path.left(query), callback ? QUrl::TolerantMode : QUrl::DecodedMode);
    if (query >= 0)
        url.setQuery(path.mid(query + 1));
    const QByteArray payload = body ? QJsonDocument(QJsonObject::fromVariantMap(*body)).toJson(QJsonDocument::Compact) : QByteArray();
    const quint64 id = ++m_nextRequestId;
    m_requests.insert(id, {method, path, std::move(callback), format});
    m_transport->send(method, url, payload, [this, id](const HttpReply &reply) {
        const Pending pending = m_requests.take(id);
        if (!pending.method.isEmpty())
            finish(pending, reply);
    });
}

void ApiClient::finish(const Pending &pending, const HttpReply &reply)
{
    const auto &method = pending.method;
    const auto &path = pending.path;
    Result result;
    if (reply.status == 0) {
        result.code = QStringLiteral("NETWORK");
        result.message = reply.networkError.isEmpty() ? QStringLiteral("API injoignable.") : reply.networkError;
    } else if (pending.format == Format::Text && reply.status < 400) {
        result.body = QString::fromUtf8(reply.body);
    } else {
        QJsonParseError parseError{};
        const QJsonDocument doc = reply.body.isEmpty() ? QJsonDocument() : QJsonDocument::fromJson(reply.body, &parseError);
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
    if (pending.callback) {
        pending.callback(result);
        return;
    }
    if (result.code.isEmpty())
        emit responseReceived(method, path, result.body);
    else
        emit requestFailed(method, path, result.code, result.message);
    // Regroupement des PUT : la valeur la plus récente part dès que la précédente a répondu.
    if (method == QStringLiteral("PUT")) {
        if (m_putPending.contains(path)) {
            const QVariantMap next = m_putPending.take(path);
            send(QStringLiteral("PUT"), path, &next);
        } else {
            m_putInFlight.remove(path);
        }
    }
}

void ApiClient::getExternal(const QUrl &url)
{
    m_transport->send(QStringLiteral("GET"), url, QByteArray(), [this, url](const HttpReply &reply) {
        if (reply.status == 0 || reply.status >= 400) {
            emit externalReceived(url, QVariant(), reply.status == 0 ? reply.networkError : QStringLiteral("HTTP %1").arg(reply.status));
            return;
        }
        emit externalReceived(url, QJsonDocument::fromJson(reply.body).toVariant(), QString());
    });
}
