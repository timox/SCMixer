#pragma once
#include "MaquetteDocument.h"
#include "MaquettePalettes.h"
#include "MaquetteValues.h"
#include <QColorDialog>

// Editor of a portable maquette: structure and properties on the left, the surface of the compiled console on the
// right. One pick is shared by both sides. The document is the only state that is saved.
class MaquetteEditor : public QWidget
{
public:
    using Pick = MaquettePick;
    struct Setup
    {
        QObject *theme = nullptr;
        QJsonObject graph, eqContract;
        QString modelName, sourceVersion;
        std::function<bool(QString, QString, QString)> openSheet;
    };
    MaquetteDocument document;
    // The document changed (edit, undo, load) or its measured size did.
    std::function<void()> changed;
    std::function<void(const QString &)> message;
    std::function<void()> adoptRequested;

private:
    // Paints the pick and the hover in the structure, as the overlay does on the surface.
    class Marker : public QStyledItemDelegate
    {
        void paint(QPainter *p, const QStyleOptionViewItem &option, const QModelIndex &index) const override
        {
            auto plain = option;
            plain.state &= ~(QStyle::State_Selected | QStyle::State_HasFocus | QStyle::State_MouseOver);
            QStyledItemDelegate::paint(p, plain, index);
        }

    public:
        using QStyledItemDelegate::QStyledItemDelegate;
        QSize sizeHint(const QStyleOptionViewItem &option, const QModelIndex &index) const override
        {
            auto size = QStyledItemDelegate::sizeHint(option, index);
            size.setHeight(std::max(size.height(), option.fontMetrics.height() + 10));
            return size;
        }
    };
    class Tree : public QTreeWidget
    {
        void drawRow(QPainter *p, const QStyleOptionViewItem &option, const QModelIndex &index) const override
        {
            QTreeWidget::drawRow(p, option, index);
            const auto part = partOf(itemFromIndex(index));
            const bool chosen = part.kind != Pick::None && part == pick;
            if (!chosen && (part.kind == Pick::None || part != hover))
                return;
            p->save();
            p->setRenderHint(QPainter::Antialiasing);
            p->setBrush(Qt::NoBrush);
            p->setPen(QPen(accentOf(part), 2, chosen ? Qt::SolidLine : Qt::DashLine));
            p->drawRoundedRect(QRectF(option.rect).adjusted(1, 1, -1, -1), 4, 4);
            p->restore();
        }
        void leaveEvent(QEvent *event) override
        {
            QTreeWidget::leaveEvent(event);
            if (left)
                left();
        }

    public:
        Pick pick, hover;
        std::function<QColor(const Pick &)> accentOf;
        std::function<void()> left;
        static Pick partOf(const QTreeWidgetItem *item)
        {
            return item
                ? Pick{Pick::Kind(item->data(0, Qt::UserRole).toInt()), item->data(0, Qt::UserRole + 1).toString()}
                : Pick{};
        }
        static void setPart(QTreeWidgetItem *item, const Pick &part)
        {
            item->setData(0, Qt::UserRole, int(part.kind));
            item->setData(0, Qt::UserRole + 1, part.id);
        }
        QTreeWidgetItem *find(const Pick &part) const
        {
            for (QTreeWidgetItemIterator it(const_cast<Tree *>(this)); *it; ++it)
                if (partOf(*it) == part)
                    return *it;
            return nullptr;
        }
    };

    // Window of the detached surface. Closing it puts the surface back in the editor.
    class SurfaceWindow : public QWidget
    {
        void closeEvent(QCloseEvent *event) override
        {
            event->ignore();
            closing();
        }

    public:
        std::function<void()> closing;
    };

    Setup setup;
    // Graph of the model with the values chosen for the frozen settings, and the values it was drawn with.
    QJsonObject effective, drawnValues;
    Mixer::Colors colors;
    Mixer::ValueStore values;
    Mixer::Surface *surface_ = nullptr;
    QWidget *host, *surfacePage;
    SurfaceWindow *detached = nullptr;
    QByteArray detachedPlace;
    QStackedWidget *views;
    MaquetteOverlay *overlay;
    Tree *structure, *table;
    QScrollArea *properties;
    QLineEdit *filter;
    QButtonGroup *states;
    QPushButton *freezeAll, *showAll, *unfoldAll;
    QToolButton *newTab = nullptr;
    QTimer redraw, measure;
    Pick pick{Pick::All, {}};
    bool editing = true, freshProperties = true, syncing = false, revealing = false;
    QSet<int> unfolded{0};
    QSize needed, room;
    QMap<QString, bool> openGroups;

    static const QList<std::pair<QString, QString>> &knobShapes()
    {
        static const QList<std::pair<QString, QString>> shapes{
            {"classic", tr("Classique")}, {"blade", tr("Lame")},      {"machined", tr("Machine")},
            {"halo", tr("Halo")},         {"slider", tr("Réglette")}, {"column", tr("Colonne")},
            {"drag", tr("À glisser")},    {"arc", tr("Grand arc")},   {"dots", tr("Points")},
            {"needle", tr("Aiguille")}};
        return shapes;
    }
    static const QList<std::pair<QString, QString>> &faderShapes()
    {
        static const QList<std::pair<QString, QString>> shapes{{"classic", tr("Classique")},
                                                               {"wide", tr("Large gradué")},
                                                               {"bars", tr("Barre")},
                                                               {"slim", tr("Fin")},
                                                               {"led", tr("LED")}};
        return shapes;
    }
    QString role(const char *name) const { return setup.theme->property(name).toString(); }
    int sources() const { return document.strips(); }
    QHash<int, int> sourceByLane() const
    {
        QHash<int, int> ranks;
        const auto lanes = setup.graph["lanes"].toArray();
        for (int i = 0; i < lanes.size(); ++i)
            if (lanes.at(i)["kind"] == "source")
                ranks.insert(i, int(ranks.size()));
        return ranks;
    }
    QString familyIdOf(const Pick &part) const
    {
        if (part.kind == Pick::Family)
            return part.id;
        const auto *family = part.kind == Pick::Setting ? document.familyOf(part.id) : nullptr;
        return family ? family->id : QString();
    }
    QColor accentOf(const Pick &part) const
    {
        const auto chosen = document.style(familyIdOf(part))["color"].toString();
        return QColor::isValidColorName(chosen) ? QColor::fromString(chosen) : colors.accent;
    }
    QString scopeOf(const QString &family) const
    {
        return family.startsWith("output.") ? tr("S’applique à toutes les sorties.")
                                            : tr("S’applique à toutes les tranches qui portent ce traitement.");
    }

    // Every edit goes through the document, then a single redraw gathers what happened in the same event.
    void refresh(bool rebuildProperties = true)
    {
        freshProperties |= rebuildProperties;
        redraw.start(0);
        if (changed)
            changed();
    }
    // A value being turned shows at once in the lists; the surface follows when the hand pauses.
    void refreshValue(const QString &key)
    {
        effective = MaquetteValues::applied(setup.graph, document.values());
        const bool before = std::exchange(syncing, true);
        for (auto *tree : {structure, table})
            if (auto *row = tree->find({Pick::Setting, key}))
                row->setText(1, Mixer::Surface::savedText(effective["lanes"].toArray(), key));
        syncing = before;
        redraw.start(150);
        if (changed)
            changed();
    }
    // The values being tried follow those of the maquette when these change.
    void applyValues()
    {
        const auto wanted = document.values();
        effective = MaquetteValues::applied(setup.graph, wanted);
        const auto keys = drawnValues.keys() + wanted.keys();
        for (const auto &key : keys)
            if (drawnValues[key] != wanted[key])
                for (const auto &place : MaquetteValues::placesOf(effective, key))
                    if (auto *atomic = values.bind(place.key))
                        *atomic = Mixer::graphValue(effective, place.key);
        drawnValues = wanted;
    }
    void sync()
    {
        applyValues();
        rebuildSurface();
        fillStructure();
        if (views->currentIndex() == 1)
            fillTable();
        if (std::exchange(freshProperties, false))
            fillProperties();
        measure.start();
    }

