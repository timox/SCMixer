#pragma once

#include "ApiClient.h"

class ScGraphResource : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap snapshot READ snapshot NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    enum class Kind { NodeTree, SignalRouting };
    ScGraphResource(Kind kind, ApiClient *client, QObject *parent = nullptr);
    QVariantMap snapshot() const { return m_snapshot; }
    QString error() const { return m_error; }
    Q_INVOKABLE void refresh();

signals:
    void changed();

private:
    void clear();
    bool m_loading = false;
    bool m_pending = false;
    const Kind m_kind;
    ApiClient *m_client;
    QVariantMap m_snapshot;
    QString m_error;
    quint64 m_revision = 0;
};
