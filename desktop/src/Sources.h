#pragma once

#include <QJSValue>
#include "ApiClient.h"

class Sources : public QObject
{
    Q_OBJECT
public:
    explicit Sources(ApiClient *client, QObject *parent = nullptr);
    Q_INVOKABLE void preview(const QString &id, QVariantMap fields, QObject *owner, QJSValue done);
    Q_INVOKABLE void save(const QString &id, const QVariantMap &fields, QObject *owner, QJSValue done);
    Q_INVOKABLE void remove(const QString &id, QObject *owner, QJSValue done);
    // Source fichier : relit le fichier depuis le début. done(ok, message).
    Q_INVOKABLE void restartFile(const QString &id, QObject *owner, QJSValue done);
    // done(applications, message) : clients de TimoxVasio pouvant alimenter une source (GET /api/sources/applications).
    Q_INVOKABLE void applications(QObject *owner, QJSValue done);

signals:
    void stateConfirmed(const QJsonObject &state);

private:
    void rememberState(const QJsonObject &state);
    ApiClient *m_client;
    quint64 m_stateRevision = 0;
    quint64 m_nextRead = 0;
    quint64 m_confirmedRead = 0;
    QJsonObject m_latestState;
};
