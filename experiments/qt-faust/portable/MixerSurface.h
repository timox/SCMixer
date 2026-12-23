// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Strip.h"
#include "LayoutStudio.h"
#include "../Probe.h"
#include <QJsonArray>
#include <QJsonObject>
#include <QtWidgets>
#include <cstring>
#include <functional>

namespace Mixer {
inline QString style()
{
    return QStringLiteral(
        "QGroupBox[output=true]{border-top:3px solid #65cf9a}"
        "QSlider::groove:horizontal{height:4px;background:#354550;border-radius:2px}"
        "QSlider::sub-page:horizontal{background:#65afb9;border-radius:2px}"
        "QSlider::handle:horizontal{width:12px;background:#8fd3dc;margin:-5px 0;border-radius:3px}"
        "QSlider::groove:vertical{width:5px;background:#354550}"
        "QSlider::add-page:vertical{background:#65afb9}"
        "QSlider::handle:vertical{height:14px;background:#8fd3dc;margin:0 -10px;border-radius:3px}"
        "QSlider:vertical{min-width:30px}"
        "QSlider:focus{border:1px solid #8fd3dc}"
        "QWidget{background:#11191e;color:#dce7ed;font:12px 'Segoe UI'}QGroupBox{border:1px solid "
        "#354550;border-top:3px solid "
        "#8fd3dc;margin-top:8px;padding-top:23px;background:#1b242b;font-weight:bold}QGroupBox::title{top:9px;left:"
        "8px}QLabel,QSlider{background:transparent}QPushButton,QComboBox{background:#283641;border:1px solid "
        "#51616c;border-radius:5px;padding:5px}QPushButton:checked{background:#8fd3dc;color:#0c1419}QPushButton:"
        "disabled{color:#879299}QProgressBar{border:0;background:#111a21}QProgressBar::chunk{background:"
        "qlineargradient(x1:0,y1:1,x2:0,y2:0,stop:0 #23af86,stop:0.87 #a3d48f,stop:1 #ffbb55)}");
}
class Scope : public QWidget
{
    QImage image{200, 31, QImage::Format_RGB32};
    double lr[2]{};
    int clips = 0;
    QColor normal, danger;
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.drawImage(QRect(0, 0, width(), height() - 22), image);
        p.setPen(clips ? danger : normal);
        p.drawText(0, height() - 5, QString("G %1    D %2    Clip %3").arg(db(lr[0]), db(lr[1])).arg(clips));
    }
    static QString db(double v) { return v > 1e-5 ? QString::number(20 * log10(v), 'f', 1) : QString("−∞"); }

public:
    explicit Scope(QObject *theme)
        : normal(theme ? theme->property("textSecondary").toString() : "#c0d3de")
        , danger(theme ? theme->property("stateDangerText").toString() : "#ff967d")
    {
        setFixedHeight(theme ? 4 * theme->property("compactHeight").toInt() : 104);
        image.fill(QColor(theme ? theme->property("bgInset").toString() : "#0e161b"));
    }
    void feed(const StereoProbe::Frame &f)
    {
        for (int j = 0; j < 31; j++) {
            auto row = (QRgb *)image.scanLine(30 - j);
            std::memmove(row, row + 1, 199 * sizeof(QRgb));
            double x = std::clamp((20 * log10(std::max(1e-6, f.bands[j])) + 90) / 90, 0., 1.);
            row[199] = qRgb(14 + 125 * x, 22 + 198 * x, 27 + 193 * x);
        }
        lr[0] = f.left;
        lr[1] = f.right;
        if (f.peak >= 1)
            clips++;
        update();
    }
};

// The keys describe presentation only. The Param index still selects the DSP control.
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

class Surface : public QWidget
{
    Strip *strips;
    std::function<void()> edited;
    QList<QGroupBox *> boxes;
    int inputs;
    QJsonObject captions, columnLabels;
    QJsonArray program;
    bool verticalEq;
    QTabWidget *tabs;
    QStackedWidget *compressors = nullptr;
    std::function<void(QString, QString)> dynamicsHelp;
    // Each callback restores the exact float and synchronizes its widget without emitting edits.
    QList<QList<std::function<void()>>> reset;

