#pragma once

#include "ApiClient.h"
#include "StateStore.h"

class Benches : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap eqState READ eqState NOTIFY changed)
    Q_PROPERTY(QVariantMap compressorResult READ compressorResult NOTIFY changed)
    Q_PROPERTY(bool compressorRunning READ compressorRunning NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    Benches(ApiClient *client, StateStore *store, QObject *parent = nullptr);
    QVariantMap eqState() const { return m_eq; }
    QVariantMap compressorResult() const { return m_compressor; }
    bool compressorRunning() const { return m_measuring; }
    QString error() const { return m_error; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void runCompressor();
    Q_INVOKABLE void startEq();
    Q_INVOKABLE void stopEq();
    Q_INVOKABLE void setEq(const QString &key, const QVariant &value);
    Q_INVOKABLE void dismissError();
signals:
    void changed();

private:
    void syncAvailability();
    void sendEq(const ApiRoutes::Operation &route, const QVariantMap &body = {});
    void sendChanges();

    ApiClient *m_client;
    StateStore *m_store;
    QVariantMap m_eq, m_compressor, m_edits;
    QString m_error;
    quint64 m_generation = 0;
    bool m_available = false, m_measuring = false, m_eqBusy = false, m_stopPending = false;
};
