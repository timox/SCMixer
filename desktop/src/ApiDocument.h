#pragma once

#include "ApiClient.h"

// Dernier document confirmé par une route de lecture. Une lecture en vol et un rattrapage au maximum.
class ApiDocument : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap document READ document NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
public:
    enum class Retention { Live, LastConfirmed };
    ApiDocument(ApiClient *client, ApiRoutes::Operation route, QObject *parent = nullptr,
                Retention retention = Retention::Live);
    QVariantMap document() const { return m_document; }
    QString error() const { return m_error; }
    bool loading() const { return m_loading; }
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void dismissError();

protected:
    void submit(const ApiRoutes::Operation &route, const QVariantMap &fields = {});
signals:
    void changed();
    void loadingChanged();

private:
    ApiClient *m_client;
    const ApiRoutes::Operation m_route;
    const Retention m_retention;
    QVariantMap m_document;
    QString m_error;
    bool m_loading = false;
    bool m_pending = false;
    quint64 m_revision = 0;
};
