// SPDX-License-Identifier: GPL-3.0-or-later
// Portable mixer surface built from prefabricated bricks. The exported JSON (layout.interface) chooses the
// variants, the tab of each DSP and the parameters kept as constants. Strips repeat for every input.
#pragma once
#include "Bricks.h"
#include "Eq.h"
#include "Strip.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QtWidgets>
#include <functional>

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
        "QPushButton:disabled{color:#879299}QTabBar::tab{padding:4px 10px;background:#1b242b}"
        "QTabBar::tab:selected{color:#8fd3dc}QLineEdit{background:#0e161b;border:1px solid #8fd3dc}");
}

// The keys describe presentation only. They name the labels that SCMixer lets the user rename.
struct Caption
{
    const char *key;
    const char *name;
    const char *shortName;
};
inline constexpr Caption deckCaptions[Count]{{"gain", "Gain", "Gain"},
                                             {"air", "Air", "Air"},
                                             {"presence", "Présence", "Prés."},
                                             {"body", "Corps", "Corps"},
                                             {"bass", "Grave", "Grv."},
                                             {"frequency", "Fréquence", "Fréq."},
                                             {"resonance", "Résonance", "Rés."},
                                             {"filter", "VCF", "VCF"},
                                             {"level", "Volume", "Vol."},
                                             {"mute", "Muet", "M"},
                                             {"cue", "Cue", "Cue"}};
inline constexpr Caption outputEqCaptions[]{
    {"high", "Aigu", "Aig."}, {"mid", "Médium", "Méd."}, {"low", "Grave", "Grv."}};
inline constexpr int captionLimit = 12;

struct Options
{
    QObject *theme = nullptr;
    QJsonObject layout;
    QString modelName, sourceVersion;
    int inputs = 4;
    QJsonArray program;
    QJsonArray constants;
    // Master then Cue settings of SCMixer's output equalizer, and the contract of its fields.
    QJsonArray outputEq;
    QJsonObject eqContract;
    // Opens the DSP sheet of a family (input, eq, vcf, multiband, mix, output) at a field, when available.
    std::function<void(QString, QString)> help;
};

class Surface : public QWidget
{
    Strip *strips;
    std::function<void()> edited;
    Options options;
    Colors colors;
    int inputs;
    QJsonObject bricks, captions, columnLabels;
    QSet<QString> constants;
    QStringList tabNames;
    QTabWidget *tabs;
    QList<QHBoxLayout *> pages;
    QList<QList<QGroupBox *>> titles;
    QList<QString> channels;
    QList<QList<std::function<void()>>> resets;
    QSet<QString> bound;
    bool duplicate = false;
    QList<EqEditor *> editors;
    QStackedWidget *eqStack = nullptr;
    QWidget *eqPage = nullptr;
    QButtonGroup *eqChoice = nullptr;

    static QJsonArray defaultChain() { return {QJsonArray{0, 1, 1}, QJsonArray{1, 1, 1}}; }
    bool legacy() const { return options.program.isEmpty(); }
    QJsonArray chain(int strip) const { return legacy() ? defaultChain() : options.program.at(strip).toArray(); }
    QJsonObject dspStyle(const QString &dsp) const { return bricks["dsp"][dsp].toObject(); }
    int tabOf(const QString &dsp) const { return dspStyle(dsp)["tab"].toInt(0); }
    Knob::Style knobOf(const QString &dsp) const
    {
        return Knob::styleOf(dspStyle(dsp)["knob"].toString(bricks["knob"].toString("classic")));
    }
    Fader::Style faderOf(const QString &dsp) const
    {
        return Fader::styleOf(dspStyle(dsp)["fader"].toString(bricks["fader"].toString("classic")));
    }
    bool shown(const QString &key) const { return !constants.contains(key); }
    bool hasEq() const { return !options.outputEq.isEmpty(); }

    QString stripName(int strip) const
    {
        const auto name = strip < inputs ? QString("Platine %1").arg(strip + 1) : strip == inputs ? "Master" : "Cue";
        return columnLabels.value(QString::number(strip)).toString(name);
    }
    QString caption(int param) const
    {
        return captions[deckCaptions[param].key].toString(QString::fromUtf8(deckCaptions[param].name));
    }
    void claim(QWidget *widget, int strip, const QString &key)
    {
        const auto id = QString("s%1.%2").arg(strip).arg(key);
        duplicate |= bound.contains(id);
        bound.insert(id);
        widget->setProperty("mixerStrip", strip);
        widget->setProperty("mixerKey", key);
    }

