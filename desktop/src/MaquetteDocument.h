#pragma once
#include <QByteArray>
#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QMap>
#include <QRect>
#include <QRegularExpression>
#include <QSet>
#include <QSize>
#include <QStringList>
#include <functional>

// Presentation of a portable model as the engine stores it (layout and icon), with its undo history. The catalog
// published by GET /api/models/{id} (bricks) says which families and settings exist; nothing here renames it.
class MaquetteDocument
{
public:
    struct Param
    {
        QString key, name, brick;
    };
    struct Family
    {
        QString id, name;
        bool movable = false;
        QList<Param> params;
        bool has(const char *brick) const
        {
            return std::any_of(params.begin(), params.end(), [&](const Param &p) { return p.brick == brick; });
        }
    };
    static constexpr int maxTabs = 24;
    // Measures on the way of the lanes, for the whole model.
    static constexpr int maxProbes = 32;
    // Tables of the maquette: the settings of a processing (its id) or the blocks of a page (« page:0 »).
    static constexpr int maxFamilyColumns = 8, maxPageColumns = 24; // mostPageColumns of MixerSurface.h
    static QString pageTable(int tab) { return QString("page:%1").arg(tab); }

private:
    struct State
    {
        QJsonObject layout;
        QByteArray icon;
        bool operator==(const State &other) const { return layout == other.layout && icon == other.icon; }
    };
    State now, base;
    QList<State> past, future;
    QString lastTag;
    QList<Family> families_;
    QStringList stripNames;
    bool presentationOnly_ = false;

    static void drop(QJsonObject &object, const char *key, const QJsonValue &standard)
    {
        // value() and not []: reading a missing key of a mutable object would add it.
        const auto value = object.value(QLatin1String(key));
        if (value == standard || value.isNull() || (value.isArray() && value.toArray().isEmpty())
            || (value.isObject() && value.toObject().isEmpty()) || (value.isString() && value.toString().isEmpty()))
            object.remove(key);
    }
    // The engine keeps only what differs from the default presentation: two equal maquettes compare equal.
    State clean(State state) const
    {
        auto ui = state.layout["interface"].toObject();
        auto dsp = ui["dsp"].toObject();
        for (const auto &id : dsp.keys()) {
            auto style = dsp[id].toObject();
            drop(style, "tab", 0);
            drop(style, "columns", 4);
            for (const char *key : {"knob", "fader", "switch", "label", "color", "order", "cells", "rowHeights",
                                    "columnWidths", "scale", "labelSize", "labelPlace", "names", "elements"})
                drop(style, key, {});
            if (style.isEmpty())
                dsp.remove(id);
            else
                dsp[id] = style;
        }
        ui["dsp"] = dsp;
        drop(ui, "knob", "classic");
        drop(ui, "fader", "classic");
        drop(ui, "probe", "spectrogram");
        drop(ui, "sheets", true);
        drop(ui, "scale", "normal");
        drop(ui, "labelPlace", "above");
        drop(ui, "switch", "slide");
        drop(ui, "names", "name");
        for (const char *kind : {"blocks", "pages"}) {
            auto all = ui.value(QLatin1String(kind)).toObject();
            for (const auto &id : all.keys()) {
                auto one = all[id].toObject();
                for (const char *key :
                     {"label", "color", "cells", "spans", "rowHeights", "columnWidths", "elements", "selector"})
                    drop(one, key, {});
                drop(one, "tab", 0);
                if (one.isEmpty())
                    all.remove(id);
                else
                    all[id] = one;
            }
            ui[QLatin1String(kind)] = all;
            drop(ui, kind, {});
        }
        // Measuring the end of a lane only is the standard; an empty list, which removes it, is a choice.
        auto probes = ui["probes"].toObject();
        for (const auto &key : probes.keys())
            if (probes[key].toArray() == QJsonArray{"end"})
                probes.remove(key);
        ui["probes"] = probes;
        // A setting shown again goes back to the value of the model.
        auto values = ui["values"].toObject();
        const auto constants = strings(ui["constants"]);
        for (const auto &key : values.keys())
            if (!constants.contains(key))
                values.remove(key);
        ui["values"] = values;
        // Without an engine of controllers, there is nothing to keep but the map being prepared.
        auto control = ui["control"].toObject();
        drop(control, "engines", {});
        drop(control, "map", {});
        drop(control, "port", 9000);
        drop(control, "device", false);
        ui["control"] = control;
        for (const char *key : {"control", "dsp", "tabs", "constants", "labels", "large", "labelSize", "sizes",
                                "values", "shapes", "probes"})
            drop(ui, key, {});
        state.layout["interface"] = ui;
        auto names = state.layout["columnLabels"].toObject();
        for (const auto &key : names.keys())
            if (names[key].toString().isEmpty() || names[key].toString() == stripNames.value(key.toInt()))
                names.remove(key);
        state.layout["columnLabels"] = names;
        QJsonArray identity;
        for (int i = 0; i < stripNames.size(); ++i)
            identity.append(i);
        drop(state.layout, "columnOrder", identity);
        drop(state.layout, "columnLabels", {});
        drop(state.layout, "interface", {});
        return state;
    }

public:
    MaquetteDocument() = default;
    MaquetteDocument(const QJsonArray &catalog, QStringList strips, bool presentationOnly = false)
        : families_(read(catalog))
        , stripNames(std::move(strips))
        , presentationOnly_(presentationOnly)
    { }
    bool presentationOnly() const { return presentationOnly_; }
    static QList<Family> read(const QJsonArray &catalog)
    {
        QList<Family> list;
        for (const auto &item : catalog) {
            const auto entry = item.toObject();
            Family family{entry["id"].toString(), entry["name"].toString(), entry["movable"].toBool(), {}};
            for (const auto &value : entry["params"].toArray()) {
                const auto param = value.toObject();
                family.params.append({param["key"].toString(), param["name"].toString(), param["brick"].toString()});
            }
            list.append(family);
        }
        return list;
    }

