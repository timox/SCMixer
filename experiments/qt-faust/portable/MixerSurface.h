// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Strip.h"
#include "../Probe.h"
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

class Surface : public QWidget
{
    Strip *strips;
    std::function<void()> edited;
    QGroupBox *boxes[6];

public:
    Surface(Strip *data, std::function<void()> onEdit, QObject *theme = nullptr)
        : strips(data)
        , edited(std::move(onEdit))
    {
        auto layout = new QHBoxLayout(this);
        layout->setContentsMargins(0, 0, 0, 0);
        for (int i = 0; i < 6; ++i)
            layout->addWidget(boxes[i] = column(i, theme), 1);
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
    void slider(QGridLayout *grid, int row, Strip &s, int param, QString label, int low, int high)
    {
        auto d = new QSlider(Qt::Horizontal);
        d->setAccessibleName(label);
        d->setProperty("mixerParam", param);
        auto text = new QLabel;
        text->setProperty("numeric", true);
        text->setAlignment(Qt::AlignCenter);
        auto &value = s.p[param];
        d->setRange(low, high);
        float start = value.load();
        d->setValue(qRound(param == Frequency       ? 1000 * log(start / 30.) / log(10000. / 30)
                               : param == Resonance ? start * 1000
                                                    : start * 10));
        auto display = [text, param, label](float v) {
            const QString unit = param == Frequency ? " Hz" : param == Resonance ? "" : " dB";
            text->setText(label + "  "
                          + (param == Gain && v <= -60 ? QString("−∞")
                                                       : QString::number(v, 'f',
                                                                         param == Frequency       ? 0
                                                                             : param == Resonance ? 3
                                                                                                  : 1)
                                     + unit));
        };
        display(start);
        connect(d, &QSlider::valueChanged, this, [this, display, &value, param](int i) {
            value = param == Frequency ? 30 * pow(10000. / 30, i / 1000.) : param == Resonance ? i / 1000. : i / 10.;
            display(value.load());
            if (param == Gain)
                edited();
        });
        auto control = new QVBoxLayout;
        control->setSpacing(0);
        control->addWidget(text);
        control->addWidget(d);
        grid->addLayout(control, row, 0, 1, 2);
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
        auto action = [&](int row, int col, int span, QString name, int key) {
            auto b = new QPushButton(name);
            b->setCheckable(true);
            b->setProperty("mixerParam", key);
            b->setChecked(s.p[key].load() != 0);
            if (key == Filter && b->isChecked())
                b->setText("VCF · Actif");
            connect(b, &QPushButton::toggled, this, [&s, key, b](bool on) {
                s.p[key] = on;
                if (key == Filter)
                    b->setText(on ? "VCF · Actif" : "VCF · Contourné");
            });
            if (key != Filter)
                connect(b, &QPushButton::toggled, this, [this] { edited(); });
            g->addWidget(b, row, col, 1, span);
        };
        if (i < 4) {

            slider(g, 2, s, Gain, "Gain", -600, 120);
            slider(g, 3, s, Air, "Air", -300, 60);
            slider(g, 4, s, Presence, "Présence", -300, 60);
            slider(g, 5, s, Body, "Corps", -300, 60);
            slider(g, 6, s, Bass, "Grave", -300, 60);
            action(8, 0, 2, "VCF · Contourné", Filter);
            slider(g, 9, s, Frequency, "Fréquence", 0, 1000);
            slider(g, 10, s, Resonance, "Résonance", 500, 6000);
            action(13, 1, 1, "Cue", Cue);
        } else {
            slider(g, 3, s, Air, "Aigu", -120, 120);
            slider(g, 4, s, Presence, "Médium", -120, 120);
            slider(g, 6, s, Bass, "Grave", -120, 120);
        }
        const int gap = theme ? theme->property("labelGap").toInt() : 3;
        const int control = theme ? theme->property("controlHeight").toInt() : 30;
        const int height = theme ? control + theme->property("space2").toInt() : 37;
        for (int k = 2; k < 11; k++)
            if (k != 7)
                g->setRowMinimumHeight(k,
                                       (k == 8 ? control : height) + (i >= 4 && k != 3 && k != 4 && k != 6 ? gap : 0));
        g->setVerticalSpacing(gap);
        g->setColumnStretch(0, 1);
        g->setColumnStretch(1, 1);
        auto f = new QSlider(Qt::Vertical);
        f->setRange(-600, 0);
        f->setValue(qRound(10 * s.p[Level].load()));
        f->setAccessibleName("Volume");
        f->setProperty("mixerParam", int(Level));
        auto value = new QLabel(f->value() == -600 ? "−∞" : QString::number(s.p[Level].load(), 'f', 1) + " dB");
        value->setProperty("numeric", true);
        g->addWidget(value, 11, 0);
        g->addWidget(f, 12, 0, Qt::AlignHCenter);
        connect(f, &QSlider::valueChanged, this, [value, &s](int v) {
            s.p[Level] = v / 10.f;
            value->setText(v == -600 ? "−∞" : QString::number(v / 10., 'f', 1) + " dB");
        });
        connect(f, &QSlider::valueChanged, this, [this] { edited(); });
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
        action(13, 0, i < 4 ? 1 : 2, "Muet", Mute);
        return box;
    }
};
} // namespace Mixer
