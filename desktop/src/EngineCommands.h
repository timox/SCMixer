#pragma once

#include <QJSValue>
#include "ApiClient.h"

class EngineCommands : public QObject
{
    Q_OBJECT
public:
    explicit EngineCommands(ApiClient *client, QObject *parent = nullptr)
        : QObject(parent)
        , m_client(client)
    { }
    Q_INVOKABLE void start(QObject *owner, QJSValue done)
    {
        m_client->command(ApiRoutes::postEngineStart(), owner, done);
    }
    Q_INVOKABLE void stop(QObject *owner, QJSValue done)
    {
        m_client->command(ApiRoutes::postEngineStop(), owner, done);
    }
    Q_INVOKABLE void restart(QObject *owner, QJSValue done)
    {
        m_client->command(ApiRoutes::postEngineRestart(), owner, done);
    }
    Q_INVOKABLE void resetProcessing(QObject *owner, QJSValue done)
    {
        m_client->command(ApiRoutes::postProcessingReset(), owner, done);
    }
    void setPanic(bool enabled)
    {
        if (!m_client->isConnected())
            return;
        m_client->request(ApiRoutes::postProcessingPanic(), this,
                          [this](const ApiClient::Result &result) {
                              if (!result.code.isEmpty())
                                  emit panicFailed(result.message);
                          },
                          {{"enabled", enabled}});
    }
signals:
    void panicFailed(const QString &message);

private:
    ApiClient *m_client;
};
