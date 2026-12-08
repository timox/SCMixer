#include "EngineLog.h"
#include <QDateTime>
#include <utility>

EngineLog::EngineLog(ApiClient *client, QObject *parent)
    : QAbstractListModel(parent)
    , m_client(client)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (m_client->isConnected()) {
            refresh();
        } else {
            ++m_read;
            m_loading = false;
            m_pending.clear();
            emit statusChanged();
        }
    });
    connect(client, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &line) {
        if (type != "engineLog" || !m_client->isConnected())
            return;
        if (m_loading || !m_error.isEmpty()) {
            if (m_pending.size() == Capacity)
                m_pending.removeFirst();
            m_pending.append(line.toVariantMap());
        } else {
            append({line.toVariantMap()});
        }
    });
}

int EngineLog::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_lines.size());
}

QHash<int, QByteArray> EngineLog::roleNames() const
{
    return {{Seq, "seq"}, {Time, "time"}, {Stream, "stream"}, {Message, "message"}};
}

QVariant EngineLog::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid | CheckIndexOption::ParentIsInvalid))
        return {};
    const auto line = m_lines.at(index.row()).toMap();
    switch (role) {
    case Seq:
        return line.value("seq");
    case Time:
        return line.value("time");
    case Stream:
        return line.value("stream");
    case Message:
        return line.value("text");
    default:
        return {};
    }
}

void EngineLog::append(const QVariantList &lines)
{
    QVariantList added;
    for (const auto &line : lines) {
        const auto seq = line.toMap().value("seq").toLongLong();
        if (seq > m_lastSeq) {
            added.append(line);
            m_lastSeq = seq;
        }
    }
    insertLines(std::move(added));
}

void EngineLog::reportError(const QString &message)
{
    if (message.isEmpty())
        return;
    m_lastActionError = message;
    insertLines({QVariantMap{{"seq", 0},
                             {"time", QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs)},
                             {"stream", "error"},
                             {"text", message}}});
    emit lastActionErrorChanged();
}

void EngineLog::insertLines(QVariantList added)
{
    if (added.isEmpty())
        return;
    if (added.size() > Capacity)
        added = added.mid(added.size() - Capacity);
    const int excess = rowCount() + int(added.size()) - Capacity;
    if (excess > 0) {
        beginRemoveRows({}, 0, excess - 1);
        m_lines.remove(0, excess);
        endRemoveRows();
    }
    beginInsertRows({}, rowCount(), rowCount() + int(added.size()) - 1);
    m_lines.append(added);
    endInsertRows();
}

void EngineLog::refresh()
{
    if (!m_client->isConnected() || m_loading)
        return;
    m_loading = true;
    m_error.clear();
    emit statusChanged();
    auto route = ApiRoutes::getEngineLog();
    route.path += "?after=" + QString::number(m_lastSeq);
    m_client->request(route, this, [this, read = ++m_read](const auto &result) {
        if (read != m_read)
            return;
        m_loading = false;
        const auto snapshot = result.body.toMap();
        if (!result.code.isEmpty()) {
            m_error = result.message;
        } else if (snapshot.value("lastSeq").toLongLong() < m_lastSeq) {
            beginResetModel();
            // The server cursor restarts with Node; desktop notifications belong to this UI session.
            m_lines.removeIf([](const QVariant &line) { return line.toMap().value("seq").toLongLong() > 0; });
            m_lastSeq = 0;
            endResetModel();
            refresh();
            return;
        } else {
            append(snapshot.value("lines").toList());
        }
        if (result.code.isEmpty())
            append(std::exchange(m_pending, {}));
        emit statusChanged();
    });
}