    bool studio, console;
    QJsonObject presentation;
    TouchOscLayout touchOsc;
    QList<StudioItem> mixers, compression;

    QString stripName(int strip) const
    {
        const auto name = strip < inputs ? QString("Platine %1").arg(strip + 1) : strip == inputs ? "Master" : "Cue";
        return columnLabels.value(QString::number(strip)).toString(name);
    }

    QString stripKey(int strip) const { return QString("s%1.").arg(strip); }

    QString widgetStyle(const QString &id) const
    {
        const auto it = touchOsc.items.constFind(id);
        if (it != touchOsc.items.cend())
            return it->shape;
        return presentation.value(id).toArray().at(2).toString();
    }

    static QAbstractSlider *sliderOf(const QString &style, bool vertical)
    {
        if (style == "dial")
            return new QDial;
        return new QSlider(vertical ? Qt::Vertical : Qt::Horizontal);
    }

    QString caption(int strip, int param) const
    {
        const auto &entry = strip >= inputs && param == Air ? outputEqCaptions[0]
            : strip >= inputs && param == Presence          ? outputEqCaptions[1]
            : strip >= inputs && param == Bass              ? outputEqCaptions[2]
                                                            : deckCaptions[param];
        return captions[entry.key].toString(QString::fromUtf8(entry.name));
    }

public:
    Surface(Strip *data, std::function<void()> onEdit, QObject *theme = nullptr, const QJsonObject &layoutOptions = {},
            const QString &modelName = {}, const QString &sourceVersion = {}, int inputs = 4,
            const QJsonArray &program = {}, std::function<void(QString, QString)> dynamicsHelp = {},
            StudioEdit studioEdit = {}, TouchOscLayout nativeLayout = {})
        : strips(data)
        , edited(std::move(onEdit))
        , inputs(inputs)
        , captions(layoutOptions["labels"].toObject())
        , columnLabels(layoutOptions["columnLabels"].toObject())
        , program(program)
        , verticalEq(layoutOptions["verticalEq"].toBool())
        , dynamicsHelp(std::move(dynamicsHelp))
        , studio(layoutOptions.value("studio").isObject() || layoutOptions.value("console").toBool()
                 || layoutOptions.value("touchosc").isObject() || !nativeLayout.items.isEmpty())
        , console(layoutOptions.value("console").toBool())
        , presentation(layoutOptions.value("studio").toObject())
        , touchOsc(nativeLayout.items.isEmpty() ? previewTouchOsc(layoutOptions["touchosc"].toObject())
                                                : std::move(nativeLayout))
    {
        auto root = new QVBoxLayout(this);
        root->setContentsMargins(0, 0, 0, 0);
        tabs = new QTabWidget;
        root->addWidget(tabs);
        reset.resize(inputs + 2);
        scope.resize(inputs + 2);
        meters.resize(2 * (inputs + 2));
        auto mixer = new QWidget;
        auto layout = new QHBoxLayout(mixer);
        boxes.resize(inputs + 2);
        const auto order = layoutOptions["columnOrder"].toArray();
        QVector<bool> seen(inputs, false);
        bool ordered = order.size() == inputs;
        for (const auto &item : order) {
            const int index = item.toInt(-1);
            if (index < 0 || index >= inputs || seen[index]) {
                ordered = false;
                break;
            }
            seen[index] = true;
        }
        for (int i = 0; i < inputs + 2; ++i) {
            const int strip = i < inputs && ordered ? order.at(i).toInt() : i;
            boxes[strip] = column(strip, theme);
            layout->addWidget(boxes[strip], 1);
        }
        if (!touchOsc.items.isEmpty()) {
            mixer->setParent(this);
            mixer->hide();
            if (compressors) {
                compressors->setParent(this);
                compressors->hide();
            }
            auto remaining = mixers + compression;
            tabs->addTab(touchOscPage(remaining, touchOsc, tabs), QObject::tr("TouchOSC"));
            if (!remaining.isEmpty())
                tabs->addTab(studioPage(remaining, {}, tabs, {}), QObject::tr("Autres commandes"));
        } else if (console) {
            mixer->setParent(this);
            mixer->hide();
            if (compressors) {
                compressors->setParent(this);
                compressors->hide();
            }
            auto viewport = new QScrollArea;
            viewport->setWidgetResizable(true);
            auto lanes = new QWidget;
            auto row = new QHBoxLayout(lanes);
            row->setSpacing(2);
            const auto update = [this, studioEdit](const QJsonObject &positions) {
                auto merged = presentation;
                for (auto it = positions.begin(); it != positions.end(); ++it)
                    merged[it.key()] = it.value();
                studioEdit(merged);
            };
            const StudioEdit edit
                = studioEdit && layoutOptions.value("studio").isObject() ? StudioEdit(update) : StudioEdit{};
            const auto view = layoutOptions.value("arrangement").toString();
            const QHash<QString, QPoint> positions{{"gain", {0, 0}},     {"probe", {1, 0}},  {"air", {0, 1}},
                                                   {"presence", {1, 1}}, {"body", {0, 2}},   {"bass", {1, 2}},
                                                   {"level", {0, 3}},    {"meters", {1, 3}}, {"cue", {0, 4}},
                                                   {"mute", {1, 4}},     {"reset", {0, 5}}};
            for (int i = 0; i < inputs + 2; ++i) {
                const int strip = i < inputs && ordered ? order.at(i).toInt() : i;
                const auto prefix = stripKey(strip);
                auto box = new QGroupBox(stripName(strip));
                box->setObjectName("console-strip");
                box->setProperty("consoleStrip", strip);
                auto stack = new QVBoxLayout(box);
                stack->setContentsMargins(2, 8, 2, 2);
                QList<StudioItem> main, filters, dynamics;
                QHash<QString, QPoint> defaults;
                for (const auto &item : std::as_const(mixers)) {
                    if (!item.id.startsWith(prefix))
                        continue;
                    const auto key = item.id.mid(prefix.size());
                    if (key == "frequency" || key == "resonance" || key == "filter") {
                        filters.append(item);
                    } else {
                        main.append(item);
                        if (positions.contains(key))
                            defaults.insert(item.id, positions.value(key));
                    }
                }
                for (const auto &item : std::as_const(compression))
                    if (item.id.startsWith(prefix))
                        dynamics.append(item);
                stack->addWidget(studioPage(main, presentation, box, edit, 2, defaults, view == "compression"));
                auto fold = [&](const QList<StudioItem> &items, const QString &title, const QString &key, bool open) {
                    if (items.isEmpty())
                        return;
                    auto toggle = new QToolButton;
                    toggle->setObjectName(prefix + key);
                    toggle->setText(title);
                    toggle->setToolButtonStyle(Qt::ToolButtonTextBesideIcon);
                    toggle->setArrowType(Qt::RightArrow);
                    toggle->setCheckable(true);
                    stack->addWidget(toggle);
                    auto controls = studioPage(items, presentation, box, edit, 2);
                    controls->hide();
                    stack->addWidget(controls);
                    connect(toggle, &QToolButton::toggled, controls, [=](bool visible) {
                        controls->setVisible(visible);
                        toggle->setArrowType(visible ? Qt::DownArrow : Qt::RightArrow);
                    });
                    toggle->setChecked(open);
                };
                fold(filters, QObject::tr("Filtre"), "filter-fold", view == "eq");
                fold(dynamics, QObject::tr("Compression"), "compression-fold", view == "compression");
                stack->addStretch();
                row->addWidget(box, 0, Qt::AlignTop);
            }
            row->addStretch();
            viewport->setWidget(lanes);
            tabs->addTab(viewport, QObject::tr("Mixeur"));
        } else if (studio) {
            mixer->setParent(this);
            mixer->hide();
            if (compressors) {
                compressors->setParent(this);
                compressors->hide();
            }
            auto newPage = [&](const QList<StudioItem> &items) {
                StudioEdit pageEdit;
                if (studioEdit)
                    pageEdit = [this, studioEdit](const QJsonObject &positions) {
                        auto update = presentation;
                        for (auto it = positions.begin(); it != positions.end(); ++it)
                            update[it.key()] = it.value();
                        studioEdit(update);
                    };
                return studioPage(items, presentation, tabs, pageEdit);
            };
            tabs->addTab(newPage(mixers), "Mixeur");
            if (!compression.isEmpty())
                tabs->addTab(newPage(compression), "Compression");
        } else {
            tabs->addTab(mixer, "Mixeur");
            if (compressors)
                tabs->addTab(compressors, "Compresseurs");
        }
        auto notice = new QTextBrowser;
        notice->setObjectName("mixer-notice");
        notice->setPlainText(
            QString("Tranches stéréo\n"
                    "%1 règle le niveau à l’entrée. DJ EQ 4 agit sur l’air, la présence, le corps et le grave. "
                    "DJ VCF est un passe-bas. Sa fréquence fixe la coupure et la résonance accentue le voisinage de "
                    "cette coupure. "
                    "Le VCF peut être contourné. Le compresseur applique une dynamique stéréo liée par bande. "
                    "Le fader règle le niveau envoyé au mixage. %2 coupe la tranche. "
                    "%3 envoie la tranche vers Cue après le fader.\n\n"
                    "Master et Cue\n"
                    "Chaque bus somme ses tranches puis applique son égaliseur trois bandes et son volume de sortie. "
                    "Le bouton %2 coupe le bus correspondant.\n\n"
                    "Sondes stéréo\n"
                    "Les sondes d’entrée mesurent avant le gain. Les sondes Master et Cue mesurent après les "
                    "traitements. "
                    "Elles affichent le spectre au fil du temps, les niveaux gauche et droite en dBFS et le compteur "
                    "de clips.\n\n"
                    "Réinitialiser\n"
                    "Chaque bouton rétablit les réglages enregistrés dans le modèle pour sa tranche ou son bus.")
                .arg(caption(0, Gain), caption(0, Mute), caption(0, Cue)));
        tabs->addTab(notice, "Notice");
        auto info = new QTextBrowser;
        info->setObjectName("mixer-info");
        info->setOpenExternalLinks(true);
        info->setHtml(QString("<p><b>%1</b></p><p>Modèle généré par SCMixer</p>"
                              "<p>Version de SCMixer · %2</p>"
                              "<p><a href='https://timox.github.io/'>timox.github.io</a></p>")
                          .arg(modelName.toHtmlEscaped(),
                               sourceVersion.isEmpty() ? QString("non renseignée") : sourceVersion.toHtmlEscaped()));
        tabs->addTab(info, "Info");
    }
    void pair(int i, const QString &channels)
    {
        boxes[i]->setTitle(stripName(i) + " · " + channels);
        if (console)
            for (auto *box : findChildren<QGroupBox *>("console-strip"))
                if (box->property("consoleStrip").toInt() == i)
                    box->setTitle(boxes[i]->title());
        if (studio) {
            for (auto *label : findChildren<QLabel *>("studio-channel-pair"))
                if (label->property("stripIndex").toInt() == i)
                    label->setText(channels);
        }
    }
    bool coversControls() const
    {
        const QSet<int> deck{Gain, Air, Presence, Body, Bass, Frequency, Resonance, Filter, Level, Mute, Cue};
        const QSet<int> output{Air, Presence, Bass, Level, Mute};
        for (int i = 0; i < inputs + 2; ++i) {
            auto missing = i < inputs ? deck : output;
            if (i < inputs && !program.isEmpty()) {
                missing = {Gain, Level, Mute, Cue};
                for (const auto &item : program.at(i).toArray()) {
                    const auto step = item.toArray();
                    if (step.at(1).toInt() != 1)
                        continue;
                    if (step.at(0).toInt() == 0)
                        missing.unite({Air, Presence, Body, Bass});
                    else if (step.at(0).toInt() == 1)
                        missing.unite({Frequency, Resonance, Filter});
                }
            }
            const auto children = studio ? findChildren<QWidget *>() : boxes[i]->findChildren<QWidget *>();
            for (auto *widget : children) {
                if (studio
                    && (!widget->property("mixerStrip").isValid() || widget->property("mixerStrip").toInt() != i))
                    continue;
                const auto param = widget->property("mixerParam");
                if (param.isValid() && !missing.remove(param.toInt()))
                    return false;
            }
            if (!missing.isEmpty())
                return false;
        }
        return true;
    }