    // ---- Surface
    Mixer::Options surfaceOptions() const
    {
        Mixer::Options options;
        options.theme = setup.theme;
        options.layout = document.layout();
        options.graph = effective;
        options.modelName = setup.modelName;
        options.sourceVersion = setup.sourceVersion;
        options.eqContract = setup.eqContract;
        return options;
    }
    void rebuildSurface()
    {
        const int tab = surface_ ? surface_->tabWidget()->currentIndex() : 0;
        const auto page = surface_ && surface_->tabWidget()->currentWidget()
            ? surface_->tabWidget()->currentWidget()->objectName()
            : QString();
        // Custom pages are named by position: after a tab was added or removed, its name finds it again.
        const auto drawn = std::exchange(drawnTabs, document.tabs());
        auto renamed = [&](const QString &object) {
            const int at = object.startsWith("mixer-tab-") ? object.mid(10).toInt() : 0;
            if (!at || drawn.size() == drawnTabs.size())
                return object;
            const int next = int(drawnTabs.indexOf(drawn.value(at - 1)));
            return next < 0 ? QString() : QString("mixer-tab-%1").arg(next + 1);
        };
        const auto wantedPage = renamed(page);
        QHash<QString, QPoint> offsets;
        if (surface_)
            for (auto *area : surface_->findChildren<QScrollArea *>())
                if (!area->objectName().isEmpty())
                    offsets.insert(renamed(area->objectName()),
                                   {area->horizontalScrollBar()->value(), area->verticalScrollBar()->value()});
        const int equalizer = surface_ ? surface_->shownEqualizer() : -1;
        delete surface_;
        auto options = surfaceOptions();
        // The values being tried live in the editor: a redrawn surface finds them again.
        options.keepValues = true;
        options.bind = [this](const QString &key) {
            return values.bind(key);
        };
        options.help = [this](const QString &scope, const QString &stage, const QString &field) {
            if (!setup.openSheet(scope, stage, field) && message)
                message(tr("Fiche « %1 » indisponible. Vérifiez la connexion au moteur.").arg(stage));
        };
        options.frozen = [this](const QString &, const QStringList &keys) {
            QStringList names;
            for (const auto &key : keys)
                names << document.nameOf(key);
            return new FrozenChips(keys, names, colors.muted, colors.muted);
        };
        surface_ = new Mixer::Surface([] {}, options);
        nameStrips(surface_);
        fold();
        auto *tabs = surface_->tabWidget();
        newTab = new QToolButton;
        newTab->setObjectName("maquette-new-tab");
        newTab->setText("+");
        newTab->setAccessibleName(tr("Ajouter un onglet"));
        newTab->setToolTip(tr("Ajouter un onglet, ou y déposer un traitement (%1 au plus)").arg(document.maxTabs));
        newTab->setEnabled(document.tabs().size() < document.maxTabs);
        newTab->setAcceptDrops(true);
        newTab->installEventFilter(this);
        connect(newTab, &QToolButton::clicked, this, [this] {
            if (document.addTab()) {
                refresh();
                openAfterRedraw = document.tabs().size();
            }
        });
        tabs->setCornerWidget(newTab, Qt::TopRightCorner);
        tabs->tabBar()->setAcceptDrops(true);
        tabs->tabBar()->installEventFilter(this);
        host->layout()->addWidget(surface_);
        surface_->show();
        // The same page comes back, by name first: a tab added or removed shifts the fixed pages that follow.
        int again = std::min(tab, tabs->count() - 1);
        for (int i = 0; i < tabs->count(); ++i)
            if (!wantedPage.isEmpty() && tabs->widget(i)->objectName() == wantedPage)
                again = i;
        if (const int wanted = std::exchange(openAfterRedraw, -1); wanted >= 0 && wanted < tabs->count())
            again = wanted;
        tabs->setCurrentIndex(again);
        surface_->showEqualizer(equalizer);
        connect(tabs, &QTabWidget::currentChanged, this, [this] { measure.start(); });
        overlay->attach(surface_, sourceByLane());
        overlay->mark(pick);
        QTimer::singleShot(0, surface_, [this, offsets] {
            for (auto *area : surface_->findChildren<QScrollArea *>())
                if (const auto at = offsets.constFind(area->objectName()); at != offsets.constEnd()) {
                    area->horizontalScrollBar()->setValue(at->x());
                    area->verticalScrollBar()->setValue(at->y());
                }
            overlay->follow();
            if (std::exchange(revealing, false))
                overlay->reveal(pick);
        });
    }
    int openAfterRedraw = -1;
    QStringList drawnTabs;
    // Physical channels after the name of each strip. Neighbouring channels read « 1–2 ».
    void nameStrips(Mixer::Surface *surface) const
    {
        const auto lanes = setup.graph["lanes"].toArray();
        for (int i = 0; i < lanes.size(); ++i) {
            surface->scope[i]->setProperty("numeric", true);
            const auto lane = lanes.at(i).toObject();
            QList<int> inputs;
            for (const auto &channel : lane["inputs"].toArray())
                inputs << channel.toInt();
            QStringList channels = ranges(inputs);
            for (const auto &item : lane["destinations"].toArray()) {
                const auto dest = item.toObject();
                if (!dest.contains("physical"))
                    continue;
                QList<int> outputs;
                for (int c = 0; c < dest["width"].toInt(); ++c)
                    outputs << dest["physical"].toInt() + c;
                channels += ranges(outputs);
            }
            if (!channels.isEmpty())
                surface->pair(i, channels.join(" · "));
        }
    }
    static QStringList ranges(const QList<int> &channels)
    {
        QStringList texts;
        for (qsizetype i = 0; i < channels.size();) {
            qsizetype end = i;
            while (end + 1 < channels.size() && channels[end + 1] == channels[end] + 1)
                ++end;
            texts << (end == i ? QString::number(channels[i]) : QString("%1–%2").arg(channels[i]).arg(channels[end]));
            i = end + 1;
        }
        return texts;
    }
    void fold()
    {
        const auto ranks = sourceByLane();
        for (auto *box : surface_->findChildren<QGroupBox *>()) {
            const int lane = box->property("mixerStrip").toInt(), strip = ranks.value(lane, -1);
            const bool main = box->objectName() == "mixer-strip";
            if ((!main && box->objectName() != "mixer-band") || strip < 0 || unfolded.contains(strip))
                continue;
            box->hide();
            if (!main)
                continue;
            auto *folded = new FoldedStrip(lane, box->title());
            auto *row = static_cast<QBoxLayout *>(box->parentWidget()->layout());
            row->insertWidget(row->indexOf(box), folded, 0, Qt::AlignTop);
            connect(folded, &QAbstractButton::clicked, this, [this, strip] { unfold(strip); });
        }
        unfoldAll->setVisible(sources() > 1);
        unfoldAll->setText(unfolded.size() > 1 ? tr("Une seule tranche") : tr("Déplier les tranches"));
    }
    void unfold(int strip)
    {
        if (unfolded.size() == 1)
            unfolded.clear();
        unfolded.insert(strip);
        redraw.start(0);
    }
    int pageOf(const Pick &part) const
    {
        const auto id = familyIdOf(part);
        const auto *tabs = surface_->tabWidget();
        // Every strip stands in Mixeur; another page keeps the pick when it shows the strip too.
        if (part.kind == Pick::Strip)
            return overlay->shows(part) ? -1 : 0;
        if (id == "output.eq") {
            for (int i = 0; i < tabs->count(); ++i)
                if (tabs->widget(i)->objectName() == "mixer-eq-tab")
                    return i;
            return 0;
        }
        return id.isEmpty() ? -1 : document.tab(id);
    }
    bool droppable(const Pick &what, const Pick &target) const
    {
        if (what == target)
            return false;
        if (what.kind == Pick::Strip)
            return target.kind == Pick::Strip;
        if (what.kind != Pick::Setting || target.kind != Pick::Setting)
            return false;
        const auto *family = document.familyOf(what.id);
        return family && family == document.familyOf(target.id) && document.grid(*family).contains(what.id)
            && document.grid(*family).contains(target.id);
    }
    bool draggable(const Pick &part) const
    {
        if (part.kind == Pick::Strip)
            return sources() > 1;
        const auto *family = document.family(familyIdOf(part));
        return family && (part.kind == Pick::Family ? family->movable : document.grid(*family).contains(part.id));
    }
    // Tab under a drop: 0 Mixeur, then the added tabs, then the new one. The fixed pages take nothing.
    int dropTab(QObject *target, const QPoint &at) const
    {
        const int added = document.tabs().size();
        if (target == newTab)
            return added < document.maxTabs ? added + 1 : -1;
        const int tab = surface_->tabWidget()->tabBar()->tabAt(at);
        return tab <= added ? tab : -1;
    }
    bool eventFilter(QObject *target, QEvent *event) override
    {
        if (surface_ && target == surface_->tabWidget()->tabBar() && event->type() == QEvent::MouseButtonDblClick) {
            const int tab
                = surface_->tabWidget()->tabBar()->tabAt(static_cast<QMouseEvent *>(event)->position().toPoint());
            if (tab > 0 && tab <= document.tabs().size()) {
                choose({Pick::All, {}});
                QTimer::singleShot(0, this, [this, tab] {
                    if (auto *name = properties->findChild<QLineEdit *>(QString("maquette-tab-%1").arg(tab))) {
                        name->setFocus();
                        name->selectAll();
                    }
                });
                return true;
            }
        }
        if (event->type() != QEvent::DragEnter && event->type() != QEvent::DragMove && event->type() != QEvent::Drop)
            return false;
        auto *drop = static_cast<QDropEvent *>(event);
        if (!drop->mimeData()->hasFormat(maquetteMime))
            return false;
        const auto what = Pick::decode(drop->mimeData()->data(maquetteMime));
        const int tab = what.kind == Pick::Family && draggable(what) ? dropTab(target, drop->position().toPoint()) : -1;
        // Entering the bar only opens the exchange: the tab under the pointer decides at each move.
        drop->setAccepted(tab >= 0 || event->type() == QEvent::DragEnter);
        if (event->type() == QEvent::Drop && tab >= 0)
            moveFamily(what.id, tab);
        return true;
    }
    void moveFamily(const QString &id, int tab)
    {
        if (!document.moveTo(id, tab))
            return;
        openAfterRedraw = tab;
        revealing = true;
        refresh();
    }

