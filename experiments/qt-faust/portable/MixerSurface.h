// SPDX-License-Identifier: GPL-3.0-or-later
// Portable mixer surface built from prefabricated bricks and the exported graph (scmixer.graph.v1): one strip per
// lane, one panel per processing step, with the controls described by the engine. The layout (layout.interface)
// chooses the brick variants, the tab of each family and the settings kept as constants. Values are bound by key
// (see valueKey), so the same surface drives the compiled console and SCMixer's preview.
#pragma once
#include "Bricks.h"
#include "ControlPanel.h"
#include "FilePlayer.h"
#include "LinkPlayer.h"
#include "Eq.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QtWidgets>
#include <atomic>
#include <cmath>
#include <functional>
#include <limits>
#include <map>
#include <memory>
#include <stdexcept>

namespace Mixer {
inline QString style()
{
    return QStringLiteral(
        "QWidget{background:#11191e;color:#dce7ed;font:12px 'Segoe UI'}"
        "QGroupBox{border:1px solid #354550;border-top:3px solid #8fd3dc;margin-top:8px;padding-top:23px;"
        "background:#1b242b;font-weight:bold}QGroupBox::title{top:9px;left:8px}"
        "QGroupBox[output=true]{border-top:3px solid #65cf9a}"
        "QFrame[brickPanel=true]{border:1px solid #354550;border-radius:4px;background:#161f25}"
        "QFrame[brickPanel=true] QWidget{background:transparent}"
        "QLabel{background:transparent}"
        "QPushButton,QComboBox,QToolButton{background:#283641;border:1px solid #51616c;border-radius:5px;padding:4px}"
        "QPushButton:checked,QToolButton:checked{background:#8fd3dc;color:#0c1419}"
        "QScrollBar{background:#161f25;border:none;margin:0}"
        "QScrollBar:vertical{width:12px}QScrollBar:horizontal{height:12px}"
        "QScrollBar::handle{background:#516775;border-radius:4px}"
        "QScrollBar::handle:vertical{min-height:28px;margin:2px}"
        "QScrollBar::handle:horizontal{min-width:28px;margin:2px}"
        "QScrollBar::handle:hover,QScrollBar::handle:pressed{background:#8fd3dc}"
        "QScrollBar::add-line,QScrollBar::sub-line{width:0;height:0;border:none;background:transparent}"
        "QScrollBar::add-page,QScrollBar::sub-page{background:transparent}"
        "QSlider::groove:horizontal{height:4px;background:#354550;border-radius:2px}"
        "QSlider::sub-page:horizontal{background:#8fd3dc;border-radius:2px}"
        "QSlider::handle:horizontal{width:12px;margin:-4px 0;border-radius:6px;background:#dce7ed}"
        "QSlider::handle:horizontal:disabled{background:#51616c}"
        "QPushButton:disabled{color:#879299}QTabBar::tab{padding:4px 10px;background:#1b242b}"
        "QTabBar::tab:selected{color:#8fd3dc}QLineEdit{background:#0e161b;border:1px solid #8fd3dc}");
}

// Key of one value of the graph, shared with graph_data.py: "<lane id>:<op index>:<control>", the bypass of a
// step "<lane id>:<op index>:@bypass", a send "<lane id>:send<n>:gain|mute" and the lane mute "<lane id>:@mute".
inline QString valueKey(const QString &lane, int op, const QString &control)
{
    return QString("%1:%2:%3").arg(lane).arg(op).arg(control);
}
inline QString bandGainKey(const QString &lane, const QJsonObject &band)
{
    const auto gain = band["gain"].toObject();
    return valueKey(lane, gain["op"].toInt(), gain["control"].toString());
}
inline QString sendKey(const QString &lane, int send, const char *field)
{
    return QString("%1:send%2:%3").arg(lane).arg(send).arg(QString::fromLatin1(field));
}

// Value saved in the graph for a key, or NaN when the graph has none. The compiled console reads the same values
// from GraphData.h; SCMixer's preview binds its controls to a local copy (ValueStore).
inline float graphValue(const QJsonObject &graph, const QString &key)
{
    const auto parts = key.split(':');
    const auto nan = std::numeric_limits<float>::quiet_NaN();
    for (const auto &item : graph["lanes"].toArray()) {
        const auto lane = item.toObject();
        if (lane["id"].toString() != parts.value(0))
            continue;
        if (parts.size() == 2 && parts[1] == "@mute")
            return lane["mute"].toBool() ? 1.f : 0.f;
        if (parts.size() != 3)
            return nan;
        if (parts[1].startsWith("send")) {
            const auto dest = lane["destinations"].toArray().at(parts[1].mid(4).toInt()).toObject();
            if (dest.isEmpty())
                return nan;
            return parts[2] == "mute" ? float(dest["mute"].toBool())
                                      : float(std::pow(10., dest["levelDb"].toDouble() / 20));
        }
        const auto op = lane["ops"].toArray().at(parts[1].toInt()).toObject();
        if (parts[2] == "@bypass")
            return op.isEmpty() ? nan : float(op["bypass"].toBool());
        const auto args = op["args"].toObject();
        return args.contains(parts[2]) ? float(args[parts[2]].toDouble()) : nan;
    }
    return nan;
}
// Local values of a preview: created on first use from the graph, kept for the life of the store.
class ValueStore
{
    QJsonObject graph;
    std::map<QString, std::unique_ptr<std::atomic<float>>> values;

public:
    explicit ValueStore(QJsonObject model = {})
        : graph(std::move(model))
    { }
    std::atomic<float> *bind(const QString &key)
    {
        auto it = values.find(key);
        if (it != values.end())
            return it->second.get();
        const float start = graphValue(graph, key);
        if (std::isnan(start))
            return nullptr;
        return values.emplace(key, std::make_unique<std::atomic<float>>(start)).first->second.get();
    }
};

// Size of the window opened by the compiled console.
constexpr QSize portableWindow{1330, 850};

// Cells of a panel, in reading order. A control with a pinned cell takes it, or the next one where it fits; the others
// follow in their order through the free cells. The editor draws its map of a panel with the same rule.
inline QList<QRect> gridCells(const QList<QSize> &spans, const QList<int> &pins, int columns)
{
    QSet<int> taken;
    QList<QRect> cells(spans.size());
    auto put = [&](qsizetype i, int &cell) {
        const int w = std::min(spans[i].width(), columns), h = spans[i].height();
        auto fits = [&] {
            for (int r = 0; r < h; ++r)
                for (int c = 0; c < w; ++c)
                    if (cell % columns + w > columns || taken.contains(cell + columns * r + c))
                        return false;
            return true;
        };
        while (!fits())
            ++cell;
        for (int r = 0; r < h; ++r)
            for (int c = 0; c < w; ++c)
                taken.insert(cell + columns * r + c);
        cells[i] = QRect(cell % columns, cell / columns, w, h);
    };
    for (qsizetype i = 0; i < spans.size(); ++i)
        if (int cell = pins.value(i, -1); cell >= 0)
            put(i, cell);
    int next = 0;
    for (qsizetype i = 0; i < spans.size(); ++i)
        if (pins.value(i, -1) < 0)
            put(i, next);
    return cells;
}

// Most columns of a page. A page without a table yet is laid out on as many columns as blocks, within this limit.
constexpr int mostPageColumns = 24;
// Cells of a table given by its layout: a panel and its settings, a page and its strips.
struct Table
{
    int columns = 4;
    QJsonObject cells, rowHeights, columnWidths, captions;
    static Table read(const QJsonObject &from, int standard)
    {
        return {from["columns"].toInt(standard), from["cells"].toObject(), from["rowHeights"].toObject(),
                from["columnWidths"].toObject(), from["elements"].toObject()};
    }
    static int last(const QJsonObject &sizes)
    {
        int end = 0;
        for (const auto &line : sizes.keys())
            end = std::max(end, line.toInt() + 1);
        return end;
    }
    static QSize spanOf(const QJsonObject &caption)
    {
        const auto span = caption["span"].toArray();
        return {std::max(1, span.at(0).toInt()), std::max(1, span.at(1).toInt())};
    }
    // Keys of the captions, in the order of their numbers: #2 before #10.
    static QStringList order(const QJsonObject &captions)
    {
        auto keys = captions.keys();
        std::sort(keys.begin(), keys.end(),
                  [](const QString &a, const QString &b) { return a.mid(1).toInt() < b.mid(1).toInt(); });
        return keys;
    }
    // Gives the lines of a filled grid their sizes. Lines left empty on purpose keep their room.
    void size(QGridLayout *grid, int rows, int narrowest) const
    {
        rows = std::max(rows, last(rowHeights));
        const bool placed = !cells.isEmpty() || !captions.isEmpty() || !rowHeights.isEmpty() || !columnWidths.isEmpty();
        if (!placed)
            return;
        for (int c = 0; c < columns; ++c) {
            const int width = columnWidths[QString::number(c)].toInt();
            grid->setColumnMinimumWidth(c, width ? width : narrowest);
            grid->setColumnStretch(c, width ? 0 : 1);
        }
        for (int r = 0; r < rows; ++r)
            grid->setRowMinimumHeight(r, rowHeights[QString::number(r)].toInt(24));
    }
};
// Block of a page: « s0 » the first source, « o1 » the second bus or output, « s0.b2 » the third band of a source.
inline QString blockKey(const QJsonArray &lanes, int lane, int band = -1)
{
    const bool source = lanes.at(lane)["kind"] == "source";
    int rank = 0;
    for (int i = 0; i < lane; ++i)
        rank += (lanes.at(i)["kind"] == "source") == source;
    const auto key = QString("%1%2").arg(source ? "s" : "o").arg(rank);
    return band < 0 ? key : QString("%1.b%2").arg(key).arg(band);
}
// Persistent identities; numerical operation and bus addresses belong only to the generated graph.
inline bool measurable(const QJsonValue &op)
{
    return op["kind"] == "input" || op["kind"] == "laneSum"
        || (op["kind"] == "laneTap" && op["sumId"].isString())
        || (op["kind"] != "laneSplit" && op["family"].isString());
}
inline QString pointId(const QJsonObject &lane, int at)
{
    if (at == -1)
        return "end";
    if (at == 256)
        return "entry:" + lane["id"].toString();
    if (at > 256) {
        for (const QJsonValue band : lane["bands"].toArray())
            if (at == 256 + band["bus"].toInt())
                return "entry:" + band["id"].toString();
    } else if (at >= 0 && at < lane["ops"].toArray().size()) {
        const auto op = lane["ops"][at];
        const auto id = op["sumId"].toString(op["id"].toString());
        if (measurable(op) && !id.isEmpty())
            return "op:" + id;
    }
    throw std::runtime_error("Invalid graph measure address");
}
inline int pointIndex(const QJsonObject &lane, const QString &id)
{
    if (id == "end")
        return -1;
    if (id == pointId(lane, 256))
        return 256;
    for (const QJsonValue band : lane["bands"].toArray()) {
        const int at = 256 + band["bus"].toInt();
        if (pointId(lane, at) == id)
            return at;
    }
    const auto ops = lane["ops"].toArray();
    for (int i = 0; i < ops.size(); ++i)
        if (measurable(ops[i]) && pointId(lane, i) == id)
            return i;
    throw std::runtime_error("Unknown measure identity: " + id.toStdString());
}
// Values of the variables a title may contain: « {tranche} · {nom} {n} ».
struct Naming
{
    QString strip, band, step;
    int rank = 1, total = 1;
    QString expand(const QString &text, const QString &own) const
    {
        if (!text.contains('{'))
            return text;
        auto shown = text;
        // The names come last: a brace written in one of them is not a variable.
        shown.replace("{n}", QString::number(rank)).replace("{total}", QString::number(total));
        QString result;
        const QList<std::pair<QString, QString>> names{
            {"{nom}", own}, {"{tranche}", strip}, {"{bande}", band}, {"{traitement}", step}};
        for (qsizetype i = 0; i < shown.size();) {
            const auto known = std::find_if(names.begin(), names.end(), [&](const auto &name) {
                return QStringView(shown).mid(i).startsWith(name.first);
            });
            if (known == names.end())
                result += shown[i++];
            else {
                result += known->second;
                i += known->first.size();
            }
        }
        return result.simplified();
    }
};

struct Options
{
    // Audio settings of the portable, placed in its Configuration tab.
    QWidget *device = nullptr;
    QObject *theme = nullptr;
    QJsonObject layout;
    QJsonObject graph;
    QJsonArray parameterSlots; // Resolved by the model API, shared by preview and both generators.
    QString modelName, sourceVersion;
    // Contract of the fields of SCMixer's output equalizer (engine/src/contract/portable-eq.json).
    QJsonObject eqContract;
    // Atomic value of a key, or nullptr: the surface never writes a value it cannot find.
    std::function<std::atomic<float> *(const QString &)> bind;
    // Opens the DSP sheet published by the engine (scope, stage of GET /api/parameters) at a field.
    std::function<void(QString, QString, QString)> help;
    // Preview only. The values bound above outlive a redrawn surface: the origin of a control is read in the graph.
    bool keepValues = false;
    // Told when the engines of the base, their ports or the map of the controls are changed (layout.interface.control).
    // Without it, there is no MIDI / OSC tab.
    std::function<void(const QJsonObject &)> control;
    // Preview only. Widget listing the frozen settings of a family (catalog keys), added to its panel.
    std::function<QWidget *(const QString &, const QStringList &)> frozen;
};

class Surface : public QWidget
{
    std::function<void()> edited;
    Options options;
    Colors colors;
    QJsonObject bricks, columnLabels;
    QJsonArray lanes;
    QHash<QString, QString> slotKeys;
    QSet<QString> constants, large;
    QJsonObject sizes, blocks;
    Naming naming;
    QStringList tabNames;
    QTabWidget *tabs;
    QList<QHBoxLayout *> pages;
    QList<QList<QGroupBox *>> titles;
    QList<QList<std::function<QString()>>> resets;
    // Controls whose display conversion reads other settings of their step (minHz, maxHz, rangeDb): refreshed when
    // such a setting changes, and after a strip reset.
    QHash<QString, QList<std::function<void()>>> dependents;
    // Controls by value key, for the axes of the surfaces, and these axes until everything is built.
    QHash<QString, QWidget *> controls;
    QList<std::function<void()>> links;
    // Controls offered to the controllers, and their panel in the MIDI / OSC tab.
    QList<Binding> bindings;
    ControlPanel *controllers = nullptr;
    QList<QList<std::function<void()>>> refreshes;
    QSet<QString> bound, expected;
    bool duplicate = false, missing = false;
    QList<EqEditor *> editors;
    QList<QPair<int, int>> editorLocation;
    QList<int> outputEditors;
    QList<BusEqControls *> eqBindings;
    QStackedWidget *eqStack = nullptr;
    QWidget *eqPage = nullptr;
    QButtonGroup *eqChoice = nullptr;
    bool eqEditable = false;

