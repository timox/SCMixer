#pragma once
#include "MaquetteDocument.h"
#include "MaquettePalettes.h"

#include <QColorDialog>
#include <QComboBox>
#include <QDialog>
#include <QDialogButtonBox>
#include <QHeaderView>
#include <QLineEdit>
#include <QPushButton>
#include <QScrollArea>
#include <QSpinBox>
#include <QStackedWidget>
#include <QTreeWidget>
#include <QFormLayout>
#include <QInputDialog>
#include <QMessageBox>
// This is an editor of the existing MaquetteDocument, not a second model or
// a renderer. Candidate descriptors come from the public circuit API. All
// durable changes are submitted by MixerPreview to its existing API routes.
class MaquetteInstances : public QWidget
{
    MaquetteDocument &document;
    QObject *theme;
    QJsonArray candidates, selectedHost;
    QJsonObject graph;
    bool vst3, updating = false;
    bool hostAutomatic = false, hostPending = false;
    QStackedWidget *content;
    QWidget *startPage, *workPage;
    QTreeWidget *parameters, *elements;
    QComboBox *pages, *groups, *render;
    QSpinBox *columns;
    QVBoxLayout *gridArea;
    QPushButton *applyHost, *automaticHost, *add, *publish, *apply;
    QString selection;
    QStringList groupPath;
    int page = 0;
    QJsonObject parameter;
    QJsonArray hostDraft;
    using Change = std::function<void(QJsonObject &)>;
    static QJsonObject ref(const QJsonValue &value)
    {
        return {{"instanceId", value["instanceId"]}, {"parameterId", value["parameterId"]}};
    }
    static QString identity(const QJsonValue &value)
    {
        return QString::fromUtf8(
            QJsonDocument(QJsonArray{value["instanceId"], value["parameterId"]}).toJson(QJsonDocument::Compact));
    }
    QString instanceName(const QString &id) const
    {
        for (const QJsonValue lane : graph["lanes"].toArray()) {
            for (const QJsonValue band : lane["bands"].toArray())
                if (band["id"].toString() == id)
                    return band["name"].toString(id);
            for (const QJsonValue op : lane["ops"].toArray())
                if (op["id"].toString() == id)
                    return op["familyName"].toString(id) + " · " + lane["name"].toString() + " (" + id + ")";
        }
        return id;
    }
    static QJsonArray refs(const QJsonObject &publicInterface)
    {
        QJsonArray result;
        for (const QJsonValue item : publicInterface["parameters"].toArray())
            for (const QJsonValue target : item["targets"].toArray())
                result.append(ref(target));
        return result;
    }
    QJsonObject table() const
    {
        auto result = document.ui()["pages"][QString::number(page)].toObject();
        for (const auto &id : groupPath)
            result = result["elements"][id]["table"].toObject();
        return result;
    }
    static void editNested(QJsonObject &table, const QStringList &path, int level, const Change &edit)
    {
        if (level == path.size()) {
            edit(table);
            return;
        }
        auto elements = table["elements"].toObject();
        auto group = elements[path[level]].toObject();
        auto child = group["table"].toObject();
        editNested(child, path, level + 1, edit);
        group["table"] = child;
        elements[path[level]] = group;
        table["elements"] = elements;
    }
    void editTable(const Change &edit)
    {
        if (document.editUi([&](QJsonObject &ui) {
                auto tables = ui["pages"].toObject();
                auto root = tables[QString::number(page)].toObject();
                editNested(root, groupPath, 0, edit);
                tables[QString::number(page)] = root;
                ui["pages"] = tables;
            }))
            changed();
    }
    static void collectIds(const QJsonObject &table, QSet<QString> &ids)
    {
        const auto entries = table["elements"].toObject();
        for (const auto &key : entries.keys()) {
            ids.insert(key);
            if (entries[key]["kind"] == "group")
                collectIds(entries[key]["table"].toObject(), ids);
        }
    }
    QString nextId() const
    {
        QSet<QString> ids;
        for (const QJsonValue page : document.ui()["pages"].toObject())
            collectIds(page.toObject(), ids);
        for (int i = 1; i <= 999; ++i)
            if (!ids.contains("#" + QString::number(i)))
                return "#" + QString::number(i);
        return {};
    }
    static QRect placement(const QJsonObject &table, const QString &id)
    {
        const int columns = table["columns"].toInt(4);
        const int cell = table["cells"][id].toInt(0);
        return QRect(QPoint(cell % columns, cell / columns), Mixer::Table::spanOf(table["elements"][id].toObject()));
    }
    static bool fits(const QJsonObject &table, const QString &id, int cell, QSize size)
    {
        const int columns = table["columns"].toInt(4);
        if (cell < 0 || cell % columns + size.width() > columns
            || cell + (size.height() - 1) * columns + size.width() - 1 > 1023)
            return false;
        const QRect rect(QPoint(cell % columns, cell / columns), size);
        for (const auto &other : table["elements"].toObject().keys())
            if (other != id && placement(table, other).intersects(rect))
                return false;
        return true;
    }
    void place(QJsonObject element)
    {
        const auto id = nextId();
        auto here = table();
        int cell = 0;
        const auto size = Mixer::Table::spanOf(element);
        while (cell <= 1023 && !fits(here, id, cell, size))
            ++cell;
        if (id.isEmpty() || cell > 1023) {
            message(tr("La grille ne dispose plus de case libre."));
            return;
        }
        selection = id;
        editTable([&](QJsonObject &current) {
            auto entries = current["elements"].toObject(), cells = current["cells"].toObject();
            entries[id] = element;
            cells[id] = cell;
            current["elements"] = entries;
            current["cells"] = cells;
        });
    }
    void move(const QString &id, int cell)
    {
        if (id.isEmpty() || !table()["elements"].toObject().contains(id))
            return;
        if (!fits(table(), id, cell, placement(table(), id).size())) {
            message(tr("La case demandée est occupée ou hors de la grille."));
            return;
        }
        editTable([&](QJsonObject &current) {
            auto cells = current["cells"].toObject();
            cells[id] = cell;
            current["cells"] = cells;
        });
    }
    QString label(const QJsonObject &entry) const
    {
        if (entry.contains("label"))
            return entry["label"].toString();
        if (entry.contains("target"))
            for (const QJsonValue candidate : candidates)
                if (ref(candidate) == entry["target"].toObject())
                    return candidate["label"].toString();
        return entry["text"].toString(entry["kind"].toString());
    }
    void addGroups(QJsonObject table, QStringList path)
    {
        const auto entries = table["elements"].toObject();
        for (const auto &id : Mixer::Table::order(entries)) {
            const auto group = entries[id].toObject();
            if (group["kind"] != "group")
                continue;
            auto next = path;
            next << id;
            groups->addItem(QString(next.size() * 2, ' ') + label(group), next.join('/'));
            addGroups(group["table"].toObject(), next);
        }
    }
    void rebuildGrid()
    {
        while (auto *item = gridArea->takeAt(0)) {
            if (auto *widget = item->widget())
                widget->deleteLater();
            delete item;
        }
        const auto table = this->table();
        QList<MaquettePalettes::CellMap::Item> rows;
        const auto entries = table["elements"].toObject();
        for (const auto &id : Mixer::Table::order(entries))
            rows.append({id, label(entries[id].toObject()), placement(table, id), true, {}});
        const auto color = [&](const char *name) {
            return theme ? QColor(theme->property(name).toString()) : QColor{};
        };
        auto *grid = new MaquettePalettes::CellMap(
            rows, selection, table["columns"].toInt(4),
            {color("accent"), color("onAccent"), color("controlBorder"), color("bgSurface"), color("textPrimary"),
             color("accent"), color("textMuted")},
            {}, table["rowHeights"].toObject(), table["columnWidths"].toObject());
        grid->chosen = [this](int cell, const QString &occupant) {
            if (!occupant.isEmpty())
                select(occupant);
            else
                move(selection, cell);
        };
        grid->moved = [this](const QString &id, int cell) {
            move(id, cell);
        };
        gridArea->addWidget(grid);
    }
    void editSelected(const Change &edit)
    {
        if (selection.isEmpty())
            return;
        editTable([&](QJsonObject &table) {
            auto entries = table["elements"].toObject();
            auto entry = entries[selection].toObject();
            edit(entry);
            entries[selection] = entry;
            table["elements"] = entries;
        });
    }
    bool findElement(QJsonObject table, const QString &id, QStringList path, QStringList &found) const
    {
        const auto entries = table["elements"].toObject();
        if (entries.contains(id)) {
            found = path;
            return true;
        }
        for (const auto &key : entries.keys())
            if (entries[key]["kind"] == "group"
                && findElement(entries[key]["table"].toObject(), id, path + QStringList{key}, found))
                return true;
        return false;
    }

public:
    std::function<void()> changed;
    std::function<void()> editTheme;
    std::function<bool(QString, QString, QString)> openSheet;
    std::function<void(QString)> message;
    std::function<void(QString)> picked;
    std::function<void(int)> pageChanged;
    std::function<void(QJsonValue)> expose;
    std::function<void(QString, QString, QString)> publishPanel; // instance, elementId, name
    std::function<void(QString, int, int)> applyPanel; // instance, page, cell
    MaquetteInstances(MaquetteDocument &doc, QObject *look, QJsonObject model, QJsonObject publicInterface, bool host)
        : document(doc)
        , theme(look)
        , candidates(publicInterface["availableParameters"].toArray())
        , selectedHost(refs(publicInterface))
        , graph(std::move(model))
        , vst3(host)
        , hostAutomatic(publicInterface["exposureMode"] == "automatic")
        , hostDraft(selectedHost)
    {
        setObjectName("maquette-instance-studio");
        auto *outer = new QVBoxLayout(this);
        outer->setContentsMargins(0, 0, 0, 0);
        content = new QStackedWidget;
        outer->addWidget(content);
        startPage = new QWidget;
        auto *start = new QVBoxLayout(startPage);
        auto *button = new QPushButton(tr("Composer par instance"));
        button->setObjectName("maquette-explicit-start");
        button->setToolTip(
            tr("Créer une présentation explicite. Aucun panneau ni réglage DSP n’est ajouté automatiquement."));
        start->addWidget(button);
        start->setContentsMargins(0, 0, 0, 0);
        connect(button, &QPushButton::clicked, this, [this] {
            if (QMessageBox::question(this, tr("Composition explicite"),
                                      tr("Créer une nouvelle composition graphique ? Les placements précédents seront "
                                         "remplacés dans le brouillon, sans modifier le circuit."))
                != QMessageBox::Yes)
                return;
            document.edit([](QJsonObject &layout, QByteArray &) {
                const auto previous = layout["interface"].toObject();
                QJsonObject ui{{"presentationMode", "explicit"},
                               {"pages", QJsonObject{{"0", QJsonObject{{"columns", 4}}}}}};
                // Only placements are replaced. An explicitly configured
                // controller map and global theme remain intact.
                for (const char *key : {"theme", "control", "knob", "fader", "switch", "scale", "labelSize",
                                        "labelPlace", "names", "sheets"})
                    if (previous.contains(key))
                        ui[key] = previous[key];
                layout = {{"interface", ui}};
            });
            page = 0;
            groupPath.clear();
            selection.clear();
            changed();
        });
        content->addWidget(startPage);
        workPage = new QWidget;
        auto *work = new QVBoxLayout(workPage);
        work->setContentsMargins(0, 0, 0, 0);
        auto *heading = new QLabel(tr("Exposition des paramètres"));
        heading->setProperty("strong", true);
        work->addWidget(heading);
        parameters = new QTreeWidget;
        parameters->setObjectName("maquette-instance-parameters");
        parameters->setHeaderLabels({tr("Paramètre"), tr("Valeur"), tr("Domaine"), tr("Widgets"), tr("Hôte VST3")});
        parameters->setColumnHidden(4, !vst3);
        parameters->header()->setSectionResizeMode(0, QHeaderView::Stretch);
        work->addWidget(parameters, 2);
        applyHost = new QPushButton(tr("Appliquer une sélection hôte personnalisée"));
        applyHost->setObjectName("maquette-public-interface-save");
        applyHost->setVisible(vst3);
        work->addWidget(applyHost);
        automaticHost = new QPushButton(tr("Rétablir l’exposition automatique des widgets"));
        automaticHost->setObjectName("maquette-public-interface-automatic");
        automaticHost->setVisible(vst3);
        work->addWidget(automaticHost);
        connect(automaticHost, &QPushButton::clicked, this, [this] {
            if (expose)
                expose(QJsonValue::Null);
        });
        connect(applyHost, &QPushButton::clicked, this, [this] {
            if (expose)
                expose(hostDraft);
        });
        connect(parameters, &QTreeWidget::currentItemChanged, this, [this](QTreeWidgetItem *item) {
            if (updating)
                return;
            parameter = item ? QJsonObject::fromVariantMap(item->data(0, Qt::UserRole).toMap()) : QJsonObject{};
            add->setEnabled(!parameter.isEmpty());
            render->clear();
            if (parameter.isEmpty())
                return;
            if (parameter["type"] == "boolean")
                render->addItem(tr("Interrupteur"), "switch");
            else {
                render->addItem(tr("Potentiomètre"), "knob");
                render->addItem(tr("Fader"), "fader");
            }
        });
        connect(parameters, &QTreeWidget::itemChanged, this, [this](QTreeWidgetItem *item, int column) {
            if (updating || column != 4 || !vst3)
                return;
            const auto target = ref(QJsonObject::fromVariantMap(item->data(0, Qt::UserRole).toMap()));
            if (target["instanceId"].toString().isEmpty())
                return;
            QJsonArray next;
            for (const QJsonValue entry : hostDraft)
                if (entry.toObject() != target)
                    next.append(entry);
            if (item->checkState(4) == Qt::Checked)
                next.append(target);
            hostDraft = next;
            applyHost->setEnabled(hostAutomatic || hostDraft != selectedHost);
        });
        auto *row = new QHBoxLayout;
        render = new QComboBox;
        add = new QPushButton(tr("Ajouter le widget"));
        add->setObjectName("maquette-instance-widget-add");
        add->setEnabled(false);
        row->addWidget(render);
        row->addWidget(add);
        auto *sheet = new QPushButton(tr("Fiche"));
        sheet->setObjectName("maquette-instance-sheet");
        connect(sheet, &QPushButton::clicked, this, [this] {
            if (parameter.isEmpty()) {
                message(tr("Sélectionnez le réglage dont vous voulez consulter la fiche."));
                return;
            }
            const auto instance = parameter["instanceId"].toString();
            const auto field = parameter["parameterId"].toString();
            for (const QJsonValue lane : graph["lanes"].toArray())
                for (const QJsonValue op : lane["ops"].toArray())
                    if (op["id"].toString() == instance) {
                        const auto ref = op["sheet"].toObject();
                        if (!ref.isEmpty() && openSheet
                            && openSheet(ref["scope"].toString(), ref["stage"].toString(),
                                         field == "@bypass" ? QString() : field))
                            return;
                    }
            message(tr("Fiche de ce réglage indisponible."));
        });
        row->addWidget(sheet);
        work->addLayout(row);
        connect(add, &QPushButton::clicked, this, [this] {
            if (!parameter.isEmpty())
                place({{"kind", "control"}, {"target", ref(parameter)}, {"render", render->currentData().toString()}});
        });
        auto *navigation = new QHBoxLayout;
        pages = new QComboBox;
        groups = new QComboBox;
        auto *pageAdd = new QPushButton("+");
        auto *pageMenu = new QPushButton(tr("Page…"));
        connect(pageMenu, &QPushButton::clicked, this, [this] {
            if (!page) {
                message(tr("La page principale ne peut pas être supprimée ou renommée."));
                return;
            }
            const auto operation = QMessageBox::question(
                this, tr("Page"), tr("Renommer cette page ? Non : supprimer ses widgets après confirmation."),
                QMessageBox::Yes | QMessageBox::No | QMessageBox::Cancel);
            if (operation == QMessageBox::Yes) {
                bool ok = false;
                const auto name = QInputDialog::getText(this, tr("Renommer"), tr("Nom"), QLineEdit::Normal,
                                                        document.tabs().value(page - 1), &ok);
                if (ok) {
                    const auto error = document.renameTab(page - 1, name);
                    if (!error.isEmpty())
                        message(error);
                    else
                        changed();
                }
            } else if (operation == QMessageBox::No
                       && QMessageBox::question(
                              this, tr("Supprimer cette page"),
                              tr("Supprimer cette page et tous ses éléments graphiques ? Le circuit reste intact."))
                           == QMessageBox::Yes) {
                if (document.removeTab(page - 1)) {
                    page = 0;
                    groupPath.clear();
                    selection.clear();
                    changed();
                    pageChanged(page);
                }
            }
        });
        pageAdd->setAccessibleName(tr("Ajouter une page"));
        navigation->addWidget(pages, 1);
        navigation->addWidget(pageAdd);
        navigation->addWidget(pageMenu);
        navigation->addWidget(groups, 1);
        work->addLayout(navigation);
        connect(pageAdd, &QPushButton::clicked, this, [this] {
            bool ok = false;
            const auto name
                = QInputDialog::getText(this, tr("Nouvelle page"), tr("Nom"), QLineEdit::Normal, {}, &ok).trimmed();
            if (!ok || name.isEmpty())
                return;
            if (document.tabs().size() >= MaquetteDocument::maxTabs || name.size() > 24
                || document.tabs().contains(name)) {
                message(tr("Nom ou nombre de pages invalide."));
                return;
            }
            document.editUi([&](QJsonObject &ui) {
                auto tabs = ui["tabs"].toArray();
                auto tables = ui["pages"].toObject();
                tabs << name;
                page = tabs.size();
                tables[QString::number(page)] = QJsonObject{{"columns", 4}};
                ui["tabs"] = tabs;
                ui["pages"] = tables;
            });
            groupPath.clear();
            selection.clear();
            changed();
            pageChanged(page);
        });
        connect(pages, qOverload<int>(&QComboBox::currentIndexChanged), this, [this](int index) {
            if (!updating && index >= 0) {
                page = index;
                groupPath.clear();
                selection.clear();
                refresh();
                pageChanged(page);
            }
        });
        connect(groups, qOverload<int>(&QComboBox::currentIndexChanged), this, [this](int) {
            if (!updating) {
                groupPath = groups->currentData().toString().split('/', Qt::SkipEmptyParts);
                selection.clear();
                refresh();
            }
        });
        auto *tools = new QHBoxLayout;
        auto *group = new QPushButton(tr("Groupe"));
        auto *text = new QPushButton(tr("Étiquette"));
        auto *pad = new QPushButton(tr("XY"));
        auto *measure = new QPushButton(tr("Mesure"));
        auto *file = new QPushButton(tr("Lecteur fichier"), workPage);
        file->setObjectName("maquette-instance-file-add");
        file->setVisible(!vst3);
        auto *appearance = new QPushButton(tr("Thème"));
        connect(appearance, &QPushButton::clicked, this, [this] {
            if (editTheme)
                editTheme();
        });
        columns = new QSpinBox;
        columns->setRange(1, 24);
        columns->setPrefix(tr("Colonnes "));
        tools->addWidget(group);
        tools->addWidget(text);
        tools->addWidget(pad);
        tools->addWidget(measure);
        tools->addWidget(file);
        tools->addWidget(appearance);
        tools->addWidget(columns);
        work->addLayout(tools);
        connect(group, &QPushButton::clicked, this, [this] {
            bool ok = false;
            const auto name
                = QInputDialog::getText(this, tr("Groupe"), tr("Titre"), QLineEdit::Normal, {}, &ok).trimmed();
            if (!ok || name.isEmpty())
                return;
            QJsonObject value{{"kind", "group"}, {"label", name}, {"table", QJsonObject{{"columns", 2}}}};
            if (!parameter.isEmpty()
                && QMessageBox::question(
                       this, tr("Panneau local"),
                       tr("Associer ce panneau à l’instance sélectionnée pour permettre sa publication ?"))
                    == QMessageBox::Yes)
                value["instanceId"] = parameter["instanceId"];
            place(value);
        });
        connect(text, &QPushButton::clicked, this, [this] {
            bool ok = false;
            const auto value
                = QInputDialog::getText(this, tr("Étiquette"), tr("Texte"), QLineEdit::Normal, {}, &ok).trimmed();
            if (ok && !value.isEmpty())
                place({{"text", value}});
        });
        connect(pad, &QPushButton::clicked, this, [this] {
            if (parameter.isEmpty() || parameter["type"] != "number") {
                message(tr("Sélectionnez le réglage numérique de l’axe X."));
                return;
            }
            QStringList labels;
            QJsonArray targets;
            for (const QJsonValue candidate : candidates) {
                if (candidate["type"] == "number" && ref(candidate) != ref(parameter)) {
                    labels << instanceName(candidate["instanceId"].toString()) + " · " + candidate["label"].toString()
                            + " (" + candidate["parameterId"].toString() + ")";
                    targets.append(ref(candidate));
                }
            }
            bool ok = false;
            const auto chosen
                = QInputDialog::getItem(this, tr("Surface XY"), tr("Réglage de l’axe Y"), labels, 0, false, &ok);
            const int index = labels.indexOf(chosen);
            if (ok && index >= 0)
                place({{"kind", "pad"},
                       {"xTarget", ref(parameter)},
                       {"yTarget", targets.at(index)},
                       {"span", QJsonArray{2, 2}}});
        });
        connect(file, &QPushButton::clicked, this, [this] {
            QStringList labels;
            QJsonArray targets;
            QSet<QString> placed;
            const auto readerIdentity = [](const QJsonValue &lane, const QJsonValue &op) {
                return QString::fromUtf8(QJsonDocument(QJsonArray{lane, op}).toJson(QJsonDocument::Compact));
            };
            std::function<void(const QJsonObject &)> visit = [&](const QJsonObject &table) {
                for (const QJsonValue item : table["elements"].toObject()) {
                    if (item["kind"] == "group")
                        visit(item["table"].toObject());
                    if (item["kind"] == "file-player")
                        placed.insert(readerIdentity(item["laneId"], item["opId"]));
                    if (item["kind"] == "link-player")
                        for (const QJsonValue lane : graph["lanes"].toArray())
                            if (lane["id"] == item["laneId"])
                                placed.insert(readerIdentity(lane["id"], lane["sourceId"].toString() + "#file"));
                }
            };
            for (const QJsonValue page : document.ui()["pages"].toObject())
                visit(page.toObject());
            // The API's portable graph owns the reader identity, including source readers.
            for (const QJsonValue lane : graph["lanes"].toArray())
                for (const QJsonValue op : lane["ops"].toArray())
                    if (op["kind"] == "laneFile" && !placed.contains(readerIdentity(lane["id"], op["id"]))) {
                        labels << lane["name"].toString() + " · " + op["id"].toString();
                        targets.append(
                            QJsonObject{{"kind", "file-player"}, {"laneId", lane["id"]}, {"opId", op["id"]}});
                    }
            if (labels.isEmpty()) {
                message(tr("Aucun lecteur fichier disponible à placer."));
                return;
            }
            bool ok = false;
            const auto chosen
                = QInputDialog::getItem(this, tr("Lecteur fichier"), tr("Lecteur existant"), labels, 0, false, &ok);
            const int index = labels.indexOf(chosen);
            if (ok && index >= 0)
                place(targets.at(index).toObject());
        });
        connect(measure, &QPushButton::clicked, this, [this] {
            QStringList laneNames;
            const auto lanes = graph["lanes"].toArray();
            for (const QJsonValue lane : lanes)
                laneNames << lane["name"].toString() + " (" + lane["id"].toString() + ")";
            bool ok = false;
            const auto chosen = QInputDialog::getItem(this, tr("Mesure"), tr("Couloir"), laneNames, 0, false, &ok);
            const int index = laneNames.indexOf(chosen);
            if (!ok || index < 0)
                return;
            const auto lane = lanes.at(index).toObject();
            QStringList names{tr("Fin de couloir")}, points{"end"};
            if (lane["kind"] != "source" || graph.contains("host")) {
                names << tr("Entrée de couloir");
                points << Mixer::pointId(lane, 256);
            }
            for (const QJsonValue band : lane["bands"].toArray()) {
                names << tr("Entrée · %1").arg(band["name"].toString());
                points << Mixer::pointId(lane, 256 + band["bus"].toInt());
            }
            const auto operations = lane["ops"].toArray();
            for (int i = 0; i < operations.size(); ++i)
                if (Mixer::measurable(operations.at(i))) {
                    names << operations.at(i)["familyName"].toString(operations.at(i)["kind"].toString()) + " ("
                            + operations.at(i)["id"].toString() + ")";
                    points << Mixer::pointId(lane, i);
                }
            const auto point = QInputDialog::getItem(this, tr("Mesure"), tr("Point"), names, 0, false, &ok);
            const int at = names.indexOf(point);
            if (!ok || at < 0)
                return;
            const QStringList kinds{tr("Vumètre"), tr("Spectrogramme")};
            const auto kind = QInputDialog::getItem(this, tr("Mesure"), tr("Affichage"), kinds, 0, false, &ok);
            if (ok)
                place({{"kind", kind == kinds.first() ? "meter" : "spectrogram"},
                       {"laneId", lane["id"]},
                       {"at", points.at(at)}});
        });
        connect(columns, qOverload<int>(&QSpinBox::valueChanged), this, [this](int count) {
            if (updating)
                return;
            auto next = table();
            next["columns"] = count;
            const auto cells = next["cells"].toObject(), entries = next["elements"].toObject();
            for (const auto &id : entries.keys())
                if (!fits(next, id, cells[id].toInt(), Mixer::Table::spanOf(entries[id].toObject()))) {
                    message(tr("La nouvelle grille déplacerait ou superposerait des éléments."));
                    refresh();
                    return;
                }
            editTable([&](QJsonObject &table) { table["columns"] = count; });
        });
        elements = new QTreeWidget;
        elements->setObjectName("maquette-instance-elements");
        elements->setHeaderLabels({tr("Élément"), tr("Type"), tr("Case")});
        work->addWidget(elements, 1);
        connect(elements, &QTreeWidget::currentItemChanged, this, [this](QTreeWidgetItem *item) {
            if (!updating && item)
                select(item->data(0, Qt::UserRole).toString());
        });
        auto *gridBody = new QWidget;
        gridArea = new QVBoxLayout(gridBody);
        gridArea->setContentsMargins(0, 0, 0, 0);
        auto *scroll = new QScrollArea;
        scroll->setWidgetResizable(true);
        scroll->setWidget(gridBody);
        work->addWidget(scroll, 1);
        auto *inspector = new QHBoxLayout;
        auto *rename = new QPushButton(tr("Propriétés"));
        auto *remove = new QPushButton(tr("Retirer"));
        inspector->addWidget(rename);
        inspector->addWidget(remove);
        work->addLayout(inspector);
        connect(rename, &QPushButton::clicked, this, [this] {
            const auto current = table()["elements"][selection].toObject();
            if (current.isEmpty())
                return;
            auto *dialog = new QDialog(this);
            dialog->setAttribute(Qt::WA_DeleteOnClose);
            dialog->setWindowTitle(tr("Propriétés de l’élément"));
            auto *form = new QFormLayout(dialog);
            auto *name = new QLineEdit(label(current));
            const auto kind = current["kind"].toString();
            const bool named = kind.isEmpty() || kind == "pad" || kind == "control" || kind == "group";
            if (named)
                form->addRow(tr("Libellé"), name);
            else
                name->hide();
            auto *color = new QPushButton(tr("Accent du thème"));
            if (kind == "group") {
                color->setText(current["color"].toString(tr("Accent du thème")));
                form->addRow(tr("Accent"), color);
                connect(color, &QPushButton::clicked, dialog, [color, this] {
                    const auto hue = QColorDialog::getColor(QColor(color->text()), this);
                    if (hue.isValid())
                        color->setText(hue.name());
                });
            } else
                color->hide();
            auto *width = new QSpinBox, *height = new QSpinBox;
            width->setRange(1, 24);
            height->setRange(1, 8);
            const auto size = Mixer::Table::spanOf(current);
            width->setValue(size.width());
            height->setValue(size.height());
            form->addRow(tr("Largeur (cases)"), width);
            form->addRow(tr("Hauteur (cases)"), height);
            auto *shape = new QComboBox;
            if (current["kind"] == "control" && shapes) {
                shape->addItem(tr("Par défaut"), "");
                for (const auto &one : shapes(current["render"].toString()))
                    shape->addItem(one.second, one.first);
                shape->setCurrentIndex(std::max(0, shape->findData(current["shape"].toString())));
                form->addRow(tr("Forme"), shape);
            }
            auto *buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
            form->addRow(buttons);
            connect(buttons, &QDialogButtonBox::rejected, dialog, &QDialog::reject);
            connect(buttons, &QDialogButtonBox::accepted, dialog,
                    [this, dialog, name, width, height, shape, current, color, named] {
                        QSize size(width->value(), height->value());
                        if ((named && name->text().trimmed().isEmpty())
                            || !fits(table(), selection, table()["cells"][selection].toInt(), size)) {
                            message(tr("Libellé ou dimensions incompatibles avec la grille."));
                            return;
                        }
                        editSelected([&](QJsonObject &entry) {
                            const auto kind = current["kind"].toString();
                            if (named)
                                entry[kind.isEmpty() || kind == "pad" ? "text" : "label"] = name->text().trimmed();
                            if (kind == "group" && QColor(color->text()).isValid())
                                entry["color"] = color->text();
                            entry["span"] = QJsonArray{size.width(), size.height()};
                            if (shape->count()) {
                                const auto value = shape->currentData().toString();
                                if (value.isEmpty())
                                    entry.remove("shape");
                                else
                                    entry["shape"] = value;
                            }
                        });
                        dialog->accept();
                    });
            dialog->open();
        });
        connect(remove, &QPushButton::clicked, this, [this] {
            if (selection.isEmpty())
                return;
            const auto id = std::exchange(selection, {});
            editTable([&](QJsonObject &table) {
                auto entries = table["elements"].toObject(), cells = table["cells"].toObject();
                entries.remove(id);
                cells.remove(id);
                table["elements"] = entries;
                table["cells"] = cells;
            });
        });
        auto *library = new QHBoxLayout;
        publish = new QPushButton(tr("Publier le panneau"));
        apply = new QPushButton(tr("Insérer un panneau"));
        library->addWidget(publish);
        library->addWidget(apply);
        work->addLayout(library);
        connect(publish, &QPushButton::clicked, this, [this] {
            const auto entry = table()["elements"][selection].toObject();
            const auto instance = entry["instanceId"].toString();
            if (!publishPanel || instance.isEmpty() || entry["kind"] != "group") {
                message(tr("Sélectionnez un panneau local à une instance."));
                return;
            }
            publishPanel(instance, selection, label(entry));
        });
        connect(apply, &QPushButton::clicked, this, [this] {
            if (!applyPanel || parameter.isEmpty() || !groupPath.isEmpty()) {
                message(tr("Sélectionnez une instance et une page, hors d’un groupe."));
                return;
            }
            int cell = 0;
            while (cell <= 1023 && !fits(table(), {}, cell, QSize(1, 1)))
                ++cell;
            if (cell > 1023) {
                message(tr("La grille ne dispose plus de case libre."));
                return;
            }
            applyPanel(parameter["instanceId"].toString(), page, cell);
        });
        content->addWidget(workPage);
    }
    std::function<QList<std::pair<QString, QString>>(QString)> shapes;
    bool explicitMode() const { return document.ui()["presentationMode"] == "explicit"; }
    void setHostPending(bool pending)
    {
        hostPending = pending;
        parameters->setEnabled(!pending);
        applyHost->setEnabled(!pending && (hostAutomatic || hostDraft != selectedHost));
        automaticHost->setEnabled(!pending && !hostAutomatic);
    }
    void setHostInterface(const QJsonObject &publicInterface, bool committed = false)
    {
        const bool dirty = hostDraft != selectedHost;
        selectedHost = refs(publicInterface);
        if (committed || !dirty)
            hostDraft = selectedHost;
        hostAutomatic = publicInterface["exposureMode"] == "automatic";
        refresh();
    }
    void select(const QString &id)
    {
        QStringList found;
        const auto all = document.ui()["pages"].toObject();
        for (const auto &key : all.keys())
            if (findElement(all[key].toObject(), id, {}, found)) {
                page = key.toInt();
                groupPath = found;
                selection = id;
                refresh();
                if (picked)
                    picked(id);
                if (pageChanged)
                    pageChanged(page);
                return;
            }
    }
    void selectPage(int index)
    {
        if (index >= 0 && index <= document.tabs().size() && index != page) {
            page = index;
            groupPath.clear();
            selection.clear();
            refresh();
        }
    }
    int currentPage() const { return page; }
    void refresh()
    {
        content->setCurrentWidget(explicitMode() ? workPage : startPage);
        if (!explicitMode())
            return;
        updating = true;
        pages->clear();
        pages->addItem(tr("Principal"));
        for (const auto &name : document.tabs())
            pages->addItem(name);
        page = std::clamp(page, 0, int(document.tabs().size()));
        pages->setCurrentIndex(page);
        groups->clear();
        groups->addItem(tr("Page"), "");
        addGroups(document.ui()["pages"][QString::number(page)].toObject(), {});
        int group = groups->findData(groupPath.join('/'));
        if (group < 0) {
            groupPath.clear();
            group = 0;
        }
        groups->setCurrentIndex(group);
        const auto current = table();
        QHash<QString, int> widgetCounts;
        std::function<void(const QJsonObject &)> visit = [&](const QJsonObject &table) {
            for (const QJsonValue entry : table["elements"].toObject()) {
                for (const auto *key : {"target", "xTarget", "yTarget"})
                    if (entry[key].isObject())
                        ++widgetCounts[identity(entry[key])];
                if (entry["kind"] == "group")
                    visit(entry["table"].toObject());
            }
        };
        for (const QJsonValue table : document.ui()["pages"].toObject())
            visit(table.toObject());
        columns->setValue(current["columns"].toInt(4));
        parameters->clear();
        QHash<QString, QTreeWidgetItem *> instances;
        QTreeWidgetItem *selectedItem = nullptr;
        QSet<QString> chosen;
        for (const QJsonValue target : hostDraft)
            chosen.insert(identity(target));
        for (const QJsonValue candidate : candidates) {
            const auto id = candidate["instanceId"].toString();
            auto *parent = instances.value(id);
            if (!parent) {
                parent = new QTreeWidgetItem(parameters, QStringList{instanceName(id)});
                parent->setToolTip(0, id);
                instances.insert(id, parent);
            }
            const auto value = candidate["value"].toVariant().toString();
            const auto domain = candidate["type"] == "boolean" ? tr("Booléen")
                                                               : QString("%1 … %2 %3")
                                                                     .arg(candidate["min"].toDouble())
                                                                     .arg(candidate["max"].toDouble())
                                                                     .arg(candidate["unit"].toString());
            auto *row
                = new QTreeWidgetItem(parent,
                                      QStringList{candidate["label"].toString(), value, domain,
                                                  QString::number(widgetCounts.value(identity(candidate))), QString()});
            row->setData(0, Qt::UserRole, candidate.toObject().toVariantMap());
            row->setToolTip(0, candidate["parameterId"].toString());
            if (vst3)
                row->setCheckState(4, chosen.contains(identity(candidate)) ? Qt::Checked : Qt::Unchecked);
            if (ref(candidate) == ref(parameter))
                selectedItem = row;
        }
        parameters->expandAll();
        if (selectedItem)
            parameters->setCurrentItem(selectedItem);
        applyHost->setEnabled(!hostPending && (hostAutomatic || hostDraft != selectedHost));
        automaticHost->setEnabled(!hostPending && !hostAutomatic);
        elements->clear();
        const auto entries = current["elements"].toObject();
        for (const auto &id : Mixer::Table::order(entries)) {
            auto *row = new QTreeWidgetItem(elements,
                                            {label(entries[id].toObject()), entries[id]["kind"].toString("texte"),
                                             QString::number(current["cells"][id].toInt() + 1)});
            row->setData(0, Qt::UserRole, id);
            if (id == selection)
                elements->setCurrentItem(row);
        }
        rebuildGrid();
        updating = false;
    }
};
