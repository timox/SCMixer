#include "WorkspaceSettings.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLockFile>
#include <QSettings>

namespace {
QString key(const QVariant &entry)
{
    return entry.toMap().value(QStringLiteral("nom")).toString().trimmed().toCaseFolded();
}

QVariant lookup(const QVariantList &entries, const QString &name)
{
    for (const auto &entry : entries)
        if (key(entry) == name)
            return entry;
    return {};
}
} // namespace

QString WorkspaceSettings::merge(const QUrl &location, const QVariantList &previous, const QVariantList &updated) const
{
    const QString file = location.toLocalFile();
    if (file.isEmpty() || !QDir().mkpath(QFileInfo(file).absolutePath()))
        return tr("Impossible d’ouvrir le dossier des espaces.");
    // This lock covers the read/merge/write transaction; QSettings has its own file lock during sync().
    QLockFile lock(file + QStringLiteral(".workspaces.lock"));
    if (!lock.tryLock(200))
        return tr("Une autre fenêtre enregistre les espaces. Réessayez.");

    QSettings settings(file, QSettings::IniFormat);
    settings.sync();
    const QString storageKey = QStringLiteral("Navigation/espaces");
    const QJsonDocument document = QJsonDocument::fromJson(settings.value(storageKey, "[]").toString().toUtf8());
    if (!document.isArray())
        return tr("Le fichier des espaces est illisible. La version sur disque a été conservée.");
    QVariantList current = document.array().toVariantList();
    const auto normalize = [](const QVariantList &entries) {
        return QJsonArray::fromVariantList(entries).toVariantList();
    };
    const QVariantList before = normalize(previous);
    const QVariantList after = normalize(updated);
    QStringList names;
    for (const auto &list : {before, after})
        for (const auto &entry : list)
            if (!names.contains(key(entry)))
                names.append(key(entry));
    for (const auto &name : names) {
        const auto oldEntry = lookup(before, name);
        const auto newEntry = lookup(after, name);
        const auto stored = lookup(current, name);
        if (oldEntry == newEntry || stored == newEntry)
            continue;
        if (stored != oldEntry)
            return tr("L’espace « %1 » a changé dans une autre fenêtre. Rechargez les espaces enregistrés.").arg(name);
        if (!newEntry.isValid())
            current.removeOne(stored);
        else if (stored.isValid())
            current[current.indexOf(stored)] = newEntry;
        else
            current.append(newEntry);
    }
    settings.setValue(
        storageKey,
        QString::fromUtf8(QJsonDocument(QJsonArray::fromVariantList(current)).toJson(QJsonDocument::Compact)));
    settings.sync();
    return settings.status() == QSettings::NoError ? QString() : tr("Impossible d’enregistrer les espaces.");
}
