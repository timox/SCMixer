#pragma once

#include <QAbstractListModel>
#include "ApiClient.h"

class EngineLog : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString lastActionError READ lastActionError NOTIFY lastActionErrorChanged)
    Q_PROPERTY(QString error READ error NOTIFY statusChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY statusChanged)
public:
    explicit EngineLog(ApiClient *client, QObject *parent = nullptr);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    QString error() const { return m_error; }
    bool loading() const { return m_loading; }
    QString lastActionError() const { return m_lastActionError; }
    Q_INVOKABLE void reportError(const QString &message);
    Q_INVOKABLE void refresh();

signals:
    void statusChanged();
    void lastActionErrorChanged();

private:
    void append(const QVariantList &lines);
    void insertLines(QVariantList added);
    enum Role { Seq = Qt::UserRole + 1, Time, Stream, Message };
    static constexpr int Capacity = 5000;
    ApiClient *m_client;
    QVariantList m_lines, m_pending;
    QString m_error, m_lastActionError;
    qint64 m_lastSeq = 0;
    quint64 m_read = 0;
    bool m_loading = false;
};
