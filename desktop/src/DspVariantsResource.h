#pragma once

#include "ApiClient.h"

class DspVariantsResource : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList entries READ entries NOTIFY entriesChanged)
    Q_PROPERTY(bool pending READ pending NOTIFY pendingChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
public:
    DspVariantsResource(ApiClient *api, QString scope, QString stage, QObject *parent);
    QVariantList entries() const { return m_entries; }
    bool pending() const { return m_pending; }
    bool connected() const { return m_api->isConnected(); }
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void copyCurrent(const QString &target);
    Q_INVOKABLE void duplicate(const QString &id);
    Q_INVOKABLE void validate(const QString &id, const QString &formula, const QVariantList &controls);
    Q_INVOKABLE void save(const QString &id, const QVariantMap &changes);
    Q_INVOKABLE void apply(const QString &id, const QString &target);
    Q_INVOKABLE void remove(const QString &id);
signals:
    void entriesChanged();
    void pendingChanged();
    void connectedChanged();
    void completed(QString action, QVariantMap entry);
    void failed(QString message);

private:
    void send(QString action, ApiRoutes::Operation route, QVariantMap fields = {}, QString id = {});
    ApiClient *m_api;
    const QString m_scope, m_stage;
    QVariantList m_entries;
    bool m_pending = false;
};
