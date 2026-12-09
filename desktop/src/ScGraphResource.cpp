#include <QQmlEngine>
#include "ScGraphResource.h"

ScGraphResource::ScGraphResource(Kind kind, ApiClient *client, QObject *parent)
    : QObject(parent)
    , m_kind(kind)
    , m_client(client)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (!m_client->isConnected())
            invalidate("disconnected");
    });
    connect(client, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &data) {
        if (type != "stateChanged" && type != "engineStateChanged")
            return;
        const auto engine = type == "stateChanged" ? data.value("engine").toObject() : data;
        const auto status = engine.value("status").toString();
        if (!status.isEmpty() && status != "running")
            invalidate(status);
    });
}

void ScGraphResource::invalidate(const QString &status)
{
    ++m_connectionRevision;
    ++m_revision;
    m_loading = m_pending = false;
    m_status = status;
    if (m_kind == Kind::NodeTree)
        m_snapshot.clear();
    m_error.clear();
    emit changed();
}

void ScGraphResource::refresh()
{
    if (!m_client->isConnected())
        return;
    if (m_loading) {
        m_pending = true;
        return;
    }
    m_loading = true;
    const auto route = m_kind == Kind::NodeTree ? ApiRoutes::getEngineNodeTree() : ApiRoutes::getSignalTopology();
    m_client->request(route, this, [this, revision = ++m_revision](const ApiClient::Result &result) {
        if (revision != m_revision)
            return;
        const auto snapshot = result.body.toMap();
        const bool isTree = m_kind == Kind::NodeTree;
        const QString status = snapshot.value("status").toString();
        const auto isList = [&](const char *key) {
            return snapshot.value(key).metaType().id() == QMetaType::QVariantList;
        };
        const bool valid = result.code.isEmpty() && isList("nodes")
            && (isTree ? snapshot.value("rootId").canConvert<int>()
                       : status == "running" && !snapshot.value("revision").toString().isEmpty()
                        && !snapshot.value("capturedAt").toString().isEmpty() && isList("groups") && isList("buses")
                        && isList("edges") && isList("orphans"));
        QString nextStatus = status;
        if (valid)
            nextStatus = QStringLiteral("running");
        else if (status != "unavailable" && status != "stale")
            nextStatus = m_snapshot.isEmpty() ? QStringLiteral("unavailable") : QStringLiteral("stale");
        QString error = result.message;
        if (!valid && error.isEmpty() && status != "stale" && status != "unavailable")
            error = isTree ? tr("Arbre indisponible") : tr("Relevé de topologie incomplet.");
        const auto next = valid ? snapshot : isTree ? QVariantMap{} : m_snapshot;
        if (next != m_snapshot || m_error != error || m_status != nextStatus) {
            m_status = nextStatus;
            m_snapshot = next;
            m_error = error;
            emit changed();
        }
        m_loading = false;
        if (m_pending) {
            m_pending = false;
            refresh();
        }
    });
}

void ScGraphResource::measureSpectrum(const QVariantMap &selection, QObject *owner, QJSValue done)
{
    if (!owner || !done.isCallable())
        return;
    m_client->request(
        ApiRoutes::postSignalTopologySpectrum(), owner,
        [owner, done = std::move(done)](const ApiClient::Result &result) {
            if (auto *engine = qmlEngine(owner))
                done.call({engine->toScriptValue(result.body), result.message});
        },
        selection);
}

void ScGraphResource::moveBlock(const QString &step, const QVariantMap &fields, QObject *owner, QJSValue done)
{
    if (!owner || !done.isCallable() || m_kind != Kind::SignalTopology)
        return;
    const bool apply = step == "apply";
    if (!apply && step != "preview" && step != "targets")
        return;
    const auto route = apply ? ApiRoutes::postSignalTopologyMovesApply()
        : step == "preview"  ? ApiRoutes::postSignalTopologyMovesPreview()
                             : ApiRoutes::postSignalTopologyMovesTargets();
    m_client->request(
        route, owner,
        [this, owner, apply, epoch = m_connectionRevision, done = std::move(done)](const ApiClient::Result &result) {
            if (epoch != m_connectionRevision)
                return;
            const auto body = result.body.toMap();
            if (apply && result.code.isEmpty() && m_client->isConnected() && m_status == "running") {
                const auto next = body.value("topology").toMap();
                if (!next.value("revision").toString().isEmpty() && next.value("status") == "running") {
                    ++m_revision;
                    m_pending = m_loading = false;
                    m_snapshot = next;
                    emit changed();
                }
            }
            if (auto *engine = qmlEngine(owner))
                done.call({engine->toScriptValue(body), result.message, result.code});
        },
        fields);
}
