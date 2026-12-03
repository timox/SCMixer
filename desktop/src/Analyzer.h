#pragma once

#include "ApiClient.h"
#include "StateStore.h"

class Analyzer : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap state READ state NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap spectrum READ spectrum NOTIFY spectrumChanged)
    Q_PROPERTY(bool pending READ pending NOTIFY commandChanged)
    Q_PROPERTY(QString error READ error NOTIFY commandChanged)
public:
    Analyzer(ApiClient *client, StateStore *store, QObject *parent = nullptr);
    QVariantMap state() const { return m_store->analyzer(); }
    QVariantMap spectrum() const { return m_store->masterSpectrum(); }
    QString error() const { return m_error; }
    bool pending() const { return m_pending; }
    Q_INVOKABLE void start();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void dismissError();

signals:
    void stateChanged();
    void spectrumChanged();
    void commandChanged();
    void started();

private:
    void setRunning(bool running);
    ApiClient *m_client;
    StateStore *m_store;
    QString m_error;
    bool m_pending = false;
};