    const QList<Family> &families() const { return families_; }
    const Family *family(const QString &id) const
    {
        for (const auto &family : families_)
            if (family.id == id)
                return &family;
        return nullptr;
    }
    const Family *familyOf(const QString &key) const
    {
        for (const auto &family : families_)
            for (const auto &param : family.params)
                if (param.key == key)
                    return &family;
        return nullptr;
    }
    const Param *param(const QString &key) const
    {
        if (const auto *family = familyOf(key))
            for (const auto &param : family->params)
                if (param.key == key)
                    return &param;
        return nullptr;
    }
    // Settings laid out in the grid of a panel: gridParams of engine/src/session/portable-layout.js.
    static QStringList grid(const Family &family)
    {
        static const QSet<QString> foot{"mix.mute", "mix.cue", "output.mix.mute"};
        QStringList keys;
        if (family.id == "band" || family.id == "output.eq")
            return keys;
        for (const auto &param : family.params)
            if (param.brick != "fader" && param.key != family.id + ".active" && !foot.contains(param.key))
                keys << param.key;
        return keys;
    }
    // Groups of the output equalizer, read in the keys: its eight points repeat the same twelve names.
    static QString group(const QString &key)
    {
        static const QRegularExpression point("^output\\.eq\\.eqBand(\\d+)"),
            cut("^output\\.eq\\.eq(Low|Mid|High)(Mute|Solo)$"),
            band("^output\\.eq\\.eq(Low|Mid|High)(Freq|Rs|Rq|Mul|Add)$");
        if (!key.startsWith("output.eq."))
            return {};
        if (const auto match = point.match(key); match.hasMatch())
            return QObject::tr("Point %1").arg(match.captured(1));
        return cut.match(key).hasMatch() ? QObject::tr("Coupures et solos")
            : band.match(key).hasMatch() ? QObject::tr("Bandes G, M et A")
                                         : QObject::tr("Général");
    }

