#pragma once
#include <memory>
#include <QtEndian>
#include "ApiClient.h"
#include "../../experiments/qt-faust/portable/MixerSurface.h"

// Preview uses a local copy of the sound parameters. The API owns model metadata and exports.
class MixerPreview : public QDialog
{
public:
    enum class ModelAction { Save, Export, Executable };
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

    std::unique_ptr<Strip[]> strips;
    QJsonObject recipe, circuit, eqContract;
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
            const auto first = strip["first"].toInt();
            layout->addWidget(new QLabel(tr("Entrées %1–%2").arg(first).arg(first + 1)));
            stages(layout, strip["steps"].toArray());
            layout->addStretch();
            columns->addWidget(box, 1);
        }
        container->addLayout(columns, 1);
        for (const auto &item : circuit["common"].toArray()) {
            const auto group = item.toObject();
            auto box = new QGroupBox(tr("Traitements communs · %1").arg(group["name"].toString()));
            auto layout = new QVBoxLayout(box);
            stages(layout, group["before"].toArray());
            layout->addWidget(new QLabel(tr("Somme · gain %1 par paire").arg(group["gain"].toDouble())));
            stages(layout, group["after"].toArray());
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

    QWidget *makePreview(const QJsonObject &presentation, std::unique_ptr<Strip[]> &data, Mixer::Surface *&mixer)
    {
        mixer = nullptr;
        const auto rows = recipe["strips"].toArray();
        const auto pairs = recipe["first"].toArray();
        if (rows.size() < 3)
            return buildCircuit(presentation);
        data = std::make_unique<Strip[]>(rows.size());
        for (qsizetype i = 0; i < rows.size(); ++i) {
            const auto row = rows.at(i).toArray();
            for (int k = 0; k < Count; ++k)
                data[i].p[k] = row.at(k).toDouble();
        }
        Mixer::Options options;
        options.theme = theme;
        options.layout = presentation;
        options.modelName = modelName;
        options.sourceVersion = sourceVersion;
        options.inputs = int(rows.size() - 2);
        options.program = recipe.value("program").toArray();
        options.constants = recipe.value("constants").toArray();
        if (!eqContract.isEmpty()) {
            options.outputEq = recipe.value("outputEq").toArray();
            options.eqContract = eqContract;
        }
        // Each frame opens the DSP sheet served by the engine for its family.
        options.help = [this](const QString &dsp, const QString &field) {
            const QHash<QString, QPair<QString, QString>> sheets{
                {"input", {"source", "input"}},     {"eq", {"lane", "scmixer.djeq"}},
                {"vcf", {"lane", "scmixer.djvcf"}}, {"multiband", {"source", "bandCompressor/low"}},
                {"mix", {"source", "mix"}},         {"output", {"output", "eq"}}};
            const auto sheet = sheets.value(dsp);
            if (sheet.first.isEmpty() || !openSheet(sheet.first, sheet.second, field))
                QMessageBox::warning(this, tr("Fiche DSP"),
                                     tr("Fiche « %1 » indisponible. Vérifiez la connexion au moteur.").arg(dsp));
        };
        mixer = new Mixer::Surface(data.get(), [] {}, options);
        for (qsizetype i = 0; i < rows.size(); ++i) {
            mixer->scope[i]->setProperty("numeric", true);
            const int n = pairs.at(i).toInt();
            mixer->pair(int(i), QString("%1–%2").arg(n).arg(n + 1));
        }
        return mixer;
    }

    void rebuildSurface()
    {
        delete scroll->takeWidget();
        scroll->setWidget(makePreview(layoutOptions, strips, surface));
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
                                     tr("Grand arc")},
            knobValues{"classic", "drag", "stepper", "arc"};
        const QStringList faderLabels{tr("Classique"), tr("Large gradué"), tr("Barre horizontale")},
            faderValues{"classic", "wide", "bars"};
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
            QList<QPair<QString, QCheckBox *>> params;
        };
        QList<Family> families;
        const auto dspSaved = saved["dsp"].toObject();
        auto constantsHelp = new QLabel(tr("Décochez un réglage pour le figer à la valeur du modèle. Il disparaît de "
                                           "l’interface et figure dans la Notice."));
        constantsHelp->setWordWrap(true);
        deck->addWidget(constantsHelp);
        for (const auto &item : catalog) {
            const auto entry = item.toObject();
            Family family{entry["id"].toString()};
            auto box = new QGroupBox(entry["name"].toString());
            box->setObjectName("brick-dsp-" + family.id);
            auto form = new QFormLayout(box);
            const auto style = dspSaved[family.id].toObject();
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
                grid->addWidget(check, index / 2, index % 2);
                ++index;
                family.params.append({key, check});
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

        deck->addWidget(
            new QLabel(tr("Libellés · 12 caractères maximum. Un champ vide reprend le libellé d’origine.")));
        QList<QPair<const Mixer::Caption *, QLineEdit *>> fields;
        const auto labels = layoutOptions["labels"].toObject();
        auto labelForm = new QFormLayout;
        deck->addLayout(labelForm);
        for (int param = Gain; param < Count; ++param) {
            const auto &c = Mixer::deckCaptions[param];
            auto input = new QLineEdit(labels[c.key].toString());
            input->setObjectName(QString::fromLatin1("caption-") + c.key);
            input->setMaxLength(Mixer::captionLimit);
            input->setPlaceholderText(QString::fromUtf8(c.name));
            input->setAccessibleName(QString::fromUtf8(c.name));
            labelForm->addRow(QString::fromUtf8(c.name), input);
            fields.append({&c, input});
        }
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
        auto abbreviate = buttons->addButton(tr("Abréger les libellés"), QDialogButtonBox::ActionRole);
        auto clear = buttons->addButton(tr("Réinitialiser la maquette"), QDialogButtonBox::ResetRole);
        content->addWidget(buttons);
        connect(abbreviate, &QPushButton::clicked, &dialog, [&] {
            for (const auto &[caption, input] : fields)
                if (input->text().isEmpty() && qstrcmp(caption->name, caption->shortName) != 0)
                    input->setText(QString::fromUtf8(caption->shortName));
        });
        QTimer redraw;
        redraw.setSingleShot(true);
        redraw.setInterval(0);
        connect(clear, &QPushButton::clicked, &dialog, [&] {
            choose(knob, "classic");
            choose(fader, "classic");
            choose(probe, "spectrogram");
            tabList->clear();
            for (auto &family : families) {
                if (family.knob)
                    family.knob->setCurrentIndex(0);
                if (family.fader)
                    family.fader->setCurrentIndex(0);
                for (const auto &param : std::as_const(family.params))
                    param.second->setChecked(true);
            }
            fillTabs();
            for (auto &family : families)
                if (family.tab)
                    family.tab->setCurrentIndex(0);
            for (const auto &entry : fields)
                entry.second->clear();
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
            QJsonObject renamed;
            for (const auto &[caption, input] : fields) {
                const auto label = input->text().trimmed();
                if (error && std::any_of(label.begin(), label.end(), [](QChar c) {
                        return !c.isPrint() || c.isSurrogate();
                    })) {
                    *error = tr("Utilisez des caractères imprimables dans %1.").arg(input->accessibleName());
                    return QJsonObject{};
                }
                if (!label.isEmpty())
                    renamed.insert(caption->key, label);
            }
            QJsonObject interface;
            if (knob->currentData().toString() != "classic")
                interface["knob"] = knob->currentData().toString();
            if (fader->currentData().toString() != "classic")
                interface["fader"] = fader->currentData().toString();
            if (probe->currentData().toString() != "spectrogram")
                interface["probe"] = probe->currentData().toString();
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
            QJsonObject dsp;
            QJsonArray fixed;
            for (const auto &family : std::as_const(families)) {
                QJsonObject style;
                if (family.tab && family.tab->currentIndex() > 0)
                    style["tab"] = family.tab->currentIndex();
                if (family.knob && !family.knob->currentData().toString().isEmpty())
                    style["knob"] = family.knob->currentData().toString();
                if (family.fader && !family.fader->currentData().toString().isEmpty())
                    style["fader"] = family.fader->currentData().toString();
                if (!style.isEmpty())
                    dsp[family.id] = style;
                for (const auto &[key, check] : family.params)
                    if (!check->isChecked())
                        fixed.append(key);
            }
            if (!dsp.isEmpty())
                interface["dsp"] = dsp;
            if (!fixed.isEmpty())
                interface["constants"] = fixed;
            QJsonObject options;
            if (!interface.isEmpty())
                options["interface"] = interface;
            if (!renamed.isEmpty())
                options.insert("labels", renamed);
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
        auto live = new QScrollArea;
        live->setObjectName("live-mixer-layout");
        live->setWidgetResizable(true);
        panel->addWidget(live, 1);
        std::unique_ptr<Strip[]> liveStrips;
        auto refresh = [&] {
            auto old = live->takeWidget();
            auto previousTabs = old ? old->findChild<QTabWidget *>() : nullptr;
            const int tab = previousTabs ? previousTabs->currentIndex() : 0;
            delete old;
            Mixer::Surface *draftSurface = nullptr;
            auto widget = makePreview(collect(nullptr), liveStrips, draftSurface);
            live->setWidget(widget);
            if (auto tabs = widget->findChild<QTabWidget *>())
                tabs->setCurrentIndex(qMin(tab, tabs->count() - 1));
        };
        connect(&redraw, &QTimer::timeout, &dialog, refresh);
        for (auto *box : {knob, fader, probe})
            connect(box, &QComboBox::currentIndexChanged, &redraw, qOverload<>(&QTimer::start));
        for (auto &family : families) {
            for (auto *box : {family.tab, family.knob, family.fader})
                if (box)
                    connect(box, &QComboBox::currentIndexChanged, &redraw, qOverload<>(&QTimer::start));
            for (const auto &param : std::as_const(family.params))
                connect(param.second, &QCheckBox::toggled, &redraw, qOverload<>(&QTimer::start));
        }
        connect(tabList, &QListWidget::itemChanged, &dialog, [&] {
            fillTabs();
            redraw.start();
        });
        for (const auto &entry : fields)
            connect(entry.second, &QLineEdit::textChanged, &redraw, qOverload<>(&QTimer::start));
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
        dialog.resize((screen()->availableGeometry().size() * 0.9).boundedTo(QSize(1500, 850)));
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
                 const QJsonArray &constants, std::function<void(const QString &)> reportError, ModelRequest request)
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
        recipe = data["profile"].toObject();
        catalog = data["bricks"].toArray();
        eqContract = data["portableEq"].toObject();
        for (const auto &problem : data["problems"].toArray())
            problems.append(problem.toString());
        auto description = new QLabel(
            tr("Maquette du modèle · %1 tranche(s) stéréo · Master et Cue").arg(circuit["columns"].toArray().size()));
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
        auto constantsView = new QPlainTextEdit;
        constantsView->setReadOnly(true);
        constantsView->hide();
        QStringList lines;
        for (const auto &group : constants) {
            const auto section = group.toObject();
            lines << section["strip"].toString() + " · " + section["stage"].toString();
            const auto settings = section["settings"].toObject();
            for (auto it = settings.constBegin(); it != settings.constEnd(); ++it) {
                auto json = QJsonDocument(QJsonArray{it.value()}).toJson(QJsonDocument::Compact);
                lines << "  " + it.key() + " = " + QString::fromUtf8(json.mid(1, json.size() - 2));
            }
            lines << QString();
        }
        constantsView->setPlainText(lines.join('\n'));
        layout->addWidget(constantsView, 1);
        status->setTextFormat(Qt::PlainText);
        status->setWordWrap(true);
        status->setTextInteractionFlags(Qt::TextSelectableByMouse);
        layout->addWidget(status);
        auto buttons = new QDialogButtonBox(QDialogButtonBox::Close);
        buttons->button(QDialogButtonBox::Close)->setText(tr("Fermer"));
        auto constantsButton = buttons->addButton(tr("Constantes du modèle"), QDialogButtonBox::ActionRole);
        constantsButton->setCheckable(true);
        connect(constantsButton, &QPushButton::toggled, this, [=](bool showConstants) {
            scroll->setVisible(!showConstants);
            constantsView->setVisible(showConstants);
        });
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
        sheet(tr("Gain d’entrée"), "source", "input");
        sheet(tr("DJ EQ 4"), "lane", "scmixer.djeq");
        sheet(tr("DJ VCF"), "lane", "scmixer.djvcf");
        sheet(tr("Volume, muet et Cue"), "source", "mix");
        sheet(tr("Égaliseur Master et Cue"), "output", "eq");
        sheet(tr("Volume de sortie"), "output", "mix");
        const auto errorStyle = "color:" + theme->property("stateDangerText").toString();
        auto save = buttons->addButton(tr("Exporter le JSON…"), QDialogButtonBox::ActionRole);
        auto github = buttons->addButton(tr("GitHub Actions"), QDialogButtonBox::ActionRole);
        auto actions = new QMenu(github);
        github->setMenu(actions);
        auto copy = actions->addAction(tr("Copier le JSON pour le workflow"));
        copy->setObjectName("copy-portable-json");
        actions->addAction(tr("Ouvrir la compilation Windows"), this, [status] {
            if (!QDesktopServices::openUrl(
                    QUrl("https://github.com/timox/SCMixer/actions/workflows/mixxx-portable.yml")))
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
            copy->setEnabled(save->isEnabled());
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
                        if (value["format"].toString() != "scmixer.mixer.v2"
                            || ref["revision"].toString() != modelRevision
                            || ref["layoutRevision"].toString() != layoutRevision || !value["strips"].isArray()) {
                            errorMessage(tr("Le moteur n’a pas renvoyé un export validé pour cette révision."));
                            return;
                        }
                        use(QJsonDocument(value).toJson());
                    });
        };
        connect(copy, &QAction::triggered, this, [=] {
            validated([=](const QByteArray &bytes) {
                QApplication::clipboard()->setText(QString::fromUtf8(bytes));
                status->setText(tr("JSON validé et copié. Collez-le dans le champ model du workflow."));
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