    QJsonObject lane(int i) const { return lanes.at(i).toObject(); }
    QString laneId(int i) const { return lane(i)["id"].toString(); }
    QJsonObject dspStyle(const QString &family) const { return bricks["dsp"][family].toObject(); }
    int tabOf(const QString &family) const { return dspStyle(family)["tab"].toInt(0); }
    // Shape chosen for one setting, else the one of its family or of the whole maquette.
    QString shapeOf(const QString &family, const QString &key, const char *kind) const
    {
        const auto own = bricks["shapes"][key].toString();
        return own.isEmpty() ? styled(family, kind).toString() : own;
    }
    Knob::Style knobOf(const QString &family) const
    {
        return Knob::styleOf(dspStyle(family)["knob"].toString(bricks["knob"].toString("classic")));
    }
    QJsonObject block(int strip, int band = -1) const { return blocks[blockKey(lanes, strip, band)].toObject(); }
    // Field of a family, else the one of the whole maquette.
    QJsonValue styled(const QString &family, const char *field) const
    {
        // value() and not []: reading a missing key of a temporary object would add it.
        const auto own = dspStyle(family).value(QLatin1String(field));
        return own.isUndefined() ? bricks.value(QLatin1String(field)) : own;
    }
    // The equalizer keeps its own presentation.
    Look lookOf(const QString &family, const QString &key = {}) const
    {
        Look look;
        if (family == "output.eq")
            return look;
        look.toggle = Switch::styleOf(shapeOf(family, key, "switch"));
        look.scale = Look::scaleOf(styled(family, "scale").toString());
        look.labelSize = styled(family, "labelSize").toInt();
        look.below = styled(family, "labelPlace").toString() == "below";
        const auto size = sizes[key].toString();
        if (large.contains(key))
            look.columns = look.rows = 2;
        else if (size == "wide")
            look.columns = 2;
        else if (size == "huge")
            look.columns = look.rows = 3;
        else if (size == "small")
            look.scale *= .8;
        return look;
    }
    bool shown(const QString &key) const { return !constants.contains(key); }
    // Label chosen in the maquette for a setting (family.control), else the engine's or its identifier.
    QString labelOf(const QString &family, const QString &control, const QString &fallback) const
    {
        const auto own = styled(family, "names").toString() == "id" ? control : fallback;
        return naming.expand(bricks["labels"][family + "." + control].toString(own), own);
    }
    // Title of a step. A processing met several times in a strip is numbered, unless its title does it itself.
    QString titleOf(const QString &family, const QString &fallback) const
    {
        const auto text = dspStyle(family)["label"].toString(fallback);
        const bool numbered = text.contains("{n}") || text.contains("{bande}") || naming.total < 2;
        return naming.expand(text, fallback) + (numbered ? QString() : QString(" · %1").arg(naming.rank));
    }
    // Name above a vertical fader renamed in the maquette (a horizontal bar draws its own name).
    QLabel *faderCaption(Fader *fader, const QString &family, const QString &labelKey) const
    {
        if (!bricks["labels"].toObject().contains(labelKey) || fader->printsName())
            return nullptr;
        auto caption = new QLabel(fader->accessibleName());
        caption->setObjectName("brick-fader-caption");
        caption->setAlignment(Qt::AlignCenter);
        caption->setWordWrap(true);
        caption->setStyleSheet(lookOf(family).styleSheet());
        return caption;
    }
    // Sheet buttons of the panels, unless the maquette hides them.
    bool sheets() const { return options.help && bricks["sheets"].toBool(true); }
    // Accent of a family chosen in the maquette: widgets copy the palette, so the surface palette is tinted while
    // the family's panel is built.
    std::shared_ptr<void> tint(const QString &family)
    {
        const auto chosen = dspStyle(family)["color"].toString();
        if (!QColor::isValidColorName(chosen))
            return {};
        auto saved = std::make_shared<Colors>(colors);
        colors.accent = QColor::fromString(chosen);
        return std::shared_ptr<void>(nullptr, [this, saved](void *) { colors = *saved; });
    }
    static bool movable(const QString &family)
    {
        // The Mix of a source, or the volume of an output, goes with its fader, its meter and its switches.
        return family != "band" && (family == "output.mix" || !family.startsWith("output."));
    }

    QString stripName(int strip) const
    {
        const auto name = lane(strip)["name"].toString();
        const bool source = lane(strip)["kind"] == "source";
        Naming mine;
        mine.total = 0;
        for (int i = 0; i < lanes.size(); ++i) {
            const bool same = (lane(i)["kind"] == "source") == source;
            mine.rank += same && i < strip;
            mine.total += same;
        }
        const auto chosen = source ? columnLabels.value(QString::number(mine.rank - 1)).toString(name)
                                   : block(strip)["label"].toString(name);
        mine.strip = name;
        return mine.expand(chosen, name);
    }
    // A band says which strip it belongs to: the title of the strip stands far away, over its last column.
    QString bandName(int strip, int band) const
    {
        const auto bands = lane(strip)["bands"].toArray();
        const auto name = bands.at(band)["name"].toString();
        Naming mine;
        mine.strip = stripName(strip);
        mine.band = name;
        mine.rank = band + 1;
        mine.total = int(bands.size());
        return mine.expand(block(strip, band)["label"].toString("{tranche} · {nom}"), name);
    }
    void tintBox(QGroupBox *box, const QString &color) const
    {
        if (QColor::isValidColorName(color))
            box->setStyleSheet(QString("QGroupBox#%1{border-top-color:%2}").arg(box->objectName(), color));
    }
    std::atomic<float> *value(const QString &key)
    {
        auto *atomic = options.bind ? options.bind(key) : nullptr;
        missing |= !atomic;
        return atomic;
    }
    void claim(QWidget *widget, int strip, const QString &key)
    {
        const auto id = QString("s%1.%2").arg(strip).arg(key);
        duplicate |= bound.contains(id);
        bound.insert(id);
        widget->setProperty("mixerStrip", strip);
        widget->setProperty("mixerKey", key);
    }
    // Catalog key (family.setting) of a control, shared by every strip.
    template<class T> static T *tag(T *widget, const QString &key)
    {
        widget->setProperty("brickKey", key);
        return widget;
    }
    // Value a control returns to: the model's, even when the surface is redrawn over values being tried.
    float startOf(const QString &key, std::atomic<float> *atomic) const
    {
        const float saved
            = options.keepValues ? graphValue(options.graph, key) : std::numeric_limits<float>::quiet_NaN();
        return std::isnan(saved) ? (atomic ? atomic->load() : 0.f) : saved;
    }
    // A setting frozen while its value was being tried goes back to the model's.
    void restore(const QString &key)
    {
        const float saved = options.keepValues ? graphValue(options.graph, key) : std::numeric_limits<float>::quiet_NaN();
        if (auto *atomic = std::isnan(saved) ? nullptr : options.bind(key))
            *atomic = saved;
    }
    void expect(int strip, const QString &key) { expected.insert(QString("s%1.%2").arg(strip).arg(key)); }

public:
    // Display conversion of a control described by the engine (display kind of GET /api/parameters). The widget
    // shows the physical unit; the audio thread keeps the SynthDef's own value. Ranges given by other settings of
    // the step (minHz, maxHz, rangeDb) are read from the values saved in the model.
    struct Conversion
    {
        QString kind;
        double lo = 0, hi = 1, range = 1;
        bool infinite = false;
        Scale scale;
        float toAudio(double v) const
        {
            if (kind == "db")
                return infinite && v <= -60 ? 0.f : float(std::pow(10., v / 20));
            if (kind == "linexp")
                return float(std::log(std::max(v, lo) / lo) / std::log(hi / lo));
            if (kind == "bipolar")
                return float((v / range + 1) / 2);
            if (kind == "crossfade")
                return float(v / 100);
            return float(v);
        }
        double fromAudio(float v) const
        {
            if (kind == "db")
                return v <= 0 ? -60. : 20 * std::log10(double(v));
            if (kind == "linexp")
                return lo * std::pow(hi / lo, std::clamp(double(v), 0., 1.));
            if (kind == "bipolar")
                return (double(v) * 2 - 1) * range;
            if (kind == "crossfade")
                return double(v) * 100;
            return v;
        }
    };
    static Conversion conversionOf(const QJsonObject &control, const QJsonObject &args)
    {
        Conversion c;
        auto &s = c.scale;
        s.min = control["min"].toDouble(0);
        s.max = control["max"].toDouble(1);
        s.log = control["log"].toBool() && s.min > 0;
        s.unit = control["unit"].toString();
        const double span = std::abs(s.max - s.min);
        s.decimals = span >= 1000 ? 0 : span >= 10 ? 1 : 2;
        c.kind = control["display"].toString();
        auto setting = [&](const char *field, double fallback) {
            const auto key = control[field].toString();
            return key.isEmpty() ? fallback : args[key].toDouble(fallback);
        };
        if (c.kind == "db") {
            c.infinite = s.min <= 0;
            s.min = s.min > 0 ? 20 * std::log10(s.min) : -60;
            s.max = s.max > 0 ? 20 * std::log10(s.max) : 0;
            s.log = false;
            s.unit = "dB";
            s.decimals = 1;
            s.infiniteAtMin = c.infinite;
        } else if (c.kind == "linexp") {
            c.lo = std::max(1e-6, setting("minControl", 20));
            c.hi = std::max(c.lo * 1.0001, setting("maxControl", 20000));
            s.min = c.lo;
            s.max = c.hi;
            s.log = true;
            s.decimals = 0;
        } else if (c.kind == "bipolar") {
            c.range = std::max(1e-6, setting("rangeControl", control["range"].toDouble(1)));
            s.min = -c.range;
            s.max = c.range;
            s.log = false;
            s.decimals = 1;
        } else if (c.kind == "crossfade") {
            s.min = 0;
            s.max = 100;
            s.log = false;
            s.decimals = 0;
        } else
            c.kind.clear();
        return c;
    }

