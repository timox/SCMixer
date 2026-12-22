#pragma once

#include <QJSValue>
#include <QJsonDocument>
#include <QJsonObject>
#include "ApiClient.h"

class EngineCommands : public QObject
{
    Q_OBJECT
public:
    explicit EngineCommands(ApiClient *client, QObject *parent = nullptr)
        : QObject(parent)
        , m_client(client)
    { }
    Q_INVOKABLE void audio(const QString &action, const QVariantMap &fields, QObject *owner, QJSValue done)
    {
        auto route = action == "list" ? ApiRoutes::getEngineAudio()
            : action == "select"      ? ApiRoutes::putEngineAudio()
                                      : ApiRoutes::postEngineAudio();
        auto body = fields;
        if (action == "inspect" || action == "panel" || action == "wasapi-list")
            body.insert("action", action);
        m_client->request(
            route, owner,
            [done](const ApiClient::Result &result) {
                done.call({result.code.isEmpty(), result.message,
                           QString::fromUtf8(QJsonDocument::fromVariant(result.body).toJson(QJsonDocument::Compact))});
            },
            body);
    }
    Q_INVOKABLE void cancelProbe(QObject *owner, QJSValue done)
    {
        m_client->command(ApiRoutes::deleteEngineAudioProbe(), owner, done);
    }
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
