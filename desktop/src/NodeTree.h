#pragma once

#include "ApiClient.h"

class NodeTree : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap snapshot READ snapshot NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    explicit NodeTree(ApiClient *client, QObject *parent = nullptr);
    QVariantMap snapshot() const { return m_snapshot; }
    QString error() const { return m_error; }
    Q_INVOKABLE void refresh();

signals:
    void changed();

private:
    ApiClient *m_client;
    QVariantMap m_snapshot;
    QString m_error;
    quint64 m_revision = 0;
};