    // A knob bound to one float of the audio thread. The double click returns to the model value.
    Knob *knob(int strip, const QString &key, const QString &dsp, const QString &title, Scale scale,
               std::atomic<float> &value, bool notify = false)
    {
        const float start = value.load();
        scale.origin = start;
        auto control = new Knob(title, scale, start, colors, knobOf(dsp));
        claim(control, strip, key);
        control->changed = [this, &value, notify](double v) {
            value = v;
            if (notify)
                edited();
        };
        resets[strip].append([control, &value, start] {
            value = start;
            control->setValue(start);
        });
        return control;
    }
    Switch *toggle(int strip, const QString &key, const QString &title, const QString &on, const QString &off,
                   std::atomic<float> &value, bool notify = false)
    {
        const bool start = value.load() != 0;
        auto control = new Switch(title, on, off, start, colors);
        claim(control, strip, key);
        connect(control, &QAbstractButton::toggled, this, [this, &value, notify](bool checked) {
            value = checked;
            if (notify)
                edited();
        });
        resets[strip].append([control, &value, start] {
            const QSignalBlocker blocker(control);
            control->setChecked(start);
            value = start;
        });
        return control;
    }
    Switch *flag(int strip, const QString &key, const QString &title, const QString &on, const QString &off,
                 std::atomic<bool> &value, bool inverted = false)
    {
        const bool start = value.load();
        auto control = new Switch(title, on, off, start != inverted, colors);
        claim(control, strip, key);
        connect(control, &QAbstractButton::toggled, this,
                [&value, inverted](bool checked) { value = checked != inverted; });
        resets[strip].append([control, &value, start, inverted] {
            const QSignalBlocker blocker(control);
            control->setChecked(start != inverted);
            value = start;
        });
        return control;
    }
    Panel *panel(const QString &title, const QString &dsp)
    {
        auto frame = new Panel(title, colors);
        frame->setProperty("portableDsp", dsp);
        if (options.help) {
            auto sheet = new QToolButton;
            sheet->setObjectName("brick-sheet");
            sheet->setText(QObject::tr("Fiche"));
            sheet->setToolTip(QObject::tr("Ouvrir la fiche DSP"));
            connect(sheet, &QToolButton::clicked, this, [this, dsp] { options.help(dsp, {}); });
            frame->addHeader(sheet);
        }
        return frame;
    }
    static Scale db(double min, double max, bool infinite = false)
    {
        Scale s;
        s.min = min;
        s.max = max;
        s.unit = "dB";
        s.infiniteAtMin = infinite;
        return s;
    }

