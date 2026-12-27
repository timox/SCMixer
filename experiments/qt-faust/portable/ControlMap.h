// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// MIDI messages and OSC addresses of the controls of a maquette (layout.interface.control). The map is generated from the
// controls the surface shows; the maquette and the portable keep only what differs from it. The map travels as a
// readable JSON file (scmixer.controls.v1), exported, edited elsewhere and imported again.
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QObject>
#include <QRegularExpression>
#include <QSet>
#include <QStringList>
#include <cmath>
#include <functional>

namespace Mixer {
// One control of the surface: its value in the graph, and the travel of a controller over it.
struct Binding
{
    // Value of the graph (valueKey), and the name the map gives it: a step inserted before it does not change it.
    QString key, name;
    int strip = 0;
    QString lane, step, title, control;
    bool toggle = false;
    // Audio value for a position from 0 to 1, with the scale of the knob.
    std::function<float(double)> audio;
    // Shows the value written elsewhere.
    std::function<void()> refresh;
    // Current normalized position and the same mutation used by the visible command.
    std::function<double()> position;
    std::function<void(double)> apply;
};

struct MidiLink
{
    // cc, note or bend; channel from 1 to 16; absolute, toggle, momentary or relative.
    QString type, mode;
    int channel = 1, number = 0;
    bool operator==(const MidiLink &other) const
    {
        return type == other.type && mode == other.mode && channel == other.channel && number == other.number;
    }
    bool empty() const { return type.isEmpty(); }
    QString text() const
    {
        if (empty())
            return QStringLiteral("—");
        const auto what = type == "bend" ? QObject::tr("Pitch bend")
            : type == "note"             ? QObject::tr("Note %1").arg(number)
                                         : QObject::tr("CC %1").arg(number);
        return QObject::tr("%1 · canal %2").arg(what).arg(channel);
    }
    QJsonValue json() const
    {
        if (empty())
            return QJsonValue::Null;
        return QJsonObject{{"type", type}, {"channel", channel}, {"number", number}, {"mode", mode}};
    }
    // Null is a control without MIDI; nothing else than the four fields is accepted.
    static bool read(const QJsonValue &from, MidiLink &link)
    {
        link = {};
        if (from.isNull())
            return true;
        const auto row = from.toObject();
        auto whole = [&](const char *field, int least, int most) {
            const double v = row[QLatin1String(field)].toDouble(-1);
            return v == std::floor(v) && v >= least && v <= most;
        };
        const QStringList fields{"channel", "mode", "number", "type"};
        if (!from.isObject() || row.keys() != fields || !whole("channel", 1, 16) || !whole("number", 0, 127)
            || !QStringList{"cc", "note", "bend"}.contains(row["type"].toString())
            || !QStringList{"absolute", "toggle", "momentary", "relative"}.contains(row["mode"].toString())
            || (row["mode"] == "relative" && row["type"] != "cc") || (row["type"] == "bend" && row["number"] != 0))
            return false;
        link = {row["type"].toString(), row["mode"].toString(), row["channel"].toInt(), row["number"].toInt()};
        return true;
    }
};

struct ControlLink
{
    MidiLink midi;
    // Empty: the control has no address.
    QString osc;
    bool operator==(const ControlLink &other) const { return midi == other.midi && osc == other.osc; }
};

class ControlMap
{
    QList<Binding> list;
    QHash<QString, ControlLink> standard, chosen;

