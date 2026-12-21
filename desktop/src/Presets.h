#pragma once

#include "ApiClient.h"

class Presets : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList list READ list NOTIFY listChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
public:
    explicit Presets(ApiClient *client, QObject *parent = nullptr);
    QVariantList list() const { return m_list; }
    QString error() const { return m_error; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE quint64 save(const QString &name);
    Q_INVOKABLE quint64 saveModel(const QString &name, bool mixxx, const QVariantList &probes = {});
    Q_INVOKABLE quint64 saveMixer(const QString &name, const QString &sourceId);
    Q_INVOKABLE void load(const QString &id);
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void dismissError() { setError({}); }

signals:
    void probesLoaded(const QVariantList &probes);
    void listChanged();
    void errorChanged();
    void saved(quint64 request, const QString &name);

private:
    void setError(const QString &message);
    void mutate(const ApiRoutes::Operation &route, const QVariantMap &body = {}, quint64 request = 0);
    ApiClient *m_client;
    QVariantList m_list;
    QString m_error;
    quint64 m_read = 0;
    quint64 m_save = 0;
};