    Panel *inputPanel(int strip)
    {
        if (!shown("input.gain"))
            return nullptr;
        auto frame = panel(QObject::tr("Entrée"), "input");
        frame->grid->addWidget(
            knob(strip, "input.gain", "input", caption(Gain), db(-60, 12, true), strips[strip].p[Gain], true), 0, 0);
        return frame;
    }
    Panel *eqPanel(int strip, const QJsonArray &step, int occurrence, const QString &suffix)
    {
        const auto prefix = QString("eq%1.").arg(occurrence);
        const bool live = !legacy();
        std::atomic<float> *values[5]{};
        if (live) {
            auto controls = std::make_unique<EffectControls>();
            for (int k = 0; k < 4; ++k)
                controls->v[k] = step.at(3 + k).toDouble();
            controls->v[EffectControls::Enabled] = step.at(2).toInt();
            for (int k = 0; k < 5; ++k)
                values[k] = &controls->v[k];
            strips[strip].effects.push_back(std::move(controls));
        } else {
            for (int k = 0; k < 4; ++k)
                values[k] = &strips[strip].p[Air + k];
        }
        const char *keys[] = {"air", "presence", "body", "bass"};
        bool any = live && shown("eq.enabled");
        for (const char *key : keys)
            any |= shown(QString("eq.") + key);
        if (!any)
            return nullptr;
        auto frame = panel("DJ EQ 4" + suffix, "eq");
        if (live && shown("eq.enabled"))
            frame->addHeader(toggle(strip, prefix + "enabled", QObject::tr("DJ EQ 4 actif"), QObject::tr("Actif"),
                                    QObject::tr("Contourné"), *values[EffectControls::Enabled]));
        int column = 0;
        for (int k = 0; k < 4; ++k)
            if (shown(QString("eq.") + keys[k]))
                frame->grid->addWidget(knob(strip, prefix + keys[k], "eq", caption(Air + k), db(-30, 6), *values[k]),
                                       column / 2, column % 2),
                    ++column;
        return frame;
    }
    Panel *vcfPanel(int strip, const QJsonArray &step, int occurrence, const QString &suffix)
    {
        const auto prefix = QString("vcf%1.").arg(occurrence);
        std::atomic<float> *frequency, *resonance, *enabled;
        if (!legacy()) {
            auto controls = std::make_unique<EffectControls>();
            controls->v[0] = step.at(3).toDouble();
            controls->v[1] = step.at(4).toDouble();
            controls->v[EffectControls::Enabled] = step.at(2).toInt();
            frequency = &controls->v[0];
            resonance = &controls->v[1];
            enabled = &controls->v[EffectControls::Enabled];
            strips[strip].effects.push_back(std::move(controls));
        } else {
            frequency = &strips[strip].p[Frequency];
            resonance = &strips[strip].p[Resonance];
            enabled = &strips[strip].p[Filter];
        }
        if (!shown("vcf.enabled") && !shown("vcf.frequency") && !shown("vcf.resonance"))
            return nullptr;
        auto frame = panel("DJ VCF" + suffix, "vcf");
        if (shown("vcf.enabled"))
            frame->addHeader(toggle(strip, prefix + "enabled", caption(Filter), QObject::tr("Actif"),
                                    QObject::tr("Contourné"), *enabled));
        int column = 0;
        if (shown("vcf.frequency")) {
            Scale hz;
            hz.min = 30;
            hz.max = 10000;
            hz.log = true;
            hz.decimals = 0;
            hz.unit = "Hz";
            frame->grid->addWidget(knob(strip, prefix + "frequency", "vcf", caption(Frequency), hz, *frequency), 0,
                                   column++);
        }
        if (shown("vcf.resonance")) {
            Scale q;
            q.min = .5;
            q.max = 6;
            q.decimals = 3;
            frame->grid->addWidget(knob(strip, prefix + "resonance", "vcf", caption(Resonance), q, *resonance), 0,
                                   column++);
        }
        return frame;
    }
    Panel *multibandPanel(int strip, const QJsonArray &step, int occurrence, const QString &suffix)
    {
        auto settings = std::make_unique<MultibandControls>();
        auto *controls = settings.get();
        strips[strip].dynamics.push_back(std::move(settings));
        controls->enabled = step.at(2).toInt() != 0;
        const char *bands[] = {"low", "mid", "high"};
        const char *names[] = {"Grave", "Médium", "Aigu"};
        struct Field
        {
            const char *key, *name;
            double min, max;
            const char *unit;
            int decimals;
        };
        const Field fields[] = {{"thresholdDb", "Seuil", -80, 0, "dB", 1},
                                {"slopeBelow", "Pente sous", .05, 10, "", 2},
                                {"slopeAbove", "Pente au-dessus", .05, 10, "", 2},
                                {"attackMs", "Attaque", 1, 100, "ms", 1},
                                {"releaseMs", "Relâchement", 10, 1000, "ms", 0}};
        for (int band = 0; band < 3; ++band) {
            const int start = 3 + 18 + 9 * band;
            controls->band[band][0] = step.at(start).toDouble();
            for (int i = 0; i < 5; ++i)
                controls->band[band][i + 1] = step.at(start + i + 1).toDouble();
        }
        const auto prefix = QString("multiband%1.").arg(occurrence);
        auto frame = panel(QObject::tr("Compresseur multibande") + suffix, "multiband");
        if (shown("multiband.enabled"))
            frame->addHeader(flag(strip, prefix + "enabled", QObject::tr("Compresseur actif"), QObject::tr("Actif"),
                                  QObject::tr("Contourné"), controls->enabled));
        bool any = shown("multiband.enabled");
        for (int band = 0; band < 3; ++band) {
            const QString group = bands[band];
            frame->grid->addWidget(new QLabel(QString::fromUtf8(names[band])), band, 0);
            if (shown("multiband." + group + ".bypass")) {
                any = true;
                auto *value = &controls->band[band][0];
                const bool start = value->load() != 0;
                auto bypass = new Switch(QObject::tr("Contourner ") + names[band], QObject::tr("Contournée"),
                                         QObject::tr("Active"), start, colors);
                claim(bypass, strip, prefix + group + ".bypass");
                connect(bypass, &QAbstractButton::toggled, this, [value](bool on) { *value = on; });
                resets[strip].append([bypass, value, start] {
                    const QSignalBlocker blocker(bypass);
                    bypass->setChecked(start);
                    *value = start;
                });
                frame->grid->addWidget(bypass, band, 1);
            }
            for (int i = 0; i < 5; ++i) {
                const auto &field = fields[i];
                const auto key = "multiband." + group + "." + field.key;
                if (!shown(key))
                    continue;
                any = true;
                Scale scale;
                scale.min = field.min;
                scale.max = field.max;
                scale.unit = QString::fromUtf8(field.unit);
                scale.decimals = field.decimals;
                scale.log = field.min > 0 && field.max / field.min >= 100;
                auto control = knob(strip, prefix + group + "." + field.key, "multiband", QString::fromUtf8(field.name),
                                    scale, controls->band[band][i + 1]);
                control->setAccessibleName(QString("%1 · %2").arg(names[band], field.name));
                frame->grid->addWidget(control, band, 2 + i);
            }
        }
        frame->grid->setColumnStretch(7, 1);
        return any ? frame : nullptr;
    }

