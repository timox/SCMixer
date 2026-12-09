#pragma once

#include "ApiClient.h"

class ScGraphResource : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap snapshot READ snapshot NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    enum class Kind { NodeTree, SignalTopology };
    ScGraphResource(Kind kind, ApiClient *client, QObject *parent = nullptr);
    QVariantMap snapshot() const { return m_snapshot; }
    QString status() const { return m_status; }
    QString error() const { return m_error; }
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void moveBlock(const QString &step, const QVariantMap &fields, QObject *owner, QJSValue done);
    Q_INVOKABLE void measureSpectrum(const QVariantMap &selection, QObject *owner, QJSValue done);

signals:
    void changed();

private:
    void invalidate(const QString &status);
    bool m_loading = false;
    bool m_pending = false;
    const Kind m_kind;
    ApiClient *m_client;
    QVariantMap m_snapshot;
    QString m_status = QStringLiteral("unavailable");
    QString m_error;
    quint64 m_revision = 0;
    quint64 m_connectionRevision = 0;
};