    QList<Scope *> scope;
    QList<QProgressBar *> meters;

private:
    QWidget *slider(int strip, int param, int low, int high, bool vertical = false)
    {
        auto control = new QWidget;
        auto layout = new QVBoxLayout(control);
        layout->setContentsMargins(0, 0, 0, 0);
        layout->setSpacing(0);
        const auto name = caption(strip, param);
        const auto id = stripKey(strip) + deckCaptions[param].key;
        auto style = widgetStyle(id);
        if (console && style.isEmpty()
            && (param == Gain || param == Air || param == Presence || param == Body || param == Bass) && !vertical)
            style = "dial";
        if (!style.isEmpty())
            vertical = style == "vertical";
        auto d = sliderOf(style, vertical);
        d->setAccessibleName(name);
        d->setProperty("mixerParam", param);
        d->setProperty("mixerStrip", strip);
        if (studio)
            mixers.append({id, stripName(strip) + " · " + name, control, {"dial", "vertical", "horizontal"}});
        auto title = new QLabel(name);
        title->setTextFormat(Qt::PlainText);
        title->setAlignment(Qt::AlignCenter);
        title->setBuddy(d);
        if (console)
            title->hide();
        auto text = new QLabel;
        text->setProperty("numeric", true);
        text->setAlignment(Qt::AlignCenter);
        auto &value = strips[strip].p[param];
        d->setRange(low, high);
        const auto start = value.load();
        const int position = qRound(param == Frequency       ? 1000 * log(start / 30.) / log(10000. / 30)
                                        : param == Resonance ? start * 1000
                                                             : start * 10);
        d->setValue(position);
        const bool eqFader = vertical && param != Level;
        auto display = [text, param, eqFader](float v) {
            const QString unit = param == Frequency ? " Hz" : param == Resonance || eqFader ? "" : " dB";
            text->setText((param == Gain || param == Level) && v <= -60 ? QString("−∞")
                                                                        : QString::number(v, 'f',
                                                                                          param == Frequency       ? 0
                                                                                              : param == Resonance ? 3
                                                                                                                   : 1)
                                  + unit);
        };
        display(start);
        connect(d, &QAbstractSlider::valueChanged, this, [this, display, &value, param](int i) {
            value = param == Frequency ? 30 * pow(10000. / 30, i / 1000.) : param == Resonance ? i / 1000. : i / 10.;
            display(value.load());
            if (param == Gain || param == Level)
                edited();
        });
        reset[strip].append([d, &value, start, position, display] {
            QSignalBlocker blocker(d);
            d->setValue(position);
            value = start;
            display(start);
        });
        if (vertical) {
            layout->addWidget(title);
            layout->addWidget(d, 1, Qt::AlignHCenter);
            layout->addWidget(text);
        } else {
            auto line = new QHBoxLayout;
            line->addWidget(title);
            line->addStretch();
            line->addWidget(text);
            layout->addLayout(line);
            layout->addWidget(d);
        }
        return control;
    }
    QPushButton *compressor(int strip, const QJsonArray &step, QObject *theme)
    {
        if (!compressors)
            compressors = new QStackedWidget;
        auto settings = std::make_unique<MultibandControls>();
        auto *controls = settings.get();
        auto &effects = strips[strip].dynamics;
        effects.push_back(std::move(settings));
        auto page = new QWidget;
        auto body = new QVBoxLayout(page);
        const auto title = QString("%1 · Compresseur %2").arg(stripName(strip)).arg(effects.size());
        const auto prefix = stripKey(strip) + QString("c%1.").arg(effects.size() - 1);
        body->addWidget(new QLabel(title));
        auto stage = new QCheckBox("Compresseur actif");
        const bool enabled = step.at(2).toInt() != 0;
        stage->setChecked(enabled);
        controls->enabled = enabled;
        connect(stage, &QCheckBox::toggled, this, [controls](bool value) { controls->enabled = value; });
        reset[strip].append([stage, controls, enabled] {
            QSignalBlocker blocker(stage);
            stage->setChecked(enabled);
            controls->enabled = enabled;
        });
        body->addWidget(stage);
        if (studio) {
            stage->setText("Actif");
            compression.append({prefix + "enabled", title, stage, {}});
        }
        auto columns = new QHBoxLayout;
        body->addLayout(columns);
        const char *names[] = {"Grave", "Médium", "Aigu"};
        const char *groups[] = {"low", "mid", "high"};
        struct Field
        {
            const char *name, *key, *help;
            double min, max;
            const char *suffix;
        };
        const Field fields[]
            = {{"Seuil", "thresholdDb", "Niveau où la courbe de gain change de pente.", -80, 0, " dB"},
               {"Pente sous le seuil", "slopeBelow", "Pente de la courbe en dB sous le seuil.", .05, 10, ""},
               {"Pente au-dessus du seuil", "slopeAbove", "Pente de la courbe en dB au-dessus du seuil.", .05, 10, ""},
               {"Attaque", "attackMs", "Temps de suivi lorsque le niveau monte.", 1, 100, " ms"},
               {"Relâchement", "releaseMs", "Temps de suivi lorsque le niveau descend.", 10, 1000, " ms"}};
        for (int band = 0; band < 3; ++band) {
            auto box = new QGroupBox(names[band]);
            columns->addWidget(box);
            auto form = new QFormLayout(box);
            const auto group = QString::fromLatin1(groups[band]);
            const auto linkColor = theme ? theme->property("accent").toString() : QString("#83cdd6");
            auto label = [this, group, linkColor](const QString &title, const QString &key) {
                auto link = new QLabel(
                    dynamicsHelp
                        ? QString("<a href=\"%1\" style=\"color:%2\">%3</a>").arg(key, linkColor, title.toHtmlEscaped())
                        : title);
                if (dynamicsHelp) {
                    link->setTextInteractionFlags(Qt::LinksAccessibleByKeyboard | Qt::LinksAccessibleByMouse);
                    link->setToolTip("Ouvrir la fiche DSP");
                    connect(link, &QLabel::linkActivated, this,
                            [this, group](const QString &field) { dynamicsHelp(group, field); });
                }
                return link;
            };
            auto bypass = new QCheckBox;
            bypass->setAccessibleName("Contourner " + QString::fromUtf8(names[band]));
            bypass->setToolTip("Laisser passer cette bande sans compression.");
            auto &flag = controls->band[band][0];
            const int start = 3 + 18 + 9 * band;
            const bool off = step.at(start).toInt() != 0;
            flag = off;
            bypass->setChecked(off);
            connect(bypass, &QCheckBox::toggled, this, [&flag](bool state) { flag = state; });
            reset[strip].append([bypass, &flag, off] {
                QSignalBlocker blocker(bypass);
                bypass->setChecked(off);
                flag = off;
            });
            if (studio) {
                auto widget = new QWidget;
                auto stack = new QVBoxLayout(widget);
                stack->setContentsMargins(0, 0, 0, 0);
                if (dynamicsHelp)
                    stack->addWidget(label("Fiche DSP", "bypass"));
                stack->addWidget(bypass);
                compression.append(
                    {prefix + group + ".bypass", stripName(strip) + " · " + names[band] + " · Contourner", widget, {}});
                form->addRow(widget);
            } else {
                form->addRow(label("Contourner", "bypass"), bypass);
            }
            for (int i = 0; i < 5; ++i) {
                const auto &field = fields[i];
                auto input = new QDoubleSpinBox;
                input->setDecimals(3);
                input->setRange(field.min, field.max);
                input->setSuffix(field.suffix);
                input->setKeyboardTracking(false);
                input->setAccessibleName(QString("%1 · %2").arg(names[band], field.name));
                input->setToolTip(QString::fromUtf8(field.help));
                const float initial = step.at(start + i + 1).toDouble();
                auto &value = controls->band[band][i + 1];
                value = initial;
                input->setValue(initial);
                connect(input, &QDoubleSpinBox::valueChanged, this, [&value](double v) { value = v; });
                const auto fieldId = prefix + group + "." + field.key;
                const auto style = widgetStyle(fieldId);
                auto widget = new QWidget;
                auto stack = new QVBoxLayout(widget);
                stack->setContentsMargins(0, 0, 0, 0);
                if (studio && dynamicsHelp)
                    stack->addWidget(label("Fiche DSP", field.key));
                stack->addWidget(input);
                QAbstractSlider *shape = nullptr;
                if (studio && (style == "dial" || style == "vertical" || style == "horizontal")) {
                    shape = sliderOf(style, style == "vertical");
                    shape->setAccessibleName(input->accessibleName());
                    shape->setRange(0, 1000);
                    const auto fromValue = [field](double v) {
                        return qRound(1000 * (v - field.min) / (field.max - field.min));
                    };
                    shape->setValue(fromValue(initial));
                    stack->addWidget(shape, 1, style == "horizontal" ? Qt::Alignment{} : Qt::AlignHCenter);
                    connect(shape, &QAbstractSlider::valueChanged, input, [input, field](int n) {
                        input->setValue(field.min + (field.max - field.min) * n / 1000.);
                    });
                    connect(input, &QDoubleSpinBox::valueChanged, shape, [shape, fromValue](double v) {
                        const QSignalBlocker blocker(shape);
                        shape->setValue(fromValue(v));
                    });
                }
                reset[strip].append([input, &value, initial] {
                    input->setValue(initial);
                    value = initial;
                });
                if (studio)
                    compression.append(
                        {fieldId,
                         stripName(strip)
                             + QString(" · %1%2 · %3")
                                   .arg(names[band],
                                        effects.size() > 1 ? QString(" %1").arg(effects.size()) : QString(),
                                        i == 1       ? "Pente sous seuil"
                                            : i == 2 ? "Pente au-dessus"
                                                     : field.name),
                         widget,
                         {"number", "dial", "vertical", "horizontal"}});
                form->addRow(label(field.name, field.key), widget);
            }
        }
        body->addStretch();
        compressors->addWidget(page);
        auto open = new QPushButton(QObject::tr("Multibande"));
        open->setAccessibleName(title);
        open->setProperty("portableTag", "bandCompressor");
        open->setToolTip("Portable · " + title);
        connect(open, &QPushButton::clicked, this, [this, page] {
            compressors->setCurrentWidget(page);
            tabs->setCurrentWidget(compressors);
        });
        return open;
    }