    // Column of one strip in one tab. The Mixeur column also carries the probe and the fader section.
    QGroupBox *column(int strip, bool output)
    {
        auto box = new QGroupBox(stripName(strip));
        box->setObjectName("mixer-strip");
        box->setProperty("output", output);
        box->setProperty("mixerStrip", strip);
        titles[strip].append(box);
        auto stack = new QVBoxLayout(box);
        stack->setContentsMargins(4, 8, 4, 4);
        stack->setSpacing(4);
        return box;
    }
    void addPanel(QVector<QGroupBox *> &boxes, int strip, int tab, Panel *frame)
    {
        if (!frame)
            return;
        if (!boxes[tab]) {
            boxes[tab] = column(strip, false);
            if (tab)
                pages[tab]->insertWidget(pages[tab]->count() - 1, boxes[tab], 0, Qt::AlignTop);
        }
        static_cast<QVBoxLayout *>(boxes[tab]->layout())->addWidget(frame);
    }
    void mixSection(QVBoxLayout *stack, int strip, const QString &dsp)
    {
        auto row = new QHBoxLayout;
        if (shown(dsp + ".level")) {
            const float start = strips[strip].p[Level].load();
            // The double click restores the level saved in the model.
            auto scale = db(-60, 0, true);
            scale.origin = start;
            auto fader = new Fader(caption(Level), scale, start, colors, faderOf(dsp));
            claim(fader, strip, dsp + ".level");
            auto &value = strips[strip].p[Level];
            QLabel *text = nullptr;
            if (!fader->printsValue()) {
                text = new QLabel(fader->text());
                text->setObjectName("brick-fader-value");
                text->setAlignment(Qt::AlignCenter);
            }
            fader->changed = [this, &value, fader, text](double v) {
                value = v;
                if (text)
                    text->setText(fader->text());
                edited();
            };
            resets[strip].append([fader, &value, start, text] {
                value = start;
                fader->setValue(start);
                if (text)
                    text->setText(fader->text());
            });
            auto faderColumn = new QVBoxLayout;
            faderColumn->addWidget(fader, 1);
            if (text)
                faderColumn->addWidget(text);
            row->addLayout(faderColumn, 1);
        }
        row->addWidget(meter[strip]);
        stack->addLayout(row, 1);
        auto switches = new QHBoxLayout;
        if (shown(dsp + ".mute"))
            switches->addWidget(
                toggle(strip, dsp + ".mute", caption(Mute), caption(Mute), caption(Mute), strips[strip].p[Mute], true));
        if (strip < inputs && shown("mix.cue"))
            switches->addWidget(toggle(strip, "mix.cue", QObject::tr("Départ ") + caption(Cue), caption(Cue),
                                       caption(Cue), strips[strip].p[Cue], true));
        stack->addLayout(switches);
        auto restore = new QPushButton(QObject::tr("Réinitialiser"));
        restore->setObjectName("reset-strip");
        restore->setToolTip(QObject::tr("Rétablir les réglages enregistrés dans le modèle pour cette tranche"));
        connect(restore, &QPushButton::clicked, this, [this, strip] {
            for (const auto &apply : std::as_const(resets[strip]))
                apply();
            if (strip >= inputs && editors.size() > strip - inputs)
                editors[strip - inputs]->reset();
            edited();
        });
        stack->addWidget(restore);
    }
    void probe(QVBoxLayout *stack, int strip, bool output)
    {
        const bool instant = bricks["probe"].toString() == "spectrum";
        const int height = options.theme ? 4 * options.theme->property("compactHeight").toInt() : 104;
        scope[strip] = new Scope(colors, instant, height);
        auto where = new QLabel(output ? QObject::tr("Après traitement · dBFS") : QObject::tr("Avant gain · dBFS"));
        where->setObjectName("probe-place");
        stack->addWidget(scope[strip]);
        stack->addWidget(where);
    }
    void inputStrip(int strip, QVector<QGroupBox *> &boxes)
    {
        auto box = boxes[0] = column(strip, false);
        auto stack = static_cast<QVBoxLayout *>(box->layout());
        probe(stack, strip, false);
        addPanel(boxes, strip, tabOf("input"), inputPanel(strip));
        int counts[3]{};
        const auto steps = chain(strip);
        int totals[3]{};
        for (const auto &item : steps)
            ++totals[std::clamp(item.toArray().at(0).toInt(), 0, 2)];
        for (const auto &item : steps) {
            const auto step = item.toArray();
            const int kind = step.at(0).toInt();
            const int n = counts[kind]++;
            const auto suffix = totals[kind] > 1 ? QString(" · %1").arg(n + 1) : QString();
            if (kind == 0)
                addPanel(boxes, strip, tabOf("eq"), eqPanel(strip, step, n, suffix));
            else if (kind == 1)
                addPanel(boxes, strip, tabOf("vcf"), vcfPanel(strip, step, n, suffix));
            else if (step.size() == 48)
                addPanel(boxes, strip, tabOf("multiband"), multibandPanel(strip, step, n, suffix));
        }
        stack->addStretch();
        mixSection(stack, strip, "mix");
    }
    void outputStrip(int strip)
    {
        auto box = column(strip, true);
        auto stack = static_cast<QVBoxLayout *>(box->layout());
        probe(stack, strip, true);
        if (hasEq()) {
            const int bus = strip - inputs;
            if (shown("output.eq")) {
                auto preview = new EqPreview(editors[bus]->state(), colors, [this, bus] { openEq(bus); });
                claim(preview, strip, "output.eq");
                editors[bus]->changed = [preview] {
                    preview->update();
                };
                stack->addWidget(preview);
            }
        } else {
            // Builds without a SCMixer model keep the three fixed bands of the default console.
            auto frame = panel(QObject::tr("Égaliseur"), "output");
            const int params[] = {Air, Presence, Bass};
            for (int k = 0; k < 3; ++k)
                frame->grid->addWidget(
                    knob(strip, QString("output.") + outputEqCaptions[k].key, "output",
                         captions[outputEqCaptions[k].key].toString(QString::fromUtf8(outputEqCaptions[k].name)),
                         db(-12, 12), strips[strip].p[params[k]]),
                    0, k);
            stack->addWidget(frame);
        }
        stack->addStretch();
        mixSection(stack, strip, "output");
        pages[0]->insertWidget(pages[0]->count() - 1, box, 0, Qt::AlignTop);
    }
    void openEq(int bus)
    {
        if (!eqPage)
            return;
        eqChoice->button(bus)->setChecked(true);
        eqStack->setCurrentIndex(bus);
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
        if (!hasEq())
            return;
        Strip *buses[] = {&strips[inputs], &strips[inputs + 1]};
        for (int bus = 0; bus < 2; ++bus) {
            const auto settings = options.outputEq.at(bus).toObject();
            QStringList keys;
            const auto controls = options.eqContract["controls"].toObject();
            for (auto it = controls.begin(); it != controls.end(); ++it)
                keys.append(it.key());
            std::vector<std::string> names;
            for (const auto &key : std::as_const(keys))
                names.push_back(key.toStdString());
            buses[bus]->eq = std::make_unique<BusEqControls>(names);
            for (int i = 0; i < keys.size(); ++i) {
                const auto v = settings.contains(keys[i]) ? settings[keys[i]] : controls[keys[i]].toObject()["default"];
                buses[bus]->eq->values[i] = v.isBool() ? float(v.toBool()) : float(v.toDouble());
            }
            QJsonObject complete = settings;
            for (auto it = controls.begin(); it != controls.end(); ++it) {
                const auto spec = it.value().toObject();
                if (!complete.contains(it.key()))
                    complete[it.key()]
                        = spec["boolean"].toBool() ? QJsonValue(spec["default"].toDouble() != 0) : spec["default"];
            }
            // Owned by the surface from the start, even when the editor stays hidden (output.eq constant).
            auto editor = new EqEditor(options.eqContract, complete, buses[bus]->eq.get(), colors, knobOf("output"));
            editor->setParent(this);
            editor->hide();
            editors.append(editor);
        }
        if (!shown("output.eq"))
            return;
        eqPage = new QWidget;
        eqPage->setObjectName("mixer-eq-tab");
        auto layout = new QVBoxLayout(eqPage);
        auto head = new QHBoxLayout;
        eqChoice = new QButtonGroup(eqPage);
        eqStack = new QStackedWidget;
        for (int bus = 0; bus < 2; ++bus) {
            auto choice = new QToolButton;
            choice->setObjectName(bus ? "eq-choose-cue" : "eq-choose-master");
            choice->setText(stripName(inputs + bus));
            choice->setCheckable(true);
            choice->setChecked(!bus);
            eqChoice->addButton(choice, bus);
            head->addWidget(choice);
            auto area = new QScrollArea;
            area->setWidgetResizable(true);
            area->setWidget(editors[bus]);
            eqStack->addWidget(area);
        }
        if (options.help) {
            auto sheet = new QToolButton;
            sheet->setText(QObject::tr("Fiche"));
            sheet->setToolTip(QObject::tr("Ouvrir la fiche DSP de l’égaliseur"));
            connect(sheet, &QToolButton::clicked, this, [this] { options.help("output", {}); });
            head->addWidget(sheet);
        }
        head->addStretch();
        connect(eqChoice, &QButtonGroup::idClicked, eqStack, &QStackedWidget::setCurrentIndex);
        layout->addLayout(head);
        layout->addWidget(eqStack, 1);
    }

