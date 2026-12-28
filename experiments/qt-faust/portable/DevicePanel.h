#pragma once
#include "Routing.h"
#include <QJsonArray>
#include <QJsonObject>
#include <QtWidgets>

// One selector per physical port of the model (graph::ports), in channels of the port's width.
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
                || ((inputless || wasapiInput->currentIndex() > 0) && wasapiOutput->currentIndex() > 0
                    && wasapiMode->currentIndex() > 0));
    }
    void listWasapi(const QJsonObject &inventory)
    {
        const auto inputs = inventory["inputs"].toArray();
        auto fillInputs = [this, inputs] {
            wasapiInput->clear();
            wasapiInput->addItem(inputless ? "Aucune entrée requise" : "Choisir une entrée…");
            wasapiInput->setEnabled(!inputless);
            if(inputless)return;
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
            if (!inputless && row["interface"].toString().isEmpty())
                continue;
            wasapiOutput->addItem(QString("%1 · %2 canaux").arg(row["name"].toString()).arg(row["channels"].toInt()),
                                  row["id"].toString());
            wasapiOutput->setItemData(wasapiOutput->count() - 1, row["interface"].toString(), Qt::UserRole + 1);
        }
        inputFilter = connect(wasapiOutput, &QComboBox::currentIndexChanged, this, fillInputs);
        fillInputs();
    }
    QMetaObject::Connection inputFilter;
    // A source of the model is an audio file: no input is needed.
    bool inputless = false;
    QSpinBox *bufferSize = new QSpinBox;
    QList<QComboBox *> pairs;
    Layout layout;
    DevicePanel(const Layout &defaults, const QStringList &names)
        : layout(defaults)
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
        int inputs = 0, outputs = 0;
        for (int i = 0; i < defaults.size(); i++)
            (defaults.input(i) ? inputs : outputs)++;
        grid->addWidget(wasapiSettings, 1 + (inputs + 3) / 4 + (outputs + 3) / 4, 0, 1, 8);
        wasapiSettings->hide();
        grid->addWidget(devices, 0, 1, 1, 5);
        grid->addWidget(new QLabel("Tampon"), 0, 6);
        grid->addWidget(bufferSize, 0, 7);
        bufferSize->setRange(0, INT_MAX);
        bufferSize->setSpecialValueText("Taille du pilote");
        bufferSize->setSuffix(" éch.");
        bufferSize->setToolTip("Saisir une taille en échantillons. 0 reprend la taille proposée par le pilote.");
        int counts[2]{};
        for (int i = 0; i < defaults.size(); i++) {
            const bool input = defaults.input(i);
            const int k = counts[input ? 0 : 1]++;
            const int width = defaults.width(i);
            int row = 1 + k / 4 + (input ? 0 : (inputs + 3) / 4), col = 2 * (k % 4);
            auto box = new QComboBox;
            pairs.append(box);
            auto label = new QLabel((input ? QString("Entrée ") : QString("Sortie ")) + names.at(i));
            label->setBuddy(box);
            grid->addWidget(label, row, col);
            grid->addWidget(box, row, col + 1);
            box->addItem("Non utilisée", 0);
            // Ports of two channels keep the odd pairs of the console, plus the saved first channel.
            for (int n = 1; n + width - 1 <= 256; n++)
                if (width != 2 || n % 2 || n == defaults.channel(i))
                    box->addItem(width == 1 ? QString::number(n) : QString("%1–%2").arg(n).arg(n + width - 1), n);
            box->setCurrentIndex(box->findData(defaults.channel(i)));
        }
    }
    QString apply(Layout &route) const
    {
        Layout next = layout;
        for (int i = 0; i < next.size(); i++)
            next.first[i] = pairs[i]->currentData().toInt();
        if ((!next.count(true) && !inputless) || !next.count())
            return inputless ? "Choisissez au moins une sortie." : "Choisissez au moins une entrée et une sortie.";
        if (next.overlap(true) || next.overlap())
            return "Deux entrées ou deux sorties partagent un canal. Modifiez un port ou choisissez « Non utilisée "
                   "».";
        route = next;
        return {};
    }
};