    const QJsonObject &layout() const { return now.layout; }
    const QByteArray &icon() const { return now.icon; }
    QJsonObject ui() const { return now.layout["interface"].toObject(); }
    QJsonObject style(const QString &family) const { return ui()["dsp"][family].toObject(); }
    QStringList list(const char *key) const { return strings(ui()[key]); }
    static QStringList strings(const QJsonValue &value)
    {
        QStringList out;
        for (const auto &item : value.toArray())
            out << item.toString();
        return out;
    }
    QStringList tabs() const { return list("tabs"); }
    int tab(const QString &family) const { return style(family)["tab"].toInt(); }
    bool frozen(const QString &key) const { return list("constants").contains(key); }
    bool large(const QString &key) const { return list("large").contains(key); }
    // Size of a control in its panel: small, normal, wide, large or huge.
    QString size(const QString &key) const
    {
        return large(key) ? QStringLiteral("large") : ui()["sizes"][key].toString("normal");
    }
    static QSize spanOf(const QString &size)
    {
        return size == "wide" ? QSize(2, 1)
            : size == "large" ? QSize(2, 2)
            : size == "huge"  ? QSize(3, 3)
                              : QSize(1, 1);
    }
    QJsonObject values() const { return ui()["values"].toObject(); }
    int columns(const QString &family) const { return style(family)["columns"].toInt(4); }
    int cell(const QString &key) const
    {
        const auto *known = familyOf(key);
        return known ? style(known->id)["cells"][key].toInt(-1) : -1;
    }
    QString label(const QString &key) const { return ui()["labels"][key].toString(); }
    static QString identifier(const QString &key) { return key.section('.', -1); }
    // Name a setting has before it is renamed: the one of the engine, or its identifier.
    QString plainName(const QString &key) const
    {
        const auto *known = familyOf(key);
        const auto mode = known ? style(known->id).value("names").toString(ui().value("names").toString()) : QString();
        const auto *setting = param(key);
        return mode == "id" || !setting ? identifier(key) : setting->name;
    }
    // Variables stay written in the lists of the editor, except the own name: they change with the strip.
    QString nameOf(const QString &key) const
    {
        const auto custom = label(key), own = plainName(key);
        return custom.isEmpty() ? own : QString(custom).replace("{nom}", own);
    }
    // Two settings of a processing may carry the same name (the thresholds of a multiband compressor).
    bool ambiguous(const QString &key) const
    {
        const auto *known = familyOf(key);
        const auto name = nameOf(key);
        return known && name != identifier(key)
            && std::count_if(known->params.begin(), known->params.end(),
                             [&](const Param &other) { return nameOf(other.key) == name; })
            > 1;
    }
    QString listName(const QString &key) const
    {
        return ambiguous(key) ? nameOf(key) + " · " + identifier(key) : nameOf(key);
    }
    QString titleOf(const QString &id) const
    {
        const auto *known = family(id);
        const auto own = known ? known->name : id;
        return style(id)["label"].toString(own).replace("{nom}", own);
    }
    // MIDI and OSC engines of the base, their settings and what differs from the generated map (ControlMap.h).
    QJsonObject control() const { return ui()["control"].toObject(); }
    bool setControl(const QJsonObject &control)
    {
        return editUi([&](QJsonObject &ui) { ui["control"] = control; });
    }
    QString shape(const QString &key) const { return ui()["shapes"][key].toString(); }
    bool setShape(const QString &key, const QString &shape)
    {
        return editUi([&](QJsonObject &ui) {
            auto shapes = ui["shapes"].toObject();
            if (shape.isEmpty())
                shapes.remove(key);
            else
                shapes[key] = shape;
            ui["shapes"] = shapes;
        });
    }
    // Settings of a family drawn by the same kind of control, that have a shape of their own.
    QStringList apart(const Family &family, const QString &brick) const
    {
        QStringList keys;
        for (const auto &param : family.params)
            if (param.brick == brick && !shape(param.key).isEmpty())
                keys << param.key;
        return keys;
    }
    // One shape for all the settings of the family drawn by this kind of control.
    bool shareShape(const Family &family, const char *brick, const QString &shape)
    {
        const auto keys = apart(family, brick);
        return editUi([&](QJsonObject &ui) {
            auto shapes = ui["shapes"].toObject();
            for (const auto &key : keys)
                shapes.remove(key);
            ui["shapes"] = shapes;
            auto dsp = ui["dsp"].toObject();
            auto style = dsp[family.id].toObject();
            if (shape.isEmpty())
                style.remove(QLatin1String(brick));
            else
                style[QLatin1String(brick)] = shape;
            dsp[family.id] = style;
            ui["dsp"] = dsp;
        });
    }
    // ---- Lanes and tabs
    // Name of a lane cut for its tab like laneLayout does: no half character, no space at the end.
    static QString tabName(const QString &name)
    {
        auto cut = name.trimmed().left(24);
        if (cut.size() < name.trimmed().size() && !cut.isEmpty() && cut.back().isHighSurrogate())
            cut.chop(1);
        return cut.trimmed();
    }
    int blockTab(const QString &key) const
    {
        const int tab = block(key.section('.', 0, 0))["tab"].toInt();
        return tab <= tabs().size() ? tab : 0;
    }
    // One tab per lane, as the engine proposes it (laneLayout). Names, colours, shapes and values stay.
    bool organize(const QJsonObject &proposal)
    {
        return editUi([&](QJsonObject &ui) {
            const auto from = proposal["interface"].toObject();
            ui["tabs"] = from["tabs"];
            ui.remove("pages");
            auto blocks = ui["blocks"].toObject();
            const auto placed = from["blocks"].toObject();
            for (const auto &key : QStringList(blocks.keys() + placed.keys())) {
                auto one = blocks[key].toObject();
                one["tab"] = placed[key]["tab"].toInt();
                blocks[key] = one;
            }
            ui["blocks"] = blocks;
            auto dsp = ui["dsp"].toObject();
            for (const auto &family : families_) {
                auto style = dsp[family.id].toObject();
                style["tab"] = from["dsp"][family.id]["tab"].toInt();
                dsp[family.id] = style;
            }
            ui["dsp"] = dsp;
        });
    }
    // ---- Measures: stable point identities, end for the end of the lane
    QStringList probes(const QString &lane) const
    {
        const auto all = ui()["probes"].toObject();
        if (!all.contains(lane))
            return {"end"};
        QStringList points;
        for (const auto &at : all[lane].toArray())
            points << at.toString();
        return points;
    }
    int probeCount() const
    {
        int count = 0;
        for (const auto &points : ui()["probes"].toObject())
            for (const auto &at : points.toArray())
                count += at.toString() != "end";
        return count;
    }
    // Several lanes at once; false when the model would measure more than the portable accepts.
    bool setProbes(const QMap<QString, QStringList> &wanted)
    {
        auto all = ui()["probes"].toObject();
        for (auto it = wanted.begin(); it != wanted.end(); ++it) {
            auto points = it.value();
            std::sort(points.begin(), points.end());
            QJsonArray list;
            for (const auto &at : points)
                list << at;
            all[it.key()] = list;
        }
        int count = 0;
        for (const auto &points : std::as_const(all))
            for (const auto &at : points.toArray())
                count += at.toString() != "end";
        return count <= maxProbes && editUi([&](QJsonObject &ui) { ui["probes"] = all; });
    }
    // ---- Captions of a table
    // Cells taken by the elements of a table.
    using Rects = QMap<QString, QRect>;
    static bool isCaption(const QString &key) { return key.startsWith('#'); }
    QJsonObject captions(const QString &table) const { return this->table(table)["elements"].toObject(); }
    // Writes a caption on free cells. The other elements keep theirs. Returns its key, empty without room.
    QString addCaption(const QString &id, Rects rects, int columns, const QRect &cells, const QJsonObject &element = {})
    {
        const auto known = captions(id);
        int number = 1;
        while (known.contains(QString("#%1").arg(number)))
            ++number;
        const auto key = QString("#%1").arg(number);
        rects[key] = cells;
        if (number > 999 || cells.height() > 8 || clash(rects, columns))
            return {};
        const bool done = settle(id, rects, columns, true, 0, 0, false, [&](QJsonObject &table) {
            auto all = table["elements"].toObject();
            auto caption = element.isEmpty() ? QJsonObject{{"text", QObject::tr("Étiquette")}} : element;
            if (cells.size() != QSize(1, 1))
                caption["span"] = QJsonArray{cells.width(), cells.height()};
            all[key] = caption;
            table["elements"] = all;
        });
        return done ? key : QString();
    }
    bool editCaption(const QString &id, const QString &key, const char *field, const QJsonValue &value)
    {
        return editTable(
            id,
            [&](QJsonObject &table) {
                auto all = table["elements"].toObject();
                auto caption = all[key].toObject();
                if (value.isNull() || value.isUndefined())
                    caption.remove(QLatin1String(field));
                else
                    caption[QLatin1String(field)] = value;
                all[key] = caption;
                table["elements"] = all;
            },
            qstrcmp(field, "text") ? QString() : QString("caption:%1:%2").arg(id, key));
    }
    bool known(const QString &key) const
    {
        const auto *owner = family(key.left(key.lastIndexOf('.')));
        return owner
            && std::any_of(owner->params.begin(), owner->params.end(), [&](const auto &p) { return p.key == key; });
    }
    // Another kind of element on the same cells.
    bool replaceCaption(const QString &id, const QString &key, QJsonObject element)
    {
        return editTable(id, [&](QJsonObject &table) {
            auto all = table["elements"].toObject();
            if (const auto span = all[key].toObject()["span"]; span.isArray())
                element["span"] = span;
            all[key] = element;
            table["elements"] = all;
        });
    }
    bool sizeCaption(const QString &id, Rects rects, int columns, const QString &key, QSize cells)
    {
        rects[key].setSize(cells);
        return !clash(rects, columns)
            && editCaption(id, key, "span",
                           cells == QSize(1, 1) ? QJsonValue() : QJsonValue(QJsonArray{cells.width(), cells.height()}));
    }
    bool removeCaption(const QString &id, const QString &key)
    {
        return editTable(id, [&](QJsonObject &table) {
            for (const char *field : {"elements", "cells"}) {
                auto all = table.value(QLatin1String(field)).toObject();
                all.remove(key);
                table[QLatin1String(field)] = all;
            }
        });
    }
    QJsonObject block(const QString &key) const { return ui()["blocks"][key].toObject(); }
    int strips() const { return stripNames.size(); }
    QString stripModelName(int index) const { return stripNames.value(index); }
    QString stripName(int index) const
    {
        return stripLabel(index)
            .replace("{nom}", stripNames.value(index))
            .replace("{tranche}", stripNames.value(index))
            .replace("{n}", QString::number(index + 1))
            .replace("{total}", QString::number(stripNames.size()));
    }
    // As it was typed, with its variables.
    QString stripLabel(int index) const
    {
        return now.layout["columnLabels"][QString::number(index)].toString(stripNames.value(index));
    }
    QList<int> stripOrder() const
    {
        QList<int> order;
        for (const auto &index : now.layout["columnOrder"].toArray())
            order << index.toInt();
        if (order.isEmpty())
            for (int i = 0; i < stripNames.size(); ++i)
                order << i;
        return order;
    }
    QStringList order(const QString &id) const
    {
        const auto *known = family(id);
        if (!known)
            return {};
        auto rest = grid(*known);
        QStringList keys;
        for (const auto &key : strings(style(id)["order"]))
            if (rest.removeOne(key))
                keys << key;
        return keys + rest;
    }

