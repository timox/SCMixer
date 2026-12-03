#pragma once

#include "ApiDocument.h"

class VstInserts : public ApiDocument {
    Q_OBJECT
public:
    explicit VstInserts(ApiClient *client, QObject *parent = nullptr)
        : ApiDocument(client, ApiRoutes::getPlugins(), parent), m_client(client) {}
    Q_INVOKABLE void add(const QString &source, const QString &plugin, QObject *owner, QJSValue done) {
        const auto route = ApiRoutes::putSourcesByIdInsertsByInstanceId(source, m_client->newInsertId());
        m_client->command(route, owner, done, {{"pluginPath", plugin}, {"beforeStage", "mix"}});
    }
    Q_INVOKABLE void eject(const QString &source, const QString &instance, qint64 generation, QObject *owner, QJSValue done) {
        m_client->command(ApiRoutes::postSourcesByIdInsertsByInstanceIdEject(source, instance), owner, done,
                          {{"generation", generation}});
    }
    Q_INVOKABLE void remove(const QString &source, const QString &instance, QObject *owner, QJSValue done) {
        m_client->command(ApiRoutes::deleteSourcesByIdInsertsByInstanceId(source, instance), owner, done);
    }
private:
    ApiClient *m_client;
};