    // ---- Structure
    void fillStructure()
    {
        syncing = true;
        QSet<QString> open;
        for (QTreeWidgetItemIterator it(structure); *it; ++it)
            if ((*it)->isExpanded() && Tree::partOf(*it).kind == Pick::Family)
                open.insert(Tree::partOf(*it).id);
        structure->clear();
        auto *all = new QTreeWidgetItem(structure, {tr("Toute la maquette")});
        Tree::setPart(all, {Pick::All, {}});
        auto bold = structure->font();
        bold.setBold(true);
        all->setFont(0, bold);
        if (document.strips()) {
            auto *head = new QTreeWidgetItem(structure, {tr("Tranches")});
            head->setFlags(Qt::ItemIsEnabled);
            head->setForeground(0, colors.muted);
            for (const int strip : document.stripOrder()) {
                auto *row = new QTreeWidgetItem(head, {document.stripName(strip)});
                Tree::setPart(row, {Pick::Strip, QString::number(strip)});
                row->setToolTip(0, document.stripModelName(strip));
            }
            head->setExpanded(true);
        }
        const auto pages = QStringList{tr("Mixeur")} + document.tabs() + QStringList{tr("Égaliseur des sorties")};
        for (int page = 0; page < pages.size(); ++page) {
            const bool equalizer = page == pages.size() - 1;
            QList<const MaquetteDocument::Family *> families;
            for (const auto &family : document.families())
                if (equalizer ? family.id == "output.eq" : family.id != "output.eq" && document.tab(family.id) == page)
                    families << &family;
            if (equalizer && families.isEmpty())
                continue;
            auto *head = new QTreeWidgetItem(structure, {pages[page]});
            head->setFlags(Qt::ItemIsEnabled);
            head->setForeground(0, colors.muted);
            for (const auto *family : families)
                fillFamily(head, *family);
            head->setExpanded(true);
        }
        for (QTreeWidgetItemIterator it(structure); *it; ++it)
            if (open.contains(Tree::partOf(*it).id) && Tree::partOf(*it).kind == Pick::Family)
                (*it)->setExpanded(true);
        showPick(structure);
        syncing = false;
    }
    void showPick(Tree *tree)
    {
        const bool before = std::exchange(syncing, true);
        tree->pick = pick;
        auto *item = tree->find(pick);
        for (auto *parent = item ? item->parent() : nullptr; parent; parent = parent->parent())
            parent->setExpanded(true);
        if (item && pick.kind == Pick::Family)
            item->setExpanded(true);
        tree->setCurrentItem(item);
        if (item)
            tree->scrollToItem(item);
        tree->viewport()->update();
        syncing = before;
    }
    void fillFamily(QTreeWidgetItem *head, const MaquetteDocument::Family &family)
    {
        int visible = 0;
        for (const auto &param : family.params)
            visible += !document.frozen(param.key);
        auto *item = new QTreeWidgetItem(
            head, {document.titleOf(family.id), QString("%1/%2").arg(visible).arg(family.params.size())});
        Tree::setPart(item, {Pick::Family, family.id});
        item->setToolTip(0, family.name);
        item->setToolTip(1, tr("Réglages visibles sur le total"));
        item->setForeground(1, colors.muted);
        QHash<QString, QTreeWidgetItem *> groups;
        for (const auto &key : settingsOf(family)) {
            auto *parent = item;
            if (const auto group = document.group(key); !group.isEmpty()) {
                parent = groups.value(group);
                if (!parent) {
                    groups[group] = parent = new QTreeWidgetItem(item, {group});
                    parent->setFlags(Qt::ItemIsEnabled);
                }
            }
            auto *row = new QTreeWidgetItem(parent, {document.nameOf(key), surface_->savedText(key)});
            Tree::setPart(row, {Pick::Setting, key});
            row->setFlags(row->flags() | Qt::ItemIsUserCheckable);
            row->setCheckState(0, document.frozen(key) ? Qt::Unchecked : Qt::Checked);
            row->setToolTip(0, tr("%1 · coché : visible, décoché : figé à la valeur affichée").arg(key));
            const bool chosen = document.values().contains(key);
            row->setToolTip(1, chosen ? tr("Valeur choisie dans la maquette") : tr("Valeur du modèle"));
            row->setForeground(1, chosen ? colors.accent : colors.muted);
            if (document.frozen(key))
                row->setForeground(0, colors.muted);
        }
    }
    // Header and foot settings keep their place around the ones laid out in the panel.
    QStringList settingsOf(const MaquetteDocument::Family &family) const
    {
        auto grid = document.order(family.id);
        QStringList keys;
        for (const auto &param : family.params)
            keys << (grid.contains(param.key) || document.grid(family).contains(param.key) ? grid.takeFirst()
                                                                                           : param.key);
        return keys;
    }

    // ---- Settings table
    struct Group
    {
        // Two processings may carry the same displayed name.
        QString id, name;
        QStringList keys, shown;
    };
    QList<Group> groups() const
    {
        QList<Group> list;
        const auto wanted = filter->text().trimmed();
        const int state = states->checkedId();
        for (const auto &family : document.families())
            for (const auto &key : settingsOf(family)) {
                const auto part = document.group(key);
                const auto name
                    = part.isEmpty() ? document.titleOf(family.id) : document.titleOf(family.id) + " · " + part;
                const auto id = family.id + "|" + part;
                if (list.isEmpty() || list.last().id != id) {
                    auto known = std::find_if(list.begin(), list.end(), [&](const Group &g) { return g.id == id; });
                    if (known != list.end()) {
                        add(*known, key, wanted, state);
                        continue;
                    }
                    list.append(Group{id, name, {}, {}});
                }
                add(list.last(), key, wanted, state);
            }
        return list;
    }
    void add(Group &group, const QString &key, const QString &wanted, int state) const
    {
        group.keys << key;
        const bool frozen = document.frozen(key);
        const auto text = QStringList{group.name, key, document.param(key)->name, document.label(key)}.join('\n');
        if ((state == 0 || (state == 2) == frozen) && text.contains(wanted, Qt::CaseInsensitive))
            group.shown << key;
    }
    QStringList listed(bool frozen) const
    {
        QStringList keys;
        for (const auto &group : groups())
            for (const auto &key : group.shown)
                if (document.frozen(key) == frozen)
                    keys << key;
        return keys;
    }
    void fillTable()
    {
        syncing = true;
        const int offset = table->verticalScrollBar()->value();
        table->clear();
        const bool filtering = !filter->text().trimmed().isEmpty() || states->checkedId() != 0;
        for (const auto &group : groups()) {
            if (group.shown.isEmpty())
                continue;
            int visible = 0;
            for (const auto &key : group.keys)
                visible += !document.frozen(key);
            auto *head = new QTreeWidgetItem(table, {group.name});
            head->setText(3, tr("%1 / %2 visibles").arg(visible).arg(group.keys.size()));
            head->setFlags(Qt::ItemIsEnabled | Qt::ItemIsUserCheckable);
            head->setData(0, Qt::UserRole + 2, group.shown);
            head->setData(0, Qt::UserRole + 3, group.id);
            int on = 0;
            for (const auto &key : group.shown)
                on += !document.frozen(key);
            head->setCheckState(3, !on ? Qt::Unchecked : on == group.shown.size() ? Qt::Checked : Qt::PartiallyChecked);
            head->setToolTip(3, tr("Affiche ou fige les réglages listés de ce groupe"));
            auto bold = table->font();
            bold.setBold(true);
            head->setFont(0, bold);
            bool holds = false;
            for (const auto &key : group.shown) {
                const bool frozen = document.frozen(key);
                auto *row = new QTreeWidgetItem(head,
                                                {document.param(key)->name, surface_->savedText(key),
                                                 document.label(key), frozen ? tr("Figé") : tr("Visible")});
                Tree::setPart(row, {Pick::Setting, key});
                row->setFlags(row->flags() | Qt::ItemIsUserCheckable | Qt::ItemIsEditable);
                row->setCheckState(3, frozen ? Qt::Unchecked : Qt::Checked);
                row->setToolTip(0, key);
                row->setToolTip(2, tr("Cliquez pour renommer dans la maquette"));
                if (frozen)
                    for (int column = 0; column < 4; ++column)
                        row->setForeground(column, colors.muted);
                if (document.values().contains(key))
                    row->setForeground(1, colors.accent);
                row->setToolTip(1,
                                !frozen ? tr("Valeur du modèle · figez le réglage pour lui en donner une autre")
                                    : MaquetteValues::describe(setup.graph, key).boolean
                                    ? tr("Réglage figé · sa valeur se choisit dans les propriétés")
                                    : tr("Cliquez pour changer la valeur figée"));
                holds |= pick == Pick{Pick::Setting, key};
            }
            // The eight points of the equalizer start closed: they repeat the same settings.
            const bool open = filtering || holds || !group.keys.first().startsWith("output.eq.");
            head->setExpanded(openGroups.value(group.id, open) || filtering || holds);
        }
        table->verticalScrollBar()->setValue(offset);
        showPick(table);
        const auto shown = listed(false), frozen = listed(true);
        freezeAll->setText(tr("Figer les %1 résultats").arg(shown.size()));
        freezeAll->setEnabled(!shown.isEmpty());
        showAll->setText(tr("Afficher les %1 figés").arg(frozen.size()));
        showAll->setEnabled(!frozen.isEmpty());
        syncing = false;
    }