    QGroupBox *column(int i, QObject *theme)
    {
        auto box = new QGroupBox;
        if (i >= inputs)
            box->setProperty("output", true);
        auto g = new QGridLayout(box);
        auto &s = strips[i];
        g->addWidget(scope[i] = new Scope(theme), 0, 0, 1, 2);
        g->addWidget(new QLabel(i < inputs ? "Avant gain · dBFS" : "Après traitement · dBFS"), 1, 0, 1, 2);
        auto action = [&](int key) {
            const auto name = caption(i, key);
            auto b = new QPushButton(name);
            b->setAccessibleName(name);
            b->setCheckable(true);
            b->setProperty("mixerParam", key);
            b->setProperty("mixerStrip", i);
            if (studio)
                mixers.append({stripKey(i) + deckCaptions[key].key, stripName(i) + " · " + name, b, {}});
            const bool initial = s.p[key].load() != 0;
            auto show = [b, name, key](bool on) {
                if (key == Filter)
                    b->setText(name + (on ? " · Actif" : " · Contourné"));
            };
            b->setChecked(initial);
            show(initial);
            connect(b, &QPushButton::toggled, this, [&s, key, show](bool on) {
                s.p[key] = on;
                show(on);
            });
            if (key != Filter)
                connect(b, &QPushButton::toggled, this, [this] { edited(); });
            reset[i].append([b, &s, key, initial, show] {
                QSignalBlocker blocker(b);
                b->setChecked(initial);
                s.p[key] = initial;
                show(initial);
            });
            return b;
        };
        const int gap = theme ? theme->property("labelGap").toInt() : 3;
        const int control = theme ? theme->property("controlHeight").toInt() : 30;
        const int height = theme ? control + theme->property("space2").toInt() : 37;
        auto eqControls = [&] {
            auto bands = new QBoxLayout(verticalEq ? QBoxLayout::LeftToRight : QBoxLayout::TopToBottom);
            bands->setSpacing(gap);
            for (int param : {Air, Presence, Body, Bass}) {
                if (i >= inputs && param == Body)
                    continue;
                auto band = slider(i, param, i < inputs ? -300 : -120, i < inputs ? 60 : 120, verticalEq);
                band->setMinimumHeight(verticalEq ? 3 * control : height);
                bands->addWidget(band, 1);
            }
            return bands;
        };
        auto stages = new QVBoxLayout;
        if (i < inputs) {
            stages->addWidget(slider(i, Gain, -600, 120));
            const auto chain
                = program.isEmpty() ? QJsonArray{QJsonArray{0, 1, 1}, QJsonArray{1, 1, 1}} : program.at(i).toArray();
            for (const auto &item : chain) {
                const auto step = item.toArray();
                const int kind = step.at(0).toInt();
                if (kind == 2) {
                    if (step.size() == 48)
                        stages->addWidget(compressor(i, step, theme));
                    continue;
                }
                const bool eq = kind == 0;
                const bool live = step.at(1).toInt() == 1;
                if (!program.isEmpty()) {
                    auto text = QString(eq ? "DJ EQ 4" : "DJ VCF");
                    if (!live)
                        text += step.at(2).toInt() ? " · Réglages du modèle" : " · Contourné";
                    auto label = new QLabel(text);
                    label->setProperty("portableTag", eq ? "scmixer.djeq" : "scmixer.djvcf");
                    label->setWordWrap(true);
                    stages->addWidget(label);
                }
                if (!live)
                    continue;
                if (eq) {
                    if (verticalEq)
                        stages->addWidget(new QLabel("EQ · dB"));
                    stages->addLayout(eqControls());
                } else {
                    stages->addWidget(action(Filter));
                    stages->addWidget(slider(i, Frequency, 0, 1000));
                    stages->addWidget(slider(i, Resonance, 500, 6000));
                }
            }
            g->addWidget(action(Cue), 5, 1);
        } else {
            if (verticalEq)
                stages->addWidget(new QLabel("EQ · dB"));
            stages->addLayout(eqControls());
        }
        stages->addStretch();
        g->addLayout(stages, 2, 0, 1, 2);
        g->setVerticalSpacing(gap);
        g->setColumnStretch(0, 1);
        g->setColumnStretch(1, 1);
        g->addWidget(slider(i, Level, -600, 0, true), 3, 0, 2, 1);
        auto bars = new QHBoxLayout;
        for (int k = 0; k < 2; k++) {
            auto b = meters[i * 2 + k] = new QProgressBar;
            b->setOrientation(Qt::Vertical);
            b->setTextVisible(false);
            b->setFixedWidth(theme ? theme->property("fontNormal").toInt() : 13);
            b->setValue(0);
            bars->addWidget(b);
        }
        g->addWidget(new QLabel("G      D"), 3, 1, Qt::AlignCenter);
        g->addLayout(bars, 4, 1);
        g->setRowStretch(4, 1);
        g->addWidget(action(Mute), 5, 0, 1, i < inputs ? 1 : 2);
        auto restore = new QPushButton("Réinitialiser");
        restore->setObjectName("reset-strip");
        restore->setToolTip("Rétablir les réglages enregistrés dans le modèle pour cette tranche");
        connect(restore, &QPushButton::clicked, this, [this, i] {
            for (const auto &apply : reset[i])
                apply();
            edited();
        });
        g->addWidget(restore, 6, 0, 1, 2);
        if (studio) {
            auto meter = new QWidget;
            auto layout = new QVBoxLayout(meter);
            layout->setContentsMargins(0, 0, 0, 0);
            layout->setSpacing(1);
            auto pairLabel = new QLabel;
            pairLabel->setObjectName("studio-channel-pair");
            pairLabel->setProperty("stripIndex", i);
            pairLabel->setAlignment(Qt::AlignCenter);
            layout->addWidget(pairLabel);
            if (touchOsc.items.contains(stripKey(i) + "probe")) {
                scope[i]->setMinimumHeight(28);
                scope[i]->setMaximumHeight(QWIDGETSIZE_MAX);
                scope[i]->setSizePolicy(QSizePolicy::Preferred, QSizePolicy::Expanding);
            }
            layout->addWidget(scope[i]);
            mixers.append({stripKey(i) + "probe", stripName(i) + " · Sonde", meter, {}});
            auto levels = new QWidget;
            auto stereo = new QHBoxLayout(levels);
            for (int k = 0; k < 2; ++k)
                stereo->addWidget(meters[i * 2 + k]);
            mixers.append({stripKey(i) + "meters", stripName(i) + " · Niveaux G/D", levels, {}});
            mixers.append({stripKey(i) + "reset", stripName(i), restore, {}});
        }
        return box;
    }
};
} // namespace Mixer