    // Name of a value that a step inserted before it leaves as it is: « <step id>:<control> », « <lane id>:@mute » or
    // « <lane id>:<target lane id>:mute » for a send. Same rule as controlNames (portable-layout.js, profile_data.py).
    static QString stableName(const QJsonObject &lane, const QString &key)
    {
        const auto parts = key.mid(lane["id"].toString().size() + 1).split(':');
        if (parts.size() < 2)
            return key;
        if (parts[0].startsWith("send"))
            return lane["id"].toString() + ":"
                + lane["destinations"].toArray().at(parts[0].mid(4).toInt())["lane"].toString() + ":" + parts[1];
        return lane["ops"].toArray().at(parts[0].toInt())["id"].toString() + ":" + parts[1];
    }

private:
    // Name of a control in an address: the arguments of a variant are numbered, their names say more.
    static QString spoken(const QJsonObject &control)
    {
        const auto name = control["control"].toString();
        return name.startsWith("mxVar") ? control["label"].toString(name) : name;
    }
    static bool writeValue(std::atomic<float> *value, float next)
    {
        if (!value || value->load() == next)
            return false;
        *value = next;
        return true;
    }
    void notifyEdited(const QStringList &keys)
    {
        if (keys.isEmpty())
            return;
        edited();
        if (valuesEdited)
            valuesEdited(keys);
    }
    void offer(int strip, const QString &key, const QString &title, const QString &control, bool toggle,
               std::function<float(double)> audio, std::function<void()> refresh,
               std::function<double()> position, std::function<void(double)> apply)
    {
        bindings.append({key, stableName(lane(strip), key), strip, stripName(strip), naming.step, title, control, toggle,
                         std::move(audio), std::move(refresh), std::move(position), std::move(apply)});
    }
    ValueControl *knob(int strip, const QString &key, const QString &family, const QJsonObject &control,
                       const QJsonObject &args, std::atomic<float> *atomic, bool fader = false)
    {
        const float start = startOf(key, atomic);
        const float now = atomic ? atomic->load() : start;
        // Settings of the same step that bound the conversion, read from their current value when they are bound.
        const auto prefix = key.left(key.lastIndexOf(':') + 1);
        QList<std::pair<QString, std::atomic<float> *>> bounds;
        for (const char *field : {"minControl", "maxControl", "rangeControl"})
            if (const auto name = control[field].toString(); !name.isEmpty())
                if (auto *bound = options.bind ? options.bind(prefix + name) : nullptr)
                    bounds.append({name, bound});
        auto current = [control, args, bounds] {
            auto values = args;
            for (const auto &[name, bound] : bounds)
                values[name] = bound->load();
            return conversionOf(control, values);
        };
        auto conversion = std::make_shared<Conversion>(current());
        auto scale = conversion->scale;
        scale.origin = conversion->fromAudio(start);
        // A control driven by the executor (branch level) names its catalogue key apart from its DSP control.
        const auto title = control.contains("labelKey")
            ? naming.expand(bricks["labels"][control["labelKey"].toString()].toString(control["label"].toString()),
                            control["label"].toString())
            : labelOf(family, control["control"].toString(), control["label"].toString());
        const auto brick = control["labelKey"].toString(family + "." + control["control"].toString());
        ValueControl *widget = fader
            ? static_cast<ValueControl *>(new Fader(title, scale, conversion->fromAudio(now), colors,
                                                       Fader::styleOf(shapeOf(family, brick, "fader")), lookOf(family)))
            : new Knob(title, scale, conversion->fromAudio(now), colors, Knob::styleOf(shapeOf(family, brick, "knob")),
                       lookOf(family, brick));
        claim(tag(widget, brick), strip, key);
        controls[key] = widget;
        offer(strip, key, title, spoken(control), false,
              [conversion](double u) { return conversion->toAudio(conversion->scale.fromUnit(u)); },
              [this, widget, atomic, conversion, key] {
                  widget->setValue(conversion->fromAudio(atomic ? atomic->load() : 0));
                  for (const auto &refresh : std::as_const(dependents[key]))
                      refresh();
              },
              [atomic, conversion] { return conversion->scale.toUnit(conversion->fromAudio(atomic->load())); },
              [widget, conversion](double u) { widget->setValueNotify(conversion->scale.fromUnit(u)); });
        widget->setProperty("portableFamily", family);
        widget->changed = [this, atomic, conversion, key](double v) {
            if (!atomic)
                return;
            const float next = conversion->toAudio(v);
            if (!writeValue(atomic, next))
                return;
            for (const auto &refresh : std::as_const(dependents[key]))
                refresh();
            notifyEdited({key});
        };
        resets[strip].append([widget, atomic, start, conversion, key] {
            const bool changed = writeValue(atomic, start);
            widget->setValue(conversion->fromAudio(start));
            return changed ? key : QString();
        });
        if (!bounds.isEmpty()) {
            // The audio value is kept; its display follows the new bounds.
            auto refresh = [this, widget, atomic, start, conversion, current] {
                *conversion = current();
                auto next = conversion->scale;
                next.origin = conversion->fromAudio(start);
                widget->setScale(next);
                widget->setValue(conversion->fromAudio(atomic ? atomic->load() : start));
                if (rescaled)
                    rescaled(widget->property("mixerKey").toString());
            };
            for (const auto &[name, bound] : bounds)
                dependents[prefix + name].append(refresh);
            refreshes[strip].append(refresh);
        }
        return widget;
    }
    // A switch bound to a value; "also" is a second value that follows it (the lane mute behind the Mix mute).
    Switch *toggle(int strip, const QString &key, const QString &title, const QString &on, const QString &off,
                   std::atomic<float> *atomic, const Look &look, bool inverted = false,
                   std::atomic<float> *also = nullptr, const QString &alsoKey = {}, const QString &tagged = {})
    {
        const float start = startOf(key, atomic);
        const float alsoStart = startOf(alsoKey, also);
        const bool checked = ((start != 0) || (alsoStart != 0)) != inverted;
        const bool now = ((atomic && *atomic != 0) || (also && *also != 0)) != inverted;
        auto control = new Switch(title, on, off, now, colors, look);
        claim(control, strip, key);
        controls[key] = control;
        connect(control, &QAbstractButton::toggled, this, [this, atomic, also, inverted, key](bool checked) {
            const float next = float(checked != inverted);
            bool changed = writeValue(atomic, next);
            if (also)
                changed |= writeValue(also, next);
            if (changed)
                notifyEdited({key});
        });
        const auto name = tagged.isEmpty() ? key.section(':', -1) : tagged;
        offer(strip, key, title, name, true, [inverted](double u) { return float((u >= .5) != inverted); },
              [control, atomic, also, inverted] {
                  const bool on = atomic && *atomic != 0;
                  if (also)
                      *also = on;
                  control->syncState(on != inverted);
              },
              [atomic, also, inverted] { return ((*atomic != 0) || (also && *also != 0)) != inverted ? 1. : 0.; },
              [control](double u) { control->setChecked(u >= .5); });
        resets[strip].append([control, atomic, start, also, alsoStart, checked, key] {
            control->syncState(checked);
            bool changed = writeValue(atomic, start);
            if (also)
                changed |= writeValue(also, alsoStart);
            return changed ? key : QString();
        });
        return control;
    }
    Panel *panel(const QString &title, const QString &family, const QJsonObject &sheetRef)
    {
        auto frame = new Panel(title, colors);
        // The title stays above the labels of its settings.
        if (const int size = lookOf(family).labelSize)
            frame->findChild<QLabel *>("brick-panel-title")
                ->setStyleSheet(QString("font-size:%1px").arg(std::max(12, size + 1)));
        frame->setProperty("portableDsp", family);
        if (sheets() && !sheetRef.isEmpty()) {
            auto sheet = new QToolButton;
            sheet->setObjectName("brick-sheet");
            sheet->setText(QObject::tr("Fiche"));
            sheet->setToolTip(QObject::tr("Ouvrir la fiche DSP"));
            const auto scope = sheetRef["scope"].toString(), stage = sheetRef["stage"].toString();
            connect(sheet, &QToolButton::clicked, this, [this, scope, stage] { options.help(scope, stage, {}); });
            frame->addHeader(sheet);
        }
        return frame;
    }

    // Controls of a family in the order chosen in the maquette, then in the order of the catalog.
    QList<QJsonObject> ordered(const QString &family, const QJsonArray &controls) const
    {
        QList<QJsonObject> first, rest;
        for (const auto &control : controls)
            rest.append(control.toObject());
        for (const auto &key : dspStyle(family)["order"].toArray()) {
            const auto at = std::find_if(rest.begin(), rest.end(), [&](const QJsonObject &control) {
                return family + "." + control["control"].toString() == key.toString();
            });
            if (at != rest.end())
                first.append(rest.takeAt(at - rest.begin()));
        }
        return first + rest;
    }

