#pragma once
#include "Routing.h"
#include <QtWidgets>

template<class Layout> struct DevicePanel : QWidget
{
    QComboBox *devices = new QComboBox;
    QSpinBox *bufferSize = new QSpinBox;
    QComboBox *pairs[Layout::inputs + Layout::outputs];
    DevicePanel(const int *defaults, const QStringList &names)
    {
        auto grid = new QGridLayout(this);
        grid->setContentsMargins(0, 0, 0, 0);
        QSettings reg("HKEY_LOCAL_MACHINE\\SOFTWARE\\ASIO", QSettings::NativeFormat);
        devices->addItem("Choisir un pilote…");
        for (auto group : reg.childGroups()) {
            auto id = QUuid(reg.value(group + "/CLSID").toString());
            if (!id.isNull())
                devices->addItem(group, id);
        }
        grid->addWidget(new QLabel("Pilote ASIO"), 0, 0);
        grid->addWidget(devices, 0, 1, 1, 5);
        grid->addWidget(new QLabel("Tampon"), 0, 6);
        grid->addWidget(bufferSize, 0, 7);
        bufferSize->setRange(0, INT_MAX);
        bufferSize->setSpecialValueText("Taille du pilote");
        bufferSize->setSuffix(" éch.");
        bufferSize->setToolTip("Saisir une taille en échantillons. 0 reprend la taille proposée par le pilote.");
        for (int i = 0; i < Layout::inputs + Layout::outputs; i++) {
            bool input = i < Layout::inputs;
            int k = input ? i : i - Layout::inputs;
            int row = 1 + k / 4 + (input ? 0 : (Layout::inputs + 3) / 4), col = 2 * (k % 4);
            auto box = pairs[i] = new QComboBox;
            auto label = new QLabel((input ? QString("Entrée ") : QString("Sortie ")) + names.at(i));
            label->setBuddy(box);
            grid->addWidget(label, row, col);
            grid->addWidget(box, row, col + 1);
            box->addItem("Non utilisée", 0);
            for (int n = 1; n <= 255; n++)
                if (n % 2 || n == defaults[i])
                    box->addItem(QString("%1–%2").arg(n).arg(n + 1), n);
            box->setCurrentIndex(box->findData(defaults[i]));
        }
    }
    QString apply(Layout &route) const
    {
        Layout next;
        for (int i = 0; i < Layout::inputs + Layout::outputs; i++)
            next.first[i] = pairs[i]->currentData().toInt();
        if (!next.count(true) || !next.count())
            return "Choisissez au moins une entrée et une sortie.";
        if (next.overlap(true) || next.overlap())
            return "Deux entrées ou deux sorties partagent un canal. Modifiez une paire ou choisissez « Non utilisée "
                   "».";
        route = next;
        return {};
    }
};