    QString notice() const
    {
        QStringList text;
        QSet<QString> present{"input", "mix", "output"};
        for (int i = 0; i < inputs; ++i)
            for (const auto &step : chain(i))
                present.insert(QStringList{"eq", "vcf", "multiband"}.value(step.toArray().at(0).toInt()));
        auto section = [&](const QString &dsp, const QString &title, const QString &body) {
            if (present.contains(dsp))
                text << title << body << QString();
        };
        section("input", QObject::tr("Entrée"),
                QObject::tr("%1 règle le niveau de la paire stéréo avant les traitements, de −∞ à +12 dB.")
                    .arg(caption(Gain)));
        section("eq", "DJ EQ 4",
                QObject::tr("Quatre bandes agissent sur l’air, la présence, le corps et le grave, de −30 à +6 dB. "
                            "Chaque occurrence de la chaîne a ses propres réglages et peut être contournée."));
        section("vcf", "DJ VCF",
                QObject::tr("Filtre passe-bas. La fréquence fixe la coupure, de 30 Hz à 10 kHz. La résonance "
                            "accentue le voisinage de cette coupure. Le filtre peut être contourné."));
        section("multiband", QObject::tr("Compresseur multibande"),
                QObject::tr("Le signal est réparti en trois bandes. Chaque bande suit le niveau crête stéréo lié et "
                            "change de pente au seuil, avec ses temps d’attaque et de relâchement. Une bande "
                            "contournée passe sans compression."));
        section("mix", QObject::tr("Fader, Muet et Cue"),
                QObject::tr("Le fader règle le niveau envoyé au Master. %1 coupe la tranche. %2 envoie la tranche "
                            "vers Cue après le fader.")
                    .arg(caption(Mute), caption(Cue)));
        section("output", QObject::tr("Master et Cue"),
                hasEq() ? QObject::tr("Chaque bus somme ses tranches puis applique l’égaliseur de SCMixer : plateau "
                                      "grave, cloche et plateau aigu réglables, coupure et solo par bande, jusqu’à "
                                      "huit points, puis son volume de sortie.")
                        : QObject::tr("Chaque bus somme ses tranches puis applique son égaliseur trois bandes et "
                                      "son volume de sortie."));
        text << QObject::tr("Sondes stéréo")
             << QObject::tr("Les sondes d’entrée mesurent avant le gain. Les sondes Master et Cue mesurent après les "
                            "traitements. Elles affichent le spectre, les niveaux gauche et droit en dBFS et le "
                            "nombre de clips.")
             << QString() << QObject::tr("Réinitialiser")
             << QObject::tr("Chaque bouton rétablit les réglages enregistrés dans le modèle pour sa tranche ou son "
                            "bus.")
             << QString();
        if (!constants.isEmpty()) {
            text << QObject::tr("Constantes choisies dans SCMixer")
                 << QObject::tr("Ces réglages gardent la valeur du modèle et n’ont pas de commande :");
            auto sorted = QStringList(constants.cbegin(), constants.cend());
            sorted.sort();
            for (const auto &key : std::as_const(sorted))
                text << "  " + key;
            text << QString();
        }
        if (!options.constants.isEmpty()) {
            text << QObject::tr("Constantes du circuit");
            for (const auto &item : options.constants) {
                const auto group = item.toObject();
                text << group["strip"].toString() + " · " + group["stage"].toString();
                const auto settings = group["settings"].toObject();
                for (auto it = settings.begin(); it != settings.end(); ++it) {
                    const auto json = QJsonDocument(QJsonArray{it.value()}).toJson(QJsonDocument::Compact);
                    text << "  " + it.key() + " = " + QString::fromUtf8(json.mid(1, json.size() - 2));
                }
            }
        }
        return text.join('\n');
    }

public:
    QList<Scope *> scope;
    QList<Meter *> meter;

