#pragma once

#include <QObject>
#include <QSettings>
#include <QUrl>
#include <QVariantMap>

class NotesStore : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;

    Q_INVOKABLE QString key(const QVariantMap &ref) const
    {
        // Keep the installed dsp-notes.ini namespace, shared across targets of the same stage and model.
        const auto scope = ref.value("scope").toString();
        const auto stage = ref.value("stage").toString();
        QString prefix;
        if (scope == "source")
            prefix = "/api/sources/processing/";
        else if (scope == "output")
            prefix = "/api/outputs/";
        else if (scope == "insert")
            prefix = "/api/sources/";
        else if (scope == "synthdef")
            prefix = "/synthdefs/";
        const auto section = prefix.isEmpty() ? QString() : prefix + stage;
        return QString::fromLatin1(QUrl::toPercentEncoding(section + "|" + ref.value("model").toString(), "!~*'()"));
    }

    Q_INVOKABLE QString read(const QUrl &location, const QVariantMap &ref) const
    {
        QSettings settings(location.toLocalFile(), QSettings::IniFormat);
        return settings.value("DSP/" + key(ref)).toString();
    }

    Q_INVOKABLE bool write(const QUrl &location, const QVariantMap &ref, const QString &note)
    {
        QSettings settings(location.toLocalFile(), QSettings::IniFormat);
        const auto id = key(ref);
        settings.setValue("DSP/" + id, note);
        settings.sync();
        if (settings.status() != QSettings::NoError)
            return false;
        emit changed(location, id);
        return true;
    }
signals:
    void changed(const QUrl &location, const QString &key);
};
