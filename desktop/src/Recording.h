#pragma once

#include "ApiClient.h"
#include "StateStore.h"

class Recording : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
public:
    Recording(ApiClient *client, StateStore *store, QObject *parent = nullptr);
    QVariantMap state() const { return m_store->recording(); }
    QString error() const { return m_error; }
    Q_INVOKABLE void start(const QString &format);
    Q_INVOKABLE void resume();
    void pause();
    void stop();

signals:
    void stateChanged();
    void errorChanged();
    void stopFailed(const QString &message);

private:
    void command(const ApiRoutes::Operation &route, const QVariantMap &body = {});
    void setError(const QString &message);
    ApiClient *m_client;
    StateStore *m_store;
    QString m_error;
    quint64 m_revision = 0;
};
