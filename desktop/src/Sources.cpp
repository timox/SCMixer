#include "Sources.h"
#include <utility>
#include <QJSEngine>
#include <QPointer>

Sources::Sources(ApiClient *client, QObject *parent)
    : QObject(parent)
    , m_client(client)
{
    connect(client, &ApiClient::initialStateReceived, this, &Sources::rememberState);
    connect(client, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &state) {
        if (type == "stateChanged")
            rememberState(state);
    });
}

void Sources::rememberState(const QJsonObject &state)
{
    m_latestState = state;
    ++m_stateRevision;
}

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
    if (!owner || !done.isCallable())
        return;
    const auto finish = [done](bool ok, const QString &message) {
        done.call({ok, message});
    };
    m_client->request(
        ApiRoutes::deleteSourcesById(id), owner,
        [this, id, guard = QPointer<QObject>(owner), finish](const ApiClient::Result &deleted) {
            if (!deleted.code.isEmpty()) {
                finish(false, deleted.message);
                return;
            }
            if (!guard)
                return;
            m_client->request(
                ApiRoutes::getState(), guard.data(),
                [this, id, finish, revision = m_stateRevision,
                 read = ++m_nextRead](const ApiClient::Result &confirmed) {
                    if (!confirmed.code.isEmpty()) {
                        finish(
                            false,
                            tr("Suppression envoyée, mais synchronisation non confirmée : %1").arg(confirmed.message));
                        return;
                    }
                    // A later WebSocket state has already updated the store; never overwrite it with an older HTTP
                    // reply.
                    const bool newerState = revision != m_stateRevision || read < m_confirmedRead;
                    const auto state = newerState ? m_latestState.toVariantMap() : confirmed.body.toMap();
                    const auto value = state.value("sources");
                    if (value.metaType().id() != QMetaType::QVariantList) {
                        finish(false, tr("Suppression non confirmée : liste des sources absente de la réponse."));
                        return;
                    }
                    for (const auto &source : value.toList()) {
                        if (source.toMap().value("id").toString() == id) {
                            finish(false,
                                   tr("Suppression non confirmée : la source %1 est encore présente dans le moteur.")
                                       .arg(id));
                            return;
                        }
                    }
                    if (!newerState) {
                        const auto snapshot = QJsonObject::fromVariantMap(state);
                        m_latestState = snapshot;
                        m_confirmedRead = read;
                        emit stateConfirmed(snapshot);
                    }
                    finish(true, {});
                });
        });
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
