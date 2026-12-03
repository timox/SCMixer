#include "ScGraphResource.h"

ScGraphResource::ScGraphResource(Kind kind, ApiClient *client, QObject *parent) : QObject(parent), m_kind(kind), m_client(client)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (!m_client->isConnected())
            clear();
    });
    connect(client, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &data) {
        if (type != "stateChanged" && type != "engineStateChanged")
            return;
        const auto engine = type == "stateChanged" ? data.value("engine").toObject() : data;
        const auto status = engine.value("status").toString();
        if (!status.isEmpty() && status != "running")
            clear();
    });
}

void ScGraphResource::clear()
{
    ++m_revision;
    m_loading = m_pending = false;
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
    const auto route = m_kind == Kind::NodeTree ? ApiRoutes::getEngineNodeTree() : ApiRoutes::getSignalGraph();
    m_client->request(route, this, [this, revision = ++m_revision](const ApiClient::Result &result) {
        if (revision != m_revision)
            return;
        const auto snapshot = result.body.toMap();
        const bool isTree = m_kind == Kind::NodeTree;
        const auto list = snapshot.value(isTree ? "nodes" : "groups");
        const bool valid = result.code.isEmpty() && list.metaType().id() == QMetaType::QVariantList
                           && (isTree ? snapshot.value("rootId").canConvert<int>()
                                      : snapshot.value("status") == "running");
        QString error = result.message;
        if (!valid && error.isEmpty())
            error = isTree ? tr("Arbre indisponible") : tr("Routage indisponible");
        if (valid && !isTree && list.toList().isEmpty())
            error = tr("Aucun groupe confirmé.");
        const auto next = valid ? snapshot : QVariantMap{};
        if (next != m_snapshot || m_error != error) {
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