    // ---- Properties
    QLabel *text(const QString &content, bool muted = true) const
    {
        auto *label = new QLabel(content);
        label->setTextFormat(Qt::PlainText);
        label->setWordWrap(true);
        label->setProperty("muted", muted);
        return label;
    }
    QPushButton *choice(const QString &label, bool on, std::function<void()> act) const
    {
        auto *button = new QPushButton(label);
        button->setCheckable(true);
        button->setChecked(on);
        // The document decides what is checked: the button only asks.
        connect(button, &QPushButton::clicked, this, [button, on, act = std::move(act)] {
            button->setChecked(on);
            if (!on)
                act();
        });
        return button;
    }
    QLineEdit *nameField(const QString &value, const QString &original, int limit) const
    {
        auto *field = new QLineEdit(value);
        field->setObjectName("maquette-name");
        field->setPlaceholderText(original);
        field->setMaxLength(limit);
        field->setAccessibleName(tr("Nom affiché"));
        return field;
    }
    void shapes(QVBoxLayout *into, const QString &caption, bool fader, const QString &current, const QColor &accent,
                const QString &inherited, std::function<void(const QString &)> act)
    {
        into->addWidget(text(caption));
        auto *grid = new QGridLayout;
        grid->setSpacing(4);
        auto entries = fader ? faderShapes() : knobShapes();
        if (!inherited.isEmpty())
            entries.prepend({QString(), tr("Comme le reste")});
        auto tinted = colors;
        tinted.accent = accent;
        int cell = 0;
        for (const auto &[value, name] : entries) {
            // The picture is the brick itself, drawn by the code of the portable.
            Mixer::Scale scale;
            scale.decimals = 2;
            const auto shape = value.isEmpty() ? inherited : value;
            std::unique_ptr<Mixer::ValueControl> brick;
            if (fader)
                brick = std::make_unique<Mixer::Fader>(QString(), scale, .7, tinted, Mixer::Fader::styleOf(shape));
            else
                brick = std::make_unique<Mixer::Knob>(QString(), scale, .6, tinted, Mixer::Knob::styleOf(shape));
            brick->setAttribute(Qt::WA_TranslucentBackground);
            brick->setParent(properties);
            const bool flat = shape == "drag" || shape == "bars" || shape == "slider" || shape == "blade";
            brick->resize(flat ? QSize(76, 34) : shape == "column" ? QSize(40, 64) : QSize(64, 64));
            auto *button = new QToolButton;
            button->setObjectName(QString("maquette-shape-%1").arg(value.isEmpty() ? "inherit" : value));
            button->setCheckable(true);
            button->setChecked(value == current);
            button->setToolButtonStyle(Qt::ToolButtonTextUnderIcon);
            button->setIconSize({76, 64});
            button->setIcon(brick->grab());
            button->setText(name);
            button->setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Fixed);
            connect(button, &QToolButton::clicked, this, [button, value = value, current, act] {
                button->setChecked(value == current);
                if (value != current)
                    act(value);
            });
            grid->addWidget(button, cell / 3, cell % 3);
            ++cell;
        }
        into->addLayout(grid);
    }
    // Values written in the unit shown by the control. False when the text is not a value of its range.
    bool typeValue(const QString &key, const QString &typed)
    {
        const auto conversion = MaquetteValues::describe(effective, key).conversion();
        const auto value = MaquetteValues::parse(typed, conversion.scale);
        if (!value) {
            if (message)
                message(tr("« %1 » n’est pas une valeur de « %2 » · de %3 à %4")
                            .arg(typed, document.nameOf(key), conversion.scale.text(conversion.scale.min),
                                 conversion.scale.text(conversion.scale.max)));
            return false;
        }
        document.setValue(key, double(conversion.toAudio(*value)));
        return true;
    }
    void valueProperties(QVBoxLayout *into, const QString &key)
    {
        const auto setting = MaquetteValues::describe(effective, key);
        const auto model = Mixer::Surface::savedText(setup.graph["lanes"].toArray(), key);
        const double now = MaquetteValues::valueOf(effective, key);
        into->addWidget(text(tr("Valeur figée")));
        if (setting.boolean) {
            auto *states = new QHBoxLayout;
            const bool step = key.endsWith(".active"), mixed = model == tr("Selon la tranche");
            for (const bool on : {true, false}) {
                auto *button = choice(step     ? on ? tr("Actif") : tr("Contourné")
                                              : on ? tr("Oui")
                                               : tr("Non"),
                                      (document.values().contains(key) || !mixed) && (now != 0) == on, [this, key, on] {
                                          document.setValue(key, on ? 1. : 0.);
                                          refresh();
                                      });
                button->setObjectName(on ? "maquette-value-on" : "maquette-value-off");
                states->addWidget(button);
            }
            into->addLayout(states);
        } else {
            const auto conversion = setting.conversion();
            const auto scale = conversion.scale;
            auto *row = new QHBoxLayout;
            auto *field = new QLineEdit(MaquetteValues::typed(conversion.fromAudio(float(now)), scale));
            field->setObjectName("maquette-value");
            field->setAccessibleName(tr("Valeur figée"));
            field->setProperty("numeric", true);
            auto shown = scale;
            shown.origin = conversion.fromAudio(float(MaquetteValues::valueOf(setup.graph, key)));
            auto *bar = new Mixer::Fader(document.nameOf(key), shown, conversion.fromAudio(float(now)), colors,
                                         Mixer::Fader::Bars);
            bar->setObjectName("maquette-value-bar");
            auto *error = text({});
            error->setObjectName("maquette-value-error");
            error->hide();
            bar->changed = [this, key, field, error, conversion, scale](double value) {
                document.setValue(key, double(conversion.toAudio(value)));
                field->setText(MaquetteValues::typed(value, scale));
                error->hide();
                refreshValue(key);
            };
            connect(field, &QLineEdit::editingFinished, this, [this, key, field, bar, error, conversion, scale] {
                const double current = conversion.fromAudio(float(MaquetteValues::valueOf(effective, key)));
                if (!document.frozen(key) || field->text() == MaquetteValues::typed(current, scale))
                    return;
                const auto value = MaquetteValues::parse(field->text(), scale);
                error->setText(tr("Valeur attendue de %1 à %2").arg(scale.text(scale.min), scale.text(scale.max)));
                error->setVisible(!value);
                if (!value)
                    return;
                document.setValue(key, double(conversion.toAudio(*value)));
                bar->setValue(*value);
                refreshValue(key);
            });
            row->addWidget(field, 1);
            row->addWidget(text(scale.unit.isEmpty()
                                    ? tr("de %1 à %2").arg(scale.text(scale.min), scale.text(scale.max))
                                    : scale.unit));
            into->addLayout(row);
            into->addWidget(bar);
            into->addWidget(error);
        }
        const auto *family = document.familyOf(key);
        into->addWidget(text(scopeOf(family->id) + " " + tr("Le modèle enregistré ne change pas.")));
        auto *back = new QPushButton(tr("Reprendre la valeur du modèle · %1").arg(model));
        back->setObjectName("maquette-value-model");
        back->setEnabled(document.values().contains(key));
        connect(back, &QPushButton::clicked, this, [this, key] {
            document.setValue(key, {});
            refresh();
        });
        // Turning the bar does not rebuild the properties: the button wakes up with the first change.
        if (auto *bar = static_cast<Mixer::Fader *>(into->parentWidget()->findChild<QWidget *>("maquette-value-bar")))
            bar->changed = [change = bar->changed, back](double value) {
                change(value);
                back->setEnabled(true);
            };
        if (auto *field = into->parentWidget()->findChild<QLineEdit *>("maquette-value"))
            connect(field, &QLineEdit::editingFinished, back,
                    [this, back, key] { back->setEnabled(document.values().contains(key)); });
        into->addWidget(back);
    }

    // ---- Palettes. An empty value follows the choice of the whole maquette.
    struct Swatch
    {
        QString value, name;
        QIcon icon;
        QString styleSheet;
    };
    void palette(QVBoxLayout *into, const QString &caption, const QString &object, const QList<Swatch> &entries,
                 const QString &current, QSize icon, int perRow, std::function<void(const QString &)> act)
    {
        if (!caption.isEmpty())
            into->addWidget(text(caption));
        auto *grid = new QGridLayout;
        grid->setSpacing(4);
        int cell = 0;
        for (const auto &entry : entries) {
            auto *button = new QToolButton;
            button->setObjectName(object + (entry.value.isEmpty() ? QString("inherit") : entry.value));
            button->setCheckable(true);
            button->setChecked(entry.value == current);
            button->setText(entry.name);
            button->setAccessibleName(entry.name);
            button->setStyleSheet(entry.styleSheet);
            if (!entry.icon.isNull()) {
                button->setIcon(entry.icon);
                button->setIconSize(icon);
                button->setToolButtonStyle(Qt::ToolButtonTextUnderIcon);
            }
            button->setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Preferred);
            connect(button, &QToolButton::clicked, this, [button, value = entry.value, current, act] {
                button->setChecked(value == current);
                if (value != current)
                    act(value);
            });
            // The entry that inherits stands above the others, on its own row.
            if (entry.value.isEmpty()) {
                grid->addWidget(button, 0, 0, 1, perRow);
                cell = perRow;
                continue;
            }
            grid->addWidget(button, cell / perRow, cell % perRow);
            ++cell;
        }
        into->addLayout(grid);
    }
    // A brick at one scale, drawn by the code of the portable on a ground common to the scales: they compare at sight.
    QIcon portrait(Mixer::Knob::Style shape, const char *size, const QColor &accent)
    {
        auto tinted = colors;
        tinted.accent = accent;
        Mixer::Scale scale;
        scale.decimals = 1;
        auto look = [](const char *name) {
            Mixer::Look chosen;
            chosen.scale = Mixer::Look::scaleOf(name);
            return chosen;
        };
        auto brick = [&](const char *name) {
            auto knob = std::make_unique<Mixer::Knob>(QString(), scale, .6, tinted, shape, look(name));
            knob->setAttribute(Qt::WA_TranslucentBackground);
            knob->setParent(properties);
            knob->ensurePolished();
            knob->resize(static_cast<QWidget *>(knob.get())->sizeHint());
            return knob;
        };
        const auto drawn = brick(size)->grab();
        const auto widest = brick("large")->size();
        QPixmap ground(QSize(std::max(widest.width(), widest.height()), widest.height()) * drawn.devicePixelRatio());
        ground.setDevicePixelRatio(drawn.devicePixelRatio());
        ground.fill(Qt::transparent);
        QPainter p(&ground);
        const auto free = ground.deviceIndependentSize() - drawn.deviceIndependentSize();
        p.drawPixmap(QPointF(free.width() / 2, free.height() / 2), drawn);
        p.end();
        return ground;
    }
    // Scale of the controls, size and place of the labels: for the whole maquette, or for one processing.
    void looks(QVBoxLayout *into, const QString &family)
    {
        const auto ui = document.ui();
        const auto own = family.isEmpty() ? ui : document.style(family);
        const auto accent = family.isEmpty() ? colors.accent : accentOf({Pick::Family, family});
        auto set = [this, family](const char *field, const QJsonValue &value) {
            if (family.isEmpty())
                document.editUi([&](QJsonObject &next) { next[QLatin1String(field)] = value; });
            else
                document.editStyle(family, field, value);
            refresh();
        };
        const auto shape = Mixer::Knob::styleOf(own["knob"].toString(ui["knob"].toString("classic")));
        const Swatch inherited{{}, tr("Comme le reste"), {}, {}};
        QList<Swatch> scales;
        if (!family.isEmpty())
            scales << inherited;
        for (const auto &[value, name] : {std::pair{"small", tr("Petites")}, std::pair{"normal", tr("Normales")},
                                          std::pair{"medium", tr("Moyennes")}, std::pair{"large", tr("Grandes")}})
            scales << Swatch{value, name, portrait(shape, value, accent), {}};
        palette(into, tr("Taille des commandes"), "maquette-scale-", scales,
                family.isEmpty() ? own["scale"].toString("normal") : own["scale"].toString(), {54, 54}, 4,
                [set](const QString &value) { set("scale", value.isEmpty() ? QJsonValue() : QJsonValue(value)); });
        QList<Swatch> bodies{family.isEmpty() ? Swatch{{}, tr("Taille d’origine"), {}, {}} : inherited};
        for (const int size : {10, 11, 12, 13, 14, 16, 18, 20, 24})
            bodies << Swatch{
                QString::number(size), QString("Aa %1").arg(size), {}, QString("font-size:%1px").arg(size)};
        palette(into, tr("Police des libellés, en pixels"), "maquette-label-size-", bodies,
                own.contains("labelSize") ? QString::number(own["labelSize"].toInt()) : QString(), {}, 3,
                [set](const QString &value) {
                    set("labelSize", value.isEmpty() ? QJsonValue() : QJsonValue(value.toInt()));
                });
        QList<Swatch> places;
        if (!family.isEmpty())
            places << inherited;
        places << Swatch{"above", tr("Au-dessus"), {}, {}} << Swatch{"below", tr("Au-dessous"), {}, {}};
        palette(into, tr("Place du libellé"), "maquette-label-", places,
                family.isEmpty() ? own["labelPlace"].toString("above") : own["labelPlace"].toString(), {}, 2,
                [set](const QString &value) { set("labelPlace", value.isEmpty() ? QJsonValue() : QJsonValue(value)); });
    }
    // Cells of the panel of a family, computed by the rule of the portable.
    void cells(QVBoxLayout *into, const MaquetteDocument::Family &family)
    {
        const int columns = document.columns(family.id);
        QList<MaquettePalettes::CellMap::Item> items;
        QList<QSize> spans;
        QList<int> pins;
        bool placed = false;
        for (const auto &key : document.order(family.id)) {
            placed |= document.cell(key) >= 0;
            if (document.frozen(key))
                continue;
            items << MaquettePalettes::CellMap::Item{key, document.nameOf(key), {}, document.cell(key) >= 0};
            spans << MaquetteDocument::spanOf(document.size(key));
            pins << document.cell(key);
        }
        const auto rects = Mixer::gridCells(spans, pins, columns);
        for (qsizetype i = 0; i < items.size(); ++i)
            items[i].cell = rects[i];
        const auto picked = pick.kind == Pick::Setting ? pick.id : QString();
        into->addWidget(text(picked.isEmpty() ? tr("Disposition du panneau · cliquez sur une commande pour la choisir")
                                              : tr("Place dans le panneau · cliquez sur une case, ou sur une commande "
                                                   "pour échanger")));
        auto *counts = new QHBoxLayout;
        counts->addWidget(text(tr("Colonnes")));
        for (int n = 1; n <= 6; ++n) {
            auto *button = choice(QString::number(n), n == columns, [this, id = family.id, n] {
                document.editStyle(id, "columns", n);
                refresh();
            });
            button->setObjectName(QString("maquette-columns-%1").arg(n));
            button->setAccessibleName(tr("%n colonne(s)", nullptr, n));
            counts->addWidget(button);
        }
        into->addLayout(counts);
        auto *map = new MaquettePalettes::CellMap(items, picked, columns,
                                                  {accentOf({Pick::Family, family.id}), QColor(role("onAccent")),
                                                   colors.track, QColor(role("bgRaised")), colors.text,
                                                   QColor(role("focusRing"))});
        map->chosen = [this, picked](int cell, const QString &occupant) {
            if (picked.isEmpty())
                return choose({Pick::Setting, occupant});
            if (occupant.isEmpty() ? document.pin(picked, cell) : document.place(picked, occupant))
                refresh();
        };
        into->addWidget(map);
        if (!placed)
            return;
        auto *flow = new QPushButton(tr("Ranger automatiquement"));
        flow->setObjectName("maquette-cells-auto");
        flow->setToolTip(tr("Les commandes de ce panneau reprennent la première case libre, dans leur ordre"));
        connect(flow, &QPushButton::clicked, this, [this, id = family.id] {
            document.editStyle(id, "cells", {});
            refresh();
        });
        into->addWidget(flow);
    }
    void familyShapes(QVBoxLayout *into, const MaquetteDocument::Family &family, const char *only = nullptr)
    {
        const auto style = document.style(family.id);
        for (const char *kind : {"knob", "fader"}) {
            const bool fader = kind[0] == 'f';
            if ((only && qstrcmp(only, kind)) || !family.has(kind))
                continue;
            const auto caption = only ? tr("Forme, pour tout « %1 »").arg(document.titleOf(family.id))
                : fader               ? tr("Forme du fader")
                                      : tr("Forme des potentiomètres");
            shapes(into, caption, fader, style[kind].toString(), accentOf({Pick::Family, family.id}),
                   document.ui()[kind].toString("classic"), [this, id = family.id, kind](const QString &value) {
                       document.editStyle(id, kind, value.isEmpty() ? QJsonValue() : QJsonValue(value));
                       refresh();
                   });
        }
    }
    void fillProperties()
    {
        auto *content = new QWidget;
        content->setObjectName("maquette-properties");
        auto *into = new QVBoxLayout(content);
        into->setSpacing(8);
        auto *title = new QLabel;
        title->setObjectName("maquette-title");
        title->setTextFormat(Qt::PlainText);
        title->setWordWrap(true);
        const auto *family = document.family(familyIdOf(pick));
        if (pick.kind == Pick::Setting && family) {
            auto *up = new QPushButton("‹ " + document.titleOf(family->id));
            up->setObjectName("maquette-up");
            connect(up, &QPushButton::clicked, this, [this, id = family->id] { choose({Pick::Family, id}); });
            into->addWidget(up, 0, Qt::AlignLeft);
        }
        into->addWidget(title);
        if (pick.kind == Pick::Setting && family)
            settingProperties(into, title, *family);
        else if (pick.kind == Pick::Family && family)
            familyProperties(into, title, *family);
        else if (pick.kind == Pick::Strip)
            stripProperties(into, title);
        else
            generalProperties(into, title);
        into->addStretch();
        // The previous panel may be the one whose button is being clicked.
        if (auto *old = properties->takeWidget())
            old->deleteLater();
        properties->setWidget(content);
    }
    void generalProperties(QVBoxLayout *into, QLabel *title)
    {
        title->setText(tr("Toute la maquette"));
        QList<Swatch> harmonies{{"theme",
                                 tr("Thème"),
                                 MaquettePalettes::strip(QStringList(6, role("accent")), {66, 14}, devicePixelRatioF()),
                                 {}}};
        for (const auto &harmony : MaquettePalettes::harmonies())
            harmonies << Swatch{
                harmony.id, harmony.name, MaquettePalettes::strip(harmony.colors, {66, 14}, devicePixelRatioF()), {}};
        QStringList painted;
        for (const auto &family : document.families())
            painted << document.style(family.id)["color"].toString();
        QString harmony = painted.join(QString()).isEmpty() ? "theme" : QString();
        for (const auto &known : MaquettePalettes::harmonies()) {
            bool same = true;
            for (qsizetype i = 0; i < painted.size(); ++i)
                same &= painted[i] == known.colors[i % known.colors.size()];
            if (same)
                harmony = known.id;
        }
        palette(into, tr("Palette de couleurs · une couleur par traitement"), "maquette-harmony-", harmonies, harmony,
                {66, 14}, 3, [this](const QString &id) {
                    QStringList chosen;
                    for (const auto &known : MaquettePalettes::harmonies())
                        if (known.id == id)
                            chosen = known.colors;
                    document.paint(chosen);
                    refresh();
                });
        looks(into, {});
        into->addWidget(text(tr("Formes par défaut. Un traitement peut choisir les siennes.")));
        const auto ui = document.ui();
        for (const char *kind : {"knob", "fader"})
            shapes(into, kind[0] == 'f' ? tr("Faders") : tr("Potentiomètres"), kind[0] == 'f',
                   ui[kind].toString("classic"), colors.accent, {}, [this, kind](const QString &value) {
                       document.editUi([&](QJsonObject &next) { next[kind] = value; });
                       refresh();
                   });
        into->addWidget(text(tr("Sondes")));
        auto *probes = new QHBoxLayout;
        for (const auto &[value, name] :
             {std::pair{"spectrogram", tr("Spectrographe")}, std::pair{"spectrum", tr("Spectre instantané")}}) {
            auto *button = choice(name, ui["probe"].toString("spectrogram") == value, [this, value = QString(value)] {
                document.editUi([&](QJsonObject &next) { next["probe"] = value; });
                refresh();
            });
            button->setObjectName(QString("maquette-probe-%1").arg(value));
            probes->addWidget(button);
        }
        into->addLayout(probes);
        auto *sheets = new QCheckBox(tr("Boutons Fiche dans les panneaux"));
        sheets->setObjectName("maquette-sheets");
        sheets->setToolTip(tr("Les fiches restent accessibles depuis le menu Fiches DSP de SCMixer."));
        sheets->setChecked(ui["sheets"].toBool(true));
        connect(sheets, &QCheckBox::toggled, this, [this](bool on) {
            document.editUi([&](QJsonObject &next) { next["sheets"] = on; });
            refresh(false);
        });
        into->addWidget(sheets);

        into->addWidget(text(tr("Onglets ajoutés après Mixeur (%1 au plus)").arg(document.maxTabs)));
        const auto tabs = document.tabs();
        auto *error = text({});
        error->setObjectName("maquette-tab-error");
        error->hide();
        for (int i = 0; i < tabs.size(); ++i) {
            auto *row = new QHBoxLayout;
            auto *name = new QLineEdit(tabs[i]);
            name->setObjectName(QString("maquette-tab-%1").arg(i + 1));
            name->setMaxLength(24);
            name->setAccessibleName(tr("Nom de l’onglet %1").arg(i + 1));
            connect(name, &QLineEdit::textEdited, this, [this, i, error](const QString &value) {
                const auto reason = document.renameTab(i, value);
                error->setText(reason);
                error->setVisible(!reason.isEmpty());
                if (reason.isEmpty())
                    refresh(false);
            });
            // A refused name is not kept in the field once it is left.
            connect(name, &QLineEdit::editingFinished, this, [this, i, name, error] {
                if (error->isVisibleTo(properties)) {
                    name->setText(document.tabs().value(i));
                    error->hide();
                }
            });
            auto *remove = new QPushButton(tr("Retirer"));
            remove->setObjectName(QString("maquette-remove-tab-%1").arg(i + 1));
            remove->setToolTip(tr("Ses traitements reviennent dans Mixeur"));
            connect(remove, &QPushButton::clicked, this, [this, i] {
                if (document.removeTab(i))
                    refresh();
            });
            row->addWidget(name, 1);
            row->addWidget(remove);
            into->addLayout(row);
        }
        into->addWidget(error);
        auto *addTab = new QPushButton(tr("Ajouter un onglet"));
        addTab->setObjectName("maquette-add-tab");
        addTab->setEnabled(tabs.size() < document.maxTabs);
        connect(addTab, &QPushButton::clicked, this, [this] {
            if (document.addTab())
                refresh();
        });
        into->addWidget(addTab);

        into->addWidget(text(document.icon().isEmpty() ? tr("Icône de l’exécutable · aucune")
                                                       : tr("Icône de l’exécutable · intégrée")));
        auto *icons = new QHBoxLayout;
        auto *pickIcon = new QPushButton(tr("Choisir une icône .ico…"));
        pickIcon->setObjectName("maquette-icon");
        connect(pickIcon, &QPushButton::clicked, this, [this] { chooseIcon(); });
        auto *dropIcon = new QPushButton(tr("Retirer"));
        dropIcon->setEnabled(!document.icon().isEmpty());
        connect(dropIcon, &QPushButton::clicked, this, [this] {
            document.edit([](QJsonObject &, QByteArray &icon) { icon.clear(); });
            refresh();
        });
        icons->addWidget(pickIcon, 1);
        icons->addWidget(dropIcon);
        into->addLayout(icons);

        into->addWidget(text(tr("Repartir d’une autre maquette")));
        auto *adopt = new QPushButton(tr("Reprendre la maquette d’un modèle…"));
        adopt->setObjectName("maquette-adopt");
        adopt->setToolTip(
            tr("Noms, formes, couleurs, onglets, réglages figés, ordre et tailles des traitements communs"));
        connect(adopt, &QPushButton::clicked, this, [this] {
            if (adoptRequested)
                adoptRequested();
        });
        into->addWidget(adopt);
        auto *blank = new QPushButton(tr("Maquette vierge"));
        blank->setObjectName("maquette-blank");
        blank->setToolTip(tr("Rétablit la présentation par défaut, noms et ordre des tranches compris"));
        connect(blank, &QPushButton::clicked, this, [this] {
            document.edit([](QJsonObject &layout, QByteArray &icon) {
                layout = {};
                icon.clear();
            });
            refresh();
        });
        into->addWidget(blank);
    }
    void familyProperties(QVBoxLayout *into, QLabel *title, const MaquetteDocument::Family &family)
    {
        title->setText(document.titleOf(family.id));
        into->addWidget(text(scopeOf(family.id)));
        // Branch columns keep the names of their bands and the output equalizer its curve: no panel title.
        if (family.id != "band" && family.id != "output.eq") {
            into->addWidget(text(tr("Nom affiché")));
            auto *name = nameField(document.style(family.id)["label"].toString(), family.name, 40);
            connect(name, &QLineEdit::textEdited, this, [this, title, id = family.id](const QString &value) {
                document.editStyle(id, "label", value.trimmed(), "title:" + id);
                title->setText(document.titleOf(id));
                refresh(false);
            });
            into->addWidget(name);
        }
        into->addWidget(text(tr("Onglet")));
        if (!family.movable)
            into->addWidget(
                text(family.id == "output.eq" ? tr("Garde sa page Égaliseur des sorties.") : tr("Reste dans Mixeur."),
                     false));
        else {
            auto *grid = new QGridLayout;
            auto names = QStringList{tr("Mixeur")} + document.tabs();
            if (document.tabs().size() < document.maxTabs)
                names << tr("+ Nouvel onglet");
            for (int i = 0; i < names.size(); ++i) {
                auto *button
                    = choice(names[i], i == document.tab(family.id), [this, id = family.id, i] { moveFamily(id, i); });
                button->setObjectName(QString("maquette-to-tab-%1").arg(i));
                grid->addWidget(button, i / 2, i % 2);
            }
            into->addLayout(grid);
        }
        into->addWidget(text(tr("Couleur")));
        auto *swatches = new QGridLayout;
        swatches->setSpacing(4);
        const auto current = document.style(family.id)["color"].toString();
        auto paint = [this, id = family.id](const QString &value) {
            document.editStyle(id, "color", value.isEmpty() ? QJsonValue() : QJsonValue(value));
            refresh();
        };
        bool listed = current.isEmpty();
        QList<std::pair<QString, QString>> tints{
            {QString(), tr("Couleur du thème")}, {role("warn"), tr("Ambre")},
            {role("bandLow"), tr("Cuivre")},     {role("ok"), tr("Vert")},
            {role("catStage"), tr("Bleu")},      {role("catPlugin"), tr("Violet")}};
        for (const auto &shade : MaquettePalettes::shades())
            if (std::none_of(tints.begin(), tints.end(), [&](const auto &tint) { return tint.first == shade; }))
                tints << std::pair{shade, shade};
        int tint = 0;
        for (const auto &[value, name] : tints) {
            auto *swatch = new QToolButton;
            const QColor color(value.isEmpty() ? role("accent") : value);
            QPixmap sample(22, 22);
            sample.fill(color);
            swatch->setIcon(sample);
            swatch->setIconSize(sample.size());
            swatch->setCheckable(true);
            swatch->setChecked(value == current);
            swatch->setAccessibleName(name);
            swatch->setToolTip(name);
            swatch->setObjectName("maquette-color-" + (value.isEmpty() ? QString("theme") : value));
            listed |= value == current;
            connect(swatch, &QToolButton::clicked, this, [paint, value = value] { paint(value); });
            swatches->addWidget(swatch, tint / 6, tint % 6);
            ++tint;
        }
        auto *other = new QPushButton(listed ? tr("Autre…") : current);
        connect(other, &QPushButton::clicked, this, [this, paint, current] {
            const auto color = QColorDialog::getColor(QColor(current.isEmpty() ? role("accent") : current), this,
                                                      tr("Couleur du traitement"));
            if (color.isValid())
                paint(color.name(QColor::HexRgb));
        });
        other->setObjectName("maquette-color-other");
        into->addLayout(swatches);
        into->addWidget(other);
        if (family.id != "output.eq")
            looks(into, family.id);
        if (!MaquetteDocument::grid(family).isEmpty())
            cells(into, family);
        familyShapes(into, family);
        if (family.id == "output.eq") {
            auto *sort = new QPushButton(tr("Trier ses %1 réglages").arg(family.params.size()));
            connect(sort, &QPushButton::clicked, this, [this] {
                filter->setText("output.eq.");
                showTable(true);
            });
            into->addWidget(sort);
        } else
            into->addWidget(text(tr("Dans la liste de gauche, cochez les réglages à garder visibles.")));
    }
    void settingProperties(QVBoxLayout *into, QLabel *title, const MaquetteDocument::Family &family)
    {
        const auto key = pick.id;
        const auto *param = document.param(key);
        const bool frozen = document.frozen(key);
        title->setText(document.nameOf(key));
        // The name given by the processing itself never changes: only the maquette has another one.
        auto *origin = text(tr("Nom d’origine · %1").arg(param->name));
        origin->setToolTip(key);
        into->addWidget(origin);
        auto *visibility = new QHBoxLayout;
        for (const bool on : {false, true}) {
            auto *button = choice(on ? tr("Figé") : tr("Visible"), on == frozen, [this, key, on] {
                document.freeze({key}, on);
                refresh();
            });
            button->setObjectName(on ? "maquette-freeze" : "maquette-show");
            visibility->addWidget(button);
        }
        into->addLayout(visibility);
        into->addWidget(text(frozen ? tr("Garde la valeur ci-dessous, sans commande. Il figure dans la Notice.")
                                    : tr("Une commande apparaît dans le portable. Figez le réglage pour lui donner une "
                                         "valeur constante.")));
        if (frozen)
            return valueProperties(into, key);
        into->addWidget(text(tr("Valeur du modèle · %1").arg(surface_->savedText(key)), false));
        into->addWidget(text(tr("Nom affiché")));
        auto *name = nameField(document.label(key), param->name, 24);
        connect(name, &QLineEdit::textEdited, this, [this, title, key](const QString &value) {
            document.rename(key, value);
            title->setText(document.nameOf(key));
            refresh(false);
        });
        into->addWidget(name);
        const auto order = document.order(family.id);
        if (order.contains(key)) {
            if (param->brick == "knob") {
                QList<Swatch> sizes;
                for (const auto &[value, name] : {std::pair{"small", tr("Réduite")}, std::pair{"normal", tr("Normale")},
                                                  std::pair{"wide", tr("Large")}, std::pair{"large", tr("Grande")},
                                                  std::pair{"huge", tr("Géante")}})
                    sizes << Swatch{value,
                                    name,
                                    MaquettePalettes::span(MaquetteDocument::spanOf(value), !qstrcmp(value, "small"),
                                                           accentOf(pick), colors.track, devicePixelRatioF()),
                                    {}};
                palette(into, tr("Taille, en cases du panneau"), "maquette-size-", sizes, document.size(key), {40, 40},
                        3, [this, key](const QString &value) {
                            document.resize(key, value);
                            refresh();
                        });
            }
            cells(into, family);
            // Frozen settings keep their rank but have no cell: they are stepped over.
            QStringList seen;
            for (const auto &other : order)
                if (!document.frozen(other))
                    seen << other;
            auto *moves = new QHBoxLayout;
            for (const int step : {-1, 1}) {
                const auto target = seen.value(seen.indexOf(key) + step);
                auto *button = new QPushButton(step < 0 ? tr("← Avant") : tr("Après →"));
                button->setObjectName(step < 0 ? "maquette-before" : "maquette-after");
                button->setEnabled(!target.isEmpty());
                connect(button, &QPushButton::clicked, this, [this, key, target] {
                    if (document.place(key, target))
                        refresh();
                });
                moves->addWidget(button);
            }
            into->addLayout(moves);
        }
        if (param->brick != "switch")
            familyShapes(into, family, param->brick == "fader" ? "fader" : "knob");
    }
    void stripProperties(QVBoxLayout *into, QLabel *title)
    {
        const int strip = pick.id.toInt();
        const auto order = document.stripOrder();
        title->setText(document.stripName(strip));
        into->addWidget(text(tr("Le nom et la place ne concernent que cette tranche.")));
        into->addWidget(text(tr("Nom affiché")));
        const auto custom
            = document.stripName(strip) == document.stripModelName(strip) ? QString() : document.stripName(strip);
        auto *name = nameField(custom, document.stripModelName(strip), 32);
        connect(name, &QLineEdit::textEdited, this, [this, title, strip](const QString &value) {
            document.renameStrip(strip, value);
            title->setText(document.stripName(strip));
            refresh(false);
        });
        into->addWidget(name);
        into->addWidget(text(tr("Place")));
        auto *moves = new QHBoxLayout;
        for (const int step : {-1, 1}) {
            const int target = order.value(order.indexOf(strip) + step, -1);
            auto *button = new QPushButton(step < 0 ? tr("← Vers la gauche") : tr("Vers la droite →"));
            button->setObjectName(step < 0 ? "maquette-strip-left" : "maquette-strip-right");
            button->setEnabled(target >= 0);
            connect(button, &QPushButton::clicked, this, [this, strip, target] {
                if (document.moveStrip(strip, target))
                    refresh();
            });
            moves->addWidget(button);
        }
        into->addLayout(moves);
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
    void chooseIcon()
    {
        const auto path
            = QFileDialog::getOpenFileName(this, tr("Icône de l’exécutable"), {}, tr("Icône Windows (*.ico)"));
        if (path.isEmpty())
            return;
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly) || file.size() > iconLimit) {
            QMessageBox::warning(this, tr("Icône"), tr("Choisissez un fichier .ico lisible de 40 Kio maximum."));
            return;
        }
        const auto bytes = file.read(iconLimit + 1);
        if (!validIcon(bytes)) {
            QMessageBox::warning(this, tr("Icône"), tr("Le fichier ne contient pas une icône Windows valide."));
            return;
        }
        document.edit([&](QJsonObject &, QByteArray &icon) { icon = bytes; });
        refresh();
    }

    // Size the shown page asks for in the portable, and the room it finds there: a surface without any of the
    // additions of the editor, in a window laid out as Mix.cpp and DevicePanel.h open it.
    void measurePage()
    {
        Mixer::ValueStore store(effective);
        auto options = surfaceOptions();
        options.bind = [&store](const QString &key) {
            return store.bind(key);
        };
        QWidget window;
        window.setAttribute(Qt::WA_DontShowOnScreen);
        window.setAttribute(Qt::WA_ShowWithoutActivating);
        window.setStyleSheet(Mixer::style());
        auto *column = new QVBoxLayout(&window);
        column->addWidget(new QPushButton("Configuration audio"));
        auto *ports = new QGridLayout;
        int inputs = 0, outputs = 0;
        for (const auto &lane : setup.graph["lanes"].toArray()) {
            inputs += lane.toObject()["kind"] == "source";
            outputs += lane.toObject()["kind"] == "output";
        }
        for (int row = 0; row < 1 + (inputs + 3) / 4 + (outputs + 3) / 4; ++row)
            ports->addWidget(new QComboBox, row, 0);
        column->addLayout(ports);
        auto *clean = new Mixer::Surface([] {}, options);
        nameStrips(clean);
        column->addWidget(clean);
        column->addWidget(new QLabel("Choisissez un pilote."));
        clean->tabWidget()->setCurrentIndex(surface_->tabWidget()->currentIndex());
        window.resize(Mixer::portableWindow);
        window.show();
        const auto *area = Mixer::Surface::scrollOf(clean->tabWidget()->currentWidget());
        needed = area ? area->widget()->minimumSizeHint() : QSize();
        room = area ? area->maximumViewportSize() : QSize();
        if (changed)
            changed();
    }

    void buildStructure(QVBoxLayout *into)
    {
        structure = new Tree;
        structure->setObjectName("maquette-structure");
        structure->setAccessibleName(tr("Structure de la maquette"));
        structure->setColumnCount(2);
        structure->setHeaderHidden(true);
        structure->header()->setStretchLastSection(false);
        structure->header()->setSectionResizeMode(0, QHeaderView::Stretch);
        structure->header()->setSectionResizeMode(1, QHeaderView::ResizeToContents);
        structure->setIndentation(12);
        structure->setMouseTracking(true);
        structure->setItemDelegate(new Marker(structure));
        structure->accentOf = [this](const Pick &part) {
            return accentOf(part);
        };
        structure->left = [this] {
            overlay->aim({});
        };
        connect(structure, &QTreeWidget::itemEntered, this, [this](QTreeWidgetItem *item) {
            structure->hover = Tree::partOf(item);
            structure->viewport()->update();
            overlay->aim(structure->hover);
        });
        connect(structure, &QTreeWidget::currentItemChanged, this, [this](QTreeWidgetItem *item) {
            if (!syncing && Tree::partOf(item).kind != Pick::None)
                choose(Tree::partOf(item));
        });
        connect(structure, &QTreeWidget::itemChanged, this, [this](QTreeWidgetItem *item) {
            const auto part = Tree::partOf(item);
            if (syncing || part.kind != Pick::Setting)
                return;
            document.freeze({part.id}, item->checkState(0) == Qt::Unchecked);
            refresh();
        });
        into->addWidget(structure);
    }
    QWidget *buildTable()
    {
        auto *page = new QWidget;
        auto *column = new QVBoxLayout(page);
        column->setContentsMargins(0, 0, 0, 0);
        auto *bar = new QHBoxLayout;
        filter = new QLineEdit;
        filter->setObjectName("maquette-filter");
        filter->setClearButtonEnabled(true);
        filter->setPlaceholderText(tr("Filtrer : lissage, fréquence, DJ VCF…"));
        bar->addWidget(filter, 1);
        states = new QButtonGroup(this);
        for (const auto &name : {tr("Tous"), tr("Visibles"), tr("Figés")}) {
            auto *button = new QPushButton(name);
            button->setCheckable(true);
            button->setChecked(states->buttons().isEmpty());
            states->addButton(button, int(states->buttons().size()));
            bar->addWidget(button);
        }
        freezeAll = new QPushButton;
        freezeAll->setObjectName("maquette-freeze-listed");
        showAll = new QPushButton;
        showAll->setObjectName("maquette-show-listed");
        bar->addWidget(freezeAll);
        bar->addWidget(showAll);
        column->addLayout(bar);
        table = new Tree;
        table->setObjectName("maquette-table");
        table->setAccessibleName(tr("Réglages de la maquette"));
        table->setHeaderLabels({tr("Réglage"), tr("Valeur"), tr("Nom dans le portable"), tr("État")});
        table->header()->setSectionResizeMode(0, QHeaderView::Stretch);
        table->header()->setSectionResizeMode(1, QHeaderView::ResizeToContents);
        table->header()->setSectionResizeMode(2, QHeaderView::Stretch);
        table->header()->setSectionResizeMode(3, QHeaderView::ResizeToContents);
        table->setEditTriggers(QAbstractItemView::NoEditTriggers);
        table->setItemDelegate(new Marker(table));
        table->accentOf = structure->accentOf;
        column->addWidget(table, 1);
        connect(filter, &QLineEdit::textChanged, this, [this] { fillTable(); });
        connect(states, &QButtonGroup::idClicked, this, [this] { fillTable(); });
        connect(freezeAll, &QPushButton::clicked, this, [this] {
            document.freeze(listed(false), true);
            refresh();
        });
        connect(showAll, &QPushButton::clicked, this, [this] {
            document.freeze(listed(true), false);
            refresh();
        });
        connect(table, &QTreeWidget::itemClicked, this, [this](QTreeWidgetItem *item, int columnIndex) {
            if (columnIndex == 2 && Tree::partOf(item).kind == Pick::Setting && !document.frozen(Tree::partOf(item).id))
                table->editItem(item, 2);
            const auto key = Tree::partOf(item).id;
            if (columnIndex == 1 && document.frozen(key) && !MaquetteValues::describe(setup.graph, key).boolean)
                table->editItem(item, 1);
        });
        connect(table, &QTreeWidget::currentItemChanged, this, [this](QTreeWidgetItem *item) {
            if (!syncing && Tree::partOf(item).kind == Pick::Setting)
                choose(Tree::partOf(item));
        });
        connect(table, &QTreeWidget::itemExpanded, this, [this](QTreeWidgetItem *item) { rememberGroup(item, true); });
        connect(table, &QTreeWidget::itemCollapsed, this,
                [this](QTreeWidgetItem *item) { rememberGroup(item, false); });
        connect(table, &QTreeWidget::itemChanged, this, [this](QTreeWidgetItem *item, int columnIndex) {
            if (syncing)
                return;
            const auto part = Tree::partOf(item);
            if (columnIndex == 2 && part.kind == Pick::Setting)
                document.rename(part.id, item->text(2).left(24));
            else if (columnIndex == 1 && part.kind == Pick::Setting)
                typeValue(part.id, item->text(1));
            else if (columnIndex == 3) {
                const auto keys = part.kind == Pick::Setting ? QStringList{part.id}
                                                             : item->data(0, Qt::UserRole + 2).toStringList();
                document.freeze(keys, item->checkState(3) == Qt::Unchecked);
            } else
                return;
            refresh();
        });
        return page;
    }
    void rememberGroup(QTreeWidgetItem *item, bool open)
    {
        if (!syncing && !item->parent())
            openGroups[item->data(0, Qt::UserRole + 3).toString()] = open;
    }

