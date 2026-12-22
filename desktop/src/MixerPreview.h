#pragma once
#include <QSettings>
#include <memory>
#include <QtEndian>
#include "ApiClient.h"
#include "../../experiments/qt-faust/portable/MixerSurface.h"

// Independent copy of the validated preset. No driver, live session or network.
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

    QVariantMap revisions() const { return {{"revision", modelRevision}, {"layoutRevision", layoutRevision}}; }

    std::unique_ptr<Strip[]> strips;
    QJsonObject recipe, circuit;
    QStringList problems;
    QString modelName;
    QString sourceVersion;
    QJsonObject layoutOptions;
    QByteArray icon;
    QObject *theme;
    std::function<bool(QString, QString, QString)> openSheet;
    QScrollArea *scroll;
    QString settingsPath, settingsNotice;
    std::function<void(const QString &)> reportSettingsError;

    void settingsFailure(const QString &operation, const QString &error)
    {
        const auto detail = tr("%1 · %2 · %3").arg(operation, QDir::toNativeSeparators(settingsPath), error);
        settingsNotice = tr("Réglages valables dans cette fenêtre. %1").arg(detail);
        if (reportSettingsError)
            reportSettingsError(detail);
    }

    void saveSettings(const QString &operation)
    {
        QDir().mkpath(QFileInfo(settingsPath).absolutePath());
        const auto bytes = QJsonDocument(QJsonObject{{"associated", associated},
                                                     {"layout", layoutOptions},
                                                     {"icon", QString::fromLatin1(icon.toBase64())}})
                               .toJson(QJsonDocument::Compact);
        QSaveFile file(settingsPath);
        if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
            settingsFailure(operation, file.errorString());
        else
            settingsNotice.clear();
    }

    void loadSettings(const QString &revision)
    {
        const QSettings userFile(QSettings::IniFormat, QSettings::UserScope, QCoreApplication::organizationName(),
                                 QCoreApplication::applicationName());
        settingsPath = QFileInfo(userFile.fileName()).absoluteDir().filePath("portable-v2/" + revision + ".json");
        QFile file(settingsPath);
        if (!file.exists()) {
            const QSettings legacy;
            const auto key = "portable/scmixer.mixer.v2/" + revision;
            associated = legacy.value(key).toBool();
            layoutOptions = QJsonDocument::fromJson(legacy.value(key + "-layout").toByteArray()).object();
            icon = legacy.value(key + "-icon").toByteArray();
            return;
        }
        const auto operation = tr("Lire les réglages de la maquette");
        if (!file.open(QIODevice::ReadOnly)) {
            settingsFailure(operation, file.errorString());
            return;
        }
        QJsonParseError parse;
        const auto data = QJsonDocument::fromJson(file.readAll(), &parse).object();
        if (file.error() != QFileDevice::NoError || parse.error != QJsonParseError::NoError
            || !data["associated"].isBool() || !data["layout"].isObject() || !data["icon"].isString()) {
            settingsFailure(operation,
                            file.error() != QFileDevice::NoError          ? file.errorString()
                                : parse.error != QJsonParseError::NoError ? parse.errorString()
                                                                          : tr("Structure JSON invalide"));
            return;
        }
        associated = data["associated"].toBool();
        layoutOptions = data["layout"].toObject();
        icon = QByteArray::fromBase64(data["icon"].toString().toLatin1());
    }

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
                                        + (!stage["portableTag"].isNull() && stage["portableTag"].isString()
                                               ? tr(" · Portable")
                                               : QString())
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

    QWidget *makePreview(const QJsonObject &presentation, std::unique_ptr<Strip[]> &data, Mixer::Surface *&mixer,
                         Mixer::StudioEdit edit = {})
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
        mixer = new Mixer::Surface(
            data.get(), [] {}, theme, presentation, modelName, sourceVersion, rows.size() - 2,
            recipe.value("program").toArray(),
            [this](const QString &group, const QString &field) {
                if (!openSheet("source", "bandCompressor/" + group, field))
                    QMessageBox::warning(this, tr("Fiche DSP"),
                                         tr("Fiche multibande indisponible. Vérifiez le moteur."));
            },
            std::move(edit));
        for (qsizetype i = 0; i < rows.size(); ++i) {
            mixer->scope[i]->setProperty("numeric", true);
            const int n = pairs.at(i).toInt();
            mixer->pair(i, QString("%1–%2").arg(n).arg(n + 1));
        }
        return mixer;
    }

    void rebuildSurface()
    {
        delete scroll->takeWidget();
        scroll->setWidget(makePreview(layoutOptions, strips, surface));
    }

    bool editLayout()
    {
        QDialog dialog(this);
        dialog.setWindowTitle(tr("Modifier la maquette"));
        auto content = new QVBoxLayout(&dialog);
        auto studio = new QCheckBox(tr("Studio graphique · déplacer et choisir les commandes"));
        studio->setObjectName("mixer-studio");
        if (layoutOptions["console"].toBool())
            studio->setText(tr("Agencer · poignées et cases libres"));
        studio->setEnabled(!recipe.value("strips").toArray().isEmpty());
        studio->setChecked(!layoutOptions["console"].toBool() && layoutOptions.value("studio").isObject());
        auto mode = new QHBoxLayout;
        mode->addWidget(studio);
        mode->addStretch();
        auto showLabels = new QPushButton(tr("Libellés"));
        showLabels->setCheckable(true);
        showLabels->setVisible(studio->isChecked());
        mode->addWidget(showLabels);
        content->addLayout(mode);
        auto studioItems = layoutOptions.value("studio").toObject();
        auto vertical = new QCheckBox(tr("Faders verticaux pour les bandes d’égaliseur"));
        vertical->setObjectName("vertical-eq");
        vertical->setChecked(layoutOptions["verticalEq"].toBool());
        content->addWidget(vertical);
        auto split = new QSplitter(Qt::Horizontal);
        split->setChildrenCollapsible(false);
        content->addWidget(split, 1);
        auto controlsScroll = new QScrollArea;
        controlsScroll->setWidgetResizable(true);
        controlsScroll->setMinimumWidth(280);
        auto controls = new QWidget;
        auto deck = new QFormLayout(controls);
        deck->setRowWrapPolicy(QFormLayout::WrapLongRows);
        auto instructions
            = new QLabel(tr("Libellés · 12 caractères maximum. Un champ vide reprend le libellé d’origine."));
        instructions->setWordWrap(true);
        deck->addRow(instructions);
        controlsScroll->setWidget(controls);
        split->addWidget(controlsScroll);
        auto presentation = new QWidget;
        auto panel = new QVBoxLayout(presentation);
        panel->setContentsMargins(0, 0, 0, 0);
        split->addWidget(presentation);
        split->setStretchFactor(1, 1);
        QList<QPair<const Mixer::Caption *, QLineEdit *>> fields;
        const auto labels = layoutOptions["labels"].toObject();
        auto field = [&](QFormLayout *form, const Mixer::Caption &c, const QString &prefix = {}) {
            auto input = new QLineEdit(labels[c.key].toString());
            input->setObjectName(QString::fromLatin1("caption-") + c.key);
            input->setMaxLength(Mixer::captionLimit);
            input->setPlaceholderText(QString::fromUtf8(c.name));
            const auto title = prefix + QString::fromUtf8(c.name);
            input->setAccessibleName(title);
            form->addRow(title, input);
            fields.append({&c, input});
        };
        deck->addRow(new QLabel(tr("Platines")));
        for (int param = Gain; param <= Filter; ++param)
            field(deck, Mixer::deckCaptions[param]);
        deck->addRow(new QLabel(tr("Master et Cue")));
        for (const auto &caption : Mixer::outputEqCaptions)
            field(deck, caption);
        deck->addRow(new QLabel(tr("Toutes les tranches")));
        field(deck, Mixer::deckCaptions[Level]);
        field(deck, Mixer::deckCaptions[Mute]);
        field(deck, Mixer::deckCaptions[Cue], tr("Départ "));
        QListWidget *stripList = nullptr;
        const auto inputs = circuit["columns"].toArray();
        auto orderPanel = new QWidget;
        auto orderContent = new QVBoxLayout(orderPanel);
        orderContent->setContentsMargins(0, 0, 0, 0);
        panel->addWidget(orderPanel);
        auto studioHelp = new QLabel(
            tr("Glissez l’en-tête d’une commande pour la déplacer. Cliquez dessus pour choisir sa forme."));
        studioHelp->setWordWrap(true);
        panel->addWidget(studioHelp);
        auto showMode = [=] {
            orderPanel->setVisible(!studio->isChecked() && !inputs.isEmpty());
            studioHelp->setVisible(studio->isChecked());
            showLabels->setVisible(studio->isChecked());
            controlsScroll->setVisible(!studio->isChecked() || showLabels->isChecked());
        };
        connect(studio, &QCheckBox::toggled, &dialog, showMode);
        connect(showLabels, &QPushButton::toggled, &dialog, showMode);
        showMode();
        if (!inputs.isEmpty()) {
            auto hint = new QLabel(tr("Glissez les en-têtes pour réordonner les tranches. Cliquez sur un libellé dans "
                                      "l’aperçu pour le modifier."));
            hint->setWordWrap(true);
            orderContent->addWidget(hint);
            stripList = new QListWidget;
            stripList->setDragDropMode(QAbstractItemView::InternalMove);
            stripList->setFlow(QListView::LeftToRight);
            stripList->setWrapping(false);
            stripList->setSpacing(4);
            stripList->setFixedHeight(58);
            stripList->setObjectName("mixer-column-order");
            stripList->setProperty("mixerHeaders", true);
            stripList->setDropIndicatorShown(true);
            stripList->setAccessibleName(tr("Ordre et libellés des colonnes"));
            auto reorder = new QHBoxLayout;
            orderContent->addLayout(reorder);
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
            const auto labels = layoutOptions["columnLabels"].toObject();
            for (const auto &index : order) {
                const int i = index.toInt();
                auto item = new QListWidgetItem(
                    labels[QString::number(i)].toString(inputs.at(i).toObject()["name"].toString()), stripList);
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
        connect(clear, &QPushButton::clicked, &dialog, [&] {
            vertical->setChecked(false);
            studioItems = {};
            studio->setChecked(false);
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
            QJsonObject options;
            if (layoutOptions["console"].toBool())
                options["console"] = true;
            if (studio->isChecked() || !studioItems.isEmpty())
                options["studio"] = studioItems;
            if (vertical->isChecked())
                options.insert("verticalEq", true);
            if (!renamed.isEmpty())
                options.insert("labels", renamed);
            QJsonObject namedColumns;
            QJsonArray displayOrder;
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
                    displayOrder.append(index);
                    reordered |= index != position;
                }
                if (reordered)
                    options.insert("columnOrder", displayOrder);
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
        QTimer redraw;
        redraw.setSingleShot(true);
        redraw.setInterval(0);
        auto refresh = [&] {
            auto horizontal = live->horizontalScrollBar();
            auto vertical = live->verticalScrollBar();
            const int x = horizontal->value(), y = vertical->value();
            auto old = live->takeWidget();
            auto previousTabs = old ? old->findChild<QTabWidget *>() : nullptr;
            const int tab = previousTabs ? previousTabs->currentIndex() : 0;
            auto previousScroll = previousTabs ? qobject_cast<QScrollArea *>(previousTabs->currentWidget()) : nullptr;
            const int left = previousScroll ? previousScroll->horizontalScrollBar()->value() : 0;
            const int top = previousScroll ? previousScroll->verticalScrollBar()->value() : 0;
            QStringList openFolds;
            if (old)
                for (auto *button : old->findChildren<QToolButton *>())
                    if (button->isChecked() && button->objectName().endsWith("-fold"))
                        openFolds.append(button->objectName());
            delete old;
            Mixer::Surface *draftSurface = nullptr;
            auto widget = makePreview(collect(nullptr), liveStrips, draftSurface, [&](const QJsonObject &items) {
                studioItems = items;
                redraw.start();
            });
            live->setWidget(widget);
            for (const auto &name : openFolds)
                if (auto *button = widget->findChild<QToolButton *>(name))
                    button->setChecked(true);
            if (auto tabs = widget->findChild<QTabWidget *>()) {
                tabs->setCurrentIndex(qMin(tab, tabs->count() - 1));
                if (auto page = qobject_cast<QScrollArea *>(tabs->currentWidget())) {
                    page->horizontalScrollBar()->setValue(left);
                    page->verticalScrollBar()->setValue(top);
                }
            }
            horizontal->setValue(x);
            vertical->setValue(y);
            if (draftSurface) {
                for (auto *label : widget->findChildren<QLabel *>()) {
                    auto *slider = qobject_cast<QAbstractSlider *>(label->buddy());
                    if (!slider || !slider->property("mixerParam").isValid())
                        continue;
                    const int parameter = slider->property("mixerParam").toInt();
                    const int inputCount = recipe.value("strips").toArray().size() - 2;
                    const bool out = slider->property("mixerStrip").toInt() >= inputCount;
                    const auto *caption = out && parameter == Air ? &Mixer::outputEqCaptions[0]
                        : out && parameter == Presence            ? &Mixer::outputEqCaptions[1]
                        : out && parameter == Bass                ? &Mixer::outputEqCaptions[2]
                                                                  : &Mixer::deckCaptions[parameter];
                    auto field = std::find_if(fields.cbegin(), fields.cend(),
                                              [caption](const auto &entry) { return entry.first == caption; });
                    if (field == fields.cend())
                        continue;
                    label->setTextFormat(Qt::RichText);
                    label->setTextInteractionFlags(Qt::LinksAccessibleByKeyboard | Qt::LinksAccessibleByMouse);
                    label->setText(QString("<a href='rename' style='color:%1'>%2</a>")
                                       .arg(theme->property("accent").toString(), label->text().toHtmlEscaped()));
                    label->setToolTip(tr("Modifier ce libellé"));
                    auto input = field->second;
                    connect(label, &QLabel::linkActivated, &dialog, [=] {
                        if (studio->isChecked())
                            showLabels->setChecked(true);
                        controlsScroll->ensureWidgetVisible(input);
                        input->setFocus();
                        input->selectAll();
                    });
                }
            }
        };
        connect(&redraw, &QTimer::timeout, &dialog, refresh);
        connect(studio, &QCheckBox::toggled, &redraw, qOverload<>(&QTimer::start));
        connect(vertical, &QCheckBox::toggled, &redraw, qOverload<>(&QTimer::start));
        for (const auto &entry : fields)
            connect(entry.second, &QLineEdit::textChanged, &redraw, qOverload<>(&QTimer::start));
        if (stripList) {
            connect(stripList, &QListWidget::itemChanged, &redraw, qOverload<>(&QTimer::start));
            connect(stripList->model(), &QAbstractItemModel::rowsMoved, &redraw, qOverload<>(&QTimer::start));
            connect(stripList->model(), &QAbstractItemModel::rowsInserted, &redraw, qOverload<>(&QTimer::start));
            connect(stripList->model(), &QAbstractItemModel::rowsRemoved, &redraw, qOverload<>(&QTimer::start));
            connect(stripList->model(), &QAbstractItemModel::modelReset, &redraw, qOverload<>(&QTimer::start));
        }
        refresh();
        auto errorLabel = new QLabel;
        errorLabel->setWordWrap(true);
        errorLabel->setStyleSheet("color:" + theme->property("stateDangerText").toString());
        errorLabel->hide();
        content->insertWidget(content->count() - 1, errorLabel);
        connect(buttons, &QDialogButtonBox::accepted, &dialog, [&] {
            QString error;
            const auto options = collect(&error);
            if (!error.isEmpty()) {
                errorLabel->setText(error);
                errorLabel->show();
                return;
            }
            const bool changed = options != layoutOptions || draftIcon != icon;
            if (changed)
                associated = false;
            layoutOptions = options;
            icon = draftIcon;
            if (!requestModel)
                saveSettings(tr("Enregistrer les réglages de la maquette"));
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
            "QFrame[studioTile=true]{border:1px solid @controlBorder;background:@bgSurface}"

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
    MixerPreview(const QString &name, const QByteArray &profile, QObject *theme,
                 std::function<bool(QString, QString, QString)> openSheet, const QString &revision,
                 const QJsonArray &constants, std::function<void(const QString &)> reportSettingsError = {},
                 ModelRequest request = {})
        : requestModel(std::move(request))
        , modelRevision(revision)
        , modelName(name)
        , sourceVersion(installedVersion())
        , theme(theme)
        , openSheet(openSheet)
        , reportSettingsError(std::move(reportSettingsError))
    {
        setWindowTitle(tr("Préparer la maquette · %1").arg(name));
        const auto data = QJsonDocument::fromJson(profile).object();
        if (requestModel) {
            const auto saved = data["maquette"].toObject();
            layoutOptions = saved["layout"].toObject();
            layoutRevision = saved["layoutRevision"].toString();
            associated = !layoutRevision.isEmpty();
            icon = QByteArray::fromBase64(saved["icon"].toString().toLatin1());
            executable = data["executable"].toObject();
        } else {
            loadSettings(revision);
        }
        setStyleSheet(skin(theme));
        auto layout = new QVBoxLayout(this);
        if (data.contains("columns")) {
            circuit = data;
            recipe = data["profile"].toObject();
            for (const auto &problem : data["problems"].toArray())
                problems.append(problem.toString());
        } else {
            recipe = data;
        }
        auto description = new QLabel(tr("Maquette du modèle · %1 tranche(s) stéréo · Master et Cue")
                                          .arg(circuit.isEmpty() ? qMax(0, recipe["strips"].toArray().size() - 2)
                                                                 : circuit["columns"].toArray().size()));
        description->setWordWrap(true);
        layout->addWidget(description);
        auto build = new QLabel;
        build->setWordWrap(true);
        build->setVisible(bool(requestModel));
        layout->addWidget(build);
        const auto showBuild = [this, build] {
            build->setText(executable.isEmpty()
                               ? tr("Exécutable · aucun build associé")
                               : tr("Exécutable · %1 · %2%3")
                                     .arg(executable["executable"].toString(), executable["version"].toString(),
                                          executable["current"].toBool() ? QString() : tr(" · révision précédente")));
        };
        showBuild();
        recipe.insert("format", "scmixer.mixer.v2");
        recipe.insert("modelName", modelName);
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
        auto associate = buttons->addButton(requestModel ? tr("Enregistrer la maquette") : tr("Associer la maquette"),
                                            QDialogButtonBox::ActionRole);
        associate->setObjectName("associate-mixer-layout");
        auto import = actions->addAction(tr("Associer un build…"));
        import->setVisible(bool(requestModel));
        auto updateStatus = [=] {
            const auto error = compatibilityError();
            customize->setEnabled(!pending);
            associate->setEnabled(!pending && (requestModel ? surface != nullptr : error.isEmpty()) && !associated);
            save->setEnabled(!pending && error.isEmpty() && associated);
            copy->setEnabled(save->isEnabled());
            import->setEnabled(save->isEnabled());
            auto message = !error.isEmpty() ? error
                : associated                ? tr("Maquette associée à cette révision. Export disponible.")
                             : tr("Vérifiez les commandes et les constantes, puis enregistrez la maquette.");
            if (!settingsNotice.isEmpty())
                message += "\n" + settingsNotice;
            status->setStyleSheet({});
            status->setText(message);
        };
        auto errorMessage = [=](const QString &message) {
            status->setStyleSheet(errorStyle);
            status->setText(message);
            if (this->reportSettingsError)
                this->reportSettingsError(message);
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
            if (!associated || pending || !compatibilityError().isEmpty())
                return;
            if (!requestModel) {
                use(exportBytes());
                return;
            }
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
            if (pending || (requestModel ? !surface : !compatibilityError().isEmpty()))
                return;
            if (!requestModel) {
                associated = true;
                saveSettings(tr("Enregistrer l’association de la maquette"));
                updateStatus();
                return;
            }
            auto draft = revisions();
            draft.insert("layout", layoutOptions.toVariantMap());
            draft.insert("icon", QString::fromLatin1(icon.toBase64()));
            perform(ModelAction::Save, draft, tr("Enregistrement de la maquette…"), [=](const QJsonObject &value) {
                const auto revision = value["layoutRevision"].toString();
                if (value["revision"].toString() != modelRevision || revision.isEmpty()) {
                    errorMessage(tr("Le moteur n’a pas confirmé la révision enregistrée."));
                    return;
                }
                layoutRevision = revision;
                associated = true;
                if (!executable.isEmpty())
                    executable["current"] = executable["model"].toObject()["layoutRevision"].toString() == revision;
                showBuild();
                updateStatus();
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
                        executable = value;
                        showBuild();
                        status->setText(tr("Exécutable associé à cette révision du modèle."));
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
    QByteArray exportBytes() const
    {
        auto data = recipe;
        if (!layoutOptions.isEmpty())
            data.insert("layout", layoutOptions);
        if (!sourceVersion.isEmpty())
            data.insert("scmixerVersion", sourceVersion);
        if (!icon.isEmpty())
            data.insert("icon", QString::fromLatin1(icon.toBase64()));
        return QJsonDocument(data).toJson();
    }

    QString writeFile(const QString &path) const
    {
        const auto error = compatibilityError();
        if (!error.isEmpty())
            return error;
        if (!associated)
            return tr("Associez la maquette avant d’exporter.");
        if (requestModel)
            return tr("Utilisez l’export validé par le moteur.");
        return writeBytes(path, exportBytes());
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