    // An element added to a table: a text, a meter or a surface with two axes. In a panel, `index` is its step.
    struct EqFieldBinding
    {
        EqEditor *editor = nullptr;
        QString field;
        Binding binding;
    };
    EqFieldBinding eqFieldBinding(const QString &key) const
    {
        const auto bound = std::find_if(bindings.cbegin(), bindings.cend(),
                                        [&key](const Binding &one) { return one.key == key; });
        if (bound == bindings.cend())
            return {};
        for (int i = 0; i < editorLocation.size(); ++i) {
            const auto [strip, index] = editorLocation[i];
            const auto prefix = valueKey(laneId(strip), index, {});
            if (!key.startsWith(prefix))
                continue;
            const auto family = lane(strip)["ops"].toArray().at(index)["family"].toString();
            const auto name = key.mid(prefix.size());
            const auto field = family == "output.eq" ? name.mid(2, 1).toLower() + name.mid(3) : name;
            if (editors[i]->state().contract["controls"].toObject().contains(field))
                return {editors[i], field, *bound};
        }
        return {};
    }
    NumericView numericView(const QString &key) const
    {
        if (auto *primary = dynamic_cast<ValueControl *>(controls.value(key)))
            return NumericView::from(primary);
        const auto eq = eqFieldBinding(key);
        if (!eq.editor || eq.binding.toggle)
            return {};
        return {eq.binding.title,
                {},
                [eq] { return eq.editor->displayScale(eq.field); },
                [eq] { return eq.editor->displayValue(eq.field); },
                [eq](double value) {
                    const auto range = eq.editor->displayScale(eq.field);
                    // A zero dB range has no travel: keep the normalized band gain unchanged.
                    if (range.min != range.max)
                        eq.binding.apply(range.toUnit(value));
                },
                [eq](std::function<void()> refresh) { eq.editor->watch(std::move(refresh)); },
                [guard = QPointer<EqEditor>(eq.editor)] { return !guard.isNull(); }};
    }
    bool explicitPresentation() const { return bricks["presentationMode"] == "explicit"; }
    QString targetKey(const QJsonValue &target) const
    {
        const auto identity = QString::fromUtf8(QJsonDocument(QJsonArray{target["instanceId"], target["parameterId"]})
                                                 .toJson(QJsonDocument::Compact));
        const auto key = slotKeys.value(identity);
        if (key.isEmpty())
            throw std::runtime_error("Paramètre de présentation absent : " + identity.toStdString());
        return key;
    }
    int explicitLane(const QJsonValue &element) const
    {
        for (int i = 0; i < lanes.size(); ++i)
            if (lanes.at(i)["id"] == element["laneId"])
                return i;
        return -1;
    }
    void explicitGrid(QGridLayout *grid, const QJsonObject &spec, const QString &accent = {})
    {
        const auto table = Table::read(spec, 4);
        QList<QWidget *> placed;
        QList<QSize> spans;
        QList<int> pins;
        for (const auto &key : Table::order(table.captions)) {
            const auto from = table.captions[key].toObject();
            placed << element(key, from, {}, explicitLane(from), -1, accent);
            spans << Table::spanOf(from);
            pins << table.cells[key].toInt(-1);
        }
        const auto cells = gridCells(spans, pins, table.columns);
        int rows = 0;
        for (qsizetype i = 0; i < placed.size(); ++i) {
            const auto &r = cells[i];
            grid->addWidget(placed[i], r.y(), r.x(), r.height(), r.width());
            rows = std::max(rows, r.y() + r.height());
        }
        table.size(grid, rows, 48);
    }
    void arrangeExplicit()
    {
        // Keep the existing primary controls (host/controller conversion and
        // notifications) alive but not presented. Linked views reference the
        // same atomic value, rather than constructing another DSP control path.
        auto *bindingsOwner = new QWidget(this);
        bindingsOwner->setObjectName("mixer-binding-owner");
        bindingsOwner->hide();
        for (int tab = 0; tab < pages.size(); ++tab) {
            for (auto *box : blocksOf(tab)) {
                pages[tab]->removeWidget(box);
                box->setParent(bindingsOwner);
                box->hide();
            }
            auto *ground = new QWidget;
            ground->setObjectName("mixer-table");
            auto *grid = new QGridLayout(ground);
            grid->setContentsMargins(0, 0, 0, 0);
            grid->setSpacing(6);
            explicitGrid(grid, bricks["pages"][QString::number(tab)].toObject());
            pages[tab]->insertWidget(0, ground, 1, Qt::AlignTop);
        }
    }
    QWidget *element(const QString &key, const QJsonObject &from, const QString &family, int strip, int index, const QString &accent = {})
    {
        QWidget *widget = nullptr;
        const auto tinted = tint(family);
        auto selected = colors;
        if (const auto hue = QColor(accent); hue.isValid()) selected.accent = hue;
        if (isKind(from, "group")) {
            auto palette = selected;
            const auto groupAccent = from["color"].toString(accent);
            if (const auto hue = QColor(groupAccent); hue.isValid()) palette.accent = hue;
            auto *group = new Panel(from["label"].toString(), palette);
            group->setObjectName("brick-visual-group");
            explicitGrid(group->grid, from["table"].toObject(), groupAccent);
            widget = group;
        } else if (isKind(from, "file-player")) {
            // Reparent the existing transport widget; FaustFiles binds it once by its stable operation.
            for (auto *child : findChildren<QWidget *>())
                if (auto *player = dynamic_cast<FilePlayer *>(child); player
                    && player->property("fileLaneId").toString() == from["laneId"].toString()
                    && player->property("fileOpId").toString() == from["opId"].toString()) {
                    widget = player;
                    break;
                }
            if (!widget) throw std::runtime_error("Lecteur fichier de la brique absent");
        } else if (isKind(from,"link-player")) {
            if(strip<0 || !lane(strip)["file"].toObject()["link"].toBool())throw std::runtime_error("Source Link de la brique absente");
            widget=fileWidget(strip);
        } else if (isKind(from, "spectrogram")) {
            auto *added = new Scope(colors, false, 104);
            added->setMaximumHeight(QWIDGETSIZE_MAX);
            added->setMinimumSize(125, 84);
            added->setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Expanding);
            if (strip >= 0) {
                const int at = index >= 0 ? index : pointIndex(lane(strip), from.contains("at") ? from["at"].toString() : QString("end"));
                (at < 0 ? laneHistory[strip] : pointHistory[rankOf(strip, at)]) << added;
            }
            widget = added;
        } else if (isKind(from, "meter")) {
            auto *added = new Meter(colors, Meter::styleOf(from["shape"].toString()));
            added->setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Expanding);
            if (strip >= 0) {
                const int at = index >= 0 ? index : pointIndex(lane(strip), from.contains("at") ? from["at"].toString() : QString("end"));
                (at < 0 ? laneMeters[strip] : pointMeters[rankOf(strip, at)]) << added;
            }
            widget = added;
        } else if (isKind(from, "control")) {
            auto *box = new QWidget;
            auto *layout = new QVBoxLayout(box);
            layout->setContentsMargins(0, 0, 0, 0);
            layout->setSpacing(2);
            const auto palette = explicitPresentation() ? selected : colors;
            // Bind after the original controls have been constructed, like Pad.
            links << [this, box = QPointer<QWidget>(box), layout, from, strip, index, palette] {
                if (!box)
                    return;
                QString originalKey;
                QString branchName;
                if (from.contains("target"))
                    originalKey = targetKey(from["target"]);
                else if (strip >= 0) {
                    const auto param = from["control"].toString();
                    if (index < 0 && param == "band.level") {
                        for (const QJsonValue item : lane(strip)["bands"].toArray())
                            if (item["id"] == from["op"]) {
                                originalKey = bandGainKey(laneId(strip), item.toObject());
                                branchName = item["name"].toString();
                                break;
                            }
                    } else {
                        const auto ops = lane(strip)["ops"].toArray();
                        int target = index;
                        if (index < 0)
                            for (int i = 0; i < ops.size(); ++i)
                                if (ops.at(i)["id"] == from["op"]) {
                                    target = i;
                                    break;
                                }
                        if (target >= 0 && ops.at(target)["family"].toString() == param.section('.', 0, -2))
                            originalKey = valueKey(laneId(strip), target,
                                from["render"] == "switch" && param.section('.', -1) == "active" ? QString("@bypass") : param.section('.', -1));
                    }
                }
                if (from["render"] == "switch") {
                    if (auto *primary = dynamic_cast<Switch *>(controls.value(originalKey))) {
                        auto *view = primary->linkedView(palette, Switch::styleOf(from["shape"].toString(bricks["switch"].toString("slide"))),
                                                         from["label"].toString());
                        view->setObjectName("brick-linked-switch");
                        layout->addWidget(view);
                        connect(view, &QAbstractButton::toggled, primary, &QAbstractButton::setChecked);
                        primary->watchers << [view = QPointer<Switch>(view)](bool checked) {
                            if (view)
                                view->syncState(checked);
                        };
                        return;
                    }
                    const auto eq = eqFieldBinding(originalKey);
                    if (eq.editor && eq.binding.toggle) {
                        Look look;
                        look.toggle = Switch::styleOf(from["shape"].toString(bricks["switch"].toString("slide")));
                        const auto title = from["label"].toString(eq.binding.title);
                        auto *view = new Switch(title, title, title, eq.editor->state().flag(eq.field), palette, look);
                        view->setObjectName("brick-linked-switch");
                        layout->addWidget(view);
                        const auto refresh = [view = QPointer<Switch>(view), eq] {
                            if (view)
                                view->syncState(eq.editor->state().flag(eq.field));
                        };
                        connect(view, &QAbstractButton::toggled, view, [eq](bool checked) {
                            eq.binding.apply(checked ? 1. : 0.);
                        });
                        eq.editor->watch(refresh);
                        return;
                    }
                }
                const auto primary = numericView(originalKey);
                if (!primary) {
                    if (from.contains("target"))
                        throw std::runtime_error("Liaison numérique absente : " + originalKey.toStdString());
                    auto *label = new QLabel(QObject::tr("Réglage figé ou absent"));
                    label->setWordWrap(true);
                    layout->addWidget(label);
                    return;
                }
                const auto title = from["label"].toString(branchName.isEmpty() ? primary.name : primary.name + " · " + branchName);
                const bool slider = from["render"] == "fader";
                const auto shape = from["shape"].toString(bricks[slider ? "fader" : "knob"].toString("classic"));
                const auto look = lookOf({});
                ValueControl *view = slider
                    ? static_cast<ValueControl *>(new Fader(title, primary.range(), primary.read(), palette,
                                                             Fader::styleOf(shape), look))
                    : new Knob(title, primary.range(), primary.read(), palette, Knob::styleOf(shape), look);
                view->setObjectName(slider ? "brick-linked-fader" : "brick-linked-knob");
                QLabel *value = nullptr;
                if (slider) {
                    auto *fader = static_cast<Fader *>(view);
                    if (!fader->printsName()) {
                        auto *label = new QLabel(title);
                        label->setAlignment(Qt::AlignCenter);
                        layout->addWidget(label);
                    }
                    if (!fader->printsValue()) {
                        value = new QLabel(fader->text());
                        value->setAlignment(Qt::AlignCenter);
                    }
                }
                layout->addWidget(view, 1);
                if (value)
                    layout->addWidget(value);
                const auto refresh = [primary, view = QPointer<ValueControl>(view), value = QPointer<QLabel>(value)] {
                    if (!view)
                        return;
                    if (!primary)
                        return;
                    view->follow(primary.range(), primary.read());
                    if (value)
                        value->setText(primary.range().text(primary.read()));
                };
                view->changed = [primary](double next) {
                    if (primary)
                        primary.write(next);
                };
                primary.watch(refresh);
            };
            widget = box;
        } else if (isKind(from, "pad")) {
            auto *pad = new Pad(naming.expand(from["text"].toString(), {}), explicitPresentation() ? selected : colors);
            // The controls of the lane may be built after this panel: the axes are bound at the end.
            if (from.contains("xTarget"))
                links << [this, pad, from] {
                    const auto x = numericView(targetKey(from["xTarget"]));
                    const auto y = numericView(targetKey(from["yTarget"]));
                    if (!x || !y) throw std::runtime_error("Liaison de surface absente.");
                    pad->bind(0, x);
                    pad->bind(1, y);
                };
            else if (strip >= 0)
                links << [this, pad, from, strip, index] {
                    pad->bind(0, numericView(controlKeyOf(strip, index, from["x"].toString())));
                    pad->bind(1, numericView(controlKeyOf(strip, index, from["y"].toString())));
                };
            widget = pad;
        } else
            widget = caption(key, from, family);
        if (explicitPresentation()) widget->setProperty("explicitElement", true);
        widget->setProperty("captionKey", key);
        widget->setProperty("captionOf", family);
        return widget;
    }
    // Control of a catalog key in a lane: the one of the given step when it is its own, else the first of the lane.
    QString controlKeyOf(int strip, int index, const QString &key) const
    {
        const auto family = key.left(key.lastIndexOf('.')), name = key.mid(key.lastIndexOf('.') + 1);
        const auto ops = lane(strip)["ops"].toArray();
        if (index >= 0 && ops.at(index)["family"].toString() == family)
            return valueKey(laneId(strip), index, name);
        for (int i = 0; i < ops.size(); ++i)
            if (ops.at(i)["family"].toString() == family)
                return valueKey(laneId(strip), i, name);
        return {};
    }
    // Text written on the cells of a table. Its variables follow the strip, like the titles.
    QLabel *caption(const QString &key, const QJsonObject &from, const QString &family = {}) const
    {
        auto label = new QLabel(naming.expand(from["text"].toString(), {}));
        label->setObjectName("brick-caption");
        label->setProperty("captionKey", key);
        label->setProperty("captionOf", family);
        label->setTextFormat(Qt::PlainText);
        label->setWordWrap(true);
        const auto align = from["align"].toString();
        label->setAlignment((align == "center" ? Qt::AlignHCenter : align == "right" ? Qt::AlignRight : Qt::AlignLeft)
                            | Qt::AlignVCenter);
        label->setStyleSheet(QString("QLabel{font-weight:600;%1}").arg(lookOf(family).styleSheet()));
        return label;
    }
    // The executor bypass is independent of the EQ's own curve bypass.
    bool stepState(Panel *frame, int strip, int index, const QJsonObject &op, QStringList &frozen)
    {
        const auto family = op["family"].toString();
        const auto id = laneId(strip);
        // Inserted step (not a fixed stage): its active / bypassed state is an executor control.
        if (op["inserted"].toBool() && shown(family + ".active")) {
            expect(strip, valueKey(id, index, "@bypass"));
            frame->addHeader(tag(toggle(strip, valueKey(id, index, "@bypass"),
                                        labelOf(family, "active", QObject::tr("État de l’étape")), QObject::tr("Actif"),
                                        QObject::tr("Contourné"), value(valueKey(id, index, "@bypass")), lookOf(family, family + ".active"), true, nullptr, {}, "active"),
                                 family + ".active"));
            return true;
        } else if (op["inserted"].toBool()) {
            frozen << family + ".active";
            restore(valueKey(id, index, "@bypass"));
        }
        return false;
    }
    // One processing step: its Actif / Contourné switch for an inserted step, then its described controls.
    Panel *stepPanel(int strip, int index, const QJsonObject &op, const QStringList &skip)
    {
        const auto family = op["family"].toString();
        const auto id = laneId(strip);
        const auto tinted = tint(family);
        auto frame = panel(naming.step, family, op["sheet"].toObject());
        QStringList frozen;
        bool any = stepState(frame, strip, index, op, frozen);
        const auto table = Table::read(dspStyle(family), 4);
        QList<QWidget *> placed;
        QList<QSize> spans;
        QList<int> pins;
        for (const auto &control : ordered(family, op["controls"].toArray())) {
            const auto name = control["control"].toString();
            if (!shown(family + "." + name)) {
                frozen << family + "." + name;
                restore(valueKey(id, index, name));
                continue;
            }
            if (skip.contains(name))
                continue;
            const auto key = valueKey(id, index, name);
            expect(strip, key);
            any = true;
            QWidget *widget;
            if (control["type"] == "boolean") {
                // The switch shows its setting's name next to it; its position gives the state.
                const auto title = labelOf(family, name, control["label"].toString());
                widget = tag(toggle(strip, key, title, title, title, value(key), lookOf(family, family + "." + name), false,
                                    nullptr, {}, spoken(control)), family + "." + name);
            } else
                widget = knob(strip, key, family, control, op["args"].toObject(), value(key));
            placed << widget;
            const auto span = widget->property("brickSpan").toSize();
            spans << (span.isValid() ? span : QSize(1, 1));
            pins << table.cells[family + "." + name].toInt(-1);
        }
        // A panel whose settings are all frozen keeps its short form, without captions.
        if (!placed.isEmpty())
            for (const auto &key : Table::order(table.captions)) {
                placed << element(key, table.captions[key].toObject(), family, strip, index);
                spans << Table::spanOf(table.captions[key].toObject());
                pins << table.cells[key].toInt(-1);
            }
        const auto rects = gridCells(spans, pins, table.columns);
        int rows = 0;
        for (qsizetype i = 0; i < placed.size(); ++i) {
            frame->grid->addWidget(placed[i], rects[i].y(), rects[i].x(), rects[i].height(), rects[i].width());
            rows = std::max(rows, rects[i].y() + rects[i].height());
            // A row made lower than its controls draws them smaller, as long as their texts stay legible.
            const int height = table.rowHeights[QString::number(rects[i].y())].toInt();
            if (height && rects[i].height() == 1 && placed[i]->objectName() == "brick-knob")
                static_cast<Knob *>(placed[i])->setRowHeight(height);
        }
        table.size(frame->grid, rows, 48);
        for (const char *key : {"mix.cue", "output.mix.mute"})
            if (QString(key).startsWith(family + ".") && !shown(key) && !frozen.contains(key))
                frozen << key;
        if (options.frozen && !frozen.isEmpty()) {
            frame->addRow(options.frozen(family, frozen));
            any = true;
        }
        if (!any) {
            delete frame;
            return nullptr;
        }
        return frame;
    }

    QGroupBox *column(int strip, bool output)
    {
        auto box = new QGroupBox(stripName(strip));
        box->setObjectName("mixer-strip");
        box->setProperty("output", output);
        box->setProperty("mixerStrip", strip);
        box->setProperty("blockKey", blockKey(lanes, strip));
        tintBox(box, block(strip)["color"].toString());
        titles[strip].append(box);
        auto stack = new QVBoxLayout(box);
        stack->setContentsMargins(4, 8, 4, 4);
        stack->setSpacing(4);
        return box;
    }
    void addPanel(QVector<QGroupBox *> &boxes, int strip, int tab, QWidget *frame, bool output)
    {
        if (!frame)
            return;
        if (!boxes[tab]) {
            boxes[tab] = column(strip, output);
            pages[tab]->insertWidget(pages[tab]->count() - 1, boxes[tab], 0, Qt::AlignTop);
        }
        static_cast<QVBoxLayout *>(boxes[tab]->layout())->addWidget(frame);
    }
    int sendTo(int strip, const QString &output) const
    {
        const auto destinations = lane(strip)["destinations"].toArray();
        for (int d = 0; d < destinations.size(); ++d) {
            const auto target = destinations.at(d).toObject()["lane"].toString();
            for (const auto &other : lanes)
                if (other.toObject()["id"] == target && other.toObject()["outputId"] == output)
                    return d;
        }
        return -1;
    }
    // Fader, meter, mute, Cue send and reset at the foot of the Mixeur column.
    void mixSection(QVBoxLayout *stack, int strip, int faderOp, const QJsonObject &fader, const QJsonObject &faderArgs,
                    const QString &family, const QString &muteKey, bool laneMute)
    {
        const auto id = laneId(strip);
        const auto tinted = tint(family);
        auto row = new QHBoxLayout;
        const auto faderControl = fader["control"].toString();
        if (faderOp >= 0 && shown(family + "." + faderControl)) {
            const auto key = valueKey(id, faderOp, faderControl);
            expect(strip, key);
            auto control = static_cast<Fader *>(knob(strip, key, family, fader, faderArgs, value(key), true));
            control->setObjectName("brick-fader");
            auto faderColumn = new QVBoxLayout;
            if (auto caption = faderCaption(control, family, family + "." + faderControl))
                faderColumn->addWidget(caption);
            faderColumn->addWidget(control, 1);
            if (!control->printsValue()) {
                auto text = new QLabel(control->text());
                text->setObjectName("brick-fader-value");
                text->setAlignment(Qt::AlignCenter);
                control->watchers.append([control, text] { text->setText(control->text()); });
                faderColumn->addWidget(text);
            }
            row->addLayout(faderColumn, 1);
        }
        // Beside a fader that lies down, the meter would be as low as it is: it takes a line of its own.
        const bool low = faderOp < 0 || !shown(family + "." + faderControl)
            || Fader::liesDown(Fader::styleOf(shapeOf(family, family + "." + faderControl, "fader")));
        if (low) {
            meter[strip]->setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Fixed);
            meter[strip]->setFixedHeight(44);
            stack->addLayout(row);
            stack->addWidget(meter[strip]);
        } else {
            row->addWidget(meter[strip]);
            stack->addLayout(row, 1);
        }
        // An explicitly chosen display at the end of the lane takes the place of the stock meter.
        if (pointsOf(strip).contains(-1) && bricks["probeModes"][blockKey(lanes, strip)]["end"].isString())
            meter[strip]->hide();
        auto switches = new QHBoxLayout;
        const auto muteName = muteKey.section(':', -1);
        if (!options.graph.contains("host") && shown(laneMute ? QString(family + ".mute") : family + "." + muteName)) {
            expect(strip, muteKey);
            // The Mix mute also carries the lane mute saved in the model: one switch, both states.
            const auto laneKey = id + ":@mute";
            auto *lane = laneMute || !options.bind ? nullptr : options.bind(laneKey);
            const auto muteTitle = labelOf(family, "mute", QObject::tr("Muet"));
            switches->addWidget(
                tag(toggle(strip, muteKey, muteTitle, muteTitle, muteTitle, value(muteKey), lookOf(family, family + ".mute"), false,
                           lane, laneKey, "mute"),
                    family + ".mute"));
        } else if (!options.graph.contains("host")) {
            restore(muteKey);
            restore(id + ":@mute");
        }
        const int cue = lane(strip)["kind"] == "source" ? sendTo(strip, "cue") : -1;
        if (cue >= 0 && shown("mix.cue")) {
            const auto key = sendKey(id, cue, "mute");
            expect(strip, key);
            const auto cueTitle = labelOf("mix", "cue", QObject::tr("Cue"));
            switches->addWidget(tag(toggle(strip, key, cueTitle, cueTitle, cueTitle, value(key), lookOf("mix", "mix.cue"), true, nullptr, {}, "cue"), "mix.cue"));
        } else if (cue >= 0)
            restore(sendKey(id, cue, "mute"));
        stack->addLayout(switches);
        auto restore = new QPushButton(QObject::tr("Réinitialiser"));
        restore->setObjectName("reset-strip");
        restore->setToolTip(QObject::tr("Rétablir les réglages enregistrés dans le modèle pour cette tranche"));
        connect(restore, &QPushButton::clicked, this, [this, strip] {
            QStringList keys;
            for (const auto &apply : std::as_const(resets[strip]))
                if (const auto key = apply(); !key.isEmpty())
                    keys << key;
            for (const auto &refresh : std::as_const(refreshes[strip]))
                refresh();
            for (int i = 0; i < editors.size(); ++i)
                if (editorLocation[i].first == strip)
                    editors[i]->reset();
            notifyEdited(keys);
        });
        stack->addWidget(restore);
    }
    void probe(QBoxLayout *stack, int strip)
    {
        const auto kind = lane(strip)["kind"].toString();
        QWidget *holder = nullptr;
        scope[strip] = measure(kind == "source" && !options.graph.contains("host") ? QObject::tr("Après le Mix · dBFS") : QObject::tr("Sortie · dBFS"),
                               holder, strip, -1);
        stack->addWidget(holder);
    }
    // Both EQ families use the same editor and contract. Source SynthDefs use the raw field names;
    // output SynthDefs prefix them with eq, as declared by the engine's portable graph.
    static QString eqControlName(const QString &family, const QString &field)
    {
        return family == "output.eq" ? "eq" + field.left(1).toUpper() + field.mid(1) : field;
    }
    EqEditor *makeEqualizer(int strip, int index, const QJsonObject &op)
    {
        const auto id = laneId(strip);
        const auto family = op["family"].toString();
        const auto contract = options.eqContract["controls"].toObject();
        const auto args = op["args"].toObject();
        QJsonObject settings;
        for (auto it = contract.begin(); it != contract.end(); ++it) {
            const auto name = eqControlName(family, it.key());
            const auto spec = it.value().toObject();
            const double v = args.contains(name) ? args[name].toDouble() : spec["default"].toDouble();
            settings[it.key()] = spec["boolean"].toBool() ? QJsonValue(v != 0) : QJsonValue(v);
        }
        auto *binding = new BusEqControls;
        eqBindings.append(binding);
        binding->locked = [this, family](const std::string &key) {
            const auto field = QString::fromStdString(key);
            return !shown(family + "." + eqControlName(family, field));
        };
        binding->find = [this, id, index, family](const std::string &key) -> std::atomic<float> * {
            const auto field = QString::fromStdString(key);
            return value(valueKey(id, index, eqControlName(family, field)));
        };
        // Labels renamed in the maquette replace those of the contract.
        auto eqContract = options.eqContract;
        auto eqLabels = eqContract["labels"].toObject();
        for (auto it = contract.begin(); it != contract.end(); ++it) {
            const auto custom
                = bricks["labels"][family + "." + eqControlName(family, it.key())].toString();
            if (custom.isEmpty())
                continue;
            auto entry = eqLabels[it.key()].toObject();
            entry["label"] = naming.expand(custom, entry["label"].toString());
            eqLabels[it.key()] = entry;
        }
        eqContract["labels"] = eqLabels;
        std::function<void(QWidget *, const QString &)> decorate;
        if (family == "eq")
            decorate = [id, strip, index, family](QWidget *widget, const QString &field) {
                const auto name = eqControlName(family, field);
                widget->setProperty("brickKey", family + "." + name);
                widget->setProperty("mixerKey", valueKey(id, index, name));
                widget->setProperty("mixerStrip", strip);
                widget->setProperty("portableFamily", family);
            };
        auto editor = new EqEditor(eqContract, settings, binding, colors, knobOf(family), decorate);
        editor->setParent(this);
        editor->hide();
        if (options.keepValues) {
            QJsonObject tried;
            for (auto it = contract.begin(); it != contract.end(); ++it) {
                const auto name = eqControlName(family, it.key());
                if (!shown(family + "." + name))
                    restore(valueKey(id, index, name));
                else if (auto *atomic = binding->find(it.key().toStdString()))
                    tried[it.key()] = it.value().toObject()["boolean"].toBool() ? QJsonValue(*atomic != 0)
                                                                              : QJsonValue(double(*atomic));
            }
            // A restored crossover may cross the one being tried, which the editor refuses as a whole: both go back.
            const auto *low = binding->find("lowMidFreq"), *high = binding->find("midHighFreq");
            if (low && high && *low >= *high)
                for (const char *name : {"lowMidFreq", "midHighFreq"}) {
                    const QString parameter(name);
                    restore(valueKey(id, index, eqControlName(family, parameter)));
                    tried.remove(parameter);
                }
            editor->apply(tried);
        }
        editors.append(editor);
        editorLocation.append({strip, index});
        for (const QJsonValue item : op["controls"].toArray()) {
            const auto name = item["control"].toString();
            const auto field = family == "output.eq" ? name.mid(2, 1).toLower() + name.mid(3) : name;
            if (!shown(family + "." + name) || !contract.contains(field))
                continue;
            const auto spec = contract[field].toObject();
            const bool boolean = spec["boolean"].toBool();
            Scale range{spec["min"].toDouble(), spec["max"].toDouble(1), spec["warp"] == "exp"};
            const auto key = valueKey(id, index, name);
            auto *atomic = value(key);
            offer(strip, key, eqLabels[field].toObject()["label"].toString(field), name, boolean,
                  [range, boolean](double u) { return boolean ? float(u >= .5) : float(range.fromUnit(u)); },
                  [editor, atomic, field, boolean] {
                      if (!atomic)
                          return;
                      editor->apply({{field, boolean ? QJsonValue(*atomic != 0) : QJsonValue(double(*atomic))}});
                      // Refused by the editor (crossovers that would cross): the engine gets the kept value back.
                      *atomic = boolean ? float(editor->state().flag(field)) : float(editor->state().number(field));
                  },
                  [atomic, range, boolean] {
                      return boolean ? double(*atomic != 0) : range.toUnit(atomic->load());
                  },
                  [editor, field, range, boolean](double u) {
                      editor->apply({{field, boolean ? QJsonValue(u >= .5) : QJsonValue(range.fromUnit(u))}});
                  });
        }
        editor->changed = [this, id, index, family](const QStringList &fields) {
            QStringList keys;
            for (const auto &field : fields)
                keys << valueKey(id, index, eqControlName(family, field));
            notifyEdited(keys);
        };
        return editor;
    }
    bool eqFieldsEditable(const QJsonObject &op) const
    {
        const auto family = op["family"].toString();
        const auto controls = op["controls"].toArray();
        return std::any_of(controls.begin(), controls.end(), [this, family](const QJsonValue &c) {
            return shown(family + "." + c.toObject()["control"].toString());
        });
    }
    // Master and Cue retain their compact preview and their existing equalizer page.
    QWidget *eqPreview(int strip, int index, const QJsonObject &op)
    {
        const auto tinted = tint(op["family"].toString());
        auto *editor = makeEqualizer(strip, index, op);
        editor->setProperty("portableDsp", "output.eq");
        outputEditors.append(editors.size() - 1);
        // Hidden only when every setting of the equalizer is a constant; otherwise each frozen field stays locked.
        const bool editable = eqFieldsEditable(op);
        eqEditable |= editable;
        if (!editable) {
            if (!options.frozen)
                return nullptr;
            // The settings are too many for a list: the panel only says that the equalizer is frozen.
            auto frame = panel(op["familyName"].toString(), "output.eq", {});
            frame->addRow(new QLabel(QObject::tr("Tous les réglages sont figés.")));
            return frame;
        }
        const auto previewKey = "output.eq:" + op["id"].toString();
        expect(strip, previewKey);
        const int which = outputEditors.size() - 1;
        auto preview = new EqPreview(editor->state(), colors, [this, which] { openEq(which); });
        preview->setProperty("portableDsp", "output.eq");
        claim(preview, strip, previewKey);
        editor->updated = [preview] { preview->update(); };
        return preview;
    }
    // Inserted/source EQ stays in its own lane and tab, with the full graph and band editor, not a generic grid.
    QWidget *eqPanel(int strip, int index, const QJsonObject &op)
    {
        const auto family = op["family"].toString();
        const auto tinted = tint(family);
        auto *frame = panel(naming.step, family, op["sheet"].toObject());
        QStringList frozen;
        const bool active = stepState(frame, strip, index, op, frozen);
        const bool editable = eqFieldsEditable(op);
        if (editable) {
            auto *editor = makeEqualizer(strip, index, op);
            const auto key = family + ":" + op["id"].toString();
            expect(strip, key);
            claim(editor, strip, key);
            frame->addRow(editor);
            editor->show();
            const auto table = Table::read(dspStyle(family), 4);
            QList<QWidget *> placed;
            QList<QSize> spans;
            QList<int> pins;
            for (const auto &caption : Table::order(table.captions)) {
                placed << element(caption, table.captions[caption].toObject(), family, strip, index);
                spans << Table::spanOf(table.captions[caption].toObject());
                pins << table.cells[caption].toInt(-1);
            }
            const auto rects = gridCells(spans, pins, table.columns);
            int rows = 0;
            for (qsizetype i = 0; i < placed.size(); ++i) {
                frame->grid->addWidget(placed[i], rects[i].y(), rects[i].x(), rects[i].height(), rects[i].width());
                rows = std::max(rows, rects[i].y() + rects[i].height());
            }
            table.size(frame->grid, rows, 48);
        } else {
            // No editable EQ: restore the frozen values without constructing an unused editor.
            for (const auto &item : op["controls"].toArray())
                restore(valueKey(laneId(strip), index, item.toObject()["control"].toString()));
        }
        // The whole equalizer is one component; frozen fields retain their value and are not changed by its gestures.
        if (options.frozen) {
            for (const auto &item : op["controls"].toArray()) {
                const auto key = family + "." + item.toObject()["control"].toString();
                if (!shown(key))
                    frozen << key;
            }
            if (!frozen.isEmpty())
                frame->addRow(options.frozen(family, frozen));
        }
        if (!editable && !active && (!options.frozen || frozen.isEmpty())) {
            delete frame;
            return nullptr;
        }
        return frame;
    }
    int homeOf(int strip) const
    {
        const int tab = block(strip)["tab"].toInt();
        return tab > 0 && tab <= tabNames.size() ? tab : 0;
    }
    // Operations measured on the way of a lane, in order. The end of the lane (-1) is measured unless it was removed.
    QList<int> pointsOf(int strip) const
    {
        if (explicitPresentation()) return {};
        const auto all = bricks["probes"].toObject();
        const auto key = blockKey(lanes, strip);
        if (!all.contains(key))
            return {-1};
        QList<int> points;
        for (const auto &at : all[key].toArray())
            points << pointIndex(lane(strip), at.toString());
        std::sort(points.begin(), points.end());
        return points;
    }
    // Meters added to the tables: after the step of their panel, or at the moment chosen on a page (-1, the end).
    static bool isKind(const QJsonValue &element, const char *kind) { return element["kind"].toString() == QLatin1String(kind); }
    QSet<int> metersOf(int strip) const
    {
        QSet<int> points;
        if (explicitPresentation()) {
            const auto collect = [&](const auto &self, const QJsonObject &table) -> void {
                for (const QJsonValue element : table["elements"].toObject()) {
                    if (isKind(element, "group"))
                        self(self, element["table"].toObject());
                    else if ((isKind(element, "meter") || isKind(element, "spectrogram"))
                             && element["laneId"] == lane(strip)["id"])
                        points << pointIndex(lane(strip), element["at"].toString("end"));
                }
            };
            for (const QJsonValue page : bricks["pages"].toObject())
                collect(collect, page.toObject());
            return points;
        }
        const auto ops = lane(strip)["ops"].toArray();
        const auto dsp = bricks["dsp"].toObject();
        for (auto style = dsp.begin(); style != dsp.end(); ++style)
            for (const QJsonValue element : style.value().toObject()["elements"].toObject())
                if ((isKind(element, "meter") || isKind(element, "spectrogram")))
                    for (int i = 0; i < ops.size(); ++i)
                        if (ops.at(i)["family"].toString() == style.key())
                            points << i;
        for (const QJsonValue page : bricks["pages"].toObject())
            for (const QJsonValue element : page["elements"].toObject())
                if ((isKind(element, "meter") || isKind(element, "spectrogram"))
                    && element["lane"].toString() == blockKey(lanes, strip))
                    points << pointIndex(lane(strip), element["at"].isUndefined() ? QString("end") : element["at"].toString());
        return points;
    }
    // Operations of a lane whose signal is read, for a spectrum or a meter.
    QList<int> readAt(int strip) const
    {
        auto all = metersOf(strip);
        for (const int point : pointsOf(strip))
            all << point;
        all.remove(-1);
        QList<int> points(all.begin(), all.end());
        std::sort(points.begin(), points.end());
        return points;
    }
    // Rank of a measure among all those of the model: lanes of the graph, then their operations (probe_points).
    int rankOf(int strip, int index) const
    {
        int rank = 0;
        for (int lane = 0; lane <= strip; ++lane)
            for (const int point : readAt(lane))
                rank += lane < strip || point < index;
        return rank;
    }
    Scope *measure(const QString &where, QWidget *&holder, int strip, int index)
    {
        const auto mode = bricks["probeModes"][blockKey(lanes, strip)][pointId(lane(strip), index)].toString(
            bricks["probe"].toString("spectrogram"));
        const bool instant = mode == "spectrum";
        const int height = options.theme ? 4 * options.theme->property("compactHeight").toInt() : 104;
        Scope *scope = nullptr;
        holder = new QWidget;
        holder->setProperty("stackItem", "probe:" + pointId(lane(strip), index));
        auto column = new QVBoxLayout(holder);
        column->setContentsMargins(0, 0, 0, 0);
        column->setSpacing(4);
        if (mode == "meter") {
            auto *added = new Meter(colors);
            added->setFixedHeight(height);
            (index < 0 ? laneMeters[strip] : pointMeters[rankOf(strip, index)]) << added;
            column->addWidget(added);
        } else {
            scope = new Scope(colors, instant, height);
            column->addWidget(scope);
        }
        auto text = new QLabel(where);
        text->setObjectName("probe-place");
        column->addWidget(text);
        return scope;
    }
    FilePlayer *fileWidget(int strip) {
        if(files[strip])return files[strip];
        const auto row=lane(strip);
        files[strip]=row["file"]["link"].toBool() ? static_cast<FilePlayer*>(new LinkPlayer(row["file"]["loop"].toBool())) : new FilePlayer(row["file"]["loop"].toBool());
        files[strip]->setProperty("fileLaneId",row["id"].toString());
        files[strip]->setProperty("fileOpId",row["sourceId"].toString()+"#file");
        if(auto *linked=dynamic_cast<LinkPlayer*>(files[strip])) {
            linked->beatGrid->setEditable(shown("fileLink.gridBpm"),shown("fileLink.gridOffset"));
        }
        return files[strip];
    }
    void laneStrip(int strip)
    {
        const auto row = lane(strip);
        const auto id = row["id"].toString();
        const auto kind = row["kind"].toString();
        const bool output = kind != "source";
        QVector<QGroupBox *> boxes(tabNames.size() + 1, nullptr);
        // Tab of the lane: Mixeur unless the maquette gives it another one.
        const int home = homeOf(strip);
        auto box = boxes[home] = column(strip, output);
        auto stack = static_cast<QVBoxLayout *>(box->layout());
        // A source that is an audio file has its player at the head of its strip.
        if (row.contains("file")) {
            auto *player=fileWidget(strip);
            bool placed=false;
            for(const QJsonValue page:bricks["pages"].toObject())
                for(const QJsonValue element:page["elements"].toObject())
                    if(isKind(element,"link-player") && element["lane"]==blockKey(options.graph["lanes"].toArray(),strip))placed=true;
            if(!placed)stack->addWidget(player);
        }
        const auto points = pointsOf(strip);
        // Alone, the probe of the lane heads its strip. Among others, it takes its place in the order of the sound.
        const bool alone = points == QList<int>{-1};
        if (alone)
            probe(stack, strip);
        const auto ops = row["ops"].toArray();
        QHash<QString, int> totals, counts;
        for (const auto &item : ops)
            if (item.toObject().contains("family"))
                ++totals[item.toObject()["family"].toString()];
        int faderOp = -1;
        QJsonObject fader, faderArgs;
        QString faderFamily, faderStep;
        QString muteKey = id + ":@mute";
        bool laneMute = true;
        // Bands and pairs of a splitter: one column each, with its steps and the level of its sum.
        const auto bands = row["bands"].toArray();
        naming = {};
        naming.strip = stripName(strip);
        QHash<int, int> bandOf;
        QVector<QVector<QGroupBox *>> bandBoxes(bands.size(), QVector<QGroupBox *>(tabNames.size() + 1, nullptr));
        for (int b = 0; b < bands.size(); ++b)
            bandOf.insert(bands.at(b).toObject()["bus"].toInt(), b);
        auto bandColumn = [&](int b, int tab) {
            auto &slot = bandBoxes[b][tab];
            if (!slot) {
                slot = new QGroupBox(bandName(strip, b));
                slot->setObjectName("mixer-band");
                slot->setProperty("mixerStrip", strip);
                slot->setProperty("blockKey", blockKey(lanes, strip, b));
                tintBox(slot, block(strip, b)["color"].toString());
                auto layout = new QVBoxLayout(slot);
                layout->setContentsMargins(4, 8, 4, 4);
                layout->setSpacing(4);
                if (sheets()) {
                    // The level of a branch is the gain of its sum (mx_laneSum): sheet of that SynthDef.
                    auto sheet = new QToolButton;
                    sheet->setObjectName("brick-sheet");
                    sheet->setText(QObject::tr("Fiche"));
                    sheet->setToolTip(QObject::tr("Ouvrir la fiche de la somme des branches"));
                    connect(sheet, &QToolButton::clicked, this,
                            [this] { options.help("synthdef", "mx_laneSum_{width}", {}); });
                    layout->addWidget(sheet, 0, Qt::AlignRight);
                }
                // The band columns stand before their lane in the Mixeur page, in the other tabs with it.
                pages[tab]->insertWidget(pages[tab]->count() - 1, slot, 0, Qt::AlignTop);
            }
            return slot;
        };
        // A probe stands under the step it measures: in the same tab, and in the column of its band.
        auto measureAfter = [&](int index, const QString &name, int band, int tab) {
            if (!points.contains(index))
                return;
            QWidget *holder = nullptr;
            pointScope[rankOf(strip, index)] = measure(name + " · dBFS", holder, strip, index);
            if (band >= 0)
                static_cast<QVBoxLayout *>(bandColumn(band, tab)->layout())->addWidget(holder);
            else
                addPanel(boxes, strip, tab, holder, output);
        };
        measureAfter(256, QObject::tr("Entrée du couloir"), -1, home);
        for (int b = 0; b < bands.size(); ++b)
            measureAfter(256 + bands.at(b)["bus"].toInt(), QObject::tr("Entrée de bande"), b, home);
        for (int index = 0; index < ops.size(); ++index) {
            const auto op = ops.at(index).toObject();
            const int band = bandOf.value(op["bus"].toInt(), -1);
            if (op["kind"] == "laneFile" && op["id"] != row["sourceId"].toString()+"#file") {
                auto player=new FilePlayer(op["args"]["loop"].toDouble()!=0);
                player->setProperty("fileLaneId",id);
                player->setProperty("fileOpId",op["id"].toString());
                addPanel(boxes,strip,home,player,output);
            }
            if (!op.contains("family")) {
                measureAfter(index, op["kind"] == "input" ? QObject::tr("Signal reçu") : QObject::tr("Après la somme"), band,
                             home);
                continue;
            }
            const auto family = op["family"].toString();
            naming.rank = ++counts[family];
            naming.total = totals[family];
            naming.band = band < 0 ? QString() : bands.at(band)["name"].toString();
            QStringList skip;
            for (const auto &item : op["controls"].toArray()) {
                const auto control = item.toObject();
                const auto name = control["control"].toString();
                if ((family == "mix" && name == "volume") || (family == "output.mix" && name == "mixVolume")) {
                    faderOp = index;
                    fader = control;
                    faderArgs = op["args"].toObject();
                    faderFamily = family;
                    skip << name;
                }
                if (family == "mix" && name == "mute") {
                    muteKey = valueKey(id, index, name);
                    laneMute = false;
                    skip << name;
                }
            }
            // Every label of the step may name it, the ones drawn outside a panel too.
            naming.step = titleOf(family, op["familyName"].toString(family));
            if (faderOp == index)
                faderStep = naming.step;
            if (family == "output.eq") {
                auto *preview = eqPreview(strip, index, op);
                if (op["inserted"].toBool()) {
                    auto *frame = panel(naming.step, family, op["sheet"].toObject());
                    QStringList frozen;
                    bool any = stepState(frame, strip, index, op, frozen);
                    if (preview)
                        frame->addRow(preview);
                    if (options.frozen && !frozen.isEmpty()) {
                        frame->addRow(options.frozen(family, frozen));
                        any = true;
                    }
                    if (preview || any)
                        preview = frame;
                    else
                        delete frame;
                }
                if (preview) {
                    if (band >= 0)
                        static_cast<QVBoxLayout *>(bandColumn(band, home)->layout())->addWidget(preview);
                    else
                        stack->addWidget(preview);
                }
                measureAfter(index, QObject::tr("Après %1").arg(naming.step), band, home);
                continue;
            }
            const int tab = movable(family) && tabOf(family) ? tabOf(family) : home;
            auto *frame = family == "eq" ? eqPanel(strip, index, op) : stepPanel(strip, index, op, skip);
            if (frame)
                frame->setProperty("stackItem", "step:" + op["id"].toString());
            if(frame && family=="fileLink")
                static_cast<QVBoxLayout*>(fileWidget(strip)->layout())->addWidget(frame);
            else if (frame && band >= 0)
                static_cast<QVBoxLayout *>(bandColumn(band, tab)->layout())->addWidget(frame);
            else
                addPanel(boxes, strip, tab, frame, output);
            measureAfter(index, op["kind"] == "input" ? naming.step : QObject::tr("Après %1").arg(naming.step), band,
                         tab);
        }
        for (int b = 0; b < bands.size(); ++b)
            if (shown("band.level")) {
                const auto band = bands.at(b).toObject();
                const auto gain = band["gain"].toObject();
                const auto key = bandGainKey(id, band);
                const QJsonObject level{{"control", gain["control"]},
                                        {"label", QObject::tr("Niveau de la branche")},
                                        {"labelKey", "band.level"},
                                        {"min", 0},
                                        {"max", 4},
                                        {"display", "db"}};
                expect(strip, key);
                naming.rank = b + 1;
                naming.total = int(bands.size());
                naming.band = band["name"].toString();
                naming.step = QObject::tr("Bandes et paires");
                const auto tinted = tint("band");
                auto fader = knob(strip, key, "band", level, {}, value(key), true);
                fader->setObjectName("brick-fader");
                auto layout = static_cast<QVBoxLayout *>(bandColumn(b, home)->layout());
                auto *group = new QWidget;
                group->setProperty("stackItem", "level");
                layout->addWidget(group);
                layout = new QVBoxLayout(group);
                layout->setContentsMargins(0, 0, 0, 0);
                if (auto caption = faderCaption(static_cast<Fader *>(fader), "band", "band.level"))
                    layout->addWidget(caption);
                layout->addWidget(fader, 1);
            }
        if (options.frozen && !shown("band.level"))
            for (int b = 0; b < bands.size(); ++b) {
                restore(bandGainKey(id, bands.at(b).toObject()));
                bandColumn(b, home)->layout()->addWidget(options.frozen("band", {"band.level"}));
            }
        const auto selector = bricks["pages"][QString::number(home)]["selector"].toArray();
        // An explicitly placed view can be empty (all its controls have been moved or frozen).
        for (int b = 0; b < bands.size(); ++b)
            if (selector.contains(blockKey(lanes, strip, b)))
                bandColumn(b, home);
        naming.rank = naming.total = 1;
        naming.band.clear();
        naming.step = faderStep;
        // The foot of the lane follows its Mix. Without one, it stays in the tab of the lane.
        const int foot = movable(faderFamily) && !faderFamily.isEmpty() && tabOf(faderFamily) ? tabOf(faderFamily) : home;
        if (foot != home) {
            if (!boxes[foot]) {
                boxes[foot] = column(strip, output);
                pages[foot]->insertWidget(pages[foot]->count() - 1, boxes[foot], 0, Qt::AlignTop);
            }
            stack = static_cast<QVBoxLayout *>(boxes[foot]->layout());
        }
        auto *mix = new QWidget;
        mix->setProperty("stackItem", "mix");
        mix->setProperty("mixerStrip", strip);
        auto *section = new QVBoxLayout(mix);
        section->setContentsMargins(0, 0, 0, 0);
        stack->addWidget(mix);
        mixSection(section, strip, faderOp, fader, faderArgs, faderFamily.isEmpty() ? QString("mix") : faderFamily,
                   muteKey, laneMute);
        if (!alone && points.contains(-1))
            probe(stack, strip);
        // Everything of the lane stands elsewhere: no empty column.
        if (!box->layout()->count() && !selector.contains(blockKey(lanes, strip))) {
            titles[strip].removeOne(box);
            delete box;
            return;
        }
        pages[home]->insertWidget(pages[home]->count() - 1, box, 0, Qt::AlignTop);
    }
    // Only reorder whole sections within their own box. Control bindings never change.
    void arrangeStack(QGroupBox *box)
    {
        auto *layout = static_cast<QVBoxLayout *>(box->layout());
        const auto order = bricks["stacks"][box->property("blockKey").toString()].toArray();
        int at = 0;
        for (int i = 0; i < layout->count(); ++i)
            if (auto *widget = layout->itemAt(i)->widget(); widget && widget->property("stackItem").isValid()) {
                at = i;
                break;
            }
        for (const auto &item : order) {
            for (int i = at; i < layout->count(); ++i) {
                auto *w = layout->itemAt(i)->widget();
                if (w && w->property("stackItem").toString() == item.toString()) {
                    layout->insertItem(at++, layout->takeAt(i));
                    break;
                }
            }
        }
        layout->addStretch();
    }
    // A selector owns only the presentation. Move the actual columns, with their original widgets and bindings,
    // into the Qt stack; the current tab index is the only selection state.
    void arrangeSelector(int tab, QList<QGroupBox *> &boxes, const QJsonArray &members)
    {
        if (members.isEmpty())
            return;
        QList<QGroupBox *> selected;
        for (const auto &member : members) {
            const auto key = member.toString();
            const auto found = std::find_if(boxes.begin(), boxes.end(), [&](const QGroupBox *box) {
                return box->property("blockKey").toString() == key;
            });
            if (found == boxes.end() || selected.contains(*found))
                throw std::runtime_error("Sélecteur de tranches : bloc absent ou répété : " + key.toStdString());
            selected << *found;
        }
        auto *group = new QGroupBox(QObject::tr("Tranches"));
        group->setObjectName("mixer-view-selector");
        group->setProperty("viewAnchor", members.first().toString());
        auto *layout = new QVBoxLayout(group);
        auto *choice = new QTabBar(group);
        choice->setObjectName("mixer-view-choice");
        choice->setAccessibleName(QObject::tr("Tranche affichée"));
        choice->setExpanding(false);
        choice->setUsesScrollButtons(true);
        choice->setElideMode(Qt::ElideRight);
        auto *stack = new QStackedWidget(group);
        stack->setObjectName("mixer-view-stack");
        const int at = boxes.indexOf(selected.first());
        boxes.insert(at, group);
        for (auto *box : selected) {
            boxes.removeOne(box);
            pages[tab]->removeWidget(box);
            const int index = choice->addTab(box->title());
            choice->setTabToolTip(index, box->title());
            stack->addWidget(box);
        }
        connect(choice, &QTabBar::currentChanged, stack, &QStackedWidget::setCurrentIndex);
        layout->addWidget(choice);
        layout->addWidget(stack);
    }
    // A page whose table was laid out in the maquette. Its blocks leave the single row for the cells they were given.
    void arrange(int tab)
    {
        const auto chosen = bricks["pages"][QString::number(tab)].toObject();
        auto boxes = blocksOf(tab);
        for (auto *box : boxes)
            arrangeStack(box);
        arrangeSelector(tab, boxes, chosen["selector"].toArray());
        // Without a lane, a page can still hold its captions.
        if (chosen.isEmpty() || (boxes.isEmpty() && chosen["elements"].toObject().isEmpty()))
            return;
        const auto table = Table::read(chosen, std::clamp(int(boxes.size()), 1, mostPageColumns));
        const auto spanOf = chosen["spans"].toObject();
        QList<QSize> spans;
        QList<int> pins;
        for (const auto *box : boxes) {
            const auto key = pageBlockKey(box);
            const auto span = spanOf[key].toArray();
            spans << QSize(std::max(1, span.at(0).toInt()), std::max(1, span.at(1).toInt()));
            pins << table.cells[key].toInt(-1);
        }
        QList<QWidget *> placed(boxes.begin(), boxes.end());
        naming = {};
        for (const auto &key : Table::order(table.captions)) {
            const auto from = table.captions[key].toObject();
            int strip = -1;
            for (int i = 0; i < lanes.size(); ++i)
                if (blockKey(lanes, i) == from["lane"].toString())
                    strip = i;
            // The page repeats nothing: its texts name the lane shown.
            naming.strip = strip < 0 ? QString() : stripName(strip);
            placed << element(key, from, {}, strip, -1);
            spans << Table::spanOf(table.captions[key].toObject());
            pins << table.cells[key].toInt(-1);
        }
        auto ground = new QWidget;
        ground->setObjectName("mixer-table");
        auto grid = new QGridLayout(ground);
        grid->setContentsMargins(0, 0, 0, 0);
        grid->setSpacing(6);
        const auto rects = gridCells(spans, pins, table.columns);
        int rows = 0;
        for (qsizetype i = 0; i < placed.size(); ++i) {
            pages[tab]->removeWidget(placed[i]);
            grid->addWidget(placed[i], rects[i].y(), rects[i].x(), rects[i].height(), rects[i].width(), Qt::AlignTop);
            rows = std::max(rows, rects[i].y() + rects[i].height());
        }
        table.size(grid, rows, 24);
        pages[tab]->insertWidget(0, ground, 0, Qt::AlignTop);
    }
    void openEq(int which)
    {
        if (!eqPage)
            return;
        showEqualizer(which);
        tabs->setCurrentWidget(eqPage);
    }
    QWidget *scrolled(QHBoxLayout *&row)
    {
        auto area = new QScrollArea;
        area->setWidgetResizable(true);
        auto content = new QWidget;
        row = new QHBoxLayout(content);
        row->setSpacing(6);
        row->addStretch();
        area->setWidget(content);
        return area;
    }
    void buildEqTab()
    {
        if (outputEditors.isEmpty() || !eqEditable)
            return;
        eqPage = new QWidget;
        eqPage->setObjectName("mixer-eq-tab");
        auto layout = new QVBoxLayout(eqPage);
        auto head = new QHBoxLayout;
        eqChoice = new QButtonGroup(eqPage);
        eqStack = new QStackedWidget;
        for (int i = 0; i < outputEditors.size(); ++i) {
            const int editor = outputEditors[i];
            auto choice = new QToolButton;
            const auto outputId = lane(editorLocation[editor].first)["outputId"].toString();
            choice->setObjectName("eq-choose-" + (outputId.isEmpty() ? QString::number(i) : outputId));
            const QString name = stripName(editorLocation[editor].first);
            choice->setText(outputId.isEmpty() && outputEditors.size() > 1 ? QString("%1 · %2").arg(name).arg(i + 1) : name);
            choice->setCheckable(true);
            choice->setChecked(!i);
            eqChoice->addButton(choice, i);
            head->addWidget(choice);
            auto area = new QScrollArea;
            area->setObjectName(QString("eq-scroll-%1").arg(i));
            area->setWidgetResizable(true);
            area->setWidget(editors[editor]);
            eqStack->addWidget(area);
        }
        if (sheets()) {
            auto sheet = new QToolButton;
            sheet->setObjectName("brick-sheet");
            sheet->setText(QObject::tr("Fiche"));
            sheet->setToolTip(QObject::tr("Ouvrir la fiche DSP de l’égaliseur"));
            connect(sheet, &QToolButton::clicked, this, [this] { options.help("output", "eq", {}); });
            head->addWidget(sheet);
        }
        head->addStretch();
        connect(eqChoice, &QButtonGroup::idClicked, eqStack, &QStackedWidget::setCurrentIndex);
        layout->addLayout(head);
        layout->addWidget(eqStack, 1);
    }

    // Settings of the base: a tab of their own, whatever the maquette. The editor has none: it shows what stands there.
    QWidget *configuration()
    {
        auto page = new QWidget;
        page->setObjectName("mixer-configuration");
        auto column = new QVBoxLayout(page);
        if (options.device)
            column->addWidget(options.device);
        else {
            auto stand = new QLabel(QObject::tr("Pilote, tampon, entrées et sorties : ces réglages apparaissent ici "
                                                "dans le portable."));
            stand->setWordWrap(true);
            column->addWidget(stand);
        }
        return scrollPage(page);
    }
    static QWidget *scrollPage(QWidget *page)
    {
        auto area = new QScrollArea;
        area->setFrameShape(QFrame::NoFrame);
        area->setWidgetResizable(true);
        area->setWidget(page);
        return area;
    }
    void addControllers()
    {
        if (options.control) {
            // Levels and switches of the foot first: they take the first numbers of their channel.
            std::stable_sort(bindings.begin(), bindings.end(), [](const Binding &a, const Binding &b) {
                auto rank = [](const Binding &one) {
                    return ControlMap::level(one) ? 0 : one.control == "mute" || one.control == "cue" ? 1 : 2;
                };
                return a.strip != b.strip ? a.strip < b.strip : rank(a) < rank(b);
            });
            controllers = new ControlPanel(bindings, bricks["control"].toObject(), options.modelName, options.keepValues);
            controllers->changed = options.control;
            if (options.keepValues || !bricks["control"].toObject()["engines"].toArray().isEmpty())
                tabs->addTab(scrollPage(controllers), QObject::tr("MIDI / OSC"));
            else {
                controllers->setParent(this);
                controllers->hide();
            }
        }
    }
    // Built once the surface knows its graph and its lanes.
    QString notice() const
    {
        QStringList text;
        QMap<QString, QString> families;
        for (const auto &row : lanes)
            for (const auto &item : row.toObject()["ops"].toArray())
                if (item.toObject().contains("family"))
                    families[item.toObject()["family"].toString()] = item.toObject()["familyName"].toString();
        text << QObject::tr("Traitements du modèle");
        for (auto it = families.begin(); it != families.end(); ++it)
            text << "  " + it.value();
        if (options.graph.contains("host"))
            text << QString() << QObject::tr("Bus d’entrée et de sortie fournis par l’hôte VST3. Les commandes visibles sont les paramètres du circuit.");
        else
            text << QString() << QObject::tr("Routage")
             << QObject::tr("Chaque tranche suit le routage du modèle SCMixer : répartitions en bandes, sommes, "
                            "sélecteurs, bus et commande externe des compresseurs. Le fader règle le niveau envoyé "
                            "par la tranche, Muet la coupe, Cue l’envoie vers la sortie Cue.")
             << QString() << QObject::tr("Sondes stéréo")
             << QObject::tr("Les sondes des tranches mesurent après le Mix. Les sondes des bus et des sorties "
                            "mesurent après leurs traitements. D’autres sondes peuvent mesurer en cours de couloir, à "
                            "l’endroit indiqué sous leur spectre. Elles affichent le spectre, les niveaux gauche et "
                            "droit en dBFS et le nombre de clips.")
             << QString() << QObject::tr("Réinitialiser")
             << QObject::tr("Chaque bouton rétablit les réglages enregistrés dans le modèle pour sa tranche ou son "
                            "bus.")
             << QString() << QObject::tr("Contraintes du portable")
             << QObject::tr("La dispersion de hauteur et de temps du décaleur de hauteur vaut 0, la taille de "
                            "fenêtre du décaleur et la durée d’anticipation du limiteur gardent la valeur du "
                            "modèle : FaustCollision ne traduit ces arguments que constants.")
             << QString();
        if (!constants.isEmpty()) {
            text << QObject::tr("Constantes choisies dans SCMixer")
                 << QObject::tr("Ces réglages gardent la valeur écrite ici et n’ont pas de commande :");
            auto sorted = QStringList(constants.cbegin(), constants.cend());
            sorted.sort();
            for (const auto &key : std::as_const(sorted))
                text << "  " + key + " · " + savedText(key);
        }
        return text.join('\n');
    }

