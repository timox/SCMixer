#include "SourceListModel.h"

#include <QSet>

namespace {
QString idOf(const QJsonObject &source)
{
    return source.value(QStringLiteral("id")).toString();
}
} // namespace

int SourceListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant SourceListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const Row &row = m_rows.at(index.row());
    switch (role) {
    case SourceIdRole:
        return idOf(row.source);
    case NameRole:
        return row.source.value("displayName").toString(row.source.value("name").toString());
    case InputsRole:
        return row.source.value("inputs").toArray().toVariantList();
    case WarningsRole:
        return row.source.value("warnings").toArray().toVariantList();
    case FileRole:
        // Source fichier : { path, playing, loop } ; absent pour une source TimoxVasio.
        return row.source.contains(QStringLiteral("file"))
            ? QVariant(row.source.value("file").toObject().toVariantMap())
            : QVariant();
    case FirstChannelRole:
        return row.source.value(QStringLiteral("firstChannel")).toInt();
    case WidthRole:
        return row.source.value(QStringLiteral("width")).toInt();
    case ProcessingRole:
        return row.source.value(QStringLiteral("processing")).toObject().toVariantMap();
    case PeakDbRole:
        return row.peakDb;
    case RmsDbRole:
        return row.rmsDb;
    default:
        return {};
    }
}

QHash<int, QByteArray> SourceListModel::roleNames() const
{
    return {{SourceIdRole, "sourceId"},
            {NameRole, "name"},
            {FirstChannelRole, "firstChannel"},
            {WidthRole, "width"},
            {InputsRole, "inputs"},
            {WarningsRole, "warnings"},
            {ProcessingRole, "processing"},
            {PeakDbRole, "peakDb"},
            {RmsDbRole, "rmsDb"},
            {FileRole, "file"}};
}

int SourceListModel::indexOf(const QString &id) const
{
    for (int i = 0; i < m_rows.size(); ++i)
        if (idOf(m_rows.at(i).source) == id)
            return i;
    return -1;
}

QVariantMap SourceListModel::get(int row) const
{
    if (row < 0 || row >= m_rows.size())
        return {};
    QVariantMap out = m_rows.at(row).source.toVariantMap();
    out.insert(QStringLiteral("peakDb"), m_rows.at(row).peakDb);
    out.insert(QStringLiteral("rmsDb"), m_rows.at(row).rmsDb);
    return out;
}

void SourceListModel::setSources(const QJsonArray &sources)
{
    const int before = int(m_rows.size());
    bool changed = false;
    QSet<QString> wanted;
    for (const QJsonValue &v : sources)
        wanted.insert(idOf(v.toObject()));

    // 1. Retrait des sources disparues (de la fin vers le début).
    for (int i = int(m_rows.size()) - 1; i >= 0; --i) {
        if (!wanted.contains(idOf(m_rows.at(i).source))) {
            changed = true;
            beginRemoveRows({}, i, i);
            m_rows.removeAt(i);
            endRemoveRows();
        }
    }
    // 2. Ordre de l'API, ajouts et mises à jour, ligne par ligne.
    for (int i = 0; i < sources.size(); ++i) {
        const QJsonObject source = sources.at(i).toObject();
        const int at = indexOf(idOf(source));
        if (at < 0) {
            changed = true;
            beginInsertRows({}, i, i);
            m_rows.insert(i, Row{source});
            endInsertRows();
            continue;
        }
        if (at != i) {
            changed = true;
            beginMoveRows({}, at, at, {}, i);
            m_rows.move(at, i);
            endMoveRows();
        }
        if (m_rows.at(i).source != source) {
            changed = true;
            m_rows[i].source = source;
            emit dataChanged(
                index(i), index(i),
                {NameRole, FirstChannelRole, WidthRole, ProcessingRole, InputsRole, WarningsRole, FileRole});
        }
    }
    if (m_rows.size() != before)
        emit countChanged();
    if (changed)
        emit configurationChanged();
}

void SourceListModel::setMeter(const QString &id, double peakDb, double rmsDb)
{
    const int i = indexOf(id);
    if (i < 0)
        return;
    m_rows[i].peakDb = peakDb;
    m_rows[i].rmsDb = rmsDb;
    emit dataChanged(index(i), index(i), {PeakDbRole, RmsDbRole});
}
