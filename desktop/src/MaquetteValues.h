#pragma once
#include "../../experiments/qt-faust/portable/MixerSurface.h"
#include <optional>

// Values chosen for the frozen settings (interface.values), by catalog key and in the unit of the SynthDef control.
// The engine writes them in the exported graph (engine/src/session/portable-values.js); the editor shows them with
// the same rule, on a copy of the graph.
namespace MaquetteValues {
struct Place
{
    QString key;
    // The step is active, or the Cue send open, when the value stored in the graph is 0.
    bool inverted = false;
};
inline QList<Place> placesOf(const QJsonObject &graph, const QString &setting)
{
    QList<Place> places;
    const auto lanes = graph["lanes"].toArray();
    QString cue;
    for (const QJsonValue lane : lanes)
        if (lane["outputId"] == "cue")
            cue = lane["id"].toString();
    for (const auto &item : lanes) {
        const auto lane = item.toObject();
        const auto id = lane["id"].toString();
        const auto ops = lane["ops"].toArray();
        for (int i = 0; i < ops.size(); ++i) {
            const auto op = ops.at(i).toObject();
            const auto family = op["family"].toString();
            if (family.isEmpty() || !setting.startsWith(family + "."))
                continue;
            const auto name = setting.mid(family.size() + 1);
            if (name == "active" && op["inserted"].toBool()) {
                places << Place{Mixer::valueKey(id, i, "@bypass"), true};
                continue;
            }
            for (const QJsonValue control : op["controls"].toArray())
                if (control["control"] == name)
                    places << Place{Mixer::valueKey(id, i, name)};
            if (name == "mute" && (family == "mix" || family == "output.mix"))
                places << Place{id + ":@mute"};
        }
        const auto sends = lane["destinations"].toArray();
        for (int i = 0; setting == "mix.cue" && lane["kind"] == "source" && i < sends.size(); ++i)
            if (!cue.isEmpty() && sends.at(i)["lane"] == cue)
                places << Place{Mixer::sendKey(id, i, "mute"), true};
        if (setting == "band.level")
            for (const QJsonValue band : lane["bands"].toArray())
                places << Place{Mixer::valueKey(id, band["gain"]["op"].toInt(), band["gain"]["control"].toString())};
    }
    return places;
}
// Reverse of Mixer::graphValue, for the keys above.
inline void write(QJsonObject &graph, const QString &key, double value)
{
    const auto parts = key.split(':');
    auto lanes = graph["lanes"].toArray();
    for (qsizetype l = 0; l < lanes.size(); ++l) {
        auto lane = lanes.at(l).toObject();
        if (lane["id"] != parts.first())
            continue;
        if (parts.size() == 2) {
            lane["mute"] = value != 0;
        } else if (parts[1].startsWith("send")) {
            auto sends = lane["destinations"].toArray();
            const int at = parts[1].mid(4).toInt();
            auto send = sends.at(at).toObject();
            send["mute"] = value != 0;
            sends[at] = send;
            lane["destinations"] = sends;
        } else {
            auto ops = lane["ops"].toArray();
            const int at = parts[1].toInt();
            auto op = ops.at(at).toObject();
            if (parts[2] == "@bypass") {
                op["bypass"] = value != 0;
            } else {
                auto args = op["args"].toObject();
                args[parts[2]] = value;
                op["args"] = args;
            }
            ops[at] = op;
            lane["ops"] = ops;
        }
        lanes[l] = lane;
        break;
    }
    graph["lanes"] = lanes;
}
inline QJsonObject applied(QJsonObject graph, const QJsonObject &values)
{
    const auto model = graph;
    for (auto it = values.begin(); it != values.end(); ++it)
        for (const auto &place : placesOf(model, it.key()))
            write(graph, place.key, place.inverted ? 1 - it->toDouble() : it->toDouble());
    return graph;
}

// How a setting is shown: the control described by the engine and the arguments of the first step that has it.
struct Setting
{
    bool boolean = true;
    QJsonObject control, args;
    Mixer::Surface::Conversion conversion() const { return Mixer::Surface::conversionOf(control, args); }
};
inline Setting describe(const QJsonObject &graph, const QString &setting)
{
    if (setting == "band.level")
        return {false, {{"min", 0}, {"max", 4}, {"display", "db"}}, {}};
    for (const QJsonValue lane : graph["lanes"].toArray())
        for (const QJsonValue op : lane["ops"].toArray()) {
            const auto family = op["family"].toString();
            if (family.isEmpty() || !setting.startsWith(family + "."))
                continue;
            for (const QJsonValue control : op["controls"].toArray())
                if (family + "." + control["control"].toString() == setting)
                    return {control["type"] == "boolean", control.toObject(), op["args"].toObject()};
        }
    return {};
}
// Value stored for a setting in the first place that holds it, seen as the user names it (active, not bypassed).
inline double valueOf(const QJsonObject &graph, const QString &setting)
{
    const auto places = placesOf(graph, setting);
    double value = 0;
    for (const auto &place : places) {
        const double found = Mixer::graphValue(graph, place.key);
        if (setting != "mix.mute")
            return place.inverted ? 1 - found : found;
        // One switch for the mute of the Mix and the one of its lane.
        value = std::max(value, found);
    }
    return value;
}
// Number typed in the unit shown, or nothing. A comma from a French keypad is understood.
inline std::optional<double> parse(QString text, const Mixer::Scale &scale)
{
    text = text.trimmed().replace(',', '.').replace(QChar(0x2212), '-');
    if (!scale.unit.isEmpty() && text.endsWith(scale.unit, Qt::CaseInsensitive))
        text.chop(scale.unit.size());
    text.remove(QChar(0x202f)).remove(' ');
    if (scale.infiniteAtMin && (text == "-∞" || text.compare("-inf", Qt::CaseInsensitive) == 0))
        return scale.min;
    bool ok = false;
    const double value = text.toDouble(&ok);
    const double slack = 1e-6 * std::max(1., std::abs(scale.max));
    if (!ok || !std::isfinite(value) || value < scale.min - slack || value > scale.max + slack)
        return {};
    return std::clamp(value, scale.min, scale.max);
}
// Text of the field: every digit that matters, where the controls round theirs.
inline QString typed(double value, const Mixer::Scale &scale)
{
    if (scale.infiniteAtMin && value <= scale.min)
        return QStringLiteral("−∞");
    return QString::number(value, 'g', 6).replace('-', QChar(0x2212));
}
} // namespace MaquetteValues
