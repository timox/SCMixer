#include "ProbeLog.h"
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QThreadPool>
#include <QPromise>
#include <QFileInfo>
#include <cmath>
#include <QSet>
#include <utility>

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
    } else if (type == "engineRuntimeChanged") {
        QJsonObject fields;
        for (auto k :
             {"cpuPeak", "sampleRateActual", "sampleRateRequested", "blockSize", "scsynthReplyAgeMs", "latencyMs"})
            if (data.contains(k))
                fields.insert(k, data[k]);
        write({{"type", type}, {"data", fields}});
    } else if (type == "outputClip" || type == "laneGainReduction") {
        write({{"type", type}, {"data", data}});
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

void ProbeLog::analyze(const QUrl &url, double first, double last)
{
    run([path = url.toLocalFile(), first, last] {
        return path + "\n"
            + QString("Intervalle (s) [%1, %2[\n")
                  .arg(first)
                  .arg(last < 0 ? QStringLiteral("fin") : QString::number(last))
            + ProbeLog::summarize(path, first, last);
    });
}
void ProbeLog::analyzeWave(const QVariantMap &options)
{
    run([options] { return wave(options); });
}
void ProbeLog::run(std::function<QString()> task)
{
    if (busy())
        return;
    analyzing = true;
    result.clear();
    emit analysisChanged();
    QPromise<QString> job;
    watcher.setFuture(job.future());
    QThreadPool::globalInstance()->start([job = std::move(job), task = std::move(task)]() mutable {
        job.start();
        job.addResult(task());
        job.finish();
    });
}

namespace {
struct Summary
{
    struct Range
    {
        double low = 0, high = 0;
        qint64 at = 0, n = 0;
        void add(double v, qint64 ms)
        {
            if (!n || v > high) {
                high = v;
                at = ms;
            }
            if (!n || v < low)
                low = v;
            ++n;
        }
    };
    qint64 n = 0, clips = 0, overs = 0, series = 0, negative = 0, invalid = 0, lastMs = 0, firstClip = -1;
    bool hot = false;
    QMap<QString, Range> ranges;
    void read(const QJsonObject &d, qint64 ms)
    {
        if (n)
            ranges["Intervalle de réception (ms)"].add(ms - lastMs, ms);
        lastMs = ms;
        ++n;
        bool clip = d["peakDb"].toDouble(-120) >= 0;
        if (clip && firstClip < 0)
            firstClip = ms;
        series += clip && !hot;
        hot = clip;
        clips += clip;
        overs += d["truePeakDbtp"].toDouble(-120) > 0;
        negative += d["correlation"].toDouble() < 0;
        invalid += d["invalidSignal"].toBool();
        for (auto key : {"peakDb", "truePeakDbtp", "rmsDb", "crestDb", "momentaryLufs", "shortLufs", "integratedLufs",
                         "loudnessRangeLu", "dcOffset", "correlation", "cpuPeak", "sampleRateActual",
                         "sampleRateRequested", "blockSize", "scsynthReplyAgeMs", "latencyMs", "reductionDb"})
            if (d[key].isDouble())
                ranges[key].add(d[key].toDouble(), ms);
        if (d["peakDb"].isDouble() && d["integratedLufs"].isDouble() && d["integratedLufs"].toDouble() > -120
            && d["truePeakDbtp"].isDouble())
            ranges["TP − LUFS I (dB, par trame)"].add(d["truePeakDbtp"].toDouble() - d["integratedLufs"].toDouble(),
                                                      ms);
        if (d["stereoRms"].isArray()) {
            const auto v = d["stereoRms"].toArray();
            if (v.size() == 2 && v[0].toDouble() > 0 && v[1].toDouble() > 0)
                ranges["Balance D/G (dB)"].add(20 * std::log10(v[1].toDouble() / v[0].toDouble()), ms);
        }
    }
};
// L'ordre vient de la carte au début de la prise, jamais de l'ordre des messages OSC.
struct Quality
{
    struct Reading
    {
        qint64 ms = -1;
        QJsonObject data;
    };
    QMap<QString, Reading> recent;
    QMap<QString, QString> upstream;
    QSet<QString> changed;
    QMap<QString, Summary::Range> differences;
    QSet<QString> incompatible;
    QStringList timeline;
    qint64 incidents = 0;
    static constexpr int limit = 100;

    explicit Quality(const QJsonObject &points)
    {
        QMap<QString, QMap<int, QString>> chains;
        for (auto it = points.begin(); it != points.end(); ++it) {
            const int order = it.value().toObject()["order"].toInt(-1);
            if (order < 0 || !it.key().contains('@'))
                continue;
            const QString group = it.key().section('@', 0, 0) + "#" + it.key().section('#', 1) + "/"
                + it.value().toObject()["io"].toString();
            chains[group][order] = it.key();
        }
        for (const auto &chain : std::as_const(chains)) {
            QString previous;
            for (const auto &id : chain) {
                if (!previous.isEmpty())
                    upstream[id] = previous;
                previous = id;
            }
        }
    }

    static QString label(const QJsonObject &points, const QString &id)
    {
        const auto meta = points[id].toObject();
        const int order = meta["order"].toInt(-1);
        return meta["lane"].toString() + " · " + (order > 0 ? QString("après %1 · ").arg(order) : QString())
            + meta["position"].toString() + " [" + id + "]"
            + (meta.contains("io") ? " · " + meta["io"].toString() : QString());
    }

    void read(const QJsonObject &points, const QString &id, const QJsonObject &data, qint64 ms)
    {
        const Reading prev = recent.value(id);
        recent[id] = {ms, data};
        const auto &old = prev.data;
        const auto meta = points[id].toObject();
        const int expected = meta["measuredWidth"].toInt();
        const int actual = data["channelRmsDb"].isArray() ? data["channelRmsDb"].toArray().size()
            : data["stereoRms"].isArray()                 ? 2
                                                          : 0;
        QStringList flags;
        if (expected && actual && actual != expected && !incompatible.contains(id)) {
            flags << QString("Format modifié · %1 canaux attendus, %2 reçus").arg(expected).arg(actual);
            incompatible.insert(id);
        }
        bool stale = changed.contains(id.section('@', 0, 0));
        for (const auto parent : meta["parents"].toArray())
            stale |= changed.contains(parent.toString());
        const auto before = upstream.value(id);
        const auto a = recent.value(before);
        const bool compatible = !stale && !incompatible.contains(id) && !incompatible.contains(before);
        const bool paired = compatible && prev.ms >= 0 && a.ms > prev.ms;
        if (paired && a.data["rmsDb"].toDouble(-120) > -120 && data["rmsDb"].toDouble(-120) > -120)
            differences[id].add(data["rmsDb"].toDouble() - a.data["rmsDb"].toDouble(), ms);
        if (data["peakDb"].toDouble(-120) >= 0 && old["peakDb"].toDouble(-120) < 0)
            flags << QString("CLIP %1 dBFS").arg(data["peakDb"].toDouble(), 0, 'f', 2);
        if (data["truePeakDbtp"].toDouble() > 0 && old["truePeakDbtp"].toDouble() <= 0)
            flags << QString("TP estimé %1 dBTP").arg(data["truePeakDbtp"].toDouble(), 0, 'f', 2);
        if (data["correlation"].toDouble() < 0 && old["correlation"].toDouble() >= 0)
            flags << QString("Corrélation %1 · écouter en mono").arg(data["correlation"].toDouble(), 0, 'f', 3);
        if (data["invalidSignal"].toBool() && !old["invalidSignal"].toBool())
            flags << "Signal invalide · indicateur mémorisé";
        if (flags.isEmpty())
            return;
        ++incidents;
        if (incidents > limit)
            return;
        timeline << QString("%1 ms · ").arg(ms) + flags.join(" / ") + " · " + label(points, id);
        if (!compatible) {
            timeline << "   Chaîne modifiée · position ou format initial à vérifier.";
            return;
        }
        if (before.isEmpty())
            return;
        if (!paired || !a.data["peakDb"].isDouble() || !data["peakDb"].isDouble()) {
            timeline << "   Comparaison indisponible · pas de crêtes appariées entre deux réceptions.";
            return;
        }
        const double peak = a.data["peakDb"].toDouble();
        const double downstream = data["peakDb"].toDouble();
        timeline << QString("   Amont à %1 ms · %2 → %3 dBFS (écart %4 dB) · ")
                        .arg(a.ms)
                        .arg(peak, 0, 'f', 2)
                        .arg(downstream, 0, 'f', 2)
                        .arg(downstream - peak, 0, 'f', 2)
                + label(points, before);
        if (downstream >= 0)
            timeline << (peak >= 0 ? "   CLIP déjà observé en amont."
                                   : "   CLIP absent de cette fenêtre amont. Vérifier le tronçon entre les sondes.");
    }

    QStringList report(const QJsonObject &points, const QMap<QString, Summary> &stats) const
    {
        QStringList lines{"\nBilan de qualité · chronologie",
                          "Heures de réception depuis le départ. Fenêtres non synchronisées. Un dépassement indique un "
                          "risque, sans prouver une distorsion."};
        if (!changed.isEmpty())
            lines << "Routage ou réglages modifiés. Les noms et positions sont ceux du début de la prise.";
        if (upstream.isEmpty())
            lines << "Pour comparer, enregistrer deux points du même couloir sur les mêmes canaux avec une version qui "
                     "conserve leur ordre.";
        int covered = 0;
        for (auto it = points.begin(); it != points.end(); ++it) {
            auto s = stats.constFind(it.key());
            if (s == stats.cend() || !s->ranges.contains("peakDb"))
                lines << "Crête indisponible · " + label(points, it.key());
            else
                ++covered;
        }
        if (!incidents && covered)
            lines << "Aucune alerte observée sur les mesures disponibles.";
        if (incidents)
            lines << QString("%1 fenêtres de début d’alerte dans la sélection (première observation comprise).")
                         .arg(incidents);
        if (incidents > limit)
            lines << QString("Les %1 premières sont affichées. Réduire la période pour voir les suivantes.").arg(limit);
        lines << timeline;
        for (auto it = upstream.begin(); it != upstream.end(); ++it) {
            const auto delta = differences.value(it.key());
            lines << "\n" + label(points, it.value()) + " → " + label(points, it.key());
            if (!delta.n)
                lines << "Écart RMS indisponible · aucune paire de fenêtres mesurables.";
            else
                lines << QString("Écart RMS aval − amont · %1 à %2 dB · maximum à %3 ms · %4 comparaisons")
                             .arg(delta.low, 0, 'f', 2)
                             .arg(delta.high, 0, 'f', 2)
                             .arg(delta.at)
                             .arg(delta.n);
        }
        lines << "\nDétail des mesures";
        return lines;
    }
};
} // namespace
QString ProbeLog::summarize(const QString &path, double first, double last)
{
    if (!std::isfinite(first) || !std::isfinite(last) || first < 0 || (last != -1 && last <= first))
        return tr("Intervalle invalide.");
    QFile input(path);
    if (!QFileInfo(path).isFile() || !input.open(QIODevice::ReadOnly))
        return tr("Lecture impossible · %1").arg(input.errorString());
    const auto header = QJsonDocument::fromJson(input.readLine(1048576)).object();
    if (header["format"] != "scmixer.probes.v1")
        return tr("Format de journal inconnu.");
    const auto points = header["points"].toObject();
    Quality quality(points);
    QMap<QString, Summary> stats;
    QStringList events;
    qint64 lines = 1, total = 0, changes = 0, prev = -1;
    bool complete = false;
    while (!input.atEnd()) {
        ++lines;
        const auto row = QJsonDocument::fromJson(input.readLine(1048576)).object();
        const qint64 ms = row["ms"].toInteger(-1);
        if (ms < 0 || ms < prev || complete || row.isEmpty())
            return tr("Journal invalide à la ligne %1.").arg(lines);
        prev = ms;
        if (row.contains("end")) {
            if (row["frames"].toInteger(-1) != total)
                return tr("Nombre de trames incohérent.");
            complete = true;
            continue;
        }
        const auto data = row["data"].toObject();
        auto type = row["type"].toString();
        if (type == "laneSpectrum")
            ++total;
        if (type == "lanes.changed" && (last < 0 || ms < last * 1000))
            quality.changed.insert(data["laneId"].toString());
        if (ms < first * 1000 || (last >= 0 && ms >= last * 1000))
            continue;
        if (type == "laneSpectrum") {
            auto id = data["point"].toString();
            if (!points.contains(id))
                return tr("Point inconnu à la ligne %1.").arg(lines);
            quality.read(points, id, data, ms);
            stats[id].read(data, ms);
        } else if (type == "engineRuntimeChanged")
            stats["Moteur"].read(data, ms);
        else if (type == "laneGainReduction")
            stats[tr("Réduction · %1 / %2").arg(data["target"].toString()).arg(data["band"].toInt())].read(data, ms);
        else if (type == "lanes.changed" || type == "outputClip") {
            ++changes;
            if (events.size() < 20)
                events << tr("%1 ms · %2 · %3").arg(ms).arg(type, data["laneId"].toString(data["output"].toString()));
        }
    }
    if (input.error() != QFile::NoError)
        return input.errorString();
    QStringList out{
        header["utc"].toString(), complete ? tr("Journal complet") : tr("Journal incomplet · fin absente"),
        tr("Fin du journal · %1 ms · événements dans la sélection · %2 (20 premiers affichés)").arg(prev).arg(changes)};
    if (stats.isEmpty())
        out << tr("Aucune mesure dans cette période.");
    out << quality.report(points, stats) << events;
    for (auto it = stats.cbegin(); it != stats.cend(); ++it) {
        const auto &s = it.value();
        const auto meta = points[it.key()].toObject();
        out << tr("\n%1 %2 · %3 · %4 trames")
                   .arg(meta["lane"].toString(), meta["position"].toString(), it.key())
                   .arg(s.n);
        if (points.contains(it.key())) {
            out << tr("CLIP %1 / %2 · %3 séries · TP > 0 %4 / %5")
                       .arg(s.clips)
                       .arg(s.ranges["peakDb"].n)
                       .arg(s.series)
                       .arg(s.overs)
                       .arg(s.ranges["truePeakDbtp"].n);
            if (s.firstClip >= 0)
                out << tr("Premier dépassement à %1 ms").arg(s.firstClip);
            out << tr("Corrélation négative · %1 fenêtres · alerte de signal invalide présente sur %2 trames")
                       .arg(s.negative)
                       .arg(s.invalid);
        }
        for (auto r = s.ranges.cbegin(); r != s.ranges.cend(); ++r)
            out << tr("%1 · %2 à %3 · max à %4 ms")
                       .arg(r.key())
                       .arg(r->low, 0, 'g', 6)
                       .arg(r->high, 0, 'g', 6)
                       .arg(r->at);
    }
    return out.join('\n');
}