    bool dirty() const { return !(now == base); }
    bool canUndo() const { return !past.isEmpty(); }
    bool canRedo() const { return !future.isEmpty(); }
    // Maquette read from the engine: a new starting point, without history.
    void load(const QJsonObject &layout, const QByteArray &icon)
    {
        now = base = clean({layout, icon});
        past.clear();
        future.clear();
        lastTag.clear();
    }
    // Maquette the engine has just saved: later edits stay unsaved, and start a new undo step.
    void saved(const QJsonObject &layout, const QByteArray &icon)
    {
        base = clean({layout, icon});
        lastTag.clear();
    }
    bool matches(const QJsonObject &layout, const QByteArray &icon) const { return now == clean({layout, icon}); }

    // One undo step. Successive edits with the same tag (typing a name) make a single step.
    bool edit(const std::function<void(QJsonObject &layout, QByteArray &icon)> &change, const QString &tag = {})
    {
        auto next = now;
        change(next.layout, next.icon);
        next = clean(next);
        if (next == now)
            return false;
        if (tag.isEmpty() || tag != lastTag)
            past.append(now);
        lastTag = tag;
        future.clear();
        now = next;
        return true;
    }
    bool editUi(const std::function<void(QJsonObject &)> &change, const QString &tag = {})
    {
        return edit(
            [&](QJsonObject &layout, QByteArray &) {
                auto ui = layout["interface"].toObject();
                change(ui);
                layout["interface"] = ui;
            },
            tag);
    }
    bool editStyle(const QString &family, const char *key, const QJsonValue &value, const QString &tag = {})
    {
        return editUi(
            [&](QJsonObject &ui) {
                auto dsp = ui["dsp"].toObject();
                auto style = dsp[family].toObject();
                style[key] = value;
                dsp[family] = style;
                ui["dsp"] = dsp;
            },
            tag);
    }
    bool undo()
    {
        if (past.isEmpty())
            return false;
        future.append(now);
        now = past.takeLast();
        lastTag.clear();
        return true;
    }
    bool redo()
    {
        if (future.isEmpty())
            return false;
        past.append(now);
        now = future.takeLast();
        lastTag.clear();
        return true;
    }