    Surface(Strip *data, std::function<void()> onEdit, Options settings)
        : strips(data)
        , edited(std::move(onEdit))
        , options(std::move(settings))
        , colors(Colors::from(options.theme))
        , inputs(options.inputs)
        , bricks(options.layout["interface"].toObject())
        , captions(options.layout["labels"].toObject())
        , columnLabels(options.layout["columnLabels"].toObject())
    {
        for (const auto &key : bricks["constants"].toArray())
            constants.insert(key.toString());
        for (const auto &name : bricks["tabs"].toArray())
            tabNames.append(name.toString());
        auto root = new QVBoxLayout(this);
        root->setContentsMargins(0, 0, 0, 0);
        tabs = new QTabWidget;
        tabs->setObjectName("mixer-tabs");
        root->addWidget(tabs);
        titles.resize(inputs + 2);
        channels.resize(inputs + 2);
        resets.resize(inputs + 2);
        scope.resize(inputs + 2);
        for (int i = 0; i < inputs + 2; ++i)
            meter.append(new Meter(colors));
        pages.resize(tabNames.size() + 1);
        for (int tab = 0; tab <= tabNames.size(); ++tab) {
            auto page = scrolled(pages[tab]);
            page->setObjectName(tab ? QString("mixer-tab-%1").arg(tab) : QString("mixer-tab-mixer"));
            tabs->addTab(page, tab ? tabNames[tab - 1] : QObject::tr("Mixeur"));
        }
        const auto order = options.layout["columnOrder"].toArray();
        QList<int> sequence;
        for (const auto &index : order)
            sequence.append(index.toInt(-1));
        auto sorted = sequence;
        std::sort(sorted.begin(), sorted.end());
        QList<int> identity;
        for (int i = 0; i < inputs; ++i)
            identity.append(i);
        if (sorted != identity)
            sequence = identity;
        buildEqTab();
        for (int strip : std::as_const(sequence)) {
            QVector<QGroupBox *> boxes(tabNames.size() + 1, nullptr);
            inputStrip(strip, boxes);
            pages[0]->insertWidget(pages[0]->count() - 1, boxes[0], 0, Qt::AlignTop);
        }
        for (int bus = 0; bus < 2; ++bus)
            outputStrip(inputs + bus);
        for (int tab = 1; tab <= tabNames.size(); ++tab)
            if (pages[tab]->count() == 1)
                pages[tab]->insertWidget(0, new QLabel(QObject::tr("Aucun traitement dans cet onglet.")));
        if (eqPage)
            tabs->addTab(eqPage, QObject::tr("Égaliseur Master et Cue"));
        auto help = new QTextBrowser;
        help->setObjectName("mixer-notice");
        help->setPlainText(notice());
        tabs->addTab(help, QObject::tr("Notice"));
        auto info = new QTextBrowser;
        info->setObjectName("mixer-info");
        info->setOpenExternalLinks(true);
        info->setHtml(QString("<p><b>%1</b></p><p>Modèle généré par SCMixer</p>"
                              "<p>Version de SCMixer · %2</p>"
                              "<p><a href='https://timox.github.io/'>timox.github.io</a></p>")
                          .arg(options.modelName.toHtmlEscaped(),
                               options.sourceVersion.isEmpty() ? QString("non renseignée")
                                                               : options.sourceVersion.toHtmlEscaped()));
        tabs->addTab(info, QObject::tr("Info"));
    }
    void pair(int strip, const QString &text)
    {
        channels[strip] = text;
        for (auto *box : std::as_const(titles[strip]))
            box->setTitle(stripName(strip) + " · " + text);
    }
    void feed(int strip, const StereoProbe::Frame &frame)
    {
        scope[strip]->feed(frame);
        meter[strip]->feed(frame.left, frame.right, frame.peak);
    }
    void resetMeters()
    {
        for (auto *m : std::as_const(meter))
            m->reset();
        for (auto *s : std::as_const(scope))
            s->reset();
    }
    // Every parameter that is not a constant has exactly one control, on every strip and every occurrence.
    QSet<QString> expectedControls() const
    {
        QSet<QString> expected;
        auto add = [&](int strip, const QString &dsp, const QString &key, const QString &occurrence = {}) {
            if (shown(dsp + "." + key))
                expected.insert(QString("s%1.%2%3.%4").arg(strip).arg(dsp, occurrence, key));
        };
        for (int strip = 0; strip < inputs; ++strip) {
            add(strip, "input", "gain");
            int counts[3]{};
            const auto steps = chain(strip);
            for (const auto &item : steps) {
                const auto step = item.toArray();
                const int kind = step.at(0).toInt();
                const auto n = QString::number(counts[kind]++);
                if (kind == 0) {
                    if (!legacy())
                        add(strip, "eq", "enabled", n);
                    for (const char *key : {"air", "presence", "body", "bass"})
                        add(strip, "eq", key, n);
                } else if (kind == 1) {
                    for (const char *key : {"enabled", "frequency", "resonance"})
                        add(strip, "vcf", key, n);
                } else if (step.size() == 48) {
                    add(strip, "multiband", "enabled", n);
                    for (const char *band : {"low", "mid", "high"})
                        for (const char *key :
                             {"bypass", "thresholdDb", "slopeBelow", "slopeAbove", "attackMs", "releaseMs"})
                            add(strip, "multiband", QString(band) + "." + key, n);
                }
            }
            for (const char *key : {"level", "mute", "cue"})
                add(strip, "mix", key);
        }
        for (int strip = inputs; strip < inputs + 2; ++strip) {
            if (hasEq())
                add(strip, "output", "eq");
            else
                for (const char *key : {"high", "mid", "low"})
                    expected.insert(QString("s%1.output.%2").arg(strip).arg(key));
            for (const char *key : {"level", "mute"})
                add(strip, "output", key);
        }
        return expected;
    }
    bool coversControls() const { return !duplicate && bound == expectedControls(); }
    QTabWidget *tabWidget() const { return tabs; }
    EqEditor *equalizer(int bus) const { return editors.value(bus); }
};
} // namespace Mixer
