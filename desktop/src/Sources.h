#pragma once

#include <QJSValue>
#include "ApiClient.h"

class Sources : public QObject
{
    Q_OBJECT
public:
    explicit Sources(ApiClient *client, QObject *parent = nullptr)
        : QObject(parent)
        , m_client(client)
    { }
    Q_INVOKABLE void preview(const QString &id, QVariantMap fields, QObject *owner, QJSValue done);
    Q_INVOKABLE void save(const QString &id, const QVariantMap &fields, QObject *owner, QJSValue done);
    Q_INVOKABLE void remove(const QString &id, QObject *owner, QJSValue done);
    // done(applications, message) : clients de TimoxVasio pouvant alimenter une source (GET /api/sources/applications).
    Q_INVOKABLE void applications(QObject *owner, QJSValue done);

private:
    ApiClient *m_client;
};
