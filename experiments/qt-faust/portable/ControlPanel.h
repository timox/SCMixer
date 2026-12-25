// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Controllers of a portable, in its Configuration tab: engines of the base (MIDI, OSC), ports, and the map of the
// controls. The same panel edits the maquette in SCMixer and the map of a console being played.
#include "ControlMap.h"
#include <QtWidgets>

namespace Mixer {
class ControlPanel : public QWidget
{
    ControlMap map;
    QJsonObject control;
    QString model;
    bool editor;
    QCheckBox *midi, *osc, *device;
    QWidget *ports, *addresses, *body;
    QListWidget *inputs, *outputs;
    QSpinBox *port, *replyPort;
    QLineEdit *replyHost, *path, *search;
    QTreeWidget *table;
    QComboBox *type, *mode;
    QSpinBox *channel, *number;
    QPushButton *learn = nullptr;
    QLabel *shared, *note, *portState, *deviceState;
    QGroupBox *chosen;
    bool filling = false;

    void say(const QString &text) { note->setText(text); }
    void tell()
    {
        QJsonArray engines;
        if (midi->isChecked())
            engines.append("midi");
        if (osc->isChecked())
            engines.append("osc");
        control["engines"] = engines;
        if (device->isChecked() && midi->isChecked())
            control["device"] = true;
        else
            control.remove("device");
        control["port"] = port->value();
        const auto host = replyHost->text().trimmed();
        if (host.isEmpty())
            control.remove("reply");
        else
            control["reply"] = QJsonObject{{"host", host}, {"port", replyPort->value()}};
        control["map"] = map.differences();
        if (!editor)
            for (auto *list : {inputs, outputs}) {
                // Ports are listed once the engine runs. Until then the ones chosen last time stay chosen.
                if (!list->count())
                    continue;
                QJsonArray names;
                for (int i = 0; i < list->count(); ++i)
                    if (list->item(i)->checkState() == Qt::Checked)
                        names.append(list->item(i)->data(Qt::UserRole).toString());
                control[list == inputs ? "inputs" : "outputs"] = names;
            }
        arrange();
        if (changed)
            changed(control);
    }
    void arrange()
    {
        const bool any = midi->isChecked() || osc->isChecked();
        ports->setVisible(midi->isChecked() && !editor);
        device->setVisible(midi->isChecked() && (editor || control["offered"].toBool()));
        addresses->setVisible(osc->isChecked());
        body->setVisible(any);
        table->setColumnHidden(2, !midi->isChecked());
        table->setColumnHidden(3, !osc->isChecked());
        for (auto *widget : std::initializer_list<QWidget *>{type, channel, number, mode})
            widget->setVisible(midi->isChecked());
        if (learn)
            learn->setVisible(midi->isChecked());
        path->setVisible(osc->isChecked());
    }
    QString selected() const
    {
        return table->currentItem() ? table->currentItem()->data(0, Qt::UserRole).toString() : QString();
    }
    void write(QTreeWidgetItem *row)
    {
        const auto name = row->data(0, Qt::UserRole).toString();
        const auto link = map.at(name);
        row->setText(2, link.midi.text());
        row->setText(3, link.osc.isEmpty() ? QStringLiteral("—") : link.osc);
        // A line that left the generated map stands out.
        auto font = table->font();
        font.setBold(map.changed(name));
        for (int c = 0; c < 4; ++c)
            row->setFont(c, font);
    }
    void rewrite()
    {
        for (int i = 0; i < table->topLevelItemCount(); ++i)
            write(table->topLevelItem(i));
        fill();
    }
    void fill()
    {
        const auto name = selected();
        filling = true;
        chosen->setEnabled(!name.isEmpty());
        if (!name.isEmpty()) {
            const auto link = map.at(name);
            chosen->setTitle(table->currentItem()->text(0) + " · " + table->currentItem()->text(1));
            type->setCurrentIndex(std::max(0, type->findData(link.midi.type)));
            mode->setCurrentIndex(std::max(0, mode->findData(link.midi.mode)));
            channel->setValue(link.midi.channel);
            number->setValue(link.midi.number);
            path->setText(link.osc);
            const auto others = map.sharing(name);
            shared->setText(others.isEmpty() ? QString() : tr("Même commande que : %1.").arg(others.join(", ")));
        }
        for (auto *widget : std::initializer_list<QWidget *>{mode, channel})
            widget->setEnabled(type->currentIndex() > 0);
        number->setEnabled(type->currentIndex() > 0 && type->currentData() != "bend");
        filling = false;
    }
    void edited()
    {
        const auto name = selected();
        if (filling || name.isEmpty())
            return;
        ControlLink link;
        link.midi.type = type->currentData().toString();
        if (!link.midi.empty()) {
            link.midi.mode = mode->currentData().toString();
            if (link.midi.type != "cc" && link.midi.mode == "relative")
                link.midi.mode = "absolute";
            link.midi.channel = channel->value();
            link.midi.number = link.midi.type == "bend" ? 0 : number->value();
        }
        link.osc = path->text().trimmed();
        if (!link.osc.isEmpty() && !ControlMap::address(link.osc)) {
            say(tr("Une adresse OSC s’écrit /tranche/réglage, avec des lettres sans accent, des chiffres, « - », « _ » "
                   "ou « . ». Elle ne commence pas par /mx/."));
            return fill();
        }
        if (link == map.at(name))
            return;
        say({});
        map.set(name, link);
        write(table->currentItem());
        fill();
        tell();
    }
    void save()
    {
        const auto to = QFileDialog::getSaveFileName(this, tr("Exporter la carte de contrôle"),
                                                     model + tr(" - carte.json"), tr("Carte de contrôle (*.json)"));
        if (to.isEmpty())
            return;
        QSaveFile file(to);
        if (!file.open(QIODevice::WriteOnly) || file.write(map.file(model)) < 0 || !file.commit())
            say(tr("Carte non enregistrée · %1").arg(file.errorString()));
        else
            say(tr("Carte enregistrée · %1").arg(QDir::toNativeSeparators(to)));
    }
    void open()
    {
        const auto from = QFileDialog::getOpenFileName(this, tr("Importer une carte de contrôle"), {},
                                                       tr("Carte de contrôle (*.json)"));
        if (from.isEmpty())
            return;
        QFile file(from);
        if (!file.open(QIODevice::ReadOnly) || file.size() > (1 << 22))
            return say(tr("Carte illisible · %1").arg(QDir::toNativeSeparators(from)));
        load(file.readAll());
    }

public:
    // Told of every change, with the whole choice (layout.interface.control, plus the ports in a portable).
    std::function<void(const QJsonObject &)> changed;
    // Portable only: waits for the next message of a controller.
    std::function<void(bool)> learning;

