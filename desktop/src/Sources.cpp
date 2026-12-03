#include "Sources.h"
#include <utility>

void Sources::save(const QString &id, const QVariantMap &fields, QObject *owner, QJSValue done)
{
    const auto route = id.isEmpty() ? ApiRoutes::postSources() : ApiRoutes::patchSourcesById(id);
    submit(route, fields, owner, std::move(done));
}

void Sources::remove(const QString &id, QObject *owner, QJSValue done)
{
    submit(ApiRoutes::deleteSourcesById(id), {}, owner, std::move(done));
}

void Sources::submit(const ApiRoutes::Operation &route, const QVariantMap &fields, QObject *owner, QJSValue done)
{
    if (!owner || !done.isCallable())
        return;
    m_client->request(route, owner, [done = std::move(done)](const ApiClient::Result &result) {
        done.call({result.code.isEmpty(), result.message});
    }, fields);
}