public:
    MaquetteEditor(const Setup &given, const QJsonArray &catalog, const QStringList &strips)
        : document(catalog, strips)
        , setup(given)
        , effective(given.graph)
        , colors(Mixer::Colors::from(given.theme))
        , values(given.graph)
    {
        setObjectName("maquette-editor");
        redraw.setSingleShot(true);
        redraw.setInterval(0);
        connect(&redraw, &QTimer::timeout, this, [this] { sync(); });
        // One measure after the last edit, not one per letter typed.
        measure.setSingleShot(true);
        measure.setInterval(300);
        connect(&measure, &QTimer::timeout, this, [this] { measurePage(); });

        auto *root = new QHBoxLayout(this);
        root->setContentsMargins(0, 0, 0, 0);
        auto *split = new QSplitter(Qt::Horizontal);
        split->setChildrenCollapsible(false);
        root->addWidget(split);
        auto *left = new QWidget;
        auto *leftColumn = new QVBoxLayout(left);
        leftColumn->setContentsMargins(0, 0, 0, 0);
        buildStructure(leftColumn);
        left->setMinimumWidth(240);
        split->addWidget(left);
        properties = new QScrollArea;
        properties->setObjectName("maquette-properties-area");
        properties->setWidgetResizable(true);
        properties->setMinimumWidth(340);
        properties->setHorizontalScrollBarPolicy(Qt::ScrollBarAlwaysOff);
        split->addWidget(properties);
        views = new QStackedWidget;
        split->addWidget(views);
        split->setStretchFactor(2, 1);
        split->setSizes({260, 350, 870});

        surfacePage = new QWidget;
        auto *surfaceColumn = new QVBoxLayout(surfacePage);
        surfaceColumn->setContentsMargins(0, 0, 0, 0);
        host = new QWidget;
        host->setObjectName("live-mixer-layout");
        (new QVBoxLayout(host))->setContentsMargins(0, 0, 0, 0);
        surfaceColumn->addWidget(host, 1);
        unfoldAll = new QPushButton;
        unfoldAll->setObjectName("maquette-unfold");
        connect(unfoldAll, &QPushButton::clicked, this, [this] {
            const bool one = unfolded.size() > 1;
            unfolded = {document.stripOrder().value(0)};
            for (int i = 0; !one && i < sources(); ++i)
                unfolded.insert(i);
            redraw.start(0);
        });
        surfaceColumn->addWidget(unfoldAll, 0, Qt::AlignRight);
        views->addWidget(surfacePage);
        views->addWidget(buildTable());

        QFont small(role("fontSans"));
        small.setPixelSize(setup.theme->property("fontCaption").toInt());
        small.setBold(true);
        overlay = new MaquetteOverlay(host, {colors.accent, QColor(role("bgCanvas")), QColor(role("onAccent")), small});
        overlay->accentOf = [this](const Pick &part) {
            return accentOf(part);
        };
        overlay->picked = [this](const Pick &part) {
            choose(part);
        };
        overlay->hovered = [this](const Pick &part) {
            structure->hover = part;
            structure->viewport()->update();
        };
        overlay->unfolded = [this](int strip) {
            unfold(strip);
        };
        overlay->draggable = [this](const Pick &part) {
            return draggable(part);
        };
        overlay->accepts = [this](const Pick &what, const Pick &target) {
            return droppable(what, target);
        };
        overlay->dropped = [this](const Pick &what, const Pick &target) {
            if (what.kind == Pick::Strip ? document.moveStrip(what.id.toInt(), target.id.toInt())
                                         : document.place(what.id, target.id))
                refresh();
        };
        // While a processing is held, the tabs that take it stand out.
        overlay->dragging = [this](const Pick &part) {
            auto *bar = surface_->tabWidget()->tabBar();
            for (int i = 0; i <= document.tabs().size() && i < bar->count(); ++i)
                bar->setTabTextColor(i, part.kind == Pick::Family && draggable(part) ? colors.ok : QColor());
        };
    }

    ~MaquetteEditor() override { delete detached; }

    // The surface in its own window, at the size the portable opens with, beside the structure, the properties and the
    // table. The pick, the drops and the history stay shared.
    void detach(bool on)
    {
        if (on == !!detached)
            return;
        if (on) {
            detached = new SurfaceWindow;
            detached->setObjectName("maquette-surface-window");
            detached->setAttribute(Qt::WA_QuitOnClose, false);
            detached->setWindowTitle(tr("Surface · %1").arg(setup.modelName));
            detached->setWindowIcon(window()->windowIcon());
            // No parent window, which it would always cover: the style sheet has to be given again.
            detached->setStyleSheet(window()->styleSheet());
            // The answer to the close event may destroy nothing under way.
            detached->closing = [this] {
                QMetaObject::invokeMethod(this, [this] { detach(false); }, Qt::QueuedConnection);
            };
            for (const auto &[keys, back] : {std::pair{QKeySequence::Undo, true}, std::pair{QKeySequence::Redo, false}})
                connect(new QShortcut(keys, detached), &QShortcut::activated, this,
                        [this, back = back] { back ? undo() : redo(); });
            auto *notice = new QWidget;
            auto *column = new QVBoxLayout(notice);
            auto *where = text(tr("La surface est dans sa propre fenêtre."));
            where->setAlignment(Qt::AlignCenter);
            auto *front = new QPushButton(tr("La montrer"));
            connect(front, &QPushButton::clicked, this, [this] { showDetached(); });
            auto *back = new QPushButton(tr("La remettre ici"));
            back->setObjectName("maquette-attach");
            connect(back, &QPushButton::clicked, this, [this] { detach(false); }, Qt::QueuedConnection);
            column->addStretch();
            column->addWidget(where);
            column->addWidget(front, 0, Qt::AlignCenter);
            column->addWidget(back, 0, Qt::AlignCenter);
            column->addStretch();
            views->removeWidget(surfacePage);
            views->insertWidget(0, notice);
            auto *frame = new QVBoxLayout(detached);
            frame->addWidget(surfacePage);
            surfacePage->show();
            if (!detached->restoreGeometry(detachedPlace))
                detached->resize(Mixer::portableWindow.boundedTo(screen()->availableGeometry().size() * .94));
            detached->show();
            showTable(editing);
        } else {
            detachedPlace = detached->saveGeometry();
            auto *notice = views->widget(0);
            views->removeWidget(notice);
            views->insertWidget(0, surfacePage);
            notice->deleteLater();
            std::exchange(detached, nullptr)->deleteLater();
            showTable(false);
        }
        overlay->follow();
    }
    bool isDetached() const { return detached; }
    void showDetached()
    {
        if (!detached)
            return;
        detached->setWindowState(detached->windowState() & ~Qt::WindowMinimized);
        detached->show();
        detached->raise();
        detached->activateWindow();
    }

    void load(const QJsonObject &layout, const QByteArray &icon)
    {
        document.load(layout, icon);
        freshProperties = true;
        sync();
        if (changed)
            changed();
    }
    Mixer::Surface *surface() const { return surface_; }
    const Pick &picked() const { return pick; }
    MaquetteOverlay *marks() const { return overlay; }
    QSize neededSize() const { return needed; }
    QSize availableSize() const { return room; }
    QString pageName() const
    {
        const auto *tabs = surface_->tabWidget();
        return tabs->tabText(tabs->currentIndex());
    }
    void choose(const Pick &part)
    {
        if (part == pick || part.kind == Pick::None)
            return;
        pick = part;
        overlay->mark(pick);
        if (const int page = pageOf(pick); page >= 0 && page < surface_->tabWidget()->count())
            surface_->tabWidget()->setCurrentIndex(page);
        overlay->follow();
        // A processing present only on folded strips opens the first of them.
        if (const int strip = overlay->foldedHolder(pick); strip >= 0) {
            revealing = true;
            unfold(strip);
        } else
            overlay->reveal(pick);
        // The structure and the table keep their rows, so that the click under way still finds its own.
        QMetaObject::invokeMethod(
            this,
            [this] {
                showPick(structure);
                if (views->currentIndex() == 1)
                    showPick(table);
                fillProperties();
            },
            Qt::QueuedConnection);
        measure.start();
    }
    void showTable(bool on)
    {
        views->setCurrentIndex(on ? 1 : 0);
        if (on)
            fillTable();
        else
            overlay->follow();
        if (changed)
            changed();
    }
    bool tableShown() const { return views->currentIndex() == 1; }
    // Edit: the mouse picks. Try: the controls move, the maquette does not.
    void setEditing(bool on)
    {
        editing = on;
        if (!on)
            views->setCurrentIndex(0);
        overlay->setEditing(on);
        if (changed)
            changed();
    }
    bool isEditing() const { return editing; }
    void undo()
    {
        if (document.undo())
            refresh();
    }
    void redo()
    {
        if (document.redo())
            refresh();
    }
    MaquetteDocument::Adopted adopt(const QJsonObject &model)
    {
        const auto result = document.adopt(model);
        refresh();
        return result;
    }
};
