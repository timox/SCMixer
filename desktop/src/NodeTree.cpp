#include "NodeTree.h"

NodeTree::NodeTree(ApiClient *client, QObject *parent) : QObject(parent), m_client(client)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (!m_client->isConnected()) {
            ++m_revision;
            m_snapshot.clear();
            m_error.clear();
            emit changed();
        }
    });
}

void NodeTree::refresh()
{
    if (!m_client->isConnected())
        return;
    m_client->request(ApiRoutes::getEngineNodeTree(), this, [this, revision = ++m_revision](const ApiClient::Result &result) {
        if (revision != m_revision)
            return;
        const auto snapshot = result.body.toMap();
        const bool valid = result.code.isEmpty() && snapshot.value("rootId").canConvert<int>()
                           && snapshot.value("nodes").metaType().id() == QMetaType::QVariantList;
        const auto error = valid ? QString{} : result.code.isEmpty() ? tr("Arbre indisponible") : result.message;
        const auto next = valid ? snapshot : QVariantMap{};
        if (next != m_snapshot || m_error != error) {
            m_snapshot = next;
            m_error = error;
            emit changed();
        }
    });
}