public:
    // Probe at the end of each lane (null when it was removed), then the ones placed on their way, in the order of
    // probe_points (profile_data.py).
    QList<Scope *> scope, pointScope;
    // Players of the sources that are audio files, by strip.
    QHash<int, FilePlayer *> files;
    // Meters added by the maquette, by lane for the end of the lane, else by point.
    QList<QList<Meter *>> laneMeters, pointMeters;
    QHash<int, QList<Scope *>> laneHistory, pointHistory;
    int configured = -1;
    QList<Meter *> meter;

    Surface(std::function<void()> onEdit, Options settings)
        : edited(std::move(onEdit))
        , options(std::move(settings))
        , colors(Colors::from(options.theme))
        , bricks(options.layout["interface"].toObject())
        , columnLabels(options.layout["columnLabels"].toObject())
        , lanes(options.graph["lanes"].toArray())
    {
        for (const QJsonValue entry : options.parameterSlots)
            slotKeys.insert(entry["identity"].toString(), entry["key"].toString());
        const auto theme = bricks["theme"].toObject();
        if (!theme.isEmpty()) {
            colors.accent = QColor(theme["accent"].toString());
            colors.text = QColor(theme["text"].toString());
            colors.surface = QColor(theme["surface"].toString());
            colors.track = QColor(theme["track"].toString());
            colors.inset = colors.surface.darker(125);
            colors.muted = colors.text;
            auto family = theme["font"].toString();
            family.remove(QRegularExpression(R"([^\p{L}\p{N} ._-])"));
            setStyleSheet(QString("QWidget{font-family:'%1';color:%2} QGroupBox,QWidget#mixer-table{background:%3} "
                                  "QTabBar::tab:selected{color:%4}")
                              .arg(family, colors.text.name(), colors.surface.name(), colors.accent.name()));
        }
        for (const auto &key : bricks["constants"].toArray())
            constants.insert(key.toString());
        for (const auto &key : bricks["large"].toArray())
            large.insert(key.toString());
        sizes = bricks["sizes"].toObject();
        blocks = bricks["blocks"].toObject();
        for (const auto &name : bricks["tabs"].toArray())
            tabNames.append(name.toString());
        auto root = new QVBoxLayout(this);
        root->setContentsMargins(0, 0, 0, 0);
        tabs = new QTabWidget;
        tabs->setObjectName("mixer-tabs");
        root->addWidget(tabs);
        const int count = lanes.size();
        titles.resize(count);
        resets.resize(count);
        refreshes.resize(count);
        scope.resize(count);
        pointScope.resize(rankOf(count, 0));
        pointMeters.resize(pointScope.size());
        laneMeters.resize(count);
        for (int i = 0; i < count; ++i)
            meter.append(new Meter(colors));
        pages.resize(tabNames.size() + 1);
        for (int tab = 0; tab <= tabNames.size(); ++tab) {
            auto page = scrolled(pages[tab]);
            page->setObjectName(tab ? QString("mixer-tab-%1").arg(tab) : QString("mixer-tab-mixer"));
            tabs->addTab(page, tab ? tabNames[tab - 1] : QObject::tr("Mixeur"));
        }
        // Sources in the order chosen by the musician, then buses and outputs in the model's order.
        QList<int> sources, others;
        for (int i = 0; i < count; ++i)
            (lane(i)["kind"] == "source" ? sources : others).append(i);
        QList<int> sequence;
        for (const auto &index : options.layout["columnOrder"].toArray())
            if (index.toInt(-1) >= 0 && index.toInt() < sources.size())
                sequence.append(sources[index.toInt()]);
        auto sorted = sequence;
        std::sort(sorted.begin(), sorted.end());
        if (sorted != sources)
            sequence = sources;
        for (int strip : std::as_const(sequence) + others)
            laneStrip(strip);
        if (explicitPresentation())
            arrangeExplicit();
        else
            for (int tab = 0; tab <= tabNames.size(); ++tab)
                arrange(tab);
        for (const auto &link : std::as_const(links))
            link();
        links.clear();
        if (!explicitPresentation()) buildEqTab();
        for (int tab = 1; tab <= tabNames.size(); ++tab)
            if (pages[tab]->count() == 1)
                pages[tab]->insertWidget(0, new QLabel(QObject::tr("Aucun traitement dans cet onglet.")));
        if (eqPage)
            tabs->addTab(eqPage,
                         options.graph.contains("host") ? QObject::tr("Égaliseur")
                                                        : QObject::tr("Égaliseur des sorties"));
        // Every lane has its own tab: Mixeur would be empty. Its rank stays, the other tabs keep their numbers.
        if (pages[0]->count() == 1 && !tabNames.isEmpty()) {
            tabs->setTabVisible(0, false);
            tabs->setCurrentIndex(1);
        }
        if (!options.graph.contains("host")) {
            configured = tabs->addTab(configuration(), QObject::tr("Configuration"));
            addControllers();
        }
        auto help = new QTextBrowser;
        help->setObjectName("mixer-notice");
        help->setOpenExternalLinks(true);
        help->setHtml(QString("<p><b>%1</b> · SCMixer %2 · "
                              "<a href='https://timox.github.io/'>timox.github.io</a></p><hr>")
                          .arg(options.modelName.toHtmlEscaped(),
                               options.sourceVersion.isEmpty() ? QString("non renseignée")
                                                               : options.sourceVersion.toHtmlEscaped()));
        auto cursor = help->textCursor();
        cursor.movePosition(QTextCursor::End);
        cursor.insertBlock();
        cursor.insertText(notice(), QTextCharFormat());
        help->moveCursor(QTextCursor::Start);
        tabs->addTab(help, QObject::tr("Notice et infos"));
    }
    // Panel of the controllers, or null (see Options::control).
    ControlPanel *controlPanel() const { return controllers; }
    const QList<Binding> &controlBindings() const { return bindings; }
    bool controlEditable(const QString &key) const {return shown(key);}
    // Called on the GUI thread with a batch of confirmed host values in DSP units (not knob travel).
    // The existing store is the destination; this is a display update, never a new edit/automation gesture.
    // Resolve the whole batch before writing it. A frozen, unknown or non-finite value is an error.
    [[nodiscard]] bool observeHostValues(const QHash<QString, float> &changes, QString &error)
    {
        error.clear();
        if (!options.graph.contains("host")) {
            error = QObject::tr("La surface ne possède pas de bus hôte.");
            return false;
        }
        if (!options.bind) {
            error = QObject::tr("La surface ne dispose pas de liaison aux valeurs DSP.");
            return false;
        }
        QList<QPair<const Binding *, std::atomic<float> *>> targets;
        for (auto it = changes.cbegin(); it != changes.cend(); ++it) {
            const auto found = std::find_if(bindings.cbegin(), bindings.cend(),
                                            [&it](const Binding &binding) { return binding.key == it.key(); });
            if (found == bindings.cend()) {
                error = QObject::tr("Réglage hôte inconnu ou figé (%1).").arg(it.key());
                return false;
            }
            if (!std::isfinite(it.value())) {
                error = QObject::tr("Valeur hôte non finie pour le réglage %1.").arg(it.key());
                return false;
            }
            auto *target = options.bind(it.key());
            if (!target) {
                error = QObject::tr("Liaison DSP absente pour le réglage %1.").arg(it.key());
                return false;
            }
            if (target->load() != it.value())
                targets.append({&*found, target});
        }
        if (targets.isEmpty())
            return true;
        QSet<QString> changed;
        for (const auto &[binding, target] : targets) {
            target->store(changes.value(binding->key));
            changed.insert(binding->key);
        }
        // A host may automate several fields of one equalizer together. Observe them in one operation:
        // the MIDI/OSC apply/refresh path is a user edit and may reject or write a value.
        for (int i = 0; i < editors.size(); ++i) {
            const auto [strip, op] = editorLocation[i];
            const auto prefix = valueKey(laneId(strip), op, {});
            QJsonObject fields;
            const auto contract = editors[i]->state().contract["controls"].toObject();
            for (auto it = contract.constBegin(); it != contract.constEnd(); ++it) {
                const auto key = prefix + eqControlName(lane(strip)["ops"].toArray().at(op)["family"].toString(), it.key());
                if (changed.remove(key)) {
                    const float v = changes.value(key);
                    fields[it.key()] = it.value().toObject()["boolean"].toBool() ? QJsonValue(v != 0)
                                                                               : QJsonValue(double(v));
                }
            }
            if (!fields.isEmpty())
                editors[i]->observe(fields);
        }
        for (const auto &[binding, target] : targets)
            if (changed.contains(binding->key))
                binding->refresh();
        return true;
    }
    // Told when the bounds of a control changed: its table for the controllers is no longer the same.
    std::function<void(const QString &)> rescaled;
    std::function<void(const QStringList &)> valuesEdited;
    // Tab of the settings of the base: driver, buffer, inputs and outputs.
    int configurationTab() const { return configured; }
    ~Surface() override { qDeleteAll(eqBindings); }
    int strips() const { return lanes.size(); }
    // A selector occupies the position of its first member, without giving that member a second identity.
    static QString pageBlockKey(const QGroupBox *box)
    {
        return box->objectName() == "mixer-view-selector" ? box->property("viewAnchor").toString()
                                                          : box->property("blockKey").toString();
    }
    // The top-level page cells, with the selector in one cell.
    QList<QGroupBox *> pageBlocksOf(int tab) const
    {
        QList<QGroupBox *> list;
        auto gather = [&](const QLayout *layout) {
            for (int i = 0; layout && i < layout->count(); ++i)
                if (auto *box = qobject_cast<QGroupBox *>(layout->itemAt(i)->widget()))
                    list << box;
        };
        gather(pages.value(tab));
        if (const auto *page = pages.value(tab) ? pages[tab]->parentWidget() : nullptr)
            if (const auto *ground = page->findChild<QWidget *>("mixer-table"))
                gather(ground->layout());
        return list;
    }
    // The real blocks for selection and binding, including the inactive (not destroyed) views.
    QList<QGroupBox *> blocksOf(int tab) const
    {
        QList<QGroupBox *> list;
        for (auto *box : pageBlocksOf(tab)) {
            if (auto *stack = box->findChild<QStackedWidget *>("mixer-view-stack", Qt::FindDirectChildrenOnly)) {
                for (int i = 0; i < stack->count(); ++i)
                    list << static_cast<QGroupBox *>(stack->widget(i));
            } else {
                list << box;
            }
        }
        return list;
    }
    QString selectedView(int tab) const
    {
        const auto *page = tabs->widget(tab);
        const auto *stack = page ? page->findChild<QStackedWidget *>("mixer-view-stack") : nullptr;
        return stack && stack->currentWidget() ? stack->currentWidget()->property("blockKey").toString() : QString();
    }
    void selectView(int tab, const QString &key)
    {
        auto *page = tabs->widget(tab);
        auto *stack = page ? page->findChild<QStackedWidget *>("mixer-view-stack") : nullptr;
        if (!stack)
            return;
        for (int i = 0; i < stack->count(); ++i)
            if (stack->widget(i)->property("blockKey").toString() == key) {
                stack->parentWidget()
                    ->findChild<QTabBar *>("mixer-view-choice", Qt::FindDirectChildrenOnly)
                    ->setCurrentIndex(i);
                return;
            }
    }
    QString blockName(const QString &key) const
    {
        for (int strip = 0; strip < lanes.size(); ++strip) {
            if (blockKey(lanes, strip) == key)
                return stripName(strip);
            for (int band = 0; band < lane(strip)["bands"].toArray().size(); ++band)
                if (blockKey(lanes, strip, band) == key)
                    return bandName(strip, band);
        }
        return {};
    }
    void pair(int strip, const QString &text)
    {
        for (auto *box : std::as_const(titles[strip]))
            box->setTitle(stripName(strip) + " · " + text);
    }
    void feed(int strip, const StereoProbe::Frame &frame)
    {
        for (auto *history : laneHistory.value(strip))
            history->feed(frame);
        if (scope[strip])
            scope[strip]->feed(frame);
        for (auto *shown : QList<Meter *>{meter[strip]} + laneMeters[strip])
            shown->feed(frame);
    }
    void feedPoint(int point, const StereoProbe::Frame &frame)
    {
        for (auto *history : pointHistory.value(point))
            history->feed(frame);
        if (auto *shown = pointScope.value(point))
            shown->feed(frame);
        for (auto *shown : pointMeters.value(point))
            shown->feed(frame);
    }
    void resetMeters()
    {
        for (auto *m : std::as_const(meter))
            m->reset();
        for (const auto &added : laneMeters + pointMeters)
            for (auto *m : added)
                m->reset();
        for (const auto &group : laneHistory.values() + pointHistory.values())
            for (auto *history : group)
                history->reset();
        for (auto *s : scope + pointScope)
            if (s)
                s->reset();
    }
    // Value saved in the model for a catalog key, in the unit of its control. A setting is common to the strips but
    // its value is not: the text says so when they differ.
    QString savedText(const QString &key) const { return savedText(lanes, key); }
    static QString savedText(const QJsonArray &lanes, const QString &key)
    {
        QString cue;
        for (const QJsonValue other : lanes)
            if (other["outputId"] == "cue")
                cue = other["id"].toString();
        QStringList texts;
        auto add = [&](const QString &text) {
            if (!texts.contains(text))
                texts << text;
        };
        auto state = [](bool on) {
            return on ? QObject::tr("Oui") : QObject::tr("Non");
        };
        for (int strip = 0; strip < lanes.size(); ++strip) {
            const auto row = lanes.at(strip).toObject();
            const auto ops = row["ops"].toArray();
            if (key == "mix.cue") {
                for (const QJsonValue send : row["destinations"].toArray())
                    if (row["kind"] == "source" && !cue.isEmpty() && send["lane"] == cue) {
                        add(state(!send["mute"].toBool()));
                        break;
                    }
                continue;
            }
            if (key == "band.level") {
                for (const auto &band : row["bands"].toArray()) {
                    const auto gain = band.toObject()["gain"].toObject();
                    const auto args = ops.at(gain["op"].toInt())["args"].toObject();
                    const QJsonObject level{{"min", 0}, {"max", 4}, {"display", "db"}};
                    const auto conversion = conversionOf(level, args);
                    add(conversion.scale.text(conversion.fromAudio(args[gain["control"].toString()].toDouble())));
                }
                continue;
            }
            for (const auto &item : ops) {
                const auto op = item.toObject();
                const auto family = op["family"].toString();
                if (family.isEmpty() || !key.startsWith(family + "."))
                    continue;
                if (key == family + ".active" && op["inserted"].toBool())
                    add(op["bypass"].toBool() ? QObject::tr("Contourné") : QObject::tr("Actif"));
                if (key == "output.mix.mute")
                    add(state(row["mute"].toBool()));
                for (const auto &entry : op["controls"].toArray()) {
                    const auto control = entry.toObject();
                    const auto name = control["control"].toString();
                    if (key != family + "." + name)
                        continue;
                    const auto args = op["args"].toObject();
                    const auto conversion = conversionOf(control, args);
                    // One switch for the mute of the Mix and the one of its lane.
                    const bool also = key == "mix.mute" && row["mute"].toBool();
                    add(control["type"] == "boolean"
                            ? state(also || args[name].toDouble() != 0)
                            : conversion.scale.text(conversion.fromAudio(float(args[name].toDouble()))));
                }
            }
        }
        return texts.size() > 1 ? QObject::tr("Selon la tranche") : texts.value(0, QStringLiteral("—"));
    }
    // Every setting that is not a constant has exactly one control, and every control found its value.
    bool coversControls() const { return !duplicate && !missing && bound == expected; }
    QTabWidget *tabWidget() const { return tabs; }
    int shownEqualizer() const { return eqPage ? eqStack->currentIndex() : -1; }
    void showEqualizer(int which)
    {
        if (!eqPage || which < 0 || which >= eqStack->count())
            return;
        eqChoice->button(which)->setChecked(true);
        eqStack->setCurrentIndex(which);
    }
    // Scrolled content of a page: the page itself, or the equalizer of the chosen output.
    static QScrollArea *scrollOf(QWidget *page)
    {
        if (page && page->objectName() == "mixer-eq-tab")
            page = page->findChild<QStackedWidget *>(QString(), Qt::FindDirectChildrenOnly)->currentWidget();
        return qobject_cast<QScrollArea *>(page);
    }
    EqEditor *equalizer(int index) const { return index >= 0 && index < outputEditors.size() ? editors.value(outputEditors.at(index)) : nullptr; }
};
} // namespace Mixer

