#pragma once

#include <QDateTime>
#include <QSortFilterProxyModel>

class JournalFilter : public QSortFilterProxyModel
{
    Q_OBJECT
    Q_PROPERTY(QString stream READ stream WRITE setStream NOTIFY filterChanged)
    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY filterChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
    explicit JournalFilter(QObject *parent = nullptr)
        : QSortFilterProxyModel(parent)
    {
        connect(this, &QAbstractItemModel::rowsInserted, this, &JournalFilter::countChanged);
        connect(this, &QAbstractItemModel::rowsRemoved, this, &JournalFilter::countChanged);
        connect(this, &QAbstractItemModel::modelReset, this, &JournalFilter::countChanged);
    }
    int count() const { return rowCount(); }
    QString stream() const { return m_stream; }
    QString query() const { return m_query; }
    void setStream(const QString &value) { setFilter(m_stream, value); }
    void setQuery(const QString &value) { setFilter(m_query, value.trimmed()); }
    Q_INVOKABLE int lastMessageRow(const QString &message) const
    {
        const auto role = roleNames().key("message");
        for (int i = rowCount() - 1; i >= 0; --i)
            if (index(i, 0).data(role).toString().contains(message))
                return i;
        return -1;
    }
    Q_INVOKABLE QString lines() const
    {
        QStringList result;
        const auto roles = roleNames();
        for (int i = 0; i < rowCount(); ++i) {
            const auto idx = index(i, 0);
            const auto time = QDateTime::fromString(idx.data(roles.key("time")).toString(), Qt::ISODateWithMs);
            result << time.toLocalTime().toString("HH:mm:ss.zzz") + "  " + idx.data(roles.key("stream")).toString()
                    + "  " + idx.data(roles.key("message")).toString();
        }
        return result.join('\n');
    }
signals:
    void countChanged();
    void filterChanged();

protected:
    bool filterAcceptsRow(int row, const QModelIndex &parent) const override
    {
        const auto index = sourceModel()->index(row, 0, parent);
        const auto roles = sourceModel()->roleNames();
        const auto stream = index.data(roles.key("stream")).toString();
        if (m_stream == "errors") {
            if (stream != "stderr" && stream != "error")
                return false;
        } else if (!m_stream.isEmpty() && stream != m_stream)
            return false;
        return m_query.isEmpty() || index.data(roles.key("message")).toString().contains(m_query, Qt::CaseInsensitive);
    }

private:
    void setFilter(QString &field, const QString &value)
    {
        if (field == value)
            return;
#if QT_VERSION >= QT_VERSION_CHECK(6, 10, 0)
        beginFilterChange();
        field = value;
        endFilterChange(Direction::Rows);
#else
        field = value;
        invalidateRowsFilter();
#endif
        emit filterChanged();
    }
    QString m_stream, m_query;
};
