#include "ApiDocument.h"
#include <utility>

ApiDocument::ApiDocument(ApiClient *client, ApiRoutes::Operation route, QObject *parent, Retention retention)
    : QObject(parent)
    , m_client(client)
    , m_route(std::move(route))
    , m_retention(retention)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (!m_client->isConnected()) {
            ++m_revision;
            m_pending = m_loading = false;
            m_error.clear();
            if (m_retention == Retention::Live)
                m_document.clear();
            emit loadingChanged();
            emit changed();
        }
    });
}

void ApiDocument::dismissError()
{
    m_error.clear();
    emit changed();
}

void ApiDocument::refresh()
{
    if (!m_client->isConnected())
        return;
    if (m_loading) {
        m_pending = true;
        return;
    }
    submit(m_route);
}

void ApiDocument::submit(const ApiRoutes::Operation &route, const QVariantMap &fields)
{
    if (!m_client->isConnected() || m_loading)
        return;
    m_loading = true;
    emit loadingChanged();
    m_client->request(
        route, this,
        [this, write = route.method != "GET", revision = ++m_revision](const ApiClient::Result &result) {
            if (revision != m_revision)
                return;
            const auto fallback = (write || m_retention == Retention::LastConfirmed) ? m_document : QVariantMap{};
            const auto next = result.code.isEmpty() ? result.body.toMap() : fallback;
            if (next != m_document || m_error != result.message) {
                m_document = next;
                m_error = result.message;
                emit changed();
            }
            m_loading = false;
            emit loadingChanged();
            if (std::exchange(m_pending, false))
                refresh();
        },
        fields);
}
