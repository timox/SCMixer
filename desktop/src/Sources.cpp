#include "Sources.h"
#include <utility>
#include <QJSEngine>

Sources::Sources(ApiClient *client, QObject *parent)
    : QObject(parent)
    , m_client(client)
{ }

void Sources::preview(const QString &id, QVariantMap fields, QObject *owner, QJSValue done)
{
    if (!owner || !done.isCallable())
        return;
    if (!id.isEmpty())
        fields.insert("sourceId", id);
    m_client->request(
        ApiRoutes::postSourcesPreview(), owner,
        [owner, done](const ApiClient::Result &result) {
            if (auto *js = qjsEngine(owner))
                done.call({js->toScriptValue(result.body.toMap().value("source")), result.message});
        },
        fields);
}

void Sources::save(const QString &id, const QVariantMap &fields, QObject *owner, QJSValue done)
{
    const auto route = id.isEmpty() ? ApiRoutes::postSources() : ApiRoutes::patchSourcesById(id);
    m_client->command(route, owner, std::move(done), fields);
}

void Sources::restartFile(const QString &id, QObject *owner, QJSValue done)
{
    m_client->command(ApiRoutes::postSourcesByIdFileRestart(id), owner, std::move(done));
}

void Sources::remove(const QString &id, QObject *owner, QJSValue done)
{
    m_client->command(ApiRoutes::deleteSourcesById(id), owner, std::move(done));
}

void Sources::applications(QObject *owner, QJSValue done)
{
    if (!owner || !done.isCallable())
        return;
    m_client->request(ApiRoutes::getSourcesApplications(), owner, [owner, done](const ApiClient::Result &result) {
        if (auto *js = qjsEngine(owner))
            done.call(
                {js->toScriptValue(result.code.isEmpty() ? result.body.toList() : QVariantList()), result.message});
    });
}