    bool freeze(const QStringList &keys, bool on) { return member("constants", keys, on); }
    bool enlarge(const QString &key, bool on) { return resize(key, on ? "large" : "normal"); }
    bool resize(const QString &key, const QString &size)
    {
        return editUi([&](QJsonObject &ui) {
            ui["large"] = sorted(ui["large"], {key}, size == "large");
            auto sizes = ui["sizes"].toObject();
            if (size == "normal" || size == "large")
                sizes.remove(key);
            else
                sizes[key] = size;
            ui["sizes"] = sizes;
        });
    }
    // Value of a frozen setting, or null to go back to the one of the model. A drag makes a single undo step.
    bool setValue(const QString &key, const QJsonValue &value)
    {
        if (presentationOnly_ || !frozen(key))
            return false;
        return editUi(
            [&](QJsonObject &ui) {
                auto all = ui["values"].toObject();
                if (value.isDouble())
                    all[key] = value;
                else
                    all.remove(key);
                ui["values"] = all;
            },
            value.isDouble() ? "value:" + key : QString());
    }
    // One color by processing, in the order of the catalog; none gives them back the color of the theme.
    bool paint(const QStringList &colors)
    {
        return editUi([&](QJsonObject &ui) {
            auto dsp = ui["dsp"].toObject();
            for (qsizetype i = 0; i < families_.size(); ++i) {
                auto style = dsp[families_[i].id].toObject();
                if (colors.isEmpty())
                    style.remove("color");
                else
                    style["color"] = colors[i % colors.size()];
                dsp[families_[i].id] = style;
            }
            ui["dsp"] = dsp;
        });
    }
    bool editBlock(const QString &key, const char *field, const QJsonValue &value, const QString &tag = {})
    {
        return editIn("blocks", key, [&](QJsonObject &block) { block[QLatin1String(field)] = value; }, tag);
    }
    // ---- Tables. `rects` holds the cells as they are drawn; a structural edit pins them all, so that nothing else
    // moves.
    static bool isPage(const QString &table) { return table.startsWith("page:"); }
    QJsonObject table(const QString &id) const { return isPage(id) ? ui()["pages"][id.mid(5)].toObject() : style(id); }
    // Elements that stand on each other, or outside the columns: the table would push them elsewhere.
    static bool clash(const Rects &rects, int columns)
    {
        for (auto a = rects.begin(); a != rects.end(); ++a) {
            if (a->left() < 0 || a->right() >= columns)
                return true;
            for (auto b = std::next(a); b != rects.end(); ++b)
                if (a->intersects(*b))
                    return true;
        }
        return false;
    }
    // Moves an element to a cell. The one that stands there takes its place. False when one of them has no room, so
    // that nothing else is ever moved.
    bool put(const QString &id, Rects rects, int columns, const QString &key, int cell)
    {
        if (!rects.contains(key) || cell < 0)
            return false;
        const auto from = rects[key].topLeft();
        const QPoint to(std::min(cell % columns, std::max(0, columns - rects[key].width())), cell / columns);
        for (auto it = rects.begin(); it != rects.end(); ++it)
            if (it.key() != key && it->contains(QPoint(cell % columns, cell / columns))) {
                const auto theirs = it->topLeft();
                it->moveTopLeft(from);
                rects[key].moveTopLeft(theirs);
                return !clash(rects, columns) && settle(id, rects, columns);
            }
        rects[key].moveTopLeft(to);
        return from != to && !clash(rects, columns) && settle(id, rects, columns);
    }
    static bool freeLine(const Rects &rects, bool row, int at)
    {
        return std::none_of(rects.begin(), rects.end(), [&](const QRect &r) {
            return row ? r.top() <= at && at <= r.bottom() : r.left() <= at && at <= r.right();
        });
    }
    // An element of several cells stands on both sides of a boundary: no line can be inserted through it.
    static bool crossed(const Rects &rects, bool row, int at)
    {
        return std::any_of(rects.begin(), rects.end(), [&](const QRect &r) {
            return row ? r.top() < at && at <= r.bottom() : r.left() < at && at <= r.right();
        });
    }
    bool insertLine(const QString &id, Rects rects, int columns, bool row, int at)
    {
        if (crossed(rects, row, at))
            return false;
        for (auto &rect : rects)
            if ((row ? rect.top() : rect.left()) >= at)
                row ? rect.translate(0, 1) : rect.translate(1, 0);
        // An empty line after the last control exists by its size only.
        const bool after = std::all_of(rects.begin(), rects.end(), [&](const QRect &r) { return r.bottom() < at; });
        return settle(id, rects, columns + !row, row, at, 1, row && after);
    }
    bool removeLine(const QString &id, Rects rects, int columns, bool row, int at)
    {
        if (!freeLine(rects, row, at) || (!row && columns < 2))
            return false;
        for (auto &rect : rects)
            if ((row ? rect.top() : rect.left()) > at)
                row ? rect.translate(0, -1) : rect.translate(-1, 0);
        return settle(id, rects, columns - !row, row, at, -1);
    }
    // Room given to a line in pixels, or 0 to follow what it holds.
    bool sizeLine(const QString &id, bool row, int at, int pixels)
    {
        const char *field = row ? "rowHeights" : "columnWidths";
        return editTable(
            id,
            [&](QJsonObject &table) {
                auto sizes = table.value(QLatin1String(field)).toObject();
                if (pixels > 0)
                    sizes[QString::number(at)] = pixels;
                else
                    sizes.remove(QString::number(at));
                table[QLatin1String(field)] = sizes;
            },
            pixels > 0 ? QString("line:%1:%2:%3").arg(id, field).arg(at) : QString());
    }
    // The placed elements keep their row and their column; the ones that no longer fit follow the order again.
    bool setColumns(const QString &id, int before, int columns)
    {
        return editTable(id, [&](QJsonObject &table) {
            auto cells = table["cells"].toObject();
            for (const auto &key : cells.keys()) {
                const int cell = cells[key].toInt(), next = cell / before * columns + cell % before;
                if (cell % before < columns && next <= lastCell(id))
                    cells[key] = next;
                else
                    cells.remove(key);
            }
            table["cells"] = cells;
            auto widths = table["columnWidths"].toObject();
            for (const auto &line : widths.keys())
                if (line.toInt() >= columns)
                    widths.remove(line);
            table["columnWidths"] = widths;
            fitCaptions(table, columns);
            table["columns"] = columns;
        });
    }
    // A caption wider than the table is cut to it, and leaves a place where it would overflow.
    static void fitCaptions(QJsonObject &table, int columns)
    {
        auto all = table["elements"].toObject();
        auto placed = table["cells"].toObject();
        for (const auto &key : all.keys()) {
            auto one = all[key].toObject();
            auto taken = one["span"].toArray();
            if (taken.isEmpty())
                continue;
            if (taken[0].toInt() > columns)
                taken[0] = columns;
            one["span"] = taken;
            all[key] = one;
            if (placed[key].toInt(0) % columns + taken[0].toInt() > columns)
                placed.remove(key);
        }
        table["elements"] = all;
        table["cells"] = placed;
    }
    // The order of the members is the order of the views. The first member anchors the group in the page.
    QStringList selector(int tab) const { return strings(table(pageTable(tab))["selector"]); }
    bool setSelector(int tab, const QStringList &members)
    {
        if (tab < 0 || tab > tabs().size() || members.size() == 1
            || QSet<QString>(members.begin(), members.end()).size() != members.size())
            return false;
        return editTable(pageTable(tab), [&](QJsonObject &table) {
            if (members.isEmpty())
                table.remove("selector");
            else
                table["selector"] = QJsonArray::fromStringList(members);
        });
    }
    // Back to the order of the elements, without empty line. A page goes back to `columns`, one per block.
    bool flow(const QString &id, int columns = 24)
    {
        return editTable(id, [&](QJsonObject &table) {
            const auto captions = table["elements"].toObject();
            for (const char *field : {"cells", "rowHeights", "columnWidths"})
                table.remove(QLatin1String(field));
            if (isPage(id)) {
                const QJsonValue views = table["selector"];
                table = {{"elements", captions}};
                if (views.isArray())
                    table["selector"] = views;
            }
            if (isPage(id))
                fitCaptions(table, columns);
        });
    }
    bool span(int tab, const QString &key, QSize cells)
    {
        return editTable(pageTable(tab), [&](QJsonObject &table) {
            auto spans = table["spans"].toObject();
            if (cells == QSize(1, 1))
                spans.remove(key);
            else
                spans[key] = QJsonArray{cells.width(), cells.height()};
            table["spans"] = spans;
        });
    }
    // Pins a control to a cell of its panel, or lets it follow the order again with -1.
    bool pin(const QString &key, int cell)
    {
        const auto *known = familyOf(key);
        if (!known || !grid(*known).contains(key) || cell > lastCell(known->id))
            return false;
        auto cells = style(known->id)["cells"].toObject();
        if (cell < 0)
            cells.remove(key);
        else
            cells[key] = cell;
        return editStyle(known->id, "cells", cells);
    }
    bool rename(const QString &key, const QString &name)
    {
        return editUi(
            [&](QJsonObject &ui) {
                auto labels = ui["labels"].toObject();
                const auto text = name.trimmed();
                if (text.isEmpty() || text == plainName(key))
                    labels.remove(key);
                else
                    labels[key] = text;
                ui["labels"] = labels;
            },
            "label:" + key);
    }
    bool renameStrip(int index, const QString &name)
    {
        return edit(
            [&](QJsonObject &layout, QByteArray &) {
                auto names = layout["columnLabels"].toObject();
                names[QString::number(index)] = name.trimmed();
                layout["columnLabels"] = names;
                // The tab of the strip follows while it carries its name.
                auto ui = layout["interface"].toObject();
                auto tabs = strings(ui["tabs"]);
                const auto next = tabName(name.trimmed().isEmpty() ? stripNames.value(index) : name);
                const int tab = blockTab(QString("s%1").arg(index)) - 1;
                if (tab < 0 || tabs.value(tab) != tabName(stripName(index)) || tabs.contains(next)
                    || next.contains('{'))
                    return;
                tabs[tab] = next;
                ui["tabs"] = QJsonArray::fromStringList(tabs);
                layout["interface"] = ui;
            },
            QString("strip:%1").arg(index));
    }
    // Puts `key` where `target` stands in the panel of their family.
    bool place(const QString &key, const QString &target)
    {
        const auto *known = familyOf(key);
        if (!known)
            return false;
        auto keys = order(known->id);
        const int from = keys.indexOf(key), to = keys.indexOf(target);
        if (from < 0 || to < 0 || from == to)
            return false;
        // A pinned control has no rank to take: both exchange their places.
        const bool pinned = cell(key) >= 0 || cell(target) >= 0;
        if (pinned)
            keys.swapItemsAt(from, to);
        else
            keys.move(from, to);
        const int mine = cell(key), theirs = cell(target);
        return editUi([&](QJsonObject &ui) {
            auto dsp = ui["dsp"].toObject();
            auto style = dsp[known->id].toObject();
            if (pinned) {
                auto cells = style["cells"].toObject();
                for (const auto &[moved, at] : {std::pair{key, theirs}, std::pair{target, mine}})
                    if (at < 0)
                        cells.remove(moved);
                    else
                        cells[moved] = at;
                style["cells"] = cells;
            }
            if (keys == grid(*known))
                style.remove("order");
            else
                style["order"] = QJsonArray::fromStringList(keys);
            dsp[known->id] = style;
            ui["dsp"] = dsp;
        });
    }
    bool moveStrip(int strip, int target)
    {
        auto order = stripOrder();
        const int from = order.indexOf(strip), to = order.indexOf(target);
        if (from < 0 || to < 0 || from == to)
            return false;
        order.move(from, to);
        return edit([&](QJsonObject &layout, QByteArray &) {
            QJsonArray next;
            for (const int index : order)
                next.append(index);
            layout["columnOrder"] = next;
        });
    }
    // Moves a family to a tab, or to a new one when `tab` follows the last.
    bool moveTo(const QString &id, int tab)
    {
        const auto *known = family(id);
        auto names = tabs();
        if (!known || !known->movable || tab < 0 || tab > names.size() + 1 || tab > maxTabs)
            return false;
        return editUi([&](QJsonObject &ui) {
            if (tab > names.size())
                ui["tabs"] = QJsonArray::fromStringList(names << freeTabName());
            auto dsp = ui["dsp"].toObject();
            auto style = dsp[id].toObject();
            style["tab"] = tab;
            dsp[id] = style;
            ui["dsp"] = dsp;
        });
    }
    bool selectorContainsLane(const QString &key) const
    {
        for (const auto &member : selector(blockTab(key)))
            if (member.section('.', 0, 0) == key)
                return true;
        return false;
    }
    // A lane, with its bands, on another tab: Mixeur, an added one, or the next one to add.
    bool moveBlockTo(const QString &key, int tab)
    {
        auto names = tabs();
        if (key.isEmpty() || key.contains('.') || tab < 0 || tab > names.size() + 1 || tab > maxTabs
            || (tab != blockTab(key) && selectorContainsLane(key)))
            return false;
        return editUi([&](QJsonObject &ui) {
            if (tab > names.size())
                ui["tabs"] = QJsonArray::fromStringList(names << freeTabName());
            auto blocks = ui["blocks"].toObject();
            auto one = blocks[key].toObject();
            one["tab"] = tab;
            blocks[key] = one;
            ui["blocks"] = blocks;
        });
    }
    bool addTab()
    {
        auto names = tabs();
        return names.size() < maxTabs
            && editUi([&](QJsonObject &ui) { ui["tabs"] = QJsonArray::fromStringList(names << freeTabName()); });
    }
    // Families of the removed tab go back to Mixeur; the following tabs move up by one.
    bool removeTab(int index)
    {
        auto names = tabs();
        if (index < 0 || index >= names.size())
            return false;
        names.removeAt(index);
        return editUi([&](QJsonObject &ui) {
            ui["tabs"] = QJsonArray::fromStringList(names);
            auto dsp = ui["dsp"].toObject();
            for (const auto &id : dsp.keys()) {
                auto style = dsp[id].toObject();
                const int tab = style["tab"].toInt();
                style["tab"] = tab == index + 1 ? 0 : tab > index + 1 ? tab - 1 : tab;
                dsp[id] = style;
            }
            ui["dsp"] = dsp;
            const auto follow = [index](int tab) {
                return tab == index + 1 ? 0 : tab > index + 1 ? tab - 1 : tab;
            };
            auto blocks = ui["blocks"].toObject();
            for (const auto &key : blocks.keys()) {
                auto one = blocks[key].toObject();
                one["tab"] = follow(one["tab"].toInt());
                blocks[key] = one;
            }
            ui["blocks"] = blocks;
            const auto drawn = ui["pages"].toObject();
            QJsonObject pages;
            for (const auto &page : drawn.keys())
                if (const int tab = page.toInt(); tab != index + 1)
                    pages[QString::number(tab > index + 1 ? tab - 1 : tab)] = drawn[page];
            ui["pages"] = pages;
        });
    }
    // Reason of the refusal, or an empty text.
    bool moveTab(int from, int to)
    {
        auto names = tabs();
        if (from < 1 || from > names.size() || to < 1 || to > names.size() || from == to)
            return false;
        const auto old = names;
        names.move(from - 1, to - 1);
        auto follow = [&](int index) {
            return index ? int(names.indexOf(old.value(index - 1))) + 1 : 0;
        };
        return editUi([&](QJsonObject &ui) {
            ui["tabs"] = QJsonArray::fromStringList(names);
            for (const QString group : {QStringLiteral("blocks"), QStringLiteral("dsp")}) {
                auto all = ui[group].toObject();
                for (auto it = all.begin(); it != all.end(); ++it) {
                    auto one = it.value().toObject();
                    if (one.contains("tab"))
                        one["tab"] = follow(one["tab"].toInt());
                    it.value() = one;
                }
                ui[group] = all;
            }
            const auto before = ui["pages"].toObject();
            QJsonObject after;
            for (const auto &key : before.keys())
                after[QString::number(follow(key.toInt()))] = before[key];
            ui["pages"] = after;
        });
    }
    QString renameTab(int index, const QString &name)
    {
        auto names = tabs();
        const auto text = name.trimmed();
        if (index < 0 || index >= names.size() || names[index] == text)
            return {};
        if (text.isEmpty() || text.size() > 24 || names.contains(text))
            return QObject::tr("Chaque onglet doit avoir un nom unique de 1 à 24 caractères.");
        names[index] = text;
        editUi([&](QJsonObject &ui) { ui["tabs"] = QJsonArray::fromStringList(names); }, QString("tab:%1").arg(index));
        return {};
    }

