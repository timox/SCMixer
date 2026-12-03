#include "Sources.h"
#include <utility>

void Sources::save(const QString &id, const QVariantMap &fields, QObject *owner, QJSValue done)
{
    const auto route = id.isEmpty() ? ApiRoutes::postSources() : ApiRoutes::patchSourcesById(id);
    m_client->command(route, owner, std::move(done), fields);
}

void Sources::remove(const QString &id, QObject *owner, QJSValue done)
{
    m_client->command(ApiRoutes::deleteSourcesById(id), owner, std::move(done));
}