    // Part of an address: lower case letters, digits and dashes, whatever the name written by the user.
    static QString part(const QString &text)
    {
        QString plain;
        for (const auto letter : text.normalized(QString::NormalizationForm_KD).toLower()) {
            if ((letter >= 'a' && letter <= 'z') || (letter >= '0' && letter <= '9'))
                plain += letter;
            else if (letter.category() != QChar::Mark_NonSpacing && !plain.isEmpty() && !plain.endsWith('-'))
                plain += '-';
        }
        while (plain.endsWith('-'))
            plain.chop(1);
        return plain.isEmpty() ? QStringLiteral("x") : plain;
    }

public:
    static bool address(const QString &text)
    {
        static const QRegularExpression rule(QStringLiteral("^(/[A-Za-z0-9_.-]+)+$"));
        return text.size() <= 200 && rule.match(text).hasMatch() && !text.startsWith("/mx/");
    }
    ControlMap() = default;
    // One channel per strip, up to 16. The level takes CC 7, its usual number, then the others follow. Bank selection,
    // data entry, sustain, parameter numbers and channel mode messages keep their meaning.
    explicit ControlMap(QList<Binding> bindings)
        : list(std::move(bindings))
    {
        static const QSet<int> reserved{0, 6, 7, 32, 38, 64, 96, 97, 98, 99, 100, 101};
        QHash<int, int> channels, numbers, notes;
        QSet<QString> addresses;
        for (const auto &one : std::as_const(list)) {
            if (!channels.contains(one.strip))
                channels.insert(one.strip, int(channels.size()) + 1);
            const int channel = channels[one.strip];
            ControlLink link;
            if (channel <= 16) {
                if (one.toggle) {
                    int &next = notes.contains(one.strip) ? notes[one.strip] : notes[one.strip] = 36;
                    if (next <= 127)
                        link.midi = {"note", "toggle", channel, next++};
                } else if (level(one) && !numbers.contains(-1 - one.strip)) {
                    numbers.insert(-1 - one.strip, 7);
                    link.midi = {"cc", "absolute", channel, 7};
                } else {
                    int &next = numbers.contains(one.strip) ? numbers[one.strip] : numbers[one.strip] = 1;
                    while (reserved.contains(next))
                        ++next;
                    if (next < 120)
                        link.midi = {"cc", "absolute", channel, next++};
                }
            }
            const auto base = "/scmixer/" + part(one.lane) + "/" + part(one.step) + "/" + part(one.control);
            link.osc = base;
            for (int n = 2; addresses.contains(link.osc); ++n)
                link.osc = base + "-" + QString::number(n);
            addresses.insert(link.osc);
            standard.insert(one.name, link);
        }
    }
    static bool level(const Binding &one) { return one.control == "volume" || one.control == "mixVolume"; }
    const QList<Binding> &bindings() const { return list; }
    ControlLink at(const QString &name) const { return chosen.value(name, standard.value(name)); }
    bool changed(const QString &name) const { return chosen.contains(name); }
    void set(const QString &name, const ControlLink &link)
    {
        if (!standard.contains(name))
            return;
        if (link == standard[name])
            chosen.remove(name);
        else
            chosen.insert(name, link);
    }
    void automatic() { chosen.clear(); }
    // Settings that answer to the same message or address.
    QStringList sharing(const QString &name) const
    {
        const auto mine = at(name);
        QStringList names;
        for (const auto &one : list) {
            const auto other = at(one.name);
            const bool midi = !mine.midi.empty() && mine.midi.type == other.midi.type
                && mine.midi.channel == other.midi.channel && mine.midi.number == other.midi.number;
            if (one.name != name && (midi || (!mine.osc.isEmpty() && mine.osc == other.osc)))
                names << one.lane + " · " + one.title;
        }
        return names;
    }
    // Differences with the generated map, as the maquette stores them. A setting that is gone is left out.
    void read(const QJsonObject &from)
    {
        chosen.clear();
        for (auto it = from.begin(); it != from.end(); ++it) {
            const auto row = it.value().toObject();
            auto link = standard.value(it.key());
            if (row.contains("midi") && !MidiLink::read(row["midi"], link.midi))
                continue;
            if (row.contains("osc"))
                link.osc = row["osc"].toString();
            set(it.key(), link);
        }
    }
    QJsonObject differences() const
    {
        QJsonObject rows;
        for (auto it = chosen.begin(); it != chosen.end(); ++it) {
            const auto base = standard[it.key()];
            QJsonObject row;
            if (!(it->midi == base.midi))
                row["midi"] = it->midi.json();
            if (it->osc != base.osc)
                row["osc"] = it->osc;
            rows[it.key()] = row;
        }
        return rows;
    }
    // The whole map, for a file: names are there to be read, « id » finds the setting again.
    QByteArray file(const QString &model) const
    {
        QJsonArray rows;
        for (const auto &one : list) {
            const auto link = at(one.name);
            rows.append(QJsonObject{{"id", one.name},
                                    {"lane", one.lane},
                                    {"step", one.step},
                                    {"name", one.title},
                                    {"midi", link.midi.json()},
                                    {"osc", link.osc}});
        }
        return QJsonDocument(
                   QJsonObject{{"format", "scmixer.controls.v1"}, {"model", model}, {"controls", rows}})
            .toJson();
    }
    struct Import
    {
        QString error;
        int read = 0, unknown = 0;
    };
    // All or nothing: a line that cannot be read leaves the map as it was. Settings of another model are counted.
    Import import(const QByteArray &bytes)
    {
        Import result;
        const auto root = QJsonDocument::fromJson(bytes).object();
        if (root["format"] != "scmixer.controls.v1" || !root["controls"].isArray()) {
            result.error = QObject::tr("Ce fichier n’est pas une carte de contrôle SCMixer (scmixer.controls.v1).");
            return result;
        }
        auto next = *this;
        const auto rows = root["controls"].toArray();
        QSet<QString> seen;
        for (qsizetype i = 0; i < rows.size(); ++i) {
            const auto row = rows[i].toObject();
            const auto name = row["id"].toString();
            auto refuse = [&](const QString &why) {
                result = {};
                result.error = QObject::tr("Réglage %1 (%2) · %3 La carte n’a pas changé.")
                                   .arg(i + 1)
                                   .arg(row["name"].toString(name), why);
            };
            if (name.isEmpty() || seen.contains(name)) {
                refuse(QObject::tr("Identifiant « id » absent ou répété."));
                return result;
            }
            seen.insert(name);
            if (!standard.contains(name)) {
                ++result.unknown;
                continue;
            }
            auto link = at(name);
            if (row.contains("midi") && !MidiLink::read(row["midi"], link.midi)) {
                refuse(QObject::tr("Message MIDI invalide."));
                return result;
            }
            if (row.contains("osc")) {
                link.osc = row["osc"].toString();
                if (!row["osc"].isString() || (!link.osc.isEmpty() && !address(link.osc))) {
                    refuse(QObject::tr("Adresse OSC invalide."));
                    return result;
                }
            }
            next.set(name, link);
            ++result.read;
        }
        if (!result.read) {
            result.error = QObject::tr("Aucun réglage de cette carte n’existe dans la maquette.");
            return result;
        }
        *this = next;
        return result;
    }
};
} // namespace Mixer