    struct Adopted
    {
        int taken = 0, ignored = 0, overflow = 0;
    };
    // Takes the presentation another model gives to the families both share. Sound, strips and icon are untouched.
    Adopted adopt(const QJsonObject &model)
    {
        Adopted result;
        const auto theirs = model["maquette"]["layout"]["interface"].toObject();
        const auto source = read(model["bricks"].toArray());
        const auto theirTabs = strings(theirs["tabs"]);
        editUi([&](QJsonObject &ui) {
            auto names = strings(ui["tabs"]);
            auto dsp = ui["dsp"].toObject();
            auto labels = ui["labels"].toObject();
            auto constants = strings(ui["constants"]), large = strings(ui["large"]);
            auto sizes = ui["sizes"].toObject();
            auto shapes = ui["shapes"].toObject();
            for (const auto &from : source) {
                const auto *mine = family(from.id);
                if (!mine) {
                    ++result.ignored;
                    continue;
                }
                ++result.taken;
                auto style = theirs["dsp"][from.id].toObject();
                // A family that followed the default shapes of its maquette keeps them here.
                for (const char *shape : {"knob", "fader", "switch"}) {
                    const QString standard = qstrcmp(shape, "switch") ? "classic" : "slide";
                    const auto shared = theirs[shape].toString(standard);
                    if (!style.contains(shape) && mine->has(shape) && shared != ui[shape].toString(standard)
                        && (standard == "classic" || from.id != "output.eq"))
                        style[shape] = shared;
                }
                for (const auto &[field, standard] :
                     {std::pair{"scale", QJsonValue("normal")},
                      std::pair{"labelSize", QJsonValue(QJsonValue::Undefined)}, std::pair{"names", QJsonValue("name")},
                      std::pair{"labelPlace", QJsonValue("above")}}) {
                    const auto shared = theirs.contains(field) ? theirs[field] : standard;
                    const auto here = ui.contains(field) ? QJsonValue(ui[field]) : standard;
                    if (!style.contains(field) && !shared.isUndefined() && shared != here && from.id != "output.eq")
                        style[field] = shared;
                }
                if (const int tab = style["tab"].toInt(); tab > 0) {
                    const auto name = theirTabs.value(tab - 1);
                    if (!names.contains(name) && names.size() < maxTabs)
                        names << name;
                    const int found = names.indexOf(name) + 1;
                    result.overflow += !found;
                    style["tab"] = mine->movable ? found : 0;
                }
                const auto placed = grid(*mine);
                QStringList order;
                for (const auto &key : strings(style["order"]))
                    if (placed.contains(key))
                        order << key;
                style["order"] = QJsonArray::fromStringList(order);
                auto cells = style["cells"].toObject();
                for (const auto &key : cells.keys())
                    if (!placed.contains(key) && !isCaption(key))
                        cells.remove(key);
                // A surface keeps its place when both its controls exist here.
                auto added = style["elements"].toObject();
                for (const auto &key : added.keys())
                    if ((added[key].toObject()["kind"] == "pad"
                         && !(known(added[key].toObject()["x"].toString())
                              && known(added[key].toObject()["y"].toString())))
                        || (added[key].toObject()["kind"] == "control"
                            && !known(added[key].toObject()["control"].toString()))) {
                        added.remove(key);
                        cells.remove(key);
                    }
                style["elements"] = added;
                style["cells"] = cells;
                dsp[from.id] = style;
                for (const auto &param : mine->params) {
                    labels.remove(param.key);
                    if (const auto label = theirs["labels"][param.key].toString(); !label.isEmpty())
                        labels[param.key] = label;
                    constants.removeAll(param.key);
                    large.removeAll(param.key);
                    sizes.remove(param.key);
                    shapes.remove(param.key);
                    if (const auto shape = theirs["shapes"][param.key]; shape.isString())
                        shapes[param.key] = shape;
                    if (strings(theirs["constants"]).contains(param.key))
                        constants << param.key;
                    if (param.brick == "knob" && placed.contains(param.key)
                        && strings(theirs["large"]).contains(param.key))
                        large << param.key;
                    if (const auto size = theirs["sizes"][param.key];
                        size.isString() && param.brick == "knob" && placed.contains(param.key))
                        sizes[param.key] = size;
                }
            }
            ui["tabs"] = QJsonArray::fromStringList(names);
            ui["dsp"] = dsp;
            ui["labels"] = labels;
            ui["constants"] = QJsonArray::fromStringList(constants);
            ui["large"] = QJsonArray::fromStringList(large);
            ui["shapes"] = shapes;
            ui["sizes"] = sizes;
        });
        return result;
    }

private:
    static int lastCell(const QString &table) { return isPage(table) ? 1023 : 255; }
    bool editIn(const char *kind, const QString &id, const std::function<void(QJsonObject &)> &change,
                const QString &tag = {})
    {
        return editUi(
            [&](QJsonObject &ui) {
                auto all = ui[QLatin1String(kind)].toObject();
                auto one = all[id].toObject();
                change(one);
                all[id] = one;
                ui[QLatin1String(kind)] = all;
            },
            tag);
    }
    bool editTable(const QString &id, const std::function<void(QJsonObject &)> &change, const QString &tag = {})
    {
        return isPage(id) ? editIn("pages", id.mid(5), change, tag) : editIn("dsp", id, change, tag);
    }
    // Writes every cell, after a line was added (step 1) or removed (step -1) at `at`.
    bool settle(const QString &id, const Rects &rects, int columns, bool row = true, int at = 0, int step = 0,
                bool sized = false, const std::function<void(QJsonObject &)> &also = {})
    {
        const int before = columns - (row ? 0 : step);
        if (columns < 1 || columns > (isPage(id) ? maxPageColumns : maxFamilyColumns))
            return false;
        for (const auto &rect : rects)
            if (rect.y() * columns + rect.x() > lastCell(id))
                return false;
        return editTable(id, [&](QJsonObject &table) {
            const auto old = table["cells"].toObject();
            QJsonObject cells;
            // A frozen setting has no cell on the surface: the one it will find again moves with the lines.
            for (const auto &key : old.keys()) {
                QPoint place(old[key].toInt() % before, old[key].toInt() / before);
                int &moved = row ? place.ry() : place.rx();
                if (step > 0 ? moved >= at : moved > at)
                    moved += step;
                if (const int cell = place.y() * columns + place.x(); place.x() < columns && cell <= lastCell(id))
                    cells[key] = cell;
            }
            for (auto it = rects.begin(); it != rects.end(); ++it)
                cells[it.key()] = it->y() * columns + it->x();
            table["cells"] = cells;
            table["columns"] = columns;
            const char *field = row ? "rowHeights" : "columnWidths";
            const auto sizes = table.value(QLatin1String(field)).toObject();
            QJsonObject next;
            for (const auto &line : sizes.keys()) {
                const int n = line.toInt();
                if (step < 0 && n == at)
                    continue;
                next[QString::number(step && (step > 0 ? n >= at : n > at) ? n + step : n)] = sizes[line];
            }
            if (sized)
                next[QString::number(at)] = 24;
            table[QLatin1String(field)] = next;
            if (also)
                also(table);
        });
    }
    bool member(const char *list, const QStringList &keys, bool on)
    {
        return editUi([&](QJsonObject &ui) { ui[list] = sorted(ui[list], keys, on); });
    }
    // Catalog order: freezing then showing a setting again leaves no trace.
    QJsonArray sorted(const QJsonValue &list, const QStringList &keys, bool on) const
    {
        auto all = strings(list);
        for (const auto &key : keys) {
            all.removeAll(key);
            if (on)
                all << key;
        }
        QJsonArray ordered;
        for (const auto &family : families_)
            for (const auto &param : family.params)
                if (all.contains(param.key))
                    ordered << param.key;
        return ordered;
    }
    QString freeTabName() const
    {
        const auto names = tabs();
        for (int n = names.size() + 1;; ++n)
            if (const auto name = QObject::tr("Onglet %1").arg(n); !names.contains(name))
                return name;
    }
};
