// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Strip.h"
#include "../Probe.h"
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
    QGroupBox *boxes[6];
    QJsonObject captions;
    bool verticalEq;
    // Each callback restores the exact float and synchronizes its widget without emitting edits.
    QList<std::function<void()>> reset[6];

    QString caption(int strip, int param) const
    {
        const auto &entry = strip >= 4 && param == Air ? outputEqCaptions[0]
            : strip >= 4 && param == Presence          ? outputEqCaptions[1]
            : strip >= 4 && param == Bass              ? outputEqCaptions[2]
                                                       : deckCaptions[param];
        return captions[entry.key].toString(QString::fromUtf8(entry.name));
    }

public:
    Surface(Strip *data, std::function<void()> onEdit, QObject *theme = nullptr, const QJsonObject &layoutOptions = {},
            const QString &modelName = {}, const QString &sourceVersion = {})
        : strips(data)
        , edited(std::move(onEdit))
        , captions(layoutOptions["labels"].toObject())
        , verticalEq(layoutOptions["verticalEq"].toBool())
    {
        auto root = new QVBoxLayout(this);
        root->setContentsMargins(0, 0, 0, 0);
        auto tabs = new QTabWidget;
        root->addWidget(tabs);
        auto mixer = new QWidget;
        auto layout = new QHBoxLayout(mixer);
        for (int i = 0; i < 6; ++i)
            layout->addWidget(boxes[i] = column(i, theme), 1);
        tabs->addTab(mixer, "Mixeur");
        auto notice = new QTextBrowser;
        notice->setObjectName("mixer-notice");
        notice->setPlainText(
            QString("Tranches stéréo\n"
                    "%1 règle le niveau à l’entrée. DJ EQ 4 agit sur l’air, la présence, le corps et le grave. "
                    "DJ VCF est un passe-bas. Sa fréquence fixe la coupure et la résonance accentue le voisinage de "
                    "cette coupure. "
                    "Le VCF peut être contourné. Le fader règle le niveau envoyé au mixage. %2 coupe la tranche. "
                    "%3 envoie la tranche vers Cue après le fader.\n\n"
                    "Master et Cue\n"
                    "Chaque bus somme ses tranches puis applique son égaliseur trois bandes et son volume de sortie. "
                    "Le bouton %2 coupe le bus correspondant.\n\n"
                    "Sondes stéréo\n"
                    "Les quatre sondes d’entrée mesurent avant le gain. Les sondes Master et Cue mesurent après les "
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
        QString name = i < 4 ? QString("Platine %1").arg(i + 1) : i == 4 ? "Master" : "Cue";
        boxes[i]->setTitle(name + " · " + channels);
    }
    bool coversControls() const
    {
        const QSet<int> deck{Gain, Air, Presence, Body, Bass, Frequency, Resonance, Filter, Level, Mute, Cue};
        const QSet<int> output{Air, Presence, Bass, Level, Mute};
        for (int i = 0; i < 6; ++i) {
            auto missing = i < 4 ? deck : output;
            for (auto *widget : boxes[i]->findChildren<QWidget *>()) {
                const auto param = widget->property("mixerParam");
                if (param.isValid() && !missing.remove(param.toInt()))
                    return false;
            }
            if (!missing.isEmpty())
                return false;
        }
        return true;
    }

    Scope *scope[6];
    QProgressBar *meters[12];

private:
    QWidget *slider(int strip, int param, int low, int high, bool vertical = false)
    {
        auto control = new QWidget;
        auto layout = new QVBoxLayout(control);
        layout->setContentsMargins(0, 0, 0, 0);
        layout->setSpacing(0);
        const auto name = caption(strip, param);
        auto d = new QSlider(vertical ? Qt::Vertical : Qt::Horizontal);
        d->setAccessibleName(name);
        d->setProperty("mixerParam", param);
        auto title = new QLabel(name);
        title->setTextFormat(Qt::PlainText);
        title->setAlignment(Qt::AlignCenter);
        title->setBuddy(d);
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
        connect(d, &QSlider::valueChanged, this, [this, display, &value, param](int i) {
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
    QGroupBox *column(int i, QObject *theme)
    {
        auto box = new QGroupBox;
        if (i >= 4)
            box->setProperty("output", true);
        auto g = new QGridLayout(box);
        auto &s = strips[i];
        g->addWidget(scope[i] = new Scope(theme), 0, 0, 1, 2);
        g->addWidget(new QLabel(i < 4 ? "Avant gain · dBFS" : "Après traitement · dBFS"), 1, 0, 1, 2);
        auto action = [&](int row, int col, int span, int key) {
            const auto name = caption(i, key);
            auto b = new QPushButton(name);
            b->setAccessibleName(name);
            b->setCheckable(true);
            b->setProperty("mixerParam", key);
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
            g->addWidget(b, row, col, 1, span);
        };
        const int gap = theme ? theme->property("labelGap").toInt() : 3;
        const int control = theme ? theme->property("controlHeight").toInt() : 30;
        const int height = theme ? control + theme->property("space2").toInt() : 37;
        if (i < 4) {
            g->addWidget(slider(i, Gain, -600, 120), 2, 0, 1, 2);
            action(8, 0, 2, Filter);
            g->addWidget(slider(i, Frequency, 0, 1000), 9, 0, 1, 2);
            g->addWidget(slider(i, Resonance, 500, 6000), 10, 0, 1, 2);
            action(13, 1, 1, Cue);
        }
        auto bands = new QBoxLayout(verticalEq ? QBoxLayout::LeftToRight : QBoxLayout::TopToBottom);
        bands->setSpacing(gap);
        for (int param : {Air, Presence, Body, Bass}) {
            if (i >= 4 && param == Body)
                continue;
            auto band = slider(i, param, i < 4 ? -300 : -120, i < 4 ? 60 : 120, verticalEq);
            band->setMinimumHeight(verticalEq ? 3 * control : height);
            bands->addWidget(band, 1);
        }
        if (verticalEq)
            g->addWidget(new QLabel("EQ · dB"), 3, 0, 1, 2);
        g->addLayout(bands, 4, 0, 1, 2);
        for (int row : {2, 8, 9, 10})
            g->setRowMinimumHeight(row, row == 8 ? control : height);
        if (!verticalEq && i >= 4)
            g->setRowMinimumHeight(4, 4 * height + 3 * gap);
        g->setVerticalSpacing(gap);
        g->setColumnStretch(0, 1);
        g->setColumnStretch(1, 1);
        g->addWidget(slider(i, Level, -600, 0, true), 11, 0, 2, 1);
        auto bars = new QHBoxLayout;
        for (int k = 0; k < 2; k++) {
            auto b = meters[i * 2 + k] = new QProgressBar;
            b->setOrientation(Qt::Vertical);
            b->setTextVisible(false);
            b->setFixedWidth(theme ? theme->property("fontNormal").toInt() : 13);
            b->setValue(0);
            bars->addWidget(b);
        }
        g->addWidget(new QLabel("G      D"), 11, 1, Qt::AlignCenter);
        g->addLayout(bars, 12, 1);
        g->setRowStretch(12, 1);
        action(13, 0, i < 4 ? 1 : 2, Mute);
        auto restore = new QPushButton("Réinitialiser");
        restore->setObjectName("reset-strip");
        restore->setToolTip("Rétablir les réglages enregistrés dans le modèle pour cette tranche");
        connect(restore, &QPushButton::clicked, this, [this, i] {
            for (const auto &apply : reset[i])
                apply();
            edited();
        });
        g->addWidget(restore, 14, 0, 1, 2);
        return box;
    }
};
} // namespace Mixer
