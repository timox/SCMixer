#pragma once
#include <memory>
#include <QtEndian>
#include <QColorDialog>
#include <QLineEdit>
#include <QScrollBar>
#include "ApiClient.h"
#include "../../experiments/qt-faust/portable/MixerSurface.h"

// Preview uses a local copy of the sound parameters. The API owns model metadata and exports.
class MixerPreview : public QDialog
{
public:
    enum class ModelAction { Save, Export, Executable, Build };
    using ModelRequest = std::function<void(ModelAction, QObject *, const QVariantMap &, ApiClient::Callback)>;

private:
    ModelRequest requestModel;
    QString modelRevision, layoutRevision;
    QJsonObject executable;
    bool pending = false;
    bool dirty = false;
    bool conflicted = false;
    QString synchronization;
    quint64 snapshotTicket = 0;
    std::function<void()> modelDisplayed;

    QVariantMap revisions() const { return {{"revision", modelRevision}, {"layoutRevision", layoutRevision}}; }

    std::unique_ptr<Mixer::ValueStore> values;
    // Portable graph (GET /api/models/{id}, field portable), with the preview of the strips (columns).
    QJsonObject graph, circuit, eqContract;
    // Catalog of the portable DSP families and of their parameters, published by GET /api/models/{id}.
    QJsonArray catalog;
    QStringList problems;
    QString modelName;
    QString sourceVersion;
    QJsonObject layoutOptions;
    QByteArray icon;
    QObject *theme;
    std::function<bool(QString, QString, QString)> openSheet;
    QScrollArea *scroll;
    std::function<void(const QString &)> reportError;

    static constexpr int iconLimit = 40 * 1024;

    static bool validIcon(const QByteArray &bytes)
    {
        if (bytes.size() < 6 || bytes.size() > iconLimit)
            return false;
        const auto data = bytes.constData();
        const int count = qFromLittleEndian<quint16>(data + 4);
        const auto tableEnd = 6 + 16 * count;
        if (qFromLittleEndian<quint16>(data) || qFromLittleEndian<quint16>(data + 2) != 1 || count == 0
            || tableEnd > bytes.size())
            return false;
        for (int i = 0; i < count; ++i) {
            const auto entry = data + 6 + 16 * i;
            const auto length = qFromLittleEndian<quint32>(entry + 8);
            const auto offset = qFromLittleEndian<quint32>(entry + 12);
            if (!length || offset < quint32(tableEnd) || quint64(offset) + length > quint64(bytes.size()))
                return false;
        }
        return true;
    }

    static QString installedVersion()
    {
        QFile file(QDir(QCoreApplication::applicationDirPath()).filePath("../engine/release.txt"));
        if (file.open(QIODevice::ReadOnly)) {
            const auto version = QString::fromUtf8(file.read(64)).trimmed();
            if (!version.isEmpty())
                return version;
        }
        return QCoreApplication::applicationVersion();
    }

    static QJsonArray displayOrder(const QJsonObject &presentation, qsizetype count)
    {
        const auto order = presentation["columnOrder"].toArray();
        QSet<int> indices;
        for (const auto &entry : order) {
            const int index = entry.toInt(-1);
            if (index >= 0 && index < count)
                indices.insert(index);
        }
        if (order.size() == count && indices.size() == count)
            return order;
        QJsonArray initial;
        for (qsizetype i = 0; i < count; ++i)
            initial.append(int(i));
        return initial;
    }

    QWidget *buildCircuit(const QJsonObject &presentation) const
    {
        auto body = new QWidget;
        auto container = new QVBoxLayout(body);
        auto columns = new QHBoxLayout;
        auto columnLabels = presentation["columnLabels"].toObject();
        auto stages = [](QVBoxLayout *layout, const QJsonArray &steps) {
            for (const auto &item : steps) {
                const auto stage = item.toObject();
                auto label = new QLabel(stage["label"].toString()
                                        + (stage["bypass"].toBool() ? tr(" · Contourné") : QString()));
                label->setTextFormat(Qt::PlainText);
                label->setWordWrap(true);
                layout->addWidget(label);
            }
        };
        auto inputs = circuit["columns"].toArray();
        const auto order = displayOrder(presentation, inputs.size());
        for (const auto &index : order) {
            const auto i = index.toInt();
            const auto strip = inputs.at(i).toObject();
            auto box = new QGroupBox(columnLabels[QString::number(i)].toString(strip["name"].toString()));
            box->setObjectName("circuit-column");
            auto layout = new QVBoxLayout(box);
            layout->addWidget(new QLabel(tr("Première entrée %1").arg(strip["first"].toInt())));
            stages(layout, strip["steps"].toArray());
            layout->addStretch();
            columns->addWidget(box, 1);
        }
        container->addLayout(columns, 1);
        for (const auto &item : circuit["buses"].toArray()) {
            const auto bus = item.toObject();
            auto box = new QGroupBox(tr("Bus · %1").arg(bus["name"].toString()));
            auto layout = new QVBoxLayout(box);
            stages(layout, bus["steps"].toArray());
            container->addWidget(box);
        }
        for (const auto &item : circuit["outputs"].toArray()) {
            const auto output = item.toObject();
            auto box = new QGroupBox(output["name"].toString());
            box->setProperty("output", true);
            auto layout = new QVBoxLayout(box);
            stages(layout, output["steps"].toArray());
            container->addWidget(box);
        }
        return body;
    }

    QWidget *makePreview(const QJsonObject &presentation, std::unique_ptr<Mixer::ValueStore> &data,
                         Mixer::Surface *&mixer)
    {
        mixer = nullptr;
        if (graph["lanes"].toArray().isEmpty())
            return buildCircuit(presentation);
        // Each preview works on its own copy of the model's values: the API owns the model.
        data = std::make_unique<Mixer::ValueStore>(graph);
        Mixer::Options options;
        options.theme = theme;
        options.layout = presentation;
        options.graph = graph;
        options.modelName = modelName;
        options.sourceVersion = sourceVersion;
        options.eqContract = eqContract;
        options.bind = [store = data.get()](const QString &key) {
            return store->bind(key);
        };
        // Each frame opens the DSP sheet served by the engine for its step.
        options.help = [this](const QString &scope, const QString &stage, const QString &field) {
            if (!openSheet(scope, stage, field))
                QMessageBox::warning(this, tr("Fiche DSP"),
                                     tr("Fiche « %1 » indisponible. Vérifiez la connexion au moteur.").arg(stage));
        };
        mixer = new Mixer::Surface([] {}, options);
        const auto lanes = graph["lanes"].toArray();
        for (qsizetype i = 0; i < lanes.size(); ++i) {
            mixer->scope[i]->setProperty("numeric", true);
            const auto lane = lanes.at(i).toObject();
            QStringList channels;
            for (const auto &channel : lane["inputs"].toArray())
                channels << QString::number(channel.toInt());
            for (const auto &item : lane["destinations"].toArray()) {
                const auto dest = item.toObject();
                if (dest.contains("physical"))
                    channels << QString("%1–%2")
                                    .arg(dest["physical"].toInt())
                                    .arg(dest["physical"].toInt() + dest["width"].toInt() - 1);
            }
            if (!channels.isEmpty())
                mixer->pair(int(i), channels.join(lane["kind"] == "source" ? "," : " · "));
        }
        return mixer;
    }

