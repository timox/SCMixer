#include "ProbeLog.h"
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>

void ProbeLog::report(const QString &text)
{
    message = text;
    emit changed();
}

bool ProbeLog::write(QJsonObject line)
{
    line.insert("ms", clock.elapsed());
    const auto bytes = QJsonDocument(line).toJson(QJsonDocument::Compact) + '\n';
    if (file.write(bytes) == bytes.size())
        return true;
    const auto error = file.errorString();
    timer.stop();
    file.close();
    report(tr("Mesures interrompues · %1 · %2").arg(file.fileName(), error));
    return false;
}

bool ProbeLog::start(const QUrl &url, int seconds, const QVariantMap &points, const QVariantList &bands)
{
    if (active())
        return false;
    if (!url.isLocalFile() || points.isEmpty() || seconds < 0 || seconds > 2147483) {
        report(tr("Choisissez un nouveau fichier local, une durée valide et une sonde visible."));
        return false;
    }
    file.setFileName(url.toLocalFile());
    if (!file.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
        report(tr("Création impossible · %1 · %2").arg(file.fileName(), file.errorString()));
        return false;
    }
    count = 0;
    keys = points.keys();
    clock.start();
    duration = qint64(seconds) * 1000;
    if (!write({{"format", "scmixer.probes.v1"},
                {"utc", QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs)},
                {"points", QJsonObject::fromVariantMap(points)},
                {"bandsHz", QJsonArray::fromVariantList(bands)},
                {"durationMs", duration}}))
        return false;
    if (duration) {
        timer.setSingleShot(true);
        timer.setTimerType(Qt::PreciseTimer);
        timer.start(int(duration));
    }
    report(tr("Enregistrement des mesures · %1").arg(file.fileName()));
    return true;
}

void ProbeLog::receive(const QString &type, const QJsonObject &data)
{
    if (!active())
        return;
    if (duration && clock.elapsed() >= duration) {
        finish(tr("Durée atteinte"));
        return;
    }
    if (type == "laneSpectrum" && keys.contains(data.value("point").toString())) {
        if (write({{"type", type}, {"data", data}}))
            ++count;
    } else if (type == "laneSpectrumPlacement" || type == "lanes.changed") {
        write({{"type", type}, {"data", data}});
    }
}

void ProbeLog::finish(const QString &reason)
{
    if (!active())
        return;
    timer.stop();
    if (!write({{"end", reason}, {"frames", count}}))
        return;
    const bool ok = file.flush();
    const auto error = file.errorString();
    file.close();
    report(ok ? tr("%1 · %2 trames · %3").arg(reason).arg(count).arg(file.fileName())
              : tr("Fichier incomplet · %1 · %2").arg(file.fileName(), error));
}