    ControlPanel(QList<Binding> bindings, const QJsonObject &from, const QString &modelName, bool inEditor)
        : map(std::move(bindings))
        , control(from)
        , model(modelName)
        , editor(inEditor)
    {
        setObjectName("control-panel");
        map.read(from["map"].toObject());
        // Ports saved as « device<tab>port »: the name shown now, without the device when it says the same.
        for (const char *side : {"inputs", "outputs"}) {
            QJsonArray names;
            for (const auto &saved : from[side].toArray()) {
                const auto device = saved.toString().section('\t', 0, 0), name = saved.toString().section('\t', 1);
                names.append(name.isEmpty() || device == name ? device : device + " " + name);
            }
            if (from.contains(side))
                control[side] = names;
        }
        auto column = new QVBoxLayout(this);
        column->setContentsMargins(0, 0, 0, 0);
        auto engines = new QHBoxLayout;
        engines->addWidget(new QLabel(tr("Contrôleurs")));
        const auto on = from["engines"].toArray();
        midi = new QCheckBox("MIDI");
        midi->setObjectName("control-midi");
        midi->setChecked(on.contains("midi"));
        osc = new QCheckBox("OSC");
        osc->setObjectName("control-osc");
        osc->setChecked(on.contains("osc"));
        engines->addWidget(midi);
        engines->addWidget(osc);
        auto explain = new QLabel(
            editor ? tr("MIDI ou OSC : le portable joue alors avec SuperCollider, embarqué dans son ZIP.")
                   : tr("Moteurs choisis dans la maquette · le son est joué par SuperCollider."));
        explain->setWordWrap(true);
        engines->addWidget(explain, 1);
        column->addLayout(engines);
        midi->setEnabled(editor);
        osc->setEnabled(editor);

        device = new QCheckBox(tr("Se présenter comme un périphérique MIDI"));
        device->setObjectName("control-device");
        device->setChecked(from["device"].toBool());
        device->setToolTip(tr("Les autres logiciels de l’ordinateur voient alors le portable parmi leurs ports MIDI. Demande "
                              "Windows 11 avec Windows MIDI Services, vérifié au lancement. Sans lui, les entrées et les "
                              "sorties choisies fonctionnent."));
        column->addWidget(device);
        deviceState = new QLabel;
        deviceState->setObjectName("control-device-state");
        deviceState->setTextFormat(Qt::PlainText);
        deviceState->setWordWrap(true);
        deviceState->hide();
        column->addWidget(deviceState);
        ports = new QWidget;
        auto portRow = new QHBoxLayout(ports);
        portRow->setContentsMargins(0, 0, 0, 0);
        inputs = new QListWidget;
        outputs = new QListWidget;
        for (auto *list : {inputs, outputs}) {
            list->setObjectName(list == inputs ? "control-inputs" : "control-outputs");
            list->setMaximumHeight(84);
            auto side = new QVBoxLayout;
            side->addWidget(new QLabel(list == inputs ? tr("Entrées MIDI") : tr("Sorties MIDI")));
            side->addWidget(list);
            portRow->addLayout(side, 1);
            connect(list, &QListWidget::itemChanged, this, [this] {
                if (!filling)
                    tell();
            });
        }
        column->addWidget(ports);
        portState = new QLabel;
        portState->setObjectName("control-port-state");
        portState->setTextFormat(Qt::PlainText);
        portState->setWordWrap(true);
        portState->hide();
        column->addWidget(portState);

        addresses = new QWidget;
        auto addressRow = new QHBoxLayout(addresses);
        addressRow->setContentsMargins(0, 0, 0, 0);
        addressRow->addWidget(new QLabel(tr("Port OSC d’écoute (UDP)")));
        port = new QSpinBox;
        port->setObjectName("control-port");
        port->setRange(1024, 65535);
        port->setValue(from["port"].toInt(9000));
        addressRow->addWidget(port);
        addressRow->addSpacing(12);
        addressRow->addWidget(new QLabel(tr("Retour vers")));
        replyHost = new QLineEdit(from["reply"]["host"].toString());
        replyHost->setObjectName("control-reply-host");
        replyHost->setPlaceholderText(tr("Aucun · exemple : 192.168.1.20"));
        replyHost->setValidator(new QRegularExpressionValidator(
            QRegularExpression(QStringLiteral("[A-Za-z0-9.-]{0,120}")), replyHost));
        addressRow->addWidget(replyHost, 1);
        replyPort = new QSpinBox;
        replyPort->setObjectName("control-reply-port");
        replyPort->setRange(1, 65535);
        replyPort->setValue(from["reply"]["port"].toInt(9001));
        addressRow->addWidget(replyPort);
        column->addWidget(addresses);

        body = new QWidget;
        auto bodyColumn = new QVBoxLayout(body);
        bodyColumn->setContentsMargins(0, 0, 0, 0);
        auto tools = new QHBoxLayout;
        search = new QLineEdit;
        search->setObjectName("control-search");
        search->setPlaceholderText(tr("Chercher un réglage, un CC ou une adresse"));
        search->setClearButtonEnabled(true);
        tools->addWidget(search, 1);
        auto button = [&](const char *name, const QString &text, const QString &tip, auto action) {
            auto made = new QPushButton(text);
            made->setObjectName(name);
            made->setToolTip(tip);
            connect(made, &QPushButton::clicked, this, action);
            tools->addWidget(made);
        };
        button("control-automatic", tr("Carte automatique"),
               tr("Un canal MIDI par tranche, un numéro par réglage, une adresse OSC par réglage"), [this] {
                   map.automatic();
                   rewrite();
                   say(tr("Carte générée pour %1 réglages.").arg(table->topLevelItemCount()));
                   tell();
               });
        button("control-export", tr("Exporter…"), tr("Enregistrer la carte dans un fichier JSON modifiable"),
               [this] { save(); });
        button("control-import", tr("Importer…"), tr("Reprendre une carte exportée, modifiée ou non"),
               [this] { open(); });
        bodyColumn->addLayout(tools);
        table = new QTreeWidget;
        table->setObjectName("control-table");
        table->setRootIsDecorated(false);
        table->setUniformRowHeights(true);
        table->setHeaderLabels({tr("Tranche"), tr("Réglage"), "MIDI", tr("Adresse OSC")});
        table->setMinimumHeight(260);
        QList<QTreeWidgetItem *> rows;
        for (const auto &one : map.bindings()) {
            auto row = new QTreeWidgetItem({one.lane, one.step.isEmpty() ? one.title : one.step + " · " + one.title});
            row->setData(0, Qt::UserRole, one.name);
            rows << row;
        }
        table->addTopLevelItems(rows);
        table->setColumnWidth(0, 130);
        table->setColumnWidth(1, 330);
        table->setColumnWidth(2, 150);
        bodyColumn->addWidget(table, 1);

        chosen = new QGroupBox(tr("Choisissez un réglage"));
        auto fields = new QHBoxLayout(chosen);
        type = new QComboBox;
        type->setObjectName("control-type");
        type->addItem(tr("Sans MIDI"), "");
        type->addItem("CC", "cc");
        type->addItem(tr("Note"), "note");
        type->addItem(tr("Pitch bend"), "bend");
        number = new QSpinBox;
        number->setObjectName("control-number");
        number->setRange(0, 127);
        number->setPrefix(tr("n° "));
        channel = new QSpinBox;
        channel->setObjectName("control-channel");
        channel->setRange(1, 16);
        channel->setPrefix(tr("canal "));
        mode = new QComboBox;
        mode->setObjectName("control-mode");
        mode->addItem(tr("Position"), "absolute");
        mode->addItem(tr("Bascule"), "toggle");
        mode->addItem(tr("Tant que tenu"), "momentary");
        mode->addItem(tr("Encodeur sans fin"), "relative");
        path = new QLineEdit;
        path->setObjectName("control-path");
        path->setPlaceholderText(tr("Sans adresse OSC"));
        for (auto *widget : std::initializer_list<QWidget *>{type, number, channel, mode})
            fields->addWidget(widget);
        if (!editor) {
            learn = new QPushButton(tr("Apprendre"));
            learn->setObjectName("control-learn");
            learn->setCheckable(true);
            learn->setEnabled(false);
            learn->setToolTip(tr("Démarrez l’audio, puis bougez une commande du contrôleur"));
            fields->addWidget(learn);
            connect(learn, &QPushButton::toggled, this, [this](bool on) {
                if (learning)
                    learning(on);
                if (on)
                    say(tr("Bougez une commande du contrôleur."));
            });
        }
        fields->addWidget(path, 1);
        bodyColumn->addWidget(chosen);
        shared = new QLabel;
        shared->setObjectName("control-shared");
        shared->setWordWrap(true);
        bodyColumn->addWidget(shared);
        column->addWidget(body, 1);
        note = new QLabel;
        note->setObjectName("control-note");
        note->setWordWrap(true);
        note->setTextFormat(Qt::PlainText);
        column->addWidget(note);

        rewrite();
        arrange();
        connect(search, &QLineEdit::textChanged, this, [this](const QString &text) {
            for (int i = 0; i < table->topLevelItemCount(); ++i) {
                auto *row = table->topLevelItem(i);
                bool found = text.isEmpty();
                for (int c = 0; c < 4 && !found; ++c)
                    found = row->text(c).contains(text, Qt::CaseInsensitive);
                row->setHidden(!found);
            }
        });
        connect(table, &QTreeWidget::currentItemChanged, this, [this] {
            if (learn)
                learn->setChecked(false);
            fill();
        });
        for (auto *combo : {type, mode})
            connect(combo, &QComboBox::activated, this, [this] { edited(); });
        for (auto *spin : {number, channel})
            connect(spin, &QSpinBox::valueChanged, this, [this] { edited(); });
        connect(path, &QLineEdit::editingFinished, this, [this] { edited(); });
        for (auto *box : {midi, osc, device})
            connect(box, &QCheckBox::toggled, this, [this] { tell(); });
        for (auto *spin : {port, replyPort})
            connect(spin, &QSpinBox::editingFinished, this, [this] { tell(); });
        connect(replyHost, &QLineEdit::editingFinished, this, [this] { tell(); });
    }
    const ControlMap &controls() const { return map; }
    const QJsonObject &state() const { return control; }
    void load(const QByteArray &bytes)
    {
        const auto result = map.import(bytes);
        if (!result.error.isEmpty())
            return say(result.error);
        rewrite();
        say(tr("Carte importée · %1 réglages").arg(result.read)
            + (result.unknown ? tr(" · %1 absents de cette maquette").arg(result.unknown) : QString()));
        tell();
    }
    // Ports found by the engine. One chosen before and now unplugged stays listed, and chosen.
    void setPorts(const QStringList &in, const QStringList &out)
    {
        filling = true;
        for (auto *list : {inputs, outputs}) {
            auto names = list == inputs ? in : out;
            QStringList wanted;
            for (const auto &name : control[list == inputs ? "inputs" : "outputs"].toArray())
                wanted << name.toString();
            const auto found = names;
            for (const auto &name : std::as_const(wanted))
                if (!names.contains(name))
                    names << name;
            list->clear();
            for (const auto &name : std::as_const(names)) {
                auto *item = new QListWidgetItem(found.contains(name) ? name : tr("%1 · absent").arg(name), list);
                item->setData(Qt::UserRole, name);
                item->setFlags(item->flags() | Qt::ItemIsUserCheckable);
                item->setCheckState(wanted.contains(name) ? Qt::Checked : Qt::Unchecked);
            }
        }
        filling = false;
        if (in.isEmpty() && midi->isChecked())
            say(tr("Aucune entrée MIDI sur cet ordinateur. Après un branchement, arrêtez puis relancez l’audio."));
    }
    // State of the chosen ports, on its own line: other messages do not erase it, and it goes when they all open.
    void setPortState(const QString &text)
    {
        portState->setText(text);
        portState->setVisible(!text.isEmpty());
    }
    // Empty when the option is off.
    void setDeviceState(const QString &text, bool present)
    {
        deviceState->setText(text);
        deviceState->setVisible(!text.isEmpty());
        deviceState->setProperty("present", present);
    }
    void setRunning(bool running)
    {
        if (learn) {
            learn->setChecked(false);
            learn->setEnabled(running);
        }
    }
    void learned(const QString &kind, int on, int which)
    {
        if (!learn || !learn->isChecked())
            return;
        learn->setChecked(false);
        const auto name = selected();
        auto link = map.at(name);
        const auto known = std::find_if(map.bindings().begin(), map.bindings().end(),
                                        [&](const Binding &one) { return one.name == name; });
        if (known == map.bindings().end())
            return;
        // An encoder stays one; a button switches, a fader gives its position.
        const bool keep = link.midi.mode == "relative" && kind == "cc";
        link.midi = {kind, keep ? QString("relative") : known->toggle ? QString("toggle") : QString("absolute"), on, which};
        map.set(name, link);
        say(tr("%1 associé.").arg(link.midi.text()));
        write(table->currentItem());
        fill();
        tell();
    }
    void notice(const QString &text) { say(text); }
};
} // namespace Mixer
