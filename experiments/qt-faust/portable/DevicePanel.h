#pragma once
#include "Routing.h"
#include <QJsonArray>
#include <QJsonObject>
#include <QtWidgets>

template<class Layout> struct DevicePanel : QWidget
{
    QComboBox *devices = new QComboBox;
    QComboBox *wasapiInput = new QComboBox, *wasapiOutput = new QComboBox, *wasapiMode = new QComboBox;
    QWidget *wasapiSettings = new QWidget;
    bool wasapi() const { return devices->currentData() == QStringLiteral("wasapi"); }
    bool ready() const
    {
        return devices->currentIndex() > 0
            && (!wasapi()
                || (wasapiInput->currentIndex() > 0 && wasapiOutput->currentIndex() > 0
                    && wasapiMode->currentIndex() > 0));
    }
    void listWasapi(const QJsonObject &inventory)
    {
        const auto inputs = inventory["inputs"].toArray();
        auto fillInputs = [this, inputs] {
            wasapiInput->clear();
            wasapiInput->addItem("Choisir une entrée…");
            const auto group = wasapiOutput->currentData(Qt::UserRole + 1).toString();
            for (const auto &value : inputs) {
                const auto row = value.toObject();
                if (!group.isEmpty() && row["interface"].toString() == group)
                    wasapiInput->addItem(
                        QString("%1 · %2 canaux").arg(row["name"].toString()).arg(row["channels"].toInt()),
                        row["id"].toString());
            }
        };
        if (inputFilter)
            disconnect(inputFilter);
        wasapiOutput->clear();
        wasapiOutput->addItem("Choisir une sortie…");
        for (const auto &value : inventory["outputs"].toArray()) {
            const auto row = value.toObject();
            if (row["interface"].toString().isEmpty())
                continue;
            wasapiOutput->addItem(QString("%1 · %2 canaux").arg(row["name"].toString()).arg(row["channels"].toInt()),
                                  row["id"].toString());
            wasapiOutput->setItemData(wasapiOutput->count() - 1, row["interface"].toString(), Qt::UserRole + 1);
        }
        inputFilter = connect(wasapiOutput, &QComboBox::currentIndexChanged, this, fillInputs);
        fillInputs();
    }
    QMetaObject::Connection inputFilter;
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
        devices->addItem("WASAPI", QStringLiteral("wasapi"));
        grid->addWidget(new QLabel("Pilote audio"), 0, 0);
        auto endpoints = new QHBoxLayout(wasapiSettings);
        endpoints->setContentsMargins(0, 0, 0, 0);
        endpoints->addWidget(wasapiOutput, 1);
        endpoints->addWidget(wasapiInput, 1);
        endpoints->addWidget(wasapiMode);
        wasapiMode->addItems({"Choisir le mode…", "Partagé", "Exclusif"});
        grid->addWidget(wasapiSettings, 1 + (Layout::inputs + 3) / 4 + (Layout::outputs + 3) / 4, 0, 1, 8);
        wasapiSettings->hide();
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