    void rebuildSurface()
    {
        delete scroll->takeWidget();
        scroll->setWidget(makePreview(layoutOptions, values, surface));
    }

    // Step 1 of the portable: variants of the bricks, tabs, tab of each DSP and parameters kept as constants.
    // The DSP families and their parameters come from the engine catalog (GET /api/models/{id}).
    bool editLayout()
    {
        QDialog dialog(this);
        const auto openedRevision = layoutRevision;
        dialog.setWindowTitle(tr("Modifier la maquette"));
        auto content = new QVBoxLayout(&dialog);
        auto split = new QSplitter(Qt::Horizontal);
        split->setChildrenCollapsible(false);
        content->addWidget(split, 1);
        auto controlsScroll = new QScrollArea;
        controlsScroll->setWidgetResizable(true);
        controlsScroll->setMinimumWidth(340);
        auto controls = new QWidget;
        auto deck = new QVBoxLayout(controls);
        controlsScroll->setWidget(controls);
        split->addWidget(controlsScroll);
        auto presentation = new QWidget;
        auto panel = new QVBoxLayout(presentation);
        panel->setContentsMargins(0, 0, 0, 0);
        split->addWidget(presentation);
        split->setStretchFactor(1, 1);

        const auto saved = layoutOptions["interface"].toObject();
        QSet<QString> constants;
        for (const auto &key : saved["constants"].toArray())
            constants.insert(key.toString());
        auto variants = [](QComboBox *box, const QStringList &labels, const QStringList &values, bool inherit) {
            if (inherit)
                box->addItem(tr("Comme le reste"), QString());
            for (int i = 0; i < labels.size(); ++i)
                box->addItem(labels[i], values[i]);
        };
        const QStringList knobLabels{tr("Classique"), tr("Valeur à glisser"), tr("Valeur avec − et +"),
                                     tr("Grand arc"), tr("Anneau de points"), tr("Aiguille")},
            knobValues{"classic", "drag", "stepper", "arc", "dots", "needle"};
        const QStringList faderLabels{tr("Classique"), tr("Large gradué"), tr("Barre horizontale"), tr("Fin"),
                                      tr("Colonne LED")},
            faderValues{"classic", "wide", "bars", "slim", "led"};
        auto choose = [](QComboBox *box, const QString &value) {
            box->setCurrentIndex(qMax(0, box->findData(value)));
        };

        auto bricks = new QGroupBox(tr("Briques"));
        auto bricksForm = new QFormLayout(bricks);
        auto knob = new QComboBox;
        knob->setObjectName("brick-knob-variant");
        variants(knob, knobLabels, knobValues, false);
        choose(knob, saved["knob"].toString("classic"));
        auto fader = new QComboBox;
        fader->setObjectName("brick-fader-variant");
        variants(fader, faderLabels, faderValues, false);
        choose(fader, saved["fader"].toString("classic"));
        auto probe = new QComboBox;
        probe->setObjectName("brick-probe-variant");
        probe->addItem(tr("Spectrographe"), "spectrogram");
        probe->addItem(tr("Spectre instantané"), "spectrum");
        choose(probe, saved["probe"].toString("spectrogram"));
        bricksForm->addRow(tr("Potentiomètres"), knob);
        bricksForm->addRow(tr("Faders"), fader);
        bricksForm->addRow(tr("Sondes"), probe);
        auto sheetsShown = new QCheckBox(tr("Boutons Fiche dans les panneaux"));
        sheetsShown->setObjectName("brick-sheets");
        sheetsShown->setToolTip(tr("Les fiches restent accessibles depuis le menu Fiches DSP de SCMixer."));
        sheetsShown->setChecked(saved["sheets"].toBool(true));
        bricksForm->addRow(sheetsShown);
        deck->addWidget(bricks);

        auto tabBox = new QGroupBox(tr("Onglets ajoutés après Mixeur (6 au plus)"));
        auto tabLayout = new QVBoxLayout(tabBox);
        auto tabList = new QListWidget;
        tabList->setObjectName("brick-tabs");
        tabList->setFixedHeight(96);
        for (const auto &name : saved["tabs"].toArray()) {
            auto item = new QListWidgetItem(name.toString(), tabList);
            item->setFlags(item->flags() | Qt::ItemIsEditable);
        }
        auto tabButtons = new QHBoxLayout;
        auto addTab = new QPushButton(tr("Ajouter un onglet"));
        addTab->setObjectName("brick-add-tab");
        auto removeTab = new QPushButton(tr("Retirer"));
        tabButtons->addWidget(addTab);
        tabButtons->addWidget(removeTab);
        tabLayout->addWidget(tabList);
        tabLayout->addLayout(tabButtons);
        deck->addWidget(tabBox);

        struct Family
        {
            QString id;
            QComboBox *tab = nullptr, *knob = nullptr, *fader = nullptr;
            QLineEdit *title = nullptr;
            QPushButton *color = nullptr;
            struct Param
            {
                QString key;
                QCheckBox *shown;
                QLineEdit *label;
            };
            QList<Param> params;
        };
        QList<Family> families;
        const auto dspSaved = saved["dsp"].toObject();
        const auto labelsSaved = saved["labels"].toObject();
        auto constantsHelp = new QLabel(tr("Décochez un réglage pour le figer à la valeur du modèle. Il disparaît de "
                                           "l’interface et figure dans la Notice. Le champ à côté renomme le "
                                           "réglage dans le portable."));
        constantsHelp->setWordWrap(true);
        deck->addWidget(constantsHelp);
        for (const auto &item : catalog) {
            const auto entry = item.toObject();
            Family family{entry["id"].toString()};
            auto box = new QGroupBox(entry["name"].toString());
            box->setObjectName("brick-dsp-" + family.id);
            auto form = new QFormLayout(box);
            const auto style = dspSaved[family.id].toObject();
            // Branch columns keep the names of their bands and the output equalizer its curve: no panel title.
            if (family.id != "band" && family.id != "output.eq") {
                family.title = new QLineEdit(style["label"].toString());
                family.title->setObjectName("brick-title-" + family.id);
                family.title->setPlaceholderText(entry["name"].toString());
                family.title->setMaxLength(40);
                form->addRow(tr("Titre"), family.title);
            }
            family.color = new QPushButton;
            family.color->setObjectName("brick-color-" + family.id);
            family.color->setProperty("chosen", style["color"].toString());
            auto showColor = [button = family.color] {
                const auto chosen = button->property("chosen").toString();
                button->setText(chosen.isEmpty() ? tr("Couleur du thème") : chosen);
                button->setStyleSheet(chosen.isEmpty() ? QString() : "border-left:14px solid " + chosen);
            };
            showColor();
            connect(family.color, &QPushButton::clicked, &dialog, [&dialog, button = family.color, showColor] {
                const QColor initial(button->property("chosen").toString());
                QColorDialog picker(initial.isValid() ? initial : QColor("#8fd3dc"), &dialog);
                picker.setWindowTitle(tr("Couleur du traitement"));
                auto reset = new QPushButton(tr("Couleur du thème"));
                picker.layout()->addWidget(reset);
                connect(reset, &QPushButton::clicked, &picker, [&picker, button] {
                    button->setProperty("chosen", QString());
                    picker.reject();
                });
                if (picker.exec() == QDialog::Accepted)
                    button->setProperty("chosen", picker.selectedColor().name(QColor::HexRgb));
                showColor();
            });
            form->addRow(tr("Couleur"), family.color);
            if (entry["movable"].toBool()) {
                family.tab = new QComboBox;
                family.tab->setObjectName("brick-tab-" + family.id);
                form->addRow(tr("Onglet"), family.tab);
            }
            bool slider = false, level = false;
            for (const auto &param : entry["params"].toArray()) {
                const auto brick = param.toObject()["brick"].toString();
                slider |= brick == "knob" || brick == "equalizer";
                level |= brick == "fader";
            }
            if (slider) {
                family.knob = new QComboBox;
                variants(family.knob, knobLabels, knobValues, true);
                choose(family.knob, style["knob"].toString());
                form->addRow(tr("Potentiomètres"), family.knob);
            }
            if (level) {
                family.fader = new QComboBox;
                variants(family.fader, faderLabels, faderValues, true);
                choose(family.fader, style["fader"].toString());
                form->addRow(tr("Fader"), family.fader);
            }
            auto shown = new QWidget;
            auto grid = new QGridLayout(shown);
            grid->setContentsMargins(0, 0, 0, 0);
            int index = 0;
            for (const auto &param : entry["params"].toArray()) {
                const auto object = param.toObject();
                const auto key = object["key"].toString();
                auto check = new QCheckBox(object["name"].toString());
                check->setObjectName("brick-param-" + key);
                check->setChecked(!constants.contains(key));
                check->setToolTip(key);
                auto label = new QLineEdit(labelsSaved[key].toString());
                label->setObjectName("brick-label-" + key);
                label->setPlaceholderText(object["name"].toString());
                label->setMaxLength(24);
                label->setEnabled(check->isChecked());
                connect(check, &QCheckBox::toggled, label, &QWidget::setEnabled);
                grid->addWidget(check, index, 0);
                grid->addWidget(label, index, 1);
                ++index;
                family.params.append({key, check, label});
            }
            form->addRow(shown);
            deck->addWidget(box);
            families.append(family);
        }
        auto fillTabs = [&] {
            for (auto &family : families) {
                if (!family.tab)
                    continue;
                const int current = family.tab->currentIndex() >= 0 ? family.tab->currentIndex()
                                                                    : dspSaved[family.id].toObject()["tab"].toInt();
                const QSignalBlocker blocker(family.tab);
                family.tab->clear();
                family.tab->addItem(tr("Mixeur"), 0);
                for (int i = 0; i < tabList->count(); ++i)
                    family.tab->addItem(tabList->item(i)->text(), i + 1);
                family.tab->setCurrentIndex(qMin(current, family.tab->count() - 1));
            }
            addTab->setEnabled(tabList->count() < 6);
        };
        fillTabs();

        deck->addStretch();

        QListWidget *stripList = nullptr;
        const auto inputs = circuit["columns"].toArray();
        if (!inputs.isEmpty()) {
            auto hint = new QLabel(
                tr("Glissez les en-têtes pour réordonner les tranches. Double-cliquez pour les renommer."));
            hint->setWordWrap(true);
            panel->addWidget(hint);
            stripList = new QListWidget;
            stripList->setDragDropMode(QAbstractItemView::InternalMove);
            stripList->setFlow(QListView::LeftToRight);
            stripList->setWrapping(false);
            stripList->setSpacing(4);
            stripList->setFixedHeight(58);
            stripList->setObjectName("mixer-column-order");
            stripList->setProperty("mixerHeaders", true);
            stripList->setAccessibleName(tr("Ordre et libellés des colonnes"));
            auto reorder = new QHBoxLayout;
            panel->addLayout(reorder);
            reorder->addWidget(stripList, 1);
            for (const int offset : {-1, 1}) {
                auto button = new QPushButton(offset < 0 ? "←" : "→");
                button->setAccessibleName(offset < 0 ? tr("Déplacer à gauche") : tr("Déplacer à droite"));
                button->setObjectName(offset < 0 ? "column-move-left" : "column-move-right");
                reorder->addWidget(button);
                auto list = stripList;
                connect(button, &QPushButton::clicked, list, [list, offset] {
                    const int current = list->currentRow();
                    const int target = current + offset;
                    if (current >= 0 && target >= 0 && target < list->count()) {
                        auto item = list->takeItem(current);
                        list->insertItem(target, item);
                        list->setCurrentRow(target);
                    }
                });
            }
            const auto order = displayOrder(layoutOptions, inputs.size());
            const auto names = layoutOptions["columnLabels"].toObject();
            for (const auto &index : order) {
                const int i = index.toInt();
                auto item = new QListWidgetItem(
                    names[QString::number(i)].toString(inputs.at(i).toObject()["name"].toString()), stripList);
                item->setData(Qt::UserRole, i);
                item->setFlags(item->flags() | Qt::ItemIsEditable | Qt::ItemIsDragEnabled);
            }
        }
        auto draftIcon = icon;
        auto iconRow = new QHBoxLayout;
        auto iconName = new QLabel;
        iconName->setTextFormat(Qt::PlainText);
        auto chooseIcon = new QPushButton(tr("Choisir une icône .ico…"));
        auto removeIcon = new QPushButton(tr("Retirer l’icône"));
        iconRow->addWidget(chooseIcon);
        iconRow->addWidget(removeIcon);
        iconRow->addWidget(iconName);
        content->addLayout(iconRow);
        auto showIcon = [&] {
            iconName->setText(draftIcon.isEmpty() ? tr("Aucune icône personnalisée") : tr("Icône intégrée"));
            removeIcon->setEnabled(!draftIcon.isEmpty());
        };
        showIcon();
        connect(chooseIcon, &QPushButton::clicked, &dialog, [&] {
            const auto path
                = QFileDialog::getOpenFileName(&dialog, tr("Icône de l’exécutable"), {}, tr("Icône Windows (*.ico)"));
            if (path.isEmpty())
                return;
            QFile file(path);
            if (!file.open(QIODevice::ReadOnly) || file.size() > iconLimit) {
                QMessageBox::warning(&dialog, tr("Icône"), tr("Choisissez un fichier .ico lisible de 40 Kio maximum."));
                return;
            }
            const auto bytes = file.read(iconLimit + 1);
            if (!validIcon(bytes)) {
                QMessageBox::warning(&dialog, tr("Icône"), tr("Le fichier ne contient pas une icône Windows valide."));
                return;
            }
            draftIcon = bytes;
            showIcon();
        });
        connect(removeIcon, &QPushButton::clicked, &dialog, [&] {
            draftIcon.clear();
            showIcon();
        });
        auto buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
        buttons->button(QDialogButtonBox::Ok)->setText(tr("Appliquer"));
        buttons->button(QDialogButtonBox::Cancel)->setText(tr("Annuler"));
        auto clear = buttons->addButton(tr("Réinitialiser la maquette"), QDialogButtonBox::ResetRole);
        content->addWidget(buttons);
        QTimer redraw;
        redraw.setSingleShot(true);
        redraw.setInterval(0);
        connect(clear, &QPushButton::clicked, &dialog, [&] {
            choose(knob, "classic");
            choose(fader, "classic");
            choose(probe, "spectrogram");
            sheetsShown->setChecked(true);
            tabList->clear();
            for (auto &family : families) {
                if (family.knob)
                    family.knob->setCurrentIndex(0);
                if (family.fader)
                    family.fader->setCurrentIndex(0);
                if (family.title)
                    family.title->clear();
                family.color->setProperty("chosen", QString());
                family.color->setText(tr("Couleur du thème"));
                family.color->setStyleSheet({});
                for (const auto &param : std::as_const(family.params)) {
                    param.shown->setChecked(true);
                    param.label->clear();
                }
            }
            fillTabs();
            for (auto &family : families)
                if (family.tab)
                    family.tab->setCurrentIndex(0);
            if (stripList) {
                stripList->clear();
                for (qsizetype i = 0; i < inputs.size(); ++i) {
                    auto item = new QListWidgetItem(inputs.at(i).toObject()["name"].toString(), stripList);
                    item->setData(Qt::UserRole, int(i));
                    item->setFlags(item->flags() | Qt::ItemIsEditable | Qt::ItemIsDragEnabled);
                }
            }
            draftIcon.clear();
            showIcon();
            redraw.start();
        });
        connect(addTab, &QPushButton::clicked, &dialog, [&] {
            auto item = new QListWidgetItem(tr("Onglet %1").arg(tabList->count() + 1), tabList);
            item->setFlags(item->flags() | Qt::ItemIsEditable);
            tabList->editItem(item);
            fillTabs();
            redraw.start();
        });
        connect(removeTab, &QPushButton::clicked, &dialog, [&] {
            const int row = tabList->currentRow();
            if (row < 0)
                return;
            delete tabList->takeItem(row);
            // DSP placed in the removed tab go back to Mixeur; the following tabs move up by one.
            for (auto &family : families)
                if (family.tab) {
                    const int tab = family.tab->currentIndex();
                    family.tab->setCurrentIndex(tab == row + 1 ? 0 : tab > row + 1 ? tab - 1 : tab);
                }
            fillTabs();
            redraw.start();
        });
        auto collect = [&](QString *error) {
            QJsonObject interface;
            if (knob->currentData().toString() != "classic")
                interface["knob"] = knob->currentData().toString();
            if (fader->currentData().toString() != "classic")
                interface["fader"] = fader->currentData().toString();
            if (probe->currentData().toString() != "spectrogram")
                interface["probe"] = probe->currentData().toString();
            if (!sheetsShown->isChecked())
                interface["sheets"] = false;
            QJsonArray tabs;
            QSet<QString> names;
            for (int i = 0; i < tabList->count(); ++i) {
                const auto name = tabList->item(i)->text().trimmed();
                if (error && (name.isEmpty() || name.size() > 24 || names.contains(name))) {
                    *error = tr("Chaque onglet doit avoir un nom unique de 1 à 24 caractères.");
                    return QJsonObject{};
                }
                names.insert(name);
                tabs.append(name);
            }
            if (!tabs.isEmpty())
                interface["tabs"] = tabs;
            QJsonObject dsp, labels;
            QJsonArray fixed;
            for (const auto &family : std::as_const(families)) {
                QJsonObject style;
                if (family.tab && family.tab->currentIndex() > 0)
                    style["tab"] = family.tab->currentIndex();
                if (family.knob && !family.knob->currentData().toString().isEmpty())
                    style["knob"] = family.knob->currentData().toString();
                if (family.fader && !family.fader->currentData().toString().isEmpty())
                    style["fader"] = family.fader->currentData().toString();
                if (const auto title = family.title ? family.title->text().trimmed() : QString(); !title.isEmpty())
                    style["label"] = title;
                if (const auto chosen = family.color->property("chosen").toString(); !chosen.isEmpty())
                    style["color"] = chosen;
                if (!style.isEmpty())
                    dsp[family.id] = style;
                for (const auto &param : family.params) {
                    if (!param.shown->isChecked())
                        fixed.append(param.key);
                    else if (const auto label = param.label->text().trimmed(); !label.isEmpty())
                        labels[param.key] = label;
                }
            }
            if (!dsp.isEmpty())
                interface["dsp"] = dsp;
            if (!fixed.isEmpty())
                interface["constants"] = fixed;
            if (!labels.isEmpty())
                interface["labels"] = labels;
            QJsonObject options;
            if (!interface.isEmpty())
                options["interface"] = interface;
            QJsonObject namedColumns;
            QJsonArray order;
            if (stripList) {
                bool reordered = false;
                for (int position = 0; position < stripList->count(); ++position) {
                    const auto *item = stripList->item(position);
                    const int index = item->data(Qt::UserRole).toInt();
                    const auto label = item->text().trimmed();
                    if (error && (label.size() > 32 || std::any_of(label.begin(), label.end(), [](QChar c) {
                                      return !c.isPrint();
                                  }))) {
                        *error = tr("Un nom de colonne doit tenir en 32 caractères imprimables.");
                        return QJsonObject{};
                    }
                    if (!label.isEmpty() && label != inputs.at(index).toObject()["name"].toString())
                        namedColumns[QString::number(index)] = label;
                    order.append(index);
                    reordered |= index != position;
                }
                if (reordered)
                    options.insert("columnOrder", order);
            }
            if (!namedColumns.isEmpty())
                options.insert("columnLabels", namedColumns);
            return options;
        };
        // One strip at a time keeps the attention on the panels being worked on; the maquette applies to every strip.
        auto focusRow = new QHBoxLayout;
        auto focus = new QComboBox;
        focus->setObjectName("live-strip-focus");
        focus->addItem(tr("Toutes les tranches"), -1);
        focusRow->addWidget(new QLabel(tr("Aperçu")));
        focusRow->addWidget(focus);
        auto focusHint = new QLabel(tr("Les réglages de la maquette s’appliquent à toutes les tranches."));
        focusHint->setWordWrap(true);
        focusRow->addWidget(focusHint, 1);
        panel->addLayout(focusRow);
        auto live = new QScrollArea;
        live->setObjectName("live-mixer-layout");
        live->setWidgetResizable(true);
        panel->addWidget(live, 1);
        auto applyFocus = [live, focus] {
            if (!live->widget())
                return;
            const int strip = focus->currentData().toInt();
            for (auto *box : live->widget()->findChildren<QGroupBox *>())
                if (box->objectName() == "mixer-strip" || box->objectName() == "mixer-band")
                    box->setVisible(strip < 0 || box->property("mixerStrip").toInt() == strip);
        };
        std::unique_ptr<Mixer::ValueStore> liveValues;
        auto refresh = [&] {
            // The redrawn preview keeps its tab and scroll position: the panel being edited stays in view.
            const int across = live->horizontalScrollBar()->value(), down = live->verticalScrollBar()->value();
            auto old = live->takeWidget();
            // Each mixer page and each output equalizer scrolls on its own: their offsets are kept in order.
            QList<QPoint> offsets;
            if (old)
                for (auto *area : old->findChildren<QScrollArea *>())
                    offsets.append({area->horizontalScrollBar()->value(), area->verticalScrollBar()->value()});
            auto previousTabs = old ? old->findChild<QTabWidget *>() : nullptr;
            const int tab = previousTabs ? previousTabs->currentIndex() : 0;
            delete old;
            Mixer::Surface *draftSurface = nullptr;
            auto widget = makePreview(collect(nullptr), liveValues, draftSurface);
            live->setWidget(widget);
            if (auto tabs = widget->findChild<QTabWidget *>())
                tabs->setCurrentIndex(qMin(tab, tabs->count() - 1));
            const int selected = focus->currentData().toInt();
            const QSignalBlocker blocker(focus);
            while (focus->count() > 1)
                focus->removeItem(1);
            QSet<int> listed;
            for (auto *box : widget->findChildren<QGroupBox *>("mixer-strip")) {
                const int strip = box->property("mixerStrip").toInt();
                if (!listed.contains(strip)) {
                    listed.insert(strip);
                    focus->addItem(box->title(), strip);
                }
            }
            focus->setCurrentIndex(qMax(0, focus->findData(selected)));
            applyFocus();
            QTimer::singleShot(0, live, [live, across, down, offsets] {
                live->horizontalScrollBar()->setValue(across);
                live->verticalScrollBar()->setValue(down);
                if (!live->widget())
                    return;
                const auto areas = live->widget()->findChildren<QScrollArea *>();
                if (areas.size() != offsets.size())
                    return;
                for (qsizetype i = 0; i < areas.size(); ++i) {
                    areas[i]->horizontalScrollBar()->setValue(offsets[i].x());
                    areas[i]->verticalScrollBar()->setValue(offsets[i].y());
                }
            });
        };
        connect(focus, &QComboBox::currentIndexChanged, &dialog, applyFocus);
        connect(&redraw, &QTimer::timeout, &dialog, refresh);
        for (auto *box : {knob, fader, probe})
            connect(box, &QComboBox::currentIndexChanged, &redraw, qOverload<>(&QTimer::start));
        connect(sheetsShown, &QCheckBox::toggled, &redraw, qOverload<>(&QTimer::start));
        for (auto &family : families) {
            for (auto *box : {family.tab, family.knob, family.fader})
                if (box)
                    connect(box, &QComboBox::currentIndexChanged, &redraw, qOverload<>(&QTimer::start));
            for (const auto &param : std::as_const(family.params)) {
                connect(param.shown, &QCheckBox::toggled, &redraw, qOverload<>(&QTimer::start));
                connect(param.label, &QLineEdit::editingFinished, &redraw, qOverload<>(&QTimer::start));
            }
            if (family.title)
                connect(family.title, &QLineEdit::editingFinished, &redraw, qOverload<>(&QTimer::start));
            connect(family.color, &QPushButton::clicked, &redraw, qOverload<>(&QTimer::start));
        }
        connect(tabList, &QListWidget::itemChanged, &dialog, [&] {
            fillTabs();
            redraw.start();
        });
        if (stripList) {
            connect(stripList, &QListWidget::itemChanged, &redraw, qOverload<>(&QTimer::start));
            connect(stripList->model(), &QAbstractItemModel::rowsMoved, &redraw, qOverload<>(&QTimer::start));
            connect(stripList->model(), &QAbstractItemModel::rowsInserted, &redraw, qOverload<>(&QTimer::start));
        }
        refresh();
        auto errorLabel = new QLabel;
        errorLabel->setObjectName("layout-error");
        errorLabel->setWordWrap(true);
        errorLabel->setStyleSheet("color:" + theme->property("stateDangerText").toString());
        errorLabel->hide();
        content->insertWidget(content->count() - 1, errorLabel);
        connect(buttons, &QDialogButtonBox::accepted, &dialog, [&] {
            if (conflicted || layoutRevision != openedRevision) {
                errorLabel->setText(tr("Le modèle ou sa maquette a changé. Fermez puis rouvrez la maquette."));
                errorLabel->show();
                return;
            }
            QString error;
            const auto options = collect(&error);
            if (!error.isEmpty()) {
                errorLabel->setText(error);
                errorLabel->show();
                return;
            }
            const bool changed = options != layoutOptions || draftIcon != icon;
            if (changed) {
                associated = false;
                dirty = true;
            }
            layoutOptions = options;
            icon = draftIcon;
            dialog.accept();
        });
        connect(buttons, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
        // Full screen area: the controls and the preview side by side without losing the panel in view.
        dialog.resize(screen()->availableGeometry().size());
        dialog.setWindowState(dialog.windowState() | Qt::WindowMaximized);
        split->setSizes({420, std::max(600, screen()->availableGeometry().width() - 420)});
        const auto result = dialog.exec();
        delete live->takeWidget();
        return result == QDialog::Accepted;
    }
    Mixer::Surface *surface = nullptr;
    bool associated = false;
    static QString skin(QObject *theme)
    {
        QString css = QStringLiteral(
            "QWidget{background:@bgCanvas;color:@textPrimary;font:@fontSmallpx '@fontSans'}"
            "QGroupBox{border:1px solid @borderStrong;border-top:3px solid "
            "@accent;margin-top:@space2px;padding-top:@compactHeightpx;background:@bgSurface;font-weight:bold}"
            "QGroupBox[output=true]{border-top-color:@ok}"
            "QFrame[brickPanel=true]{border:1px solid "
            "@controlBorder;border-radius:@radiusSmallpx;background:@bgSurface}"
            "QFrame[brickPanel=true] QWidget{background:transparent}"

            "QGroupBox::title{top:@space2px;left:@space2px}"
            "QLabel,QSlider{background:transparent}"
            "QListWidget[mixerHeaders=true],QTabWidget::pane,QLineEdit,QTextBrowser{border:1px solid "
            "@controlBorder;background:@bgSurface}"
            "QListWidget[mixerHeaders=true]::item{border:1px solid "
            "@controlBorder;padding:@space2px;background:@bgRaised}"
            "QListWidget[mixerHeaders=true]::item:selected{border-color:@accent;color:@accent}"
            "QTabBar::tab{padding:@space1px @space2px;background:@bgRaised}"
            "QTabBar::tab:selected{background:@bgSurface;color:@accent}"
            "QTabBar::tab:focus,QLineEdit:focus{border:1px solid @focusRing}"
            "QLabel[numeric=true],QWidget[numeric=true]{font:@fontMonoNormalpx '@fontMono'}"
            "QPushButton{background:@bgRaised;border:1px solid "
            "@controlBorder;border-radius:@radiusSmallpx;padding:@space1px}"
            "QPushButton:checked{background:@accent;color:@onAccent}"
            "QPushButton:hover,QPushButton:focus{border-color:@focusRing}"
            "QProgressBar{border:0;background:@meterTrack}"
            "QSlider::groove:horizontal{height:@sliderTrackHeightpx;background:@borderStrong}"
            "QSlider::groove:vertical{width:@sliderTrackHeightpx;background:@borderStrong}"
            "QSlider::sub-page:horizontal,QSlider::add-page:vertical{background:@accent}"
            "QSlider::handle:horizontal{width:@sliderHandleSizepx;margin:-@space1px "
            "0;background:@accent;border-radius:@labelGappx}"
            "QSlider::handle:vertical{height:@sliderHandleSizepx;margin:0 "
            "-@space2px;background:@accent;border-radius:@labelGappx}"
            "QSlider:vertical{min-width:@controlHeightpx}");
        for (const char *role :
             {"bgCanvas",   "textPrimary",       "fontSmall",        "fontSans", "borderStrong",   "accent",
              "space2",     "compactHeight",     "bgSurface",        "ok",       "fontMonoNormal", "fontMono",
              "bgRaised",   "controlBorder",     "radiusSmall",      "space1",   "onAccent",       "focusRing",
              "meterTrack", "sliderTrackHeight", "sliderHandleSize", "labelGap", "controlHeight"})
            css.replace(QString("@") + role, theme->property(role).toString());
        return css;
    }

public:
    void observeModel(ApiClient &api, const QString &id)
    {
        connect(&api, &ApiClient::eventReceived, this, [this, id](const QString &type, const QJsonObject &data) {
            if (type != "models.changed" || data["id"].toString() != id)
                return;
            ++snapshotTicket;
            applyModelChange(data);
        });
        auto reconnect = [this, &api, id] {
            const auto ticket = ++snapshotTicket;
            if (!api.isConnected()) {
                synchronization
                    = tr("Connexion au moteur interrompue. La maquette sera resynchronisée à la reconnexion.");
                modelDisplayed();
                return;
            }
            synchronization = tr("Resynchronisation du modèle…");
            modelDisplayed();
            api.request(ApiRoutes::getModelsById(id), this, [this, ticket](const ApiClient::Result &result) {
                if (ticket != snapshotTicket)
                    return;
                if (!result.code.isEmpty()) {
                    synchronization = tr("Resynchronisation impossible · %1 · %2").arg(result.code, result.message);
                    if (reportError)
                        reportError(synchronization);
                    modelDisplayed();
                    return;
                }
                applyModelChange(QJsonObject::fromVariantMap(result.body.toMap()));
            });
        };
        connect(&api, &ApiClient::connectedChanged, this, reconnect);
        if (!api.isConnected())
            reconnect();
    }

    // Changes to the persisted model arrive on the engine event channel for every open editor.
    void applyModelChange(const QJsonObject &change)
    {
        synchronization.clear();
        const auto saved = change["maquette"].toObject();
        if (change["removed"].toBool() || saved["revision"].toString() != modelRevision) {
            conflicted = true;
        } else {
            const auto next = saved["layoutRevision"].toString();
            const auto options = saved["layout"].toObject();
            const auto image = QByteArray::fromBase64(saved["icon"].toString().toLatin1());
            const bool differs = options != layoutOptions || image != icon;
            if (next != layoutRevision && dirty && differs) {
                conflicted = true;
            } else if (next != layoutRevision || !differs) {
                layoutRevision = next;
                layoutOptions = options;
                icon = image;
                dirty = false;
                associated = !next.isEmpty();
                if (differs)
                    rebuildSurface();
            }
            executable = change["executable"].toObject();
        }
        modelDisplayed();
    }

    MixerPreview(const QString &name, const QByteArray &profile, QObject *theme,
                 std::function<bool(QString, QString, QString)> openSheet, const QString &revision,
                 std::function<void(const QString &)> reportError, ModelRequest request)
        : requestModel(std::move(request))
        , modelRevision(revision)
        , modelName(name)
        , sourceVersion(installedVersion())
        , theme(theme)
        , openSheet(openSheet)
        , reportError(std::move(reportError))
    {
        setWindowTitle(tr("Préparer la maquette · %1").arg(name));
        const auto data = QJsonDocument::fromJson(profile).object();
        const auto saved = data["maquette"].toObject();
        layoutOptions = saved["layout"].toObject();
        layoutRevision = saved["layoutRevision"].toString();
        associated = !layoutRevision.isEmpty();
        icon = QByteArray::fromBase64(saved["icon"].toString().toLatin1());
        executable = data["executable"].toObject();
        setStyleSheet(skin(theme));
        auto layout = new QVBoxLayout(this);
        circuit = data;
        graph = data["portable"].toObject();
        catalog = data["bricks"].toArray();
        eqContract = data["portableEq"].toObject();
        for (const auto &problem : data["problems"].toArray())
            problems.append(problem.toString());
        auto description = new QLabel(tr("Maquette du modèle · %1 tranche(s) · %2 bus · %3 sortie(s)")
                                          .arg(circuit["columns"].toArray().size())
                                          .arg(circuit["buses"].toArray().size())
                                          .arg(circuit["outputs"].toArray().size()));
        description->setWordWrap(true);
        layout->addWidget(description);
        auto build = new QLabel;
        build->setWordWrap(true);
        layout->addWidget(build);
        const auto showBuild = [this, build] {
            build->setText(executable.isEmpty()
                               ? tr("Exécutable · aucun build associé")
                               : tr("Exécutable · %1 · %2%3")
                                     .arg(executable["executable"].toString(), executable["version"].toString(),
                                          executable["current"].toBool() ? QString() : tr(" · révision précédente")));
        };
        showBuild();
        scroll = new QScrollArea;
        scroll->setWidgetResizable(true);
        rebuildSurface();
        layout->addWidget(scroll, 1);
        auto status = new QLabel;
        status->setObjectName("mixer-preview-status");
        status->setTextFormat(Qt::PlainText);
        status->setWordWrap(true);
        status->setTextInteractionFlags(Qt::TextSelectableByMouse);
        layout->addWidget(status);
        auto buttons = new QDialogButtonBox(QDialogButtonBox::Close);
        buttons->button(QDialogButtonBox::Close)->setText(tr("Fermer"));
        auto customize = buttons->addButton(tr("Modifier la maquette…"), QDialogButtonBox::ActionRole);
        customize->setObjectName("customize-mixer-layout");
        auto docs = buttons->addButton(tr("Fiches DSP"), QDialogButtonBox::ActionRole);
        auto menu = new QMenu(docs);
        menu->setObjectName("mixer-dsp-menu");
        docs->setMenu(menu);
        auto sheet = [menu, openSheet, status](QString label, QString scope, QString stage) {
            menu->addAction(label, [=] {
                if (!openSheet(scope, stage, {}))
                    status->setText(
                        tr("Fiche %1 indisponible · Vérifiez la connexion au moteur et le dictionnaire DSP.")
                            .arg(label));
            });
        };
        // One entry per processing family of the graph, with the sheet reference published by the engine.
        QSet<QString> listed;
        for (const auto &lane : graph["lanes"].toArray())
            for (const auto &item : lane.toObject()["ops"].toArray()) {
                const auto op = item.toObject();
                const auto ref = op["sheet"].toObject();
                if (ref.isEmpty() || listed.contains(op["family"].toString()))
                    continue;
                listed.insert(op["family"].toString());
                sheet(op["familyName"].toString(), ref["scope"].toString(), ref["stage"].toString());
            }
        const auto errorStyle = "color:" + theme->property("stateDangerText").toString();
        auto save = buttons->addButton(tr("Exporter le JSON…"), QDialogButtonBox::ActionRole);
        auto github = buttons->addButton(tr("GitHub Actions"), QDialogButtonBox::ActionRole);
        auto actions = new QMenu(github);
        github->setMenu(actions);
        // The engine launches the build through the GitHub API with a compact model: the workflow form accepts at
        // most 65,535 characters, less than an indented export.
        auto launch = actions->addAction(tr("Lancer la compilation Windows"));
        launch->setObjectName("launch-portable-build");
        auto verifyAudio = actions->addAction(tr("Qualifier l’audio pendant la compilation"));
        verifyAudio->setObjectName("verify-portable-audio");
        verifyAudio->setCheckable(true);
        // Workflow page of the repository the engine dispatched to (SCMIXER_GITHUB_REPO), known after a launch.
        auto runs = std::make_shared<QUrl>("https://github.com/timox/SCMixer/actions/workflows/portable.yml");
        actions->addAction(tr("Ouvrir la compilation Windows"), this, [status, runs] {
            if (!QDesktopServices::openUrl(*runs))
                status->setText(tr("Impossible d’ouvrir GitHub Actions dans le navigateur."));
        });
        auto associate = buttons->addButton(tr("Enregistrer la maquette"), QDialogButtonBox::ActionRole);
        associate->setObjectName("associate-mixer-layout");
        auto import = actions->addAction(tr("Associer un build…"));
        auto updateStatus = [=] {
            const auto error = compatibilityError();
            customize->setEnabled(!pending && !conflicted);
            associate->setEnabled(!pending && synchronization.isEmpty() && !conflicted && surface && !associated);
            save->setEnabled(!pending && synchronization.isEmpty() && !conflicted && error.isEmpty() && associated);
            launch->setEnabled(save->isEnabled());
            import->setEnabled(save->isEnabled());
            auto message = conflicted
                ? tr("Le modèle ou sa maquette a changé. Rouvrez la maquette depuis la liste des modèles.")
                : !synchronization.isEmpty() ? synchronization
                : !error.isEmpty()           ? error
                : associated                 ? tr("Maquette associée à cette révision. Export disponible.")
                             : tr("Vérifiez les commandes et les constantes, puis enregistrez la maquette.");
            status->setStyleSheet({});
            status->setText(message);
        };
        modelDisplayed = [=] {
            showBuild();
            updateStatus();
        };
        auto errorMessage = [=](const QString &message) {
            status->setStyleSheet(errorStyle);
            status->setText(message);
            if (this->reportError)
                this->reportError(message);
        };
        auto perform = [=](ModelAction action, const QVariantMap &body, const QString &progress,
                           std::function<void(QJsonObject)> done) {
            pending = true;
            updateStatus();
            status->setText(progress);
            requestModel(action, this, body, [=](const ApiClient::Result &result) {
                pending = false;
                updateStatus();
                if (!result.code.isEmpty()) {
                    errorMessage(tr("%1 · %2").arg(result.code, result.message));
                    return;
                }
                done(QJsonObject::fromVariantMap(result.body.toMap()));
            });
        };
        auto validated = [=](std::function<void(QByteArray)> use) {
            if (!associated || pending || conflicted || !synchronization.isEmpty() || !compatibilityError().isEmpty())
                return;
            auto check = revisions();
            if (!sourceVersion.isEmpty())
                check.insert("scmixerVersion", sourceVersion);
            perform(ModelAction::Export, check, tr("Validation du modèle et de la maquette…"),
                    [=](const QJsonObject &value) {
                        const auto ref = value["model"].toObject();
                        if (value["format"].toString() != "scmixer.mixer.v3"
                            || ref["revision"].toString() != modelRevision
                            || ref["layoutRevision"].toString() != layoutRevision || !value["graph"].isObject()) {
                            errorMessage(tr("Le moteur n’a pas renvoyé un export validé pour cette révision."));
                            return;
                        }
                        use(QJsonDocument(value).toJson());
                    });
        };
        connect(launch, &QAction::triggered, this, [=] {
            if (!associated || pending || conflicted || !synchronization.isEmpty() || !compatibilityError().isEmpty())
                return;
            auto request = revisions();
            if (!sourceVersion.isEmpty())
                request.insert("scmixerVersion", sourceVersion);
            request.insert("verifyAudio", verifyAudio->isChecked());
            perform(ModelAction::Build, request, tr("Envoi du modèle à GitHub Actions…"),
                    [=](const QJsonObject &value) {
                        const auto id = value["request"].toString();
                        if (const QUrl page(value["runs"].toString());
                            page.scheme() == "https" && page.host() == "github.com")
                            *runs = page;
                        if (id.isEmpty()) {
                            errorMessage(tr("Le moteur n’a pas confirmé la compilation."));
                            return;
                        }
                        status->setText(tr("Compilation demandée (%1, %2 caractères) · Suivez-la dans GitHub Actions, "
                                           "menu GitHub Actions › Ouvrir la compilation Windows.")
                                            .arg(id)
                                            .arg(value["characters"].toInt()));
                    });
        });
        connect(customize, &QPushButton::clicked, this, [=] {
            if (editLayout()) {
                rebuildSurface();
                updateStatus();
            }
        });
        connect(associate, &QPushButton::clicked, this, [=] {
            if (pending || conflicted || !synchronization.isEmpty() || !surface)
                return;
            auto draft = revisions();
            draft.insert("layout", layoutOptions.toVariantMap());
            draft.insert("icon", QString::fromLatin1(icon.toBase64()));
            perform(ModelAction::Save, draft, tr("Enregistrement de la maquette…"), [=](const QJsonObject &value) {
                const auto revision = value["layoutRevision"].toString();
                if (value["revision"].toString() != modelRevision || revision.isEmpty()) {
                    errorMessage(tr("Le moteur n’a pas confirmé la révision enregistrée."));
                    return;
                }
                if (layoutRevision != revision && !conflicted)
                    status->setText(tr("Maquette enregistrée. En attente de l’événement du moteur."));
            });
        });
        connect(import, &QAction::triggered, this, [=] {
            const auto path = QFileDialog::getOpenFileName(this, tr("Choisir le build.json du portable"), {},
                                                           tr("Métadonnées du build (*.json)"));
            if (path.isEmpty())
                return;
            QFile file(path);
            if (!file.open(QIODevice::ReadOnly)) {
                errorMessage(tr("Lecture du build impossible · %1").arg(file.errorString()));
                return;
            }
            if (file.size() > 64 * 1024) {
                errorMessage(tr("Les métadonnées du build dépassent 64 Kio."));
                return;
            }
            const auto metadata = QJsonDocument::fromJson(file.readAll());
            if (!metadata.isObject()) {
                errorMessage(tr("Métadonnées de build invalides · Choisissez build.json."));
                return;
            }
            perform(ModelAction::Executable, metadata.object().toVariantMap(), tr("Vérification du build…"),
                    [=](const QJsonObject &value) {
                        if (executable["version"] != value["version"] && !conflicted)
                            status->setText(tr("Build enregistré. En attente de l’événement du moteur."));
                    });
        });
        connect(buttons, &QDialogButtonBox::rejected, this, &QDialog::reject);
        connect(save, &QPushButton::clicked, this, [=] {
            auto dialog = new QFileDialog(this, tr("Exporter le modèle portable"));
            dialog->setAttribute(Qt::WA_DeleteOnClose);
            dialog->setAcceptMode(QFileDialog::AcceptSave);
            dialog->setDefaultSuffix("json");
            dialog->setNameFilter(tr("Fichier Mixer (*.json)"));
            dialog->selectFile("Mixer.scmixer.json");
            connect(dialog, &QFileDialog::fileSelected, this, [=](const QString &path) {
                validated([=](const QByteArray &bytes) {
                    const auto error = writeBytes(path, bytes);
                    if (error.isEmpty())
                        status->setText(tr("Fichier validé et enregistré · %1").arg(path));
                    else
                        errorMessage(tr("Échec de l’export · %1 · %2").arg(path, error));
                });
            });
            dialog->open();
        });
        layout->addWidget(buttons);
        // A different monitor may change the result, even if the preset is already associated.
        winId();
        connect(windowHandle(), &QWindow::screenChanged, this, updateStatus);
        updateStatus();
        resize(QSize(6 * (theme->property("sourceStripMaxWidth").toInt() + theme->property("space6").toInt()),
                     theme->property("dialogWidthLarge").toInt())
                   .boundedTo(screen()->availableGeometry().size() * 0.94));
    }
    QString compatibilityError() const
    {
        if (!surface)
            return problems.isEmpty() ? tr("Compilation audio indisponible pour ce circuit.") : problems.join("\n");
        if (!surface->coversControls())
            return tr("Couverture incomplète · Un contrôle du gabarit Mixer est manquant ou dupliqué.");
        const auto available = screen()->availableGeometry().size();
        const auto needed = surface->minimumSizeHint();
        if (needed.width() > available.width() || needed.height() > available.height())
            return tr("La surface Mixer nécessite %1 × %2 pixels logiques. Écran disponible · %3 × %4.")
                .arg(needed.width())
                .arg(needed.height())
                .arg(available.width())
                .arg(available.height());
        return {};
    }

private:
    static QString writeBytes(const QString &path, const QByteArray &bytes)
    {
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
            return file.errorString();
        return {};
    }
};
