#pragma once
#include "MaquetteDocument.h"
#include "MaquettePalettes.h"
#include "MaquetteValues.h"
#include "MaquetteInstances.h"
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
        // One tab per lane, as the engine proposes it for this model.
        QJsonObject proposal;
        std::function<bool(QString, QString, QString)> openSheet;
        bool presentationOnly = false;
        QJsonArray parameterSlots;
        QJsonObject publicInterface;
    };
    MaquetteDocument document;
    // The document changed (edit, undo, load) or its measured size did.
    std::function<void()> changed;
    std::function<void(const QString &)> message;
    std::function<void()> adoptRequested;
    MaquetteInstances *instances = nullptr;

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
    QWidget *legacyStructure = nullptr;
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
    int pressedTab = -1;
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
            {"needle", tr("Aiguille")},   {"ticks", tr("Gradué")},    {"cap", tr("Sélecteur")},
            {"center", tr("Centre")}};
        return shapes;
    }
    static const QList<std::pair<QString, QString>> &faderShapes()
    {
        static const QList<std::pair<QString, QString>> shapes{
            {"classic", tr("Classique")}, {"wide", tr("Large gradué")},
            {"slim", tr("Fin")},          {"led", tr("LED")},
            {"console", tr("Console")},   {"fill", tr("Colonne")},
            {"bars", tr("Barre ↔")},      {"hslim", tr("Fin ↔")},
            {"hled", tr("LED ↔")},        {"hconsole", tr("Console ↔")},
            {"hblade", tr("Lame ↔")},     {"marker", tr("Repère")}};
        return shapes;
    }
    static const QList<std::pair<QString, QString>> &switchShapes()
    {
        static const QList<std::pair<QString, QString>> shapes{
            {"slide", tr("Glissière")}, {"segments", tr("Deux positions")}, {"key", tr("Touche lumineuse")},
            {"lamp", tr("Voyant")},     {"rocker", tr("Levier")},           {"power", tr("Marche")}};
        return shapes;
    }
    static QString standardShape(const QString &kind) { return kind == "switch" ? "slide" : "classic"; }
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
        const auto block = blockOf(part);
        const auto chosen
            = (block.isEmpty() ? document.style(familyIdOf(part)) : document.block(block))["color"].toString();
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
        const bool instanceMode = instances && instances->explicitMode();
        if (legacyStructure)
            legacyStructure->setVisible(!instanceMode);
        properties->setVisible(!instanceMode);
        if (instances) {
            instances->setVisible(!instanceMode || editing);
            instances->refresh();
        }
        rebuildSurface();
        if (instanceMode) {
            views->setCurrentIndex(0);
            unfoldAll->hide();
            measure.start();
            return;
        }
        unfoldAll->show();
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
        options.parameterSlots = setup.parameterSlots;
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
            if (!at || (drawn.size() == drawnTabs.size() && !drawnTabs.contains(drawn.value(at - 1))))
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
        QHash<QString, QString> selectedViews;
        if (surface_)
            for (int i = 0; i < surface_->tabWidget()->count(); ++i)
                if (const auto key = surface_->selectedView(i); !key.isEmpty())
                    selectedViews.insert(renamed(surface_->tabWidget()->widget(i)->objectName()), key);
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
        // The panel shows its own change: the surface is only drawn again by an undo.
        options.control = [this](const QJsonObject &control) {
            if (document.setControl(control) && changed)
                changed();
        };
        surface_ = new Mixer::Surface([] {}, options);
        if (instances && instances->explicitMode()) {
            host->layout()->addWidget(surface_);
            surface_->show();
            auto *tabs = surface_->tabWidget();
            tabs->setCurrentIndex(std::clamp(instances->currentPage(), 0, tabs->count() - 1));
            connect(tabs, &QTabWidget::currentChanged, this, [this](int page) {
                instances->selectPage(page);
                measure.start();
            });
            overlay->attach(surface_, sourceByLane());
            overlay->setEditing(editing);
            overlay->mark(pick.kind == Pick::Element ? pick : Pick{});
            return;
        }
        nameStrips(surface_);
        fold();
        auto *tabs = surface_->tabWidget();
        newTab = new QToolButton;
        newTab->setObjectName("maquette-new-tab");
        newTab->setText("+");
        newTab->setAccessibleName(tr("Ajouter un onglet"));
        newTab->setToolTip(
            tr("Ajouter un onglet, y déposer un traitement ou un couloir (%1 au plus)").arg(document.maxTabs));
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
        auto *bar = tabs->tabBar();
        bar->setContextMenuPolicy(Qt::CustomContextMenu);
        connect(bar, &QTabBar::customContextMenuRequested, this, [this, bar](QPoint at) {
            const int tab = bar->tabAt(at);
            if (!editing || tab < 0 || tab > document.tabs().size())
                return;
            surface_->tabWidget()->setCurrentIndex(tab);
            auto *menu = new QMenu(bar);
            menu->setAttribute(Qt::WA_DeleteOnClose);
            menu->addAction(tr("Carte et dimensions de l’onglet"), this, [this] { showMap(); });
            menu->addAction(tr("Sélecteur de tranches…"), this, [this, tab] { editSelector(tab); });
            if (tab > 0) {
                for (int dir : {-1, 1}) {
                    const int next = tab + dir;
                    menu->addAction(dir < 0 ? tr("Déplacer à gauche") : tr("Déplacer à droite"), this,
                                    [this, tab, next] {
                                        if (document.moveTab(tab, next))
                                            refresh();
                                    })
                        ->setEnabled(next > 0 && next <= document.tabs().size());
                }
            }
            menu->addAction(tr("Éditer le thème…"), this, [this] { editTheme(); });
            menu->popup(bar->mapToGlobal(at));
        });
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
        // An empty Mixeur is hidden: the first tab replaces it.
        tabs->setCurrentIndex(tabs->isTabVisible(again) ? again : 1);
        surface_->showEqualizer(equalizer);
        for (int i = 0; i < tabs->count(); ++i)
            if (const auto key = selectedViews.value(tabs->widget(i)->objectName()); !key.isEmpty())
                surface_->selectView(i, key);
        connect(tabs, &QTabWidget::currentChanged, this, [this] {
            measure.start();
            // The table of the page follows the page shown.
            if (pick.kind == Pick::All || !blockOf(pick).isEmpty())
                QMetaObject::invokeMethod(this, [this] { fillProperties(); }, Qt::QueuedConnection);
        });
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
            if (surface->scope[i])
                surface->scope[i]->setProperty("numeric", true);
            const auto lane = lanes.at(i).toObject();
            if (setup.graph.contains("host")) {
                const auto auxiliary = setup.graph["host"]["sidechain"].toObject();
                auto label = tr("Bus hôte · %1 voies").arg(lane["width"].toInt());
                if (document.presentationOnly()) {
                    if (setup.graph["host"]["input"]["lane"] == lane["id"])
                        label = tr("Entrée hôte · %1 voies").arg(lane["width"].toInt());
                    else if (setup.graph["host"]["output"]["lane"] == lane["id"])
                        label = tr("Sortie hôte · %1 voies").arg(lane["width"].toInt());
                    else
                        label = tr("Transit interne · %1 voies").arg(lane["width"].toInt());
                }
                if (auxiliary["lane"] == lane["id"])
                    label += tr(" · Sidechain %1 voie(s)").arg(auxiliary["width"].toInt());
                surface->pair(i, label);
                continue;
            }
            QList<int> inputs;
            for (const auto &channel : lane["inputs"].toArray())
                inputs << channel.toInt();
            QStringList channels = ranges(inputs);
            if (lane.contains("file"))
                channels << tr("Fichier audio");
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
        // Only the strips that share a page are folded: with one tab per lane, there is nothing to make room for.
        const auto crowded = crowdedStrips();
        for (auto *box : surface_->findChildren<QGroupBox *>()) {
            const int lane = box->property("mixerStrip").toInt(), strip = ranks.value(lane, -1);
            const bool main = box->objectName() == "mixer-strip";
            if ((!main && box->objectName() != "mixer-band") || qobject_cast<QStackedWidget *>(box->parentWidget())
                || strip < 0 || unfolded.contains(strip) || !crowded.contains(strip))
                continue;
            box->hide();
            if (!main)
                continue;
            auto *folded = new FoldedStrip(lane, box->title());
            auto *parent = box->parentWidget()->layout();
            // The stand-in takes the cell of its strip in a page laid out as a table.
            if (auto *grid = qobject_cast<QGridLayout *>(parent)) {
                int row = 0, column = 0, rows = 0, columns = 0;
                grid->getItemPosition(grid->indexOf(box), &row, &column, &rows, &columns);
                grid->addWidget(folded, row, column, rows, columns, Qt::AlignTop | Qt::AlignLeft);
            } else {
                auto *row = static_cast<QBoxLayout *>(parent);
                row->insertWidget(row->indexOf(box), folded, 0, Qt::AlignTop);
            }
            connect(folded, &QAbstractButton::clicked, this, [this, strip] { unfold(strip); });
        }
        unfoldAll->setVisible(!crowded.isEmpty());
        unfoldAll->setText(unfolded.size() > 1 ? tr("Une seule tranche") : tr("Déplier les tranches"));
    }
    QSet<int> crowdedStrips() const
    {
        QHash<int, QList<int>> pages;
        for (int strip = 0; strip < sources(); ++strip) {
            const auto key = QString("s%1").arg(strip);
            const int tab = document.blockTab(key);
            if (!document.selectorContainsLane(key))
                pages[tab] << strip;
        }
        QSet<int> crowded;
        for (const auto &strips : std::as_const(pages))
            if (strips.size() > 1)
                crowded.unite(QSet<int>(strips.begin(), strips.end()));
        return crowded;
    }
    void unfold(int strip)
    {
        if (unfolded.size() == 1)
            unfolded.clear();
        unfolded.insert(strip);
        redraw.start(0);
    }
    int pageOf(const Pick &part, bool onSurface) const
    {
        const auto id = familyIdOf(part);
        const auto *tabs = surface_->tabWidget();
        // A lane picked in a list opens its own tab; clicked in another one that shows a part of it, it stays there.
        if (part.kind == Pick::Strip || part.kind == Pick::Block) {
            int home = document.blockTab(blockOf(part));
            // A lane whose processings all left its tab opens the first one that shows it.
            auto holds = [&](int page) {
                const auto boxes = surface_->blocksOf(page);
                return std::any_of(boxes.begin(), boxes.end(), [&](const QGroupBox *box) {
                    return box->property("blockKey").toString() == blockOf(part);
                });
            };
            for (int page = 0; !holds(home) && page <= document.tabs().size(); ++page)
                if (holds(page))
                    home = page;
            return overlay->shows(part) && (onSurface || !home) ? -1 : home;
        }
        if (id == "output.eq") {
            for (int i = 0; i < tabs->count(); ++i)
                if (tabs->widget(i)->objectName() == "mixer-eq-tab")
                    return i;
            return 0;
        }
        if (id.isEmpty())
            return -1;
        if (const int tab = document.tab(id))
            return tab;
        // It stands with its lanes: the shown one if it has it, else the first that does.
        if (overlay->shows(part))
            return -1;
        for (int page = 0; page <= document.tabs().size(); ++page)
            for (const auto *box : surface_->blocksOf(page))
                for (const auto *panel : box->findChildren<QWidget *>())
                    if (panel->property("portableDsp") == id || panel->property("portableFamily") == id)
                        return page;
        return 0;
    }
    bool droppable(const Pick &what, const Pick &target) const
    {
        if (what == target)
            return false;
        if (const auto block = blockOf(what); !block.isEmpty())
            return !blockOf(target).isEmpty();
        if (what.kind != Pick::Setting || target.kind != Pick::Setting)
            return false;
        const auto *family = document.familyOf(what.id);
        return family && family == document.familyOf(target.id) && document.grid(*family).contains(what.id)
            && document.grid(*family).contains(target.id);
    }
    bool draggable(const Pick &part) const
    {
        // A lane goes to another tab or to another cell. A band stays with its lane: it only changes cells.
        if (const auto block = blockOf(part); !block.isEmpty())
            return !block.contains('.') || surface_->blocksOf(shownPage()).size() > 1;
        const auto *family = document.family(familyIdOf(part));
        return family && (part.kind == Pick::Family ? family->movable : document.grid(*family).contains(part.id));
    }
    // Two strips dropped on each other in a plain row exchange their rank; elsewhere, the blocks exchange their cells.
    void dropBlock(const Pick &what, const Pick &target)
    {
        const int page = shownPage();
        if (what.kind == Pick::Strip && target.kind == Pick::Strip
            && document.table(MaquetteDocument::pageTable(page)).isEmpty()) {
            if (document.moveStrip(what.id.toInt(), target.id.toInt()))
                refresh();
            return;
        }
        const auto grid = gridOf(page);
        const auto to = grid.rects.value(blockOf(target));
        if (grid.rects.contains(blockOf(what)) && grid.rects.contains(blockOf(target)))
            sendTo(grid, blockOf(what), to.y() * grid.columns + to.x());
    }
    // What a tab takes: a processing that may leave its lane, or a whole lane.
    bool changesTab(const Pick &part) const
    {
        const auto block = blockOf(part);
        return block.isEmpty() ? part.kind == Pick::Family && draggable(part) : !block.contains('.');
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
        if (editing && surface_ && target == surface_->tabWidget()->tabBar()
            && (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::MouseButtonRelease)) {
            const auto *mouse = static_cast<QMouseEvent *>(event);
            if (mouse->button() == Qt::LeftButton) {
                const int tab = surface_->tabWidget()->tabBar()->tabAt(mouse->position().toPoint());
                if (event->type() == QEvent::MouseButtonPress)
                    pressedTab = tab;
                else if (document.moveTab(std::exchange(pressedTab, -1), tab)) {
                    openAfterRedraw = tab;
                    refresh();
                }
            }
        }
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
        const int tab = changesTab(what) ? dropTab(target, drop->position().toPoint()) : -1;
        // Entering the bar only opens the exchange: the tab under the pointer decides at each move.
        drop->setAccepted(tab >= 0 || event->type() == QEvent::DragEnter);
        if (event->type() == QEvent::Drop && tab >= 0)
            blockOf(what).isEmpty() ? moveFamily(what.id, tab) : moveLane(blockOf(what), tab);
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

    void moveLane(const QString &key, int tab)
    {
        if (tab != document.blockTab(key) && document.selectorContainsLane(key)) {
            if (message)
                message(
                    tr("Retirez la tranche et ses branches du sélecteur avant de les déplacer vers un autre onglet."));
            return;
        }
        if (!document.moveBlockTo(key, tab))
            return;
        openAfterRedraw = tab;
        revealing = true;
        refresh();
    }

    // ---- Structure
    void fillStructure()
    {
        syncing = true;
        // The rows are redrawn after each edit: what was open, closed or scrolled stays as it was.
        const auto pathOf = [](const QTreeWidgetItem *item) {
            const auto part = Tree::partOf(item);
            QString path = part.kind != Pick::None ? QString("%1:%2").arg(int(part.kind)).arg(part.id) : item->text(0);
            for (const auto *up = item->parent(); up; up = up->parent())
                path.prepend(up->text(0) + "/");
            return part.kind == Pick::Family || part.kind == Pick::Strip
                ? QString("%1:%2").arg(int(part.kind)).arg(part.id)
                : path;
        };
        QHash<QString, bool> open;
        for (QTreeWidgetItemIterator it(structure, QTreeWidgetItemIterator::HasChildren); *it; ++it)
            open.insert(pathOf(*it), (*it)->isExpanded());
        const int offset = structure->verticalScrollBar()->value();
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
                for (const auto &band : bandsOf(strip))
                    Tree::setPart(new QTreeWidgetItem(row, {shortName(band)}), {Pick::Block, band});
                row->setExpanded(true);
            }
            head->setExpanded(true);
        }
        if (const auto others = otherBlocks(); !others.isEmpty()) {
            auto *head = new QTreeWidgetItem(structure, {tr("Bus et sorties")});
            head->setFlags(Qt::ItemIsEnabled);
            head->setForeground(0, colors.muted);
            for (const auto &key : others)
                Tree::setPart(new QTreeWidgetItem(head, {surface_->blockName(key)}), {Pick::Block, key});
            head->setExpanded(true);
        }
        const auto pages
            = QStringList{tr("Avec leur couloir")} + document.tabs() + QStringList{tr("Égaliseur des sorties")};
        for (int page = 0; page < pages.size(); ++page) {
            const bool equalizer = page == pages.size() - 1;
            QList<const MaquetteDocument::Family *> families;
            for (const auto &family : document.families())
                if (equalizer ? family.id == "output.eq" : family.id != "output.eq" && document.tab(family.id) == page)
                    families << &family;
            // A tab that only holds lanes is listed with them.
            const bool lanes = page > 0 && !equalizer && !surface_->blocksOf(page).isEmpty();
            if ((equalizer || lanes) && families.isEmpty())
                continue;
            auto *head = new QTreeWidgetItem(structure, {pages[page]});
            head->setFlags(Qt::ItemIsEnabled);
            head->setForeground(0, colors.muted);
            for (const auto *family : families)
                fillFamily(head, *family);
            head->setExpanded(true);
        }
        for (QTreeWidgetItemIterator it(structure, QTreeWidgetItemIterator::HasChildren); *it; ++it)
            if (const auto known = open.constFind(pathOf(*it)); known != open.constEnd())
                (*it)->setExpanded(*known);
        structure->doItemsLayout();
        structure->verticalScrollBar()->setValue(offset);
        showPick(structure);
        syncing = false;
    }
    QStringList bandsOf(int strip) const
    {
        const auto lanes = setup.graph["lanes"].toArray();
        QStringList keys;
        for (const auto &[lane, rank] : sourceByLane().asKeyValueRange())
            for (int b = 0; rank == strip && b < lanes.at(lane)["bands"].toArray().size(); ++b)
                keys << Mixer::blockKey(lanes, lane, b);
        return keys;
    }
    // Under its strip or in a narrow cell, a band does not repeat the name of the strip.
    QString shortName(const QString &key) const
    {
        const auto lanes = setup.graph["lanes"].toArray();
        if (!key.contains(".b") || !document.block(key)["label"].toString().isEmpty())
            return surface_->blockName(key);
        for (int i = 0; i < lanes.size(); ++i)
            for (int b = 0; b < lanes.at(i)["bands"].toArray().size(); ++b)
                if (Mixer::blockKey(lanes, i, b) == key)
                    return lanes.at(i)["bands"].toArray().at(b)["name"].toString();
        return key;
    }
    QStringList otherBlocks() const
    {
        const auto lanes = setup.graph["lanes"].toArray();
        QStringList keys;
        for (int i = 0; i < lanes.size(); ++i)
            for (int b = -1; lanes.at(i)["kind"] != "source" && b < lanes.at(i)["bands"].toArray().size(); ++b)
                keys << Mixer::blockKey(lanes, i, b);
        return keys;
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
            auto *row = new QTreeWidgetItem(parent, {document.listName(key), surface_->savedText(key)});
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
                auto *row = new QTreeWidgetItem(
                    head,
                    {document.param(key)->name
                         + (document.ambiguous(key) ? " · " + document.identifier(key) : QString()),
                     surface_->savedText(key), document.label(key), frozen ? tr("Figé") : tr("Visible")});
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
                if (document.presentationOnly())
                    row->setToolTip(1, tr("Valeur du circuit · éditeur de chaîne"));
                else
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
    void shapes(QVBoxLayout *into, const QString &caption, const QString &kind, const QString &current,
                const QColor &accent, const QString &inherited, std::function<void(const QString &)> act,
                const QString &follow = tr("Comme le reste"))
    {
        into->addWidget(text(caption));
        auto *grid = new QGridLayout;
        grid->setSpacing(4);
        const bool fader = kind == "fader", toggle = kind == "switch";
        const int perRow = toggle ? 2 : 3;
        auto entries = fader ? faderShapes() : toggle ? switchShapes() : knobShapes();
        if (!inherited.isEmpty())
            entries.prepend({QString(), follow});
        auto tinted = colors;
        tinted.accent = accent;
        int cell = 0;
        for (const auto &[value, name] : entries) {
            // The picture is the brick itself, drawn by the code of the portable.
            Mixer::Scale scale;
            scale.decimals = 2;
            const auto shape = value.isEmpty() ? inherited : value;
            std::unique_ptr<QWidget> brick;
            if (toggle) {
                Mixer::Look look;
                look.toggle = Mixer::Switch::styleOf(shape);
                brick = std::make_unique<Mixer::Switch>(QString(), tr("Actif"), tr("Contourné"), true, tinted, look);
            } else if (fader)
                brick = std::make_unique<Mixer::Fader>(QString(), scale, .7, tinted, Mixer::Fader::styleOf(shape));
            else
                brick = std::make_unique<Mixer::Knob>(QString(), scale, .6, tinted, Mixer::Knob::styleOf(shape));
            brick->setAttribute(Qt::WA_TranslucentBackground);
            brick->setParent(properties);
            const bool flat = shape == "drag" || shape == "slider" || shape == "blade"
                || (fader && Mixer::Fader::liesDown(Mixer::Fader::styleOf(shape)));
            if (toggle) {
                brick->ensurePolished();
                brick->resize(brick->sizeHint());
            } else
                brick->resize(flat ? QSize(76, 34) : shape == "column" ? QSize(40, 64) : QSize(64, 64));
            auto *button = new QToolButton;
            button->setObjectName(QString("maquette-shape-%1").arg(value.isEmpty() ? "inherit" : value));
            button->setCheckable(true);
            button->setChecked(value == current);
            button->setToolButtonStyle(Qt::ToolButtonTextUnderIcon);
            button->setIconSize(toggle ? QSize(130, 26) : QSize(76, 64));
            button->setIcon(brick->grab());
            button->setText(name);
            button->setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Fixed);
            connect(button, &QToolButton::clicked, this, [button, value = value, current, act] {
                button->setChecked(value == current);
                if (value != current)
                    act(value);
            });
            grid->addWidget(button, cell / perRow, cell % perRow);
            ++cell;
        }
        into->addLayout(grid);
    }
    // Values written in the unit shown by the control. False when the text is not a value of its range.
    bool typeValue(const QString &key, const QString &typed)
    {
        if (document.presentationOnly())
            return false;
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
        QList<Swatch> namings;
        if (!family.isEmpty())
            namings << inherited;
        namings << Swatch{"name", tr("Nom court"), {}, {}} << Swatch{"id", tr("Identifiant"), {}, {}};
        palette(into, tr("Noms des réglages · l’identifiant distingue les homonymes"), "maquette-names-", namings,
                family.isEmpty() ? own["names"].toString("name") : own["names"].toString(), {}, 2,
                [set](const QString &value) { set("names", value.isEmpty() ? QJsonValue() : QJsonValue(value)); });
        palette(into, tr("Place du libellé"), "maquette-label-", places,
                family.isEmpty() ? own["labelPlace"].toString("above") : own["labelPlace"].toString(), {}, 2,
                [set](const QString &value) { set("labelPlace", value.isEmpty() ? QJsonValue() : QJsonValue(value)); });
    }
    // ---- Tables: the settings of a panel, the strips and the bands of a page. Same rule as the portable.
    struct Grid
    {
        QString id;
        QList<MaquettePalettes::CellMap::Item> items;
        QList<QSize> spans;
        QList<int> pins;
        int columns = 4, most = 8;
        QColor accent;
        MaquetteDocument::Rects rects;
        void place()
        {
            const auto cells = Mixer::gridCells(spans, pins, columns);
            for (qsizetype i = 0; i < items.size(); ++i) {
                items[i].cell = cells[i];
                items[i].pinned = pins[i] >= 0;
                rects[items[i].key] = cells[i];
            }
        }
    };
    using Line = MaquettePalettes::CellMap::Line;
    Line line;
    QString lineTable;
    void refused(const Grid &grid, Line which)
    {
        if (!message)
            return;
        message(MaquetteDocument::crossed(grid.rects, which.row, which.at)
                    ? tr("Un élément de plusieurs cases traverse cet endroit. Insérez avant ou après lui.")
                    : tr("Ce tableau ne peut pas s’agrandir davantage (%1 colonnes au plus).").arg(grid.most));
    }
    void sendTo(const Grid &grid, const QString &key, int cell)
    {
        if (document.put(grid.id, grid.rects, grid.columns, key, cell))
            refresh();
        else
            noRoom();
    }
    void noRoom()
    {
        if (message)
            message(tr("Pas assez de cases libres à cet endroit. Insérez une ligne vide, ou réduisez l’élément."));
    }
    Grid gridOf(const MaquetteDocument::Family &family) const
    {
        Grid grid;
        grid.id = family.id;
        grid.columns = document.columns(family.id);
        grid.most = document.maxFamilyColumns;
        grid.accent = accentOf({Pick::Family, family.id});
        for (const auto &key : document.order(family.id)) {
            if (document.frozen(key))
                continue;
            // Homonyms read by their identifier: the cell has no room for both.
            grid.items << MaquettePalettes::CellMap::Item{
                key,
                document.ambiguous(key) ? document.identifier(key) : document.nameOf(key),
                {},
                false,
                QString("%1 · %2").arg(document.nameOf(key), document.identifier(key))};
            grid.spans << MaquetteDocument::spanOf(document.size(key));
            grid.pins << document.cell(key);
        }
        if (!grid.items.isEmpty())
            addCaptions(grid);
        grid.place();
        return grid;
    }
    void addCaptions(Grid &grid) const
    {
        const auto table = document.table(grid.id);
        const auto captions = table["elements"].toObject();
        for (const auto &key : Mixer::Table::order(captions)) {
            const auto kind = kindOf(captions[key]);
            const auto text = kind == "text" ? captions[key]["text"].toString()
                : kind == "link-player"      ? tr("Lecteur Link Audio")
                : kind == "spectrogram"      ? tr("Spectrographe")
                : kind == "meter"            ? tr("Vumètre")
                : kind == "control"          ? document.nameOf(captions[key]["control"].toString())
                                             : captions[key]["text"].toString(tr("X/Y"));
            const auto told = kind == "text"               ? tr("Étiquette · %1").arg(text)
                : kind == "control"                        ? tr("Commande liée · %1").arg(text)
                : kind == "meter" || kind == "spectrogram" ? text
                                                           : tr("Surface · %1 et %2")
                                                                 .arg(document.nameOf(captions[key]["x"].toString()),
                                                                      document.nameOf(captions[key]["y"].toString()));
            grid.items << MaquettePalettes::CellMap::Item{key, text, {}, false, told};
            grid.spans << Mixer::Table::spanOf(captions[key].toObject());
            grid.pins << table["cells"][key].toInt(-1);
        }
    }
    int shownPage() const
    {
        const int page = surface_->tabWidget()->currentIndex();
        return page <= document.tabs().size() ? page : 0;
    }
    Grid gridOf(int page) const
    {
        Grid grid;
        grid.id = MaquetteDocument::pageTable(page);
        const auto table = document.table(grid.id);
        const auto boxes = surface_->pageBlocksOf(page);
        grid.columns = table["columns"].toInt(std::clamp(int(boxes.size()), 1, Mixer::mostPageColumns));
        grid.most = document.maxPageColumns;
        grid.accent = colors.accent;
        for (const auto *box : boxes) {
            const auto key = Mixer::Surface::pageBlockKey(box);
            const auto span = table["spans"][key].toArray();
            const auto label
                = box->objectName() == "mixer-view-selector" ? tr("Sélecteur de tranches") : shortName(key);
            grid.items << MaquettePalettes::CellMap::Item{
                key, label, {}, false, box->objectName() == "mixer-view-selector" ? label : surface_->blockName(key)};
            grid.spans << QSize(std::max(1, span.at(0).toInt()), std::max(1, span.at(1).toInt()));
            grid.pins << table["cells"][key].toInt(-1);
        }
        addCaptions(grid);
        grid.place();
        return grid;
    }
    Pick pickOf(const QString &block) const
    {
        return block.startsWith('s') && !block.contains('.') ? Pick{Pick::Strip, block.mid(1)}
                                                             : Pick{Pick::Block, block};
    }
    // Block a pick stands for in the table of a page, if any.
    static QString blockOf(const Pick &part)
    {
        return part.kind == Pick::Strip ? "s" + part.id : part.kind == Pick::Block ? part.id : QString();
    }
    // Room a line takes now on the surface, to start from what is seen.
    int measured(const Grid &grid, Line which) const
    {
        const QGridLayout *layout = nullptr;
        if (MaquetteDocument::isPage(grid.id)) {
            if (const auto *page = surface_->tabWidget()->widget(grid.id.mid(5).toInt()))
                if (const auto *ground = page->findChild<QWidget *>("mixer-table"))
                    layout = qobject_cast<QGridLayout *>(ground->layout());
        } else
            for (auto *frame : surface_->findChildren<QFrame *>("brick-panel"))
                if (!layout && frame->property("portableDsp") == grid.id && frame->isVisibleTo(surface_))
                    layout = static_cast<Mixer::Panel *>(frame)->grid;
        if (!layout || which.at >= (which.row ? layout->rowCount() : layout->columnCount()))
            return which.row ? 60 : 80;
        const auto cell = layout->cellRect(which.row ? which.at : 0, which.row ? 0 : which.at);
        return std::max(8, which.row ? cell.height() : cell.width());
    }
    // Caption being edited, and the table that holds it.
    QString caption, captionTable;
    void chooseCaption(const QString &table, const QString &key)
    {
        caption = key;
        captionTable = table;
        QMetaObject::invokeMethod(this, [this] { fillProperties(); }, Qt::QueuedConnection);
    }
    static QString kindOf(const QJsonValue &element) { return element["kind"].toString("text"); }
    // Lane of the elements of a table: the one of the page picked or shown, or a lane that has the processing.
    QString laneFor(const QString &table) const
    {
        const auto lanes = setup.graph["lanes"].toArray();
        if (MaquetteDocument::isPage(table)) {
            if (const auto block = blockOf(pick).section('.', 0, 0); !block.isEmpty())
                return block;
            for (const auto *box : surface_->blocksOf(shownPage()))
                return box->property("blockKey").toString().section('.', 0, 0);
            return Mixer::blockKey(lanes, 0);
        }
        for (int i = 0; i < lanes.size(); ++i)
            for (const auto &op : lanes.at(i)["ops"].toArray())
                if (op.toObject()["family"].toString() == table)
                    return Mixer::blockKey(lanes, i);
        return {};
    }
    // Controls that an axis can turn in a lane, in the order of the sound: name shown, key.
    QList<std::pair<QString, QString>> axesOf(const QString &laneKey) const
    {
        QList<std::pair<QString, QString>> list;
        const auto lanes = setup.graph["lanes"].toArray();
        QSet<QString> listed;
        for (int i = 0; i < lanes.size(); ++i) {
            if (Mixer::blockKey(lanes, i) != laneKey)
                continue;
            for (const auto &op : lanes.at(i)["ops"].toArray()) {
                const auto id = op.toObject()["family"].toString();
                const auto *family = document.family(id);
                if (!family || id == "output.eq" || listed.contains(id))
                    continue;
                listed << id;
                for (const auto &param : family->params)
                    if ((param.brick == "knob" || param.brick == "fader") && !document.frozen(param.key))
                        list << std::pair{document.titleOf(id) + " · " + document.nameOf(param.key), param.key};
            }
        }
        return list;
    }
    // Moments read by the spectra and the added meters, once each. The portable has a limit for the whole model.
    int measuredCount() const
    {
        const auto ui = document.ui();
        const auto lanes = setup.graph["lanes"].toArray();
        int count = 0;
        for (int i = 0; i < lanes.size(); ++i) {
            const auto key = Mixer::blockKey(lanes, i);
            QSet<QString> points;
            for (const auto &at : document.probes(key))
                points << at;
            const auto dsp = ui["dsp"].toObject();
            const auto ops = lanes.at(i)["ops"].toArray();
            for (int op = 0; op < ops.size(); ++op)
                for (const auto &element : dsp[ops.at(op)["family"].toString()]["elements"].toObject())
                    if ((kindOf(element) == "meter" || kindOf(element) == "spectrogram"))
                        points << Mixer::pointId(lanes.at(i).toObject(), op);
            for (const QJsonValue page : ui["pages"].toObject())
                for (const QJsonValue element : page["elements"].toObject())
                    if ((kindOf(element) == "meter" || kindOf(element) == "spectrogram") && element["lane"] == key)
                        points << element["at"].toString("end");
            points.remove("end");
            count += int(points.size());
        }
        return count;
    }
    // Takes the last edit back when it measures more than the portable accepts.
    void checkMeasures()
    {
        if (measuredCount() > document.maxProbes) {
            document.undo();
            tooManyMeasures();
        }
        refresh();
    }
    void tooManyMeasures()
    {
        if (message)
            message(tr("Le portable mesure %1 moments au plus en cours de couloir, spectres et vumètres compris. "
                       "Retirez-en un, ou mesurez à la fin.")
                        .arg(document.maxProbes));
    }
    // A panel names its own parameter; a page names a specific operation, even when a family occurs twice.
    QList<std::pair<QString, QString>> linkedTargets(const QString &table, const QString &laneKey,
                                                     bool toggle = false) const
    {
        QList<std::pair<QString, QString>> result;
        const bool page = MaquetteDocument::isPage(table);
        const auto lanes = setup.graph["lanes"].toArray();
        for (int i = 0; i < lanes.size(); ++i) {
            if (Mixer::blockKey(lanes, i) != laneKey)
                continue;
            if (!toggle && page && document.family("band") && !document.frozen("band.level"))
                for (const QJsonValue band : lanes.at(i)["bands"].toArray()) {
                    const auto id = band["id"].toString();
                    if (!id.isEmpty())
                        result << std::pair{document.nameOf("band.level") + " · " + band["name"].toString() + " (" + id
                                                + ")",
                                            id + ":band.level"};
                }
            for (const auto &item : lanes.at(i)["ops"].toArray()) {
                const auto op = item.toObject();
                const auto familyId = op["family"].toString();
                if ((!page && familyId != table) || familyId == "output.eq")
                    continue;
                const auto *family = document.family(familyId);
                if (!family)
                    continue;
                for (const auto &param : family->params) {
                    const auto argument = param.key.section('.', -1);
                    const bool bypass = toggle && argument == "active";
                    const auto declared = op["controls"].toArray();
                    const bool boolean = std::any_of(declared.begin(), declared.end(), [&](const QJsonValue &c) {
                        return c["control"] == argument && c["type"] == "boolean";
                    });
                    if ((toggle ? param.brick != "switch" : (param.brick != "knob" && param.brick != "fader"))
                        || document.frozen(param.key)
                        || (bypass ? (!page || !op["inserted"].toBool())
                                   : (!op["args"].toObject().contains(argument) || (toggle && !boolean))))
                        continue;
                    const auto id = page ? op["id"].toString() + ":" + param.key : param.key;
                    const auto title = document.titleOf(familyId) + " · " + document.nameOf(param.key);
                    result << std::pair{page ? title + " (" + op["id"].toString() + ")" : title, id};
                }
                if (!page)
                    break;
            }
        }
        return result;
    }
    static void setLinkedTarget(QJsonObject &element, const QString &target, bool page)
    {
        element["control"] = page ? target.section(':', -1) : target;
        if (page)
            element["op"] = target.section(':', 0, -2);
    }
    // A new element of the library, ready to be placed.
    QJsonObject newElement(const QString &kind, const QString &table) const
    {
        const bool page = MaquetteDocument::isPage(table);
        QJsonObject element{{"kind", kind}};
        if (page)
            element["lane"] = laneFor(table);
        if (kind == "link-player") {
            if (!page)
                return {};
            const auto lanes = setup.graph["lanes"].toArray();
            QSet<QString> placed;
            for (const QJsonValue page : document.ui()["pages"].toObject())
                for (const QJsonValue item : page["elements"].toObject())
                    if (kindOf(item) == "link-player")
                        placed.insert(item["lane"].toString());
            for (int i = 0; i < lanes.size(); ++i)
                if (lanes.at(i)["file"]["link"].toBool() && !placed.contains(Mixer::blockKey(lanes, i))) {
                    element["lane"] = Mixer::blockKey(lanes, i);
                    return element;
                }
            return {};
        }
        if (kind == "text")
            return {{"text", tr("Étiquette")}};
        if (kind == "meter" || kind == "spectrogram")
            return element;
        if (kind == "control" || kind == "linked-knob" || kind == "linked-fader" || kind == "linked-switch") {
            const auto targets = linkedTargets(table, laneFor(table), kind == "linked-switch");
            if (targets.isEmpty())
                return {};
            element["kind"] = "control";
            element["render"] = kind == "linked-switch" ? "switch" : kind == "linked-knob" ? "knob" : "fader";
            setLinkedTarget(element, targets.first().second, page);
            return element;
        }
        const auto axes = axesOf(laneFor(table));
        // The processing of the panel first.
        QStringList keys;
        for (const auto &axis : axes)
            if (page || axis.second.startsWith(table + "."))
                keys << axis.second;
        for (const auto &axis : axes)
            if (!keys.contains(axis.second))
                keys << axis.second;
        if (keys.isEmpty())
            return {};
        element["x"] = keys[0];
        element["y"] = keys.value(1, keys[0]);
        return element;
    }
    // Drop-down list that lets the wheel scroll the properties.
    struct Choices : QComboBox
    {
        void wheelEvent(QWheelEvent *event) override { event->ignore(); }
    };
    QComboBox *pickList(QVBoxLayout *into, const QString &title, const char *name,
                        const QList<std::pair<QString, QString>> &entries, const QString &current,
                        std::function<void(const QString &)> act)
    {
        into->addWidget(text(title));
        auto *list = new Choices;
        list->setObjectName(name);
        list->setAccessibleName(title);
        list->setSizeAdjustPolicy(QComboBox::AdjustToMinimumContentsLengthWithIcon);
        list->setMinimumContentsLength(12);
        for (const auto &[shown, value] : entries)
            list->addItem(shown, value);
        list->setCurrentIndex(std::max(0, list->findData(current)));
        connect(list, &QComboBox::activated, this, [list, act] { act(list->currentData().toString()); });
        into->addWidget(list);
        return list;
    }
    void laneProperty(QVBoxLayout *into, const Grid &grid, const QJsonObject &known)
    {
        if (!MaquetteDocument::isPage(grid.id))
            return;
        QList<std::pair<QString, QString>> entries;
        const auto lanes = setup.graph["lanes"].toArray();
        for (int i = 0; i < lanes.size(); ++i)
            if (kindOf(known) != "link-player" || lanes.at(i)["file"]["link"].toBool())
                entries << std::pair{shortName(Mixer::blockKey(lanes, i)), Mixer::blockKey(lanes, i)};
        pickList(into, tr("Couloir"), "maquette-element-lane", entries, known["lane"].toString(),
                 [this, grid, key = caption, known, kind = kindOf(known)](const QString &lane) {
                     // The moments and the controls are those of a lane: another one starts from its own.
                     auto next = kind == "control" || kind == "link-player" ? known : newElement(kind, grid.id);
                     next["lane"] = lane;
                     if (kind == "control") {
                         const auto targets = linkedTargets(grid.id, lane, known["render"] == "switch");
                         if (targets.isEmpty()) {
                             if (message)
                                 message(tr("Ce couloir n’a pas de réglage compatible à lier."));
                             refresh();
                             return;
                         }
                         setLinkedTarget(next, targets.first().second, true);
                     }
                     if (kind == "pad") {
                         const auto axes = axesOf(lane);
                         if (axes.isEmpty())
                             return;
                         next["x"] = axes[0].second;
                         next["y"] = axes.value(1, axes[0]).second;
                     }
                     document.replaceCaption(grid.id, key, next);
                     refresh();
                 });
    }
    void meterProperties(QVBoxLayout *into, const Grid &grid, const QJsonObject &known)
    {
        laneProperty(into, grid, known);
        if (MaquetteDocument::isPage(grid.id)) {
            QList<std::pair<QString, QString>> moments;
            for (const auto &moment : momentsOf(known["lane"].toString()))
                moments << std::pair{moment.name, moment.point};
            pickList(into, tr("À quel moment mesurer ?"), "maquette-element-at", moments, known["at"].toString("end"),
                     [this, id = grid.id, key = caption](const QString &at) {
                         document.editCaption(id, key, "at", at == "end" ? QJsonValue() : QJsonValue(at));
                         checkMeasures();
                     });
        } else
            into->addWidget(text(tr("Mesure le signal après ce traitement, sur chaque tranche.")));
        if (kindOf(known) == "spectrogram")
            return;
        auto *row = new QGridLayout;
        int index = 0;
        for (const auto &[value, name] :
             {std::pair{"bars", tr("Barres")}, std::pair{"leds", tr("Segments")}, std::pair{"needle", tr("Aiguilles")},
              std::pair{"numeric", tr("Numérique")}, std::pair{"peak", tr("Crêtes")}, std::pair{"signal", tr("Signal")},
              std::pair{"clip", tr("Clip")}}) {
            auto *button = choice(name, known["shape"].toString("bars") == value,
                                  [this, id = grid.id, key = caption, value = QString(value)] {
                                      document.editCaption(id, key, "shape", value == "bars" ? QJsonValue() : value);
                                      refresh();
                                  });
            button->setObjectName(QString("maquette-meter-%1").arg(value));
            row->addWidget(button, index / 3, index % 3);
            ++index;
        }
        into->addLayout(row);
    }
    void padProperties(QVBoxLayout *into, const Grid &grid, const QJsonObject &known)
    {
        laneProperty(into, grid, known);
        const bool page = MaquetteDocument::isPage(grid.id);
        const auto axes = axesOf(page ? known["lane"].toString() : laneFor(grid.id));
        for (const auto &[field, title] : {std::pair{"x", tr("Axe horizontal")}, std::pair{"y", tr("Axe vertical")}}) {
            auto entries = axes;
            const auto now = known[field].toString();
            if (std::none_of(axes.begin(), axes.end(), [&](const auto &axis) { return axis.second == now; }))
                entries.prepend({tr("%1 · figé").arg(document.nameOf(now)), now});
            pickList(into, title, field[0] == 'x' ? "maquette-pad-x" : "maquette-pad-y", entries, now,
                     [this, id = grid.id, key = caption, field = field](const QString &control) {
                         document.editCaption(id, key, field, control);
                         refresh();
                     });
        }
    }
    void linkedProperties(QVBoxLayout *into, const Grid &grid, const QJsonObject &known)
    {
        laneProperty(into, grid, known);
        const bool page = MaquetteDocument::isPage(grid.id);
        auto targets
            = linkedTargets(grid.id, page ? known["lane"].toString() : laneFor(grid.id), known["render"] == "switch");
        const auto current
            = page ? known["op"].toString() + ":" + known["control"].toString() : known["control"].toString();
        if (std::none_of(targets.begin(), targets.end(), [&](const auto &target) { return target.second == current; }))
            targets.prepend({tr("Réglage figé ou absent"), current});
        pickList(into, tr("Paramètre DSP"), "maquette-linked-target", targets, current,
                 [this, grid, known, key = caption, page](const QString &target) {
                     auto next = known;
                     setLinkedTarget(next, target, page);
                     document.replaceCaption(grid.id, key, next);
                     refresh();
                 });
        const auto render = known["render"].toString();
        if (render != "switch")
            pickList(into, tr("Présentation"), "maquette-linked-render",
                     {{tr("Potentiomètre"), "knob"}, {tr("Fader"), "fader"}}, render,
                     [this, grid, known, key = caption](const QString &render) {
                         auto next = known;
                         next["render"] = render;
                         next.remove("shape");
                         document.replaceCaption(grid.id, key, next);
                         refresh();
                     });
        shapes(into, tr("Forme"), render, known["shape"].toString(render == "switch" ? "slide" : "classic"),
               colors.accent, {}, [this, grid, key = caption](const QString &shape) {
                   document.editCaption(grid.id, key, "shape", shape);
                   refresh();
               });
    }
    void captionProperties(QVBoxLayout *into, const Grid &grid)
    {
        const auto known = document.captions(grid.id)[caption].toObject();
        const auto kind = kindOf(known);
        const bool label = kind == "text";
        into->addWidget(text(tr("Élément")));
        auto *kinds = new QGridLayout;
        for (const auto &[value, name] :
             {std::pair{"text", tr("Étiquette")}, std::pair{"meter", tr("Vumètre")},
              std::pair{"spectrogram", tr("Spectrographe")}, std::pair{"pad", tr("Surface X/Y")},
              std::pair{"control", tr("Commande liée")}}) {
            auto *button = choice(name, kind == value, [this, grid, key = caption, value = QString(value)] {
                if (const auto next = newElement(value, grid.id); !next.isEmpty())
                    document.replaceCaption(grid.id, key, next);
                checkMeasures();
            });
            button->setObjectName(QString("maquette-element-%1").arg(value));
            button->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Fixed);
            kinds->addWidget(button, kinds->count() / 2, kinds->count() % 2);
        }
        into->addLayout(kinds);
        if (kind == "link-player")
            laneProperty(into, grid, known);
        if (kind == "meter" || kind == "spectrogram")
            meterProperties(into, grid, known);
        if (kind == "pad")
            padProperties(into, grid, known);
        if (kind == "control")
            linkedProperties(into, grid, known);
        if (kind != "meter" && kind != "spectrogram" && kind != "control" && kind != "link-player") {
            auto *field = new QLineEdit(known["text"].toString());
            field->setObjectName("maquette-caption-text");
            field->setMaxLength(120);
            field->setPlaceholderText(label ? QString() : tr("Titre, facultatif"));
            field->setAccessibleName(label ? tr("Texte de l’étiquette") : tr("Titre de la surface"));
            connect(field, &QLineEdit::textEdited, this,
                    [this, id = grid.id, key = caption, label](const QString &value) {
                        const auto typed = value.trimmed();
                        // An empty text would leave a label that cannot be seen: the last one stays until another is
                        // typed.
                        if (typed.isEmpty() && label)
                            return;
                        document.editCaption(id, key, "text", typed.isEmpty() ? QJsonValue() : QJsonValue(typed));
                        refresh(false);
                    });
            into->addWidget(field);
            if (!MaquetteDocument::isPage(grid.id))
                variables(into, field, {"{n}", "{total}", "{tranche}", "{bande}", "{traitement}"});
        }
        const auto span = grid.rects.value(caption).size();
        for (const bool wide : {true, false}) {
            auto *row = new QHBoxLayout;
            row->setSpacing(3);
            row->addWidget(text(wide ? tr("Largeur, en cases") : tr("Hauteur, en cases")));
            for (int n = 1; n <= (wide ? std::min(grid.columns, 8) : 4); ++n) {
                auto *button = choice(QString::number(n), n == (wide ? span.width() : span.height()),
                                      [this, grid, key = caption, span, wide, n] {
                                          const QSize next = wide ? QSize(n, span.height()) : QSize(span.width(), n);
                                          if (document.sizeCaption(grid.id, grid.rects, grid.columns, key, next))
                                              refresh();
                                          else
                                              noRoom();
                                      });
                button->setObjectName(QString("maquette-caption-%1-%2").arg(wide ? "w" : "h").arg(n));
                button->setMinimumWidth(20);
                row->addWidget(button);
            }
            into->addLayout(row);
        }
        auto *aligned = new QHBoxLayout;
        for (const auto &[value, name] : !label
                 ? QList<std::pair<const char *, QString>>{}
                 : QList<std::pair<const char *, QString>>{std::pair{"left", tr("À gauche")},
                                                           std::pair{"center", tr("Au centre")},
                                                           std::pair{"right", tr("À droite")}}) {
            auto *button = choice(name, known["align"].toString("left") == value,
                                  [this, id = grid.id, key = caption, value = QString(value)] {
                                      document.editCaption(id, key, "align", value == "left" ? QJsonValue() : value);
                                      refresh();
                                  });
            button->setObjectName(QString("maquette-caption-%1").arg(value));
            aligned->addWidget(button);
        }
        into->addLayout(aligned);
        auto *remove = new QPushButton(tr("Retirer cet élément"));
        remove->setObjectName("maquette-caption-remove");
        connect(remove, &QPushButton::clicked, this, [this, id = grid.id] {
            document.removeCaption(id, std::exchange(caption, {}));
            refresh();
        });
        into->addWidget(remove);
    }
    void tableEditor(QVBoxLayout *into, const Grid &grid, const QString &heading, const QString &chosenItem,
                     std::function<void(const QString &)> pickItem)
    {
        using Map = MaquettePalettes::CellMap;
        const auto stored = document.table(grid.id);
        into->addWidget(text(heading));
        const bool writing = captionTable == grid.id && grid.rects.contains(caption);
        const auto picked = writing ? caption : chosenItem;
        auto *map = new Map(grid.items, picked, grid.columns,
                            {grid.accent, QColor(role("onAccent")), colors.track, QColor(role("bgRaised")), colors.text,
                             QColor(role("focusRing")), colors.muted},
                            lineTable == grid.id ? line : Line{}, stored["rowHeights"].toObject(),
                            stored["columnWidths"].toObject());
        map->chosen = [this, grid, picked, pickItem](int cell, const QString &occupant) {
            if (MaquetteDocument::isCaption(occupant))
                return chooseCaption(grid.id, occupant);
            if (!occupant.isEmpty()) {
                caption.clear();
                // The setting already picked was hidden behind the caption.
                if (occupant == blockOf(pick) || occupant == pick.id)
                    return chooseCaption({}, {});
                return pickItem(occupant);
            }
            sendTo(grid, picked, cell);
        };
        map->moved = [this, grid](const QString &key, int cell) {
            sendTo(grid, key, cell);
        };
        auto write = [this, grid](const QRect &cells, const QJsonObject &element) {
            const auto key = document.addCaption(grid.id, grid.rects, grid.columns, cells, element);
            if (key.isEmpty())
                return noRoom();
            caption = key;
            captionTable = grid.id;
            checkMeasures();
        };
        map->drawn = [write](const QRect &cells) {
            write(cells, {});
        };
        auto insert = [this, grid](Line which) {
            if (!document.insertLine(grid.id, grid.rects, grid.columns, which.row, which.at))
                return refused(grid, which);
            line = which;
            lineTable = grid.id;
            refresh();
        };
        map->inserted = insert;
        map->lineChosen = [this, id = grid.id](Line which) {
            line = which;
            lineTable = id;
            // The map that asks is still answering its click.
            QMetaObject::invokeMethod(this, [this] { fillProperties(); }, Qt::QueuedConnection);
        };
        into->addWidget(map);
        // Library of the elements that are not settings of the model.
        auto *library = new QGridLayout;
        library->setSpacing(4);
        const bool page = MaquetteDocument::isPage(grid.id);
        const std::tuple<const char *, QString, const char *, QString, QSize> kinds[]{
            {"link-player", tr("+ Lecteur Link Audio"), "maquette-link-player-add",
             tr("Lie une source fichier Link existante. Créez cette source avant le Studio ; sa largeur et son routage "
                "restent figés."),
             QSize(2, 2)},
            {"text", tr("+ Étiquette"), "maquette-caption-add",
             tr("Pose un texte sur la première case libre. Dans le tableau, un tracé sur des cases vides choisit "
                "sa place et sa taille."),
             QSize(1, 1)},
            {"meter", tr("+ Vumètre"), "maquette-meter-add",
             tr("Niveaux gauche et droit, crêtes et clips, à l’endroit de votre choix"), QSize(1, page ? 1 : 2)},
            {"spectrogram", tr("+ Spectrographe"), "maquette-spectrogram-add",
             tr("Historique des fréquences au point choisi"), QSize(2, page ? 1 : 2)},
            {"pad", tr("+ Surface X/Y"), "maquette-pad-add",
             tr("Une surface qui règle deux commandes à la fois, une par axe"), page ? QSize(1, 1) : QSize(2, 2)},
            {"linked-knob", tr("+ Knob lié"), "maquette-linked-knob-add", tr("Représentation d’un réglage existant"),
             QSize(1, 1)},
            {"linked-fader", tr("+ Fader lié"), "maquette-linked-fader-add", tr("Représentation d’un réglage existant"),
             QSize(1, 2)},
            {"linked-switch", tr("+ Interrupteur lié"), "maquette-linked-switch-add",
             tr("Commande d’un interrupteur DSP existant"), QSize(1, 1)}};
        for (const auto &[kind, name, object, tip, wanted] : kinds) {
            auto *add = new QPushButton(name);
            add->setObjectName(object);
            add->setToolTip(tip);
            add->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Fixed);
            const auto element = newElement(kind, grid.id);
            add->setEnabled(!element.isEmpty());
            if (QString(kind) == "link-player" && element.isEmpty())
                add->setToolTip(tr("Aucune source fichier Link compatible : créez-la avant d’ouvrir le Studio. La "
                                   "topologie du modèle est figée ici."));
            const QSize size(std::min(wanted.width(), grid.columns), wanted.height());
            connect(add, &QPushButton::clicked, this, [grid, write, element, size] {
                for (int cell = 0;; ++cell) {
                    const QRect at(QPoint(cell % grid.columns, cell / grid.columns), size);
                    if (at.right() < grid.columns
                        && std::none_of(grid.rects.begin(), grid.rects.end(),
                                        [&](const QRect &r) { return r.intersects(at); }))
                        return write(at, element);
                }
            });
            library->addWidget(add, library->count() / 2, library->count() % 2);
        }
        into->addLayout(library);
        if (writing)
            captionProperties(into, grid);
        const bool chosen
            = lineTable == grid.id && line.at >= 0 && (line.row ? line.at < map->rowCount() : line.at < grid.columns);
        if (chosen) {
            const auto which = line;
            const auto sizes = stored[which.row ? "rowHeights" : "columnWidths"].toObject();
            const int own = sizes[QString::number(which.at)].toInt();
            auto *name = text(which.row ? tr("Ligne %1").arg(which.at + 1) : tr("Colonne %1").arg(which.at + 1), false);
            name->setObjectName("maquette-line-name");
            into->addWidget(name);
            auto *acts = new QHBoxLayout;
            auto act = [&](const QString &label, const char *object, bool on, std::function<void()> run) {
                auto *button = new QPushButton(label);
                button->setObjectName(object);
                button->setEnabled(on);
                connect(button, &QPushButton::clicked, this, std::move(run));
                acts->addWidget(button);
                return button;
            };
            act(which.row ? tr("+ Au-dessus") : tr("+ À gauche"), "maquette-line-before", true,
                [insert, which] { insert(which); });
            act(which.row ? tr("+ Au-dessous") : tr("+ À droite"), "maquette-line-after", true,
                [insert, which] { insert({which.row, which.at + 1}); });
            const bool last = which.row && which.at == map->rowCount() - 1;
            act(tr("Supprimer"), "maquette-line-remove",
                map->lineIsEmpty(which) && !last && (which.row || grid.columns > 1),
                [this, grid, which] {
                    if (document.removeLine(grid.id, grid.rects, grid.columns, which.row, which.at))
                        refresh();
                })
                ->setToolTip(tr("Une ligne ou une colonne se supprime quand elle est vide"));
            into->addLayout(acts);
            if (!last) {
                Mixer::Scale scale;
                scale.min = 8;
                scale.max = MaquetteDocument::isPage(grid.id) ? 1200 : 400;
                scale.decimals = 0;
                scale.unit = "px";
                const int now = own ? own : measured(grid, which);
                scale.origin = now;
                auto *bar = new Mixer::Fader(which.row ? tr("Hauteur") : tr("Largeur"), scale, now, colors,
                                             Mixer::Fader::Bars);
                bar->setObjectName("maquette-line-size");
                auto *follow = new QPushButton(tr("Suivre le contenu"));
                follow->setObjectName("maquette-line-auto");
                follow->setEnabled(own);
                bar->changed = [this, id = grid.id, which, follow](double value) {
                    document.sizeLine(id, which.row, which.at, qRound(value));
                    follow->setEnabled(true);
                    redraw.start(120);
                    if (changed)
                        changed();
                };
                connect(follow, &QPushButton::clicked, this, [this, id = grid.id, which] {
                    if (document.sizeLine(id, which.row, which.at, 0))
                        refresh();
                });
                into->addWidget(bar);
                into->addWidget(follow);
            }
        } else
            into->addWidget(text(tr("Glissez un élément vers une case. Entre deux numéros, le signe + insère une "
                                    "ligne ou une colonne vide. Un clic sur un numéro règle sa taille. Tracez des "
                                    "cases vides pour y écrire une étiquette.")));
        if (stored["cells"].toObject().isEmpty() && stored["rowHeights"].toObject().isEmpty()
            && stored["columnWidths"].toObject().isEmpty())
            return;
        auto *flow = new QPushButton(tr("Ranger automatiquement"));
        flow->setObjectName("maquette-cells-auto");
        flow->setToolTip(tr("Chaque élément reprend la première case libre, sans ligne vide ni taille imposée"));
        connect(flow, &QPushButton::clicked, this, [this, id = grid.id] {
            line = {};
            const int blocks = MaquetteDocument::isPage(id) ? int(surface_->pageBlocksOf(shownPage()).size()) : 0;
            if (document.flow(id, std::clamp(blocks, 1, Mixer::mostPageColumns)))
                refresh();
        });
        into->addWidget(flow);
    }
    void cells(QVBoxLayout *into, const MaquetteDocument::Family &family)
    {
        const auto grid = gridOf(family);
        auto *counts = new QHBoxLayout;
        counts->setSpacing(3);
        counts->addWidget(text(tr("Colonnes")));
        for (int n = 1; n <= grid.most; ++n) {
            auto *button = choice(QString::number(n), n == grid.columns, [this, id = family.id, now = grid.columns, n] {
                document.setColumns(id, now, n);
                refresh();
            });
            button->setObjectName(QString("maquette-columns-%1").arg(n));
            button->setAccessibleName(tr("%n colonne(s)", nullptr, n));
            button->setMinimumWidth(20);
            counts->addWidget(button);
        }
        const auto picked = pick.kind == Pick::Setting ? pick.id : QString();
        tableEditor(into, grid, tr("Tableau du panneau"), picked,
                    [this](const QString &key) { choose({Pick::Setting, key}); });
        into->addLayout(counts);
    }
    void stackMenu(QWidget *target, QPoint pos)
    {
        auto *menu = new QMenu(overlay);
        menu->setAttribute(Qt::WA_DeleteOnClose);
        menu->setObjectName("maquette-context");
        QWidget *part = nullptr;
        while (target && !target->property("blockKey").isValid()) {
            if (target->property("stackItem").isValid())
                part = target;
            target = target->parentWidget();
        }
        if (target) {
            const auto block = target->property("blockKey").toString();
            QStringList order;
            auto *stack = target->layout();
            for (int i = 0; i < stack->count(); ++i)
                if (auto *widget = stack->itemAt(i)->widget(); widget && widget->property("stackItem").isValid())
                    order << widget->property("stackItem").toString();
            const int index = part ? order.indexOf(part->property("stackItem").toString()) : -1;
            if (index >= 0) {
                menu->addSection(tr("Dans %1").arg(surface_->blockName(block)));
                for (int dir : {-1, 1}) {
                    const int next = index + dir;
                    menu->addAction(dir < 0 ? tr("Monter") : tr("Descendre"), this,
                                    [this, order, block, index, next]() mutable {
                                        order.move(index, next);
                                        document.editUi([&](QJsonObject &ui) {
                                            auto stacks = ui["stacks"].toObject();
                                            stacks[block] = QJsonArray::fromStringList(order);
                                            ui["stacks"] = stacks;
                                        });
                                        refresh();
                                    })
                        ->setEnabled(next >= 0 && next < order.size());
                }
            }
            menu->addAction(tr("Sélectionner la colonne"), this, [this, block] { choose(pickOf(block), true); });
        }
        menu->addAction(tr("Carte et dimensions de l’onglet"), this, [this] { showMap(); });
        menu->addAction(tr("Sélecteur de tranches…"), this, [this] { editSelector(shownPage()); });
        menu->addAction(tr("Éditer le thème…"), this, [this] { editTheme(); });
        menu->popup(pos);
    }
    void editSelector(int page)
    {
        // Select presentation blocks already belonging to this page, not a second list of DSP or controls.
        const auto before = document.selector(page);
        QStringList candidates = before;
        for (const auto *box : surface_->blocksOf(page)) {
            const auto key = box->property("blockKey").toString();
            if (document.blockTab(key.section('.', 0, 0)) == page && !candidates.contains(key))
                candidates << key;
        }
        if (candidates.size() < 2) {
            if (message)
                message(tr("Le sélecteur demande au moins deux tranches ou branches de cet onglet."));
            return;
        }
        QDialog dialog(this);
        dialog.setObjectName("maquette-selector-dialog");
        dialog.setWindowTitle(tr("Sélecteur de tranches"));
        auto *layout = new QVBoxLayout(&dialog);
        auto *help = new QLabel(tr("Cochez les blocs à afficher à tour de rôle. Les autres restent visibles. "
                                   "Décochez tout pour retirer le sélecteur."));
        help->setWordWrap(true);
        layout->addWidget(help);
        auto *list = new QListWidget;
        list->setObjectName("maquette-selector-members");
        for (const auto &key : candidates) {
            auto *item = new QListWidgetItem(surface_->blockName(key), list);
            item->setData(Qt::UserRole, key);
            item->setFlags(item->flags() | Qt::ItemIsUserCheckable);
            item->setCheckState(before.contains(key) ? Qt::Checked : Qt::Unchecked);
        }
        layout->addWidget(list);
        auto *buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
        layout->addWidget(buttons);
        auto selected = [list] {
            QStringList keys;
            for (int i = 0; i < list->count(); ++i)
                if (list->item(i)->checkState() == Qt::Checked)
                    keys << list->item(i)->data(Qt::UserRole).toString();
            return keys;
        };
        connect(list, &QListWidget::itemChanged, &dialog,
                [buttons, selected] { buttons->button(QDialogButtonBox::Ok)->setEnabled(selected().size() != 1); });
        connect(buttons, &QDialogButtonBox::accepted, &dialog, &QDialog::accept);
        connect(buttons, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
        if (dialog.exec() == QDialog::Accepted && document.setSelector(page, selected())) {
            openAfterRedraw = page;
            refresh();
        }
    }
    void showMap()
    {
        choose({Pick::All, {}}, true);
        QTimer::singleShot(0, this, [this] { properties->verticalScrollBar()->setValue(0); });
    }
    void pageCells(QVBoxLayout *into)
    {
        const int page = shownPage();
        const auto name = page ? document.tabs().value(page - 1) : tr("Mixeur");
        const auto grid = gridOf(page);
        if (grid.items.isEmpty())
            return into->addWidget(text(tr("L’onglet « %1 » ne contient aucune tranche.").arg(name)));
        auto *selector = new QPushButton(tr("Sélecteur de tranches…"));
        selector->setObjectName("maquette-selector");
        connect(selector, &QPushButton::clicked, this, [this, page] { editSelector(page); });
        into->addWidget(selector);
        const auto picked = grid.rects.contains(blockOf(pick)) ? blockOf(pick) : QString();
        auto *dimensions = new QPushButton(tr("Dimensions de l’onglet…"));
        dimensions->setObjectName("maquette-dimensions");
        connect(dimensions, &QPushButton::clicked, this, [this, grid, name, page] {
            int rows = 1;
            for (const auto &rect : grid.rects)
                rows = std::max(rows, rect.bottom() + 1);
            rows = std::max(rows, Mixer::Table::last(document.table(grid.id)["rowHeights"].toObject()));
            QDialog dialog(this);
            dialog.setWindowTitle(name);
            auto *form = new QFormLayout(&dialog);
            form->addRow(text(tr("%1 colonnes × %2 lignes · répartition uniforme, hors marges. Les commandes gardent "
                                 "leur taille minimale.")
                                  .arg(grid.columns)
                                  .arg(rows)));
            const auto table = document.table(grid.id);
            auto dimension = [&](QString label, QString field, int count, int normal) {
                auto *box = new QSpinBox;
                box->setRange(8 * count, 1200 * count);
                box->setSuffix(" px");
                int sum = 0;
                for (int i = 0; i < count; ++i)
                    sum += table[field][QString::number(i)].toInt(normal);
                box->setValue(sum);
                form->addRow(label, box);
                return box;
            };
            auto *width = dimension(tr("Largeur"), "columnWidths", grid.columns, 240);
            auto *height = dimension(tr("Hauteur"), "rowHeights", rows, 160);
            auto *buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
            form->addRow(buttons);
            connect(buttons, &QDialogButtonBox::accepted, &dialog, &QDialog::accept);
            connect(buttons, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
            if (dialog.exec() != QDialog::Accepted)
                return;
            document.editUi([&](QJsonObject &ui) {
                auto pages = ui["pages"].toObject();
                auto updated = table;
                auto distribute = [](int pixels, int count) {
                    QJsonObject sizes;
                    for (int i = 0; i < count; ++i)
                        sizes[QString::number(i)] = pixels / count + (i < pixels % count);
                    return sizes;
                };
                updated["columns"] = grid.columns;
                updated["columnWidths"] = distribute(width->value(), grid.columns);
                updated["rowHeights"] = distribute(height->value(), rows);
                pages[QString::number(page)] = updated;
                ui["pages"] = pages;
            });
            refresh();
        });
        into->addWidget(dimensions);
        tableEditor(into, grid, tr("Tableau de l’onglet « %1 » · tranches, bandes et sorties").arg(name), picked,
                    [this](const QString &key) { choose(pickOf(key)); });
        if (picked.isEmpty())
            return;
        // Several cells for a tall strip, so that shorter ones stand on top of each other beside it.
        const auto span = grid.rects[picked].size();
        for (const bool wide : {true, false}) {
            auto *row = new QHBoxLayout;
            row->setSpacing(3);
            row->addWidget(text(wide ? tr("Largeur, en cases") : tr("Hauteur, en cases")));
            for (int n = 1; n <= 4; ++n) {
                auto *button
                    = choice(QString::number(n), n == (wide ? span.width() : span.height()),
                             [this, page, picked, span, wide, n] {
                                 document.span(page, picked, wide ? QSize(n, span.height()) : QSize(span.width(), n));
                                 refresh();
                             });
                button->setObjectName(QString("maquette-span-%1-%2").arg(wide ? "w" : "h").arg(n));
                button->setEnabled(!wide || n <= grid.columns);
                button->setMinimumWidth(20);
                row->addWidget(button);
            }
            into->addLayout(row);
        }
    }
    // Variables offered under a name: they follow the strip, the band or the rank wherever the title is repeated.
    void variables(QVBoxLayout *into, QLineEdit *field, const QStringList &names)
    {
        static const QHash<QString, QString> meanings{{"{nom}", tr("Nom d’origine")},
                                                      {"{n}", tr("Rang : 1, 2, 3…")},
                                                      {"{total}", tr("Nombre d’éléments répétés")},
                                                      {"{tranche}", tr("Nom de la tranche")},
                                                      {"{bande}", tr("Nom de la bande, vide hors d’une bande")},
                                                      {"{traitement}", tr("Titre du traitement")}};
        auto *row = new QGridLayout;
        row->setSpacing(4);
        int cell = 0;
        for (const auto &name : names) {
            auto *button = new QToolButton;
            button->setObjectName("maquette-variable-" + name.mid(1, name.size() - 2));
            button->setText(name);
            button->setToolTip(tr("Insérer : %1").arg(meanings.value(name)));
            button->setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Fixed);
            connect(button, &QToolButton::clicked, field, [field, name] {
                field->insert(name);
                field->setFocus();
                emit field->textEdited(field->text());
            });
            row->addWidget(button, cell / 3, cell % 3);
            ++cell;
        }
        into->addLayout(row);
    }
    void colorChoice(QVBoxLayout *into, const QString &caption, const QString &current,
                     std::function<void(const QString &)> paint)
    {
        into->addWidget(text(caption));
        auto *swatches = new QGridLayout;
        swatches->setSpacing(4);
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
            const auto color
                = QColorDialog::getColor(QColor(current.isEmpty() ? role("accent") : current), this, tr("Couleur"));
            if (color.isValid())
                paint(color.name(QColor::HexRgb));
        });
        other->setObjectName("maquette-color-other");
        into->addLayout(swatches);
        into->addWidget(other);
    }
    // Shape of one setting. It follows its processing until it is given its own.
    void settingShape(QVBoxLayout *into, const MaquetteDocument::Family &family, const QString &key,
                      const QString &brick)
    {
        if (family.id == "output.eq")
            return familyShapes(into, family, qPrintable(brick));
        const auto kind = brick.toLatin1();
        const auto shared = document.style(family.id)[kind.constData()].toString(
            document.ui()[kind.constData()].toString(standardShape(brick)));
        const auto own = document.shape(key);
        shapes(
            into, tr("Forme de ce réglage"), brick, own, accentOf(pick), shared,
            [this, key](const QString &value) {
                document.setShape(key, value);
                refresh();
            },
            tr("Du traitement"));
        int others = 0;
        for (const auto &param : family.params)
            others += param.brick == brick && param.key != key;
        if (!others)
            return;
        auto *all = new QPushButton(tr("Appliquer à tout le traitement"));
        all->setObjectName("maquette-shape-share");
        all->setEnabled(!own.isEmpty() || !document.apart(family, brick).isEmpty());
        all->setToolTip(tr("Les autres réglages du même genre prennent aussi cette forme"));
        connect(all, &QPushButton::clicked, this, [this, family, kind, shape = own.isEmpty() ? shared : own] {
            document.shareShape(family, kind.constData(), shape);
            refresh();
        });
        into->addWidget(all);
    }
    void familyShapes(QVBoxLayout *into, const MaquetteDocument::Family &family, const char *only = nullptr)
    {
        const auto style = document.style(family.id);
        for (const char *kind : {"knob", "fader", "switch"}) {
            const bool fader = kind[0] == 'f', toggle = kind[0] == 's';
            if (toggle && family.id == "output.eq")
                continue;
            if ((only && qstrcmp(only, kind)) || !family.has(kind))
                continue;
            const auto caption = only ? tr("Forme, pour tout « %1 »").arg(document.titleOf(family.id))
                : fader               ? tr("Forme du fader · ↔ : horizontale")
                : toggle              ? tr("Forme des interrupteurs")
                                      : tr("Forme des potentiomètres");
            shapes(into, caption, kind, style[kind].toString(), accentOf({Pick::Family, family.id}),
                   document.ui()[kind].toString(standardShape(kind)),
                   [this, id = family.id, kind](const QString &value) {
                       document.editStyle(id, kind, value.isEmpty() ? QJsonValue() : QJsonValue(value));
                       refresh();
                   });
            if (const auto apart = document.apart(family, kind); !apart.isEmpty()) {
                auto *restore = new QPushButton(tr("%n réglage(s) à part · Uniformiser", nullptr, int(apart.size())));
                restore->setObjectName(QString("maquette-shape-same-%1").arg(kind));
                QStringList names;
                for (const auto &key : apart)
                    names << document.nameOf(key);
                restore->setToolTip(names.join(", "));
                connect(restore, &QPushButton::clicked, this, [this, family, kind, shape = style[kind].toString()] {
                    document.shareShape(family, kind, shape);
                    refresh();
                });
                into->addWidget(restore);
            }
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
        else if (pick.kind == Pick::Block)
            blockProperties(into, title);
        else
            generalProperties(into, title);
        into->addStretch();
        const auto place = placeOfProperties();
        // The previous panel may be the one whose button is being clicked.
        if (auto *old = properties->takeWidget())
            old->deleteLater();
        properties->setWidget(content);
        shownPick = pick;
        restoreProperties(content, place);
        // Once more when the labels have wrapped to the width they were given.
        QTimer::singleShot(0, content, [this, content, place] { restoreProperties(content, place); });
    }
    // Where the hand was in the properties: they are rebuilt after each choice, and must not jump under it.
    struct Place
    {
        int offset = 0, nth = 0, cursor = -1;
        QString focus;
        // Height of the table in the view, when it has to stay there.
        std::optional<int> map;
    };
    Pick shownPick;
    Place placeOfProperties() const
    {
        Place place;
        const auto *old = properties->widget();
        if (!old)
            return place;
        // The same part, or another one of the same kind, keeps the same offset.
        if (shownPick.kind == pick.kind)
            place.offset = properties->verticalScrollBar()->value();
        // The table stays under the mouse that has just chosen in it.
        if (const auto *map = old->findChild<QWidget *>("maquette-cells"); map && shownPick != pick) {
            const int top = map->mapTo(properties->viewport(), QPoint()).y();
            if (top > -map->height() && top < properties->viewport()->height())
                place.map = top;
        }
        const auto *focused = QApplication::focusWidget();
        if (focused && old->isAncestorOf(focused) && !focused->objectName().isEmpty() && shownPick == pick) {
            place.focus = focused->objectName();
            place.nth = int(old->findChildren<QWidget *>(place.focus).indexOf(const_cast<QWidget *>(focused)));
            if (const auto *field = qobject_cast<const QLineEdit *>(focused))
                place.cursor = field->cursorPosition();
        }
        return place;
    }
    void restoreProperties(QWidget *content, const Place &place)
    {
        if (properties->widget() != content)
            return;
        content->layout()->activate();
        auto *bar = properties->verticalScrollBar();
        const auto *map = content->findChild<QWidget *>("maquette-cells");
        const int wanted = place.map && map ? map->mapTo(content, QPoint()).y() - *place.map : place.offset;
        // A shorter panel could not scroll that far: it is given the height that keeps the place.
        if (wanted > bar->maximum()) {
            content->setMinimumHeight(wanted + properties->viewport()->height());
            content->resize(content->width(), std::max(content->height(), content->minimumHeight()));
        }
        bar->setValue(wanted);
        if (place.focus.isEmpty() || content->isAncestorOf(QApplication::focusWidget()))
            return;
        if (auto *again = content->findChildren<QWidget *>(place.focus).value(place.nth)) {
            // The offset is already the right one: taking the focus must not scroll.
            const int offset = bar->value();
            again->setFocus(Qt::OtherFocusReason);
            if (auto *field = qobject_cast<QLineEdit *>(again); field && place.cursor >= 0)
                field->setCursorPosition(place.cursor);
            bar->setValue(offset);
        }
    }
    void editTheme()
    {
        const auto ui = document.ui();
        const auto theme = ui["theme"].toObject();
        QDialog dialog(this);
        dialog.setWindowTitle(tr("Éditeur de thèmes"));
        auto *form = new QFormLayout(&dialog);
        auto *preset = new QComboBox;
        preset->addItems({tr("Personnalisé"), tr("Studio ardoise"), tr("Cuivre"), tr("Nuit bleue")});
        form->addRow(tr("Base"), preset);
        auto *name = new QLineEdit(theme["name"].toString(tr("Mon thème")));
        name->setObjectName("theme-name");
        name->setMaxLength(48);
        form->addRow(tr("Nom"), name);
        auto *font = new QFontComboBox;
        font->setCurrentFont(QFont(theme["font"].toString(role("fontSans"))));
        form->addRow(tr("Police"), font);
        auto *size = new QSpinBox;
        size->setRange(9, 24);
        size->setValue(ui["labelSize"].toInt(12));
        form->addRow(tr("Libellés en pixels"), size);
        QMap<QString, QPushButton *> swatches;
        auto paint = [](QPushButton *button, QColor color) {
            button->setText(color.name());
            QPixmap sample(32, 16);
            sample.fill(color);
            button->setIcon(QIcon(sample));
        };
        auto swatch = [&](QString key, QString label, QColor fallback) {
            auto *button = new QPushButton;
            swatches[key] = button;
            paint(button, QColor(theme[key].toString(fallback.name())));
            connect(button, &QPushButton::clicked, &dialog, [button, paint] {
                const auto color = QColorDialog::getColor(QColor(button->text()), button);
                if (color.isValid())
                    paint(button, color);
            });
            form->addRow(label, button);
        };
        swatch("surface", tr("Fond des panneaux"), colors.surface);
        swatch("text", tr("Texte"), colors.text);
        swatch("track", tr("Pistes"), colors.track);
        swatch("accent", tr("Accent"), colors.accent);
        auto shapes = [&](QString key, QString label, const auto &choices) {
            auto *box = new QComboBox;
            for (const auto &[id, title] : choices)
                box->addItem(title, id);
            box->setCurrentIndex(std::max(0, box->findData(ui[key].toString())));
            form->addRow(label, box);
            return box;
        };
        auto *knob = shapes("knob", tr("Potentiomètres"), knobShapes());
        auto *fader = shapes("fader", tr("Curseurs"), faderShapes());
        auto *toggle = shapes("switch", tr("Interrupteurs"), switchShapes());
        connect(preset, &QComboBox::activated, &dialog, [=](int index) {
            if (!index)
                return;
            name->setText(preset->currentText());
            const QStringList values = index == 1
                ? QStringList{"#1b242b", "#dce7ed", "#354550", "#8fd3dc", "ticks", "console", "slide", "Segoe UI"}
                : index == 2
                ? QStringList{"#30251e", "#ffeed6", "#745544", "#f4b474", "cap", "wide", "rocker", "Georgia"}
                : QStringList{"#101932", "#e1ecff", "#354774", "#77d6ff", "halo", "led", "lamp", "Verdana"};
            int i = 0;
            for (auto key : {"surface", "text", "track", "accent"})
                paint(swatches.value(key), QColor(values[i++]));
            for (auto *box : {knob, fader, toggle})
                box->setCurrentIndex(box->findData(values[i++]));
            font->setCurrentFont(QFont(values.last()));
        });
        auto *buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
        form->addRow(buttons);
        connect(buttons, &QDialogButtonBox::accepted, &dialog, [&] {
            if (name->text().trimmed().isEmpty()) {
                QMessageBox::warning(&dialog, tr("Thème"), tr("Donnez un nom au thème."));
                return;
            }
            dialog.accept();
        });
        connect(buttons, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
        if (dialog.exec() != QDialog::Accepted)
            return;
        document.editUi([&](QJsonObject &next) {
            QJsonObject chosen{{"name", name->text().trimmed()}, {"font", font->currentFont().family()}};
            for (auto it = swatches.begin(); it != swatches.end(); ++it)
                chosen[it.key()] = it.value()->text();
            next["theme"] = chosen;
            next["knob"] = knob->currentData().toString();
            next["fader"] = fader->currentData().toString();
            next["switch"] = toggle->currentData().toString();
            next["labelSize"] = size->value();
        });
        refresh();
    }
    void generalProperties(QVBoxLayout *into, QLabel *title)
    {
        title->setText(tr("Toute la maquette"));
        auto *themeButton = new QPushButton(
            tr("Éditer le thème · %1…").arg(document.ui().value("theme")["name"].toString(tr("SCMixer"))));
        themeButton->setObjectName("maquette-theme");
        connect(themeButton, &QPushButton::clicked, this, [this] { editTheme(); });
        into->addWidget(themeButton);
        const auto proposed = setup.proposal["interface"].toObject();
        if (proposed.contains("probes")) {
            auto *restore = new QPushButton(tr("Reprendre les sondes du modèle"));
            connect(restore, &QPushButton::clicked, this, [this, proposed] {
                if (document.editUi([&](QJsonObject &ui) {
                        ui["probes"] = proposed["probes"];
                        ui["probeModes"] = proposed["probeModes"];
                    }))
                    checkMeasures();
            });
            into->addWidget(restore);
        }
        pageCells(into);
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
        for (const char *kind : {"knob", "fader", "switch"})
            shapes(into,
                   kind[0] == 'f'       ? tr("Faders · ↔ : horizontaux")
                       : kind[0] == 's' ? tr("Interrupteurs")
                                        : tr("Potentiomètres"),
                   kind, ui[kind].toString(standardShape(kind)), colors.accent, {}, [this, kind](const QString &value) {
                       document.editUi([&](QJsonObject &next) { next[kind] = value; });
                       refresh();
                   });
        into->addWidget(text(tr("Affichage par défaut · les choix par point sont prioritaires")));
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

        into->addWidget(text(tr("Organisation")));
        if (!setup.proposal["interface"].toObject().isEmpty()) {
            auto *lanes = new QPushButton(tr("Un onglet par couloir"));
            lanes->setObjectName("maquette-by-lane");
            lanes->setToolTip(tr("Entrée, un onglet par couloir, puis Sortie. Remplace les "
                                 "onglets et leurs tableaux ; les noms, les couleurs et les formes restent."));
            connect(lanes, &QPushButton::clicked, this, [this] {
                if (document.organize(setup.proposal))
                    refresh();
            });
            into->addWidget(lanes);
        }
        auto *single = new QPushButton(tr("Tous les couloirs dans un seul onglet"));
        single->setObjectName("maquette-one-page");
        single->setEnabled(!document.tabs().isEmpty());
        connect(single, &QPushButton::clicked, this, [this] {
            if (document.organize({}))
                refresh();
        });
        into->addWidget(single);
        into->addWidget(text(tr("Onglets (%1 au plus)").arg(document.maxTabs)));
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
            remove->setToolTip(tr("Ses couloirs reviennent dans Mixeur, ses traitements avec leur couloir"));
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
            auto *name = nameField(document.style(family.id)["label"].toString(), family.name, 64);
            connect(name, &QLineEdit::textEdited, this, [this, title, id = family.id](const QString &value) {
                document.editStyle(id, "label", value.trimmed(), "title:" + id);
                title->setText(document.titleOf(id));
                refresh(false);
            });
            into->addWidget(name);
            variables(into, name, {"{nom}", "{n}", "{total}", "{tranche}", "{bande}"});
        }
        into->addWidget(text(tr("Onglet")));
        if (!family.movable)
            into->addWidget(text(family.id == "output.eq" ? tr("Garde sa page Égaliseur des sorties.")
                                                          : tr("Reste avec son couloir."),
                                 false));
        else {
            auto *grid = new QGridLayout;
            auto names = QStringList{tr("Avec son couloir")} + document.tabs();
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
        colorChoice(into, tr("Couleur"), document.style(family.id)["color"].toString(),
                    [this, id = family.id](const QString &value) {
                        document.editStyle(id, "color", value.isEmpty() ? QJsonValue() : QJsonValue(value));
                        refresh();
                    });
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
        auto *origin = text(tr("Nom d’origine · %1\nIdentifiant · %2").arg(param->name, document.identifier(key)));
        origin->setToolTip(key);
        origin->setTextInteractionFlags(Qt::TextSelectableByMouse);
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
        if (document.presentationOnly()) {
            if (frozen) {
                into->addWidget(text(tr("Masqué · conserve la valeur du circuit.")));
                into->addWidget(text(tr("Valeur du circuit · %1").arg(surface_->savedText(key)), false));
                return;
            }
            into->addWidget(text(tr("Une commande apparaît dans le portable.")));
        } else {
            if (frozen) {
                into->addWidget(text(tr("Garde la valeur ci-dessous, sans commande. Il figure dans la Notice.")));
                return valueProperties(into, key);
            }
            const auto instruction = tr("Une commande apparaît dans le portable. "
                                        "Figez le réglage pour lui en donner une valeur constante.");
            into->addWidget(text(instruction));
        }
        into->addWidget(text(tr("Valeur du modèle · %1").arg(surface_->savedText(key)), false));
        into->addWidget(text(tr("Nom affiché")));
        auto *name = nameField(document.label(key), document.plainName(key), 48);
        connect(name, &QLineEdit::textEdited, this, [this, title, key](const QString &value) {
            document.rename(key, value);
            title->setText(document.nameOf(key));
            refresh(false);
        });
        into->addWidget(name);
        variables(into, name, {"{nom}", "{n}", "{total}", "{tranche}", "{bande}", "{traitement}"});
        if (document.nameOf(key) != document.identifier(key)) {
            auto *identifier = new QPushButton(tr("Nommer par l’identifiant · %1").arg(document.identifier(key)));
            identifier->setObjectName("maquette-name-id");
            connect(identifier, &QPushButton::clicked, this, [this, key] {
                document.rename(key, document.identifier(key).left(48));
                refresh();
            });
            into->addWidget(identifier);
        }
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
        settingShape(into, family, key, param->brick);
    }
    void stripProperties(QVBoxLayout *into, QLabel *title)
    {
        const int strip = pick.id.toInt();
        const auto order = document.stripOrder();
        title->setText(document.stripName(strip));
        into->addWidget(text(tr("Le nom, la couleur et la place ne concernent que cette tranche.")));
        const auto bands = bandsOf(strip);
        if (!bands.isEmpty())
            into->addWidget(
                text(tr("Ses %n bande(s) ont chacune leur colonne, qui rappelle ce nom.", nullptr, int(bands.size()))));
        into->addWidget(text(tr("Nom affiché")));
        const auto custom
            = document.stripLabel(strip) == document.stripModelName(strip) ? QString() : document.stripLabel(strip);
        auto *name = nameField(custom, document.stripModelName(strip), 64);
        connect(name, &QLineEdit::textEdited, this, [this, title, strip](const QString &value) {
            document.renameStrip(strip, value);
            title->setText(document.stripName(strip));
            refresh(false);
        });
        into->addWidget(name);
        variables(into, name, {"{nom}", "{n}", "{total}"});
        if (!bands.isEmpty()) {
            auto *grid = new QGridLayout;
            for (int i = 0; i < bands.size(); ++i) {
                auto *button = new QPushButton(surface_->blockName(bands[i]) + " ›");
                button->setObjectName(QString("maquette-band-%1").arg(i));
                button->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Fixed);
                connect(button, &QPushButton::clicked, this, [this, key = bands[i]] { choose({Pick::Block, key}); });
                grid->addWidget(button, i / 2, i % 2);
            }
            into->addWidget(text(tr("Bandes")));
            into->addLayout(grid);
        }
        laneTab(into, blockOf(pick));
        measures(into, blockOf(pick));
        blockColor(into, blockOf(pick));
        pageCells(into);
        // In a page laid out as a table, the cells give the place.
        if (!document.table(MaquetteDocument::pageTable(shownPage())).isEmpty())
            return;
        into->addWidget(text(tr("Rang parmi les tranches")));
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

    // Tab of a lane, with its bands. Its processings follow, except those sent to a tab of their own.
    void laneTab(QVBoxLayout *into, const QString &key)
    {
        into->addWidget(text(tr("Onglet")));
        auto *grid = new QGridLayout;
        const auto names = QStringList{tr("Mixeur")} + document.tabs();
        for (int i = 0; i < names.size(); ++i) {
            auto *button = choice(names[i], i == document.blockTab(key), [this, key, i] { moveLane(key, i); });
            button->setObjectName(QString("maquette-lane-tab-%1").arg(i));
            button->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Fixed);
            grid->addWidget(button, i / 2, i % 2);
        }
        into->addLayout(grid);
    }
    // Moments of a lane where a probe may measure, in the order of the sound. Two lanes with the same processings give
    // the same signs, so that a choice can be repeated on all of them.
    struct Moment
    {
        int op = -1;
        QString name, sign, point;
    };
    QList<Moment> momentsOf(const QString &key) const
    {
        QList<Moment> list;
        const auto lanes = setup.graph["lanes"].toArray();
        for (int i = 0; i < lanes.size(); ++i) {
            if (Mixer::blockKey(lanes, i) != key)
                continue;
            const auto ops = lanes.at(i)["ops"].toArray();
            const auto bands = lanes.at(i)["bands"].toArray();
            if (lanes.at(i)["kind"] != "source" || setup.graph.contains("host"))
                list << Moment{256, tr("Entrée du couloir"), "entry", Mixer::pointId(lanes.at(i).toObject(), 256)};
            for (const QJsonValue band : bands)
                list << Moment{256 + band["bus"].toInt(), tr("%1 · Entrée").arg(band["name"].toString()),
                               "entry/" + QString::number(band["bus"].toInt()),
                               Mixer::pointId(lanes.at(i).toObject(), 256 + band["bus"].toInt())};
            QHash<QString, int> seen;
            for (int index = 0; index < ops.size(); ++index) {
                const auto op = ops.at(index).toObject();
                const auto kind = op["kind"].toString(), family = op["family"].toString();
                // The Mix ends a source: it is the last moment of the list.
                if (kind == "laneSplit" || family == "mix" || family == "output.mix"
                    || (family.isEmpty() && kind != "input" && kind != "laneSum"
                        && !(kind == "laneTap" && op.contains("sumId"))))
                    continue;
                const auto id = family.isEmpty() ? kind : family;
                const int rank = ++seen[id];
                auto name = kind == "input" ? tr("Signal reçu")
                    : family.isEmpty()      ? tr("Après la somme")
                                            : tr("Après %1").arg(document.titleOf(family));
                for (const auto &band : bands)
                    if (band.toObject()["bus"] == op["bus"] && op["bus"].toInt())
                        name = band.toObject()["name"].toString() + " · " + name;
                list << Moment{index, name, QString("%1/%2").arg(id).arg(rank),
                               Mixer::pointId(lanes.at(i).toObject(), index)};
            }
            const bool mix = lanes.at(i)["kind"] == "source" && !setup.graph.contains("host");
            list << Moment{-1, mix ? tr("Fin, après le Mix") : tr("Fin du couloir"), "end", "end"};
        }
        return list;
    }
    void measures(QVBoxLayout *into, const QString &key)
    {
        into->addWidget(text(tr("Sondes · moment et affichage")));
        const auto moments = momentsOf(key);
        const auto chosen = document.probes(key);
        for (const auto &moment : moments) {
            auto *box = new QCheckBox(moment.name);
            box->setObjectName(QString("maquette-measure-%1").arg(moment.op));
            box->setChecked(chosen.contains(moment.point));
            connect(box, &QCheckBox::toggled, this, [this, key, op = moment.point](bool on) {
                auto points = document.probes(key);
                points.removeAll(op);
                if (on)
                    points << op;
                measureAt({{key, points}});
            });
            auto *row = new QHBoxLayout;
            row->addWidget(box, 1);
            if (box->isChecked()) {
                auto *mode = new Choices;
                mode->setAccessibleName(tr("Affichage · %1").arg(moment.name));
                mode->setObjectName(QString("maquette-mode-%1").arg(moment.op));
                mode->addItem(tr("Par défaut"), "");
                mode->addItem(tr("Spectrographe"), "spectrogram");
                mode->addItem(tr("Spectre instantané"), "spectrum");
                mode->addItem(tr("Vumètre"), "meter");
                const auto at = moment.point;
                mode->setCurrentIndex(mode->findData(document.ui()["probeModes"][key][at].toString()));
                connect(mode, &QComboBox::activated, this, [this, key, at, mode] {
                    document.editUi([&](QJsonObject &ui) {
                        auto all = ui["probeModes"].toObject();
                        auto lane = all[key].toObject();
                        const auto value = mode->currentData().toString();
                        if (value.isEmpty())
                            lane.remove(at);
                        else
                            lane[at] = value;
                        if (lane.isEmpty())
                            all.remove(key);
                        else
                            all[key] = lane;
                        if (all.isEmpty())
                            ui.remove("probeModes");
                        else
                            ui["probeModes"] = all;
                    });
                    refresh();
                });
                row->addWidget(mode);
            }
            into->addLayout(row);
        }
        // Lanes of the same kind that have at least one of these moments.
        QMap<QString, QStringList> others;
        QSet<QString> signs;
        for (const auto &moment : moments)
            if (chosen.contains(moment.point))
                signs << moment.sign;
        const auto lanes = setup.graph["lanes"].toArray();
        for (int i = 0; i < lanes.size(); ++i) {
            const auto other = Mixer::blockKey(lanes, i);
            if (other == key || other[0] != key[0])
                continue;
            QStringList points;
            for (const auto &moment : momentsOf(other))
                if (signs.contains(moment.sign))
                    points << moment.point;
            others[other] = points;
        }
        if (others.isEmpty())
            return;
        auto *all = new QPushButton(tr("Mesurer aux mêmes moments partout"));
        all->setObjectName("maquette-measure-all");
        all->setToolTip(tr("Reprend ces choix sur les autres couloirs, pour les traitements qu’ils ont aussi"));
        connect(all, &QPushButton::clicked, this, [this, others] { measureAt(others); });
        into->addWidget(all);
    }
    void measureAt(const QMap<QString, QStringList> &points)
    {
        // The document refuses a choice that is too long for the portable and stays as it was.
        const bool same = std::all_of(points.keyBegin(), points.keyEnd(), [&](const QString &key) {
            const auto now = document.probes(key), wanted = points[key];
            return QSet<QString>(now.begin(), now.end()) == QSet<QString>(wanted.begin(), wanted.end());
        });
        if (!document.setProbes(points) && !same)
            tooManyMeasures();
        checkMeasures();
    }
    void blockColor(QVBoxLayout *into, const QString &key)
    {
        colorChoice(into, tr("Couleur"), document.block(key)["color"].toString(), [this, key](const QString &value) {
            document.editBlock(key, "color", value.isEmpty() ? QJsonValue() : QJsonValue(value));
            refresh();
        });
    }
    // A band of a strip, a bus or an output.
    void blockProperties(QVBoxLayout *into, QLabel *title)
    {
        const auto key = pick.id;
        const bool band = key.contains(".b");
        title->setText(surface_->blockName(key));
        const auto lanes = setup.graph["lanes"].toArray();
        QString origin;
        QStringList sisters;
        for (int i = 0; i < lanes.size(); ++i) {
            const auto bands = lanes.at(i)["bands"].toArray();
            if (Mixer::blockKey(lanes, i) == key)
                origin = lanes.at(i)["name"].toString();
            for (int b = 0; b < bands.size(); ++b) {
                const auto id = Mixer::blockKey(lanes, i, b);
                if (id == key)
                    origin = bands.at(b)["name"].toString();
                if (band && id.section('.', 0, 0) == key.section('.', 0, 0))
                    sisters << id;
            }
        }
        if (band) {
            auto *up = new QPushButton("‹ " + surface_->blockName(key.section('.', 0, 0)));
            up->setObjectName("maquette-up");
            connect(up, &QPushButton::clicked, this, [this, key] { choose(pickOf(key.section('.', 0, 0))); });
            into->insertWidget(0, up, 0, Qt::AlignLeft);
        }
        into->addWidget(text(band ? tr("Le nom, la couleur et la place ne concernent que cette bande. Ses réglages se "
                                       "choisissent par traitement, pour toutes les bandes qui le portent.")
                                  : tr("Le nom, la couleur et la place ne concernent que cette colonne.")));
        into->addWidget(text(tr("Nom affiché")));
        auto *name = nameField(document.block(key)["label"].toString(), band ? "{tranche} · {nom}" : origin, 64);
        name->setToolTip(tr("Nom d’origine · %1").arg(origin));
        connect(name, &QLineEdit::textEdited, this, [this, key](const QString &value) {
            document.editBlock(key, "label", value.trimmed(), "block:" + key);
            refresh(false);
        });
        into->addWidget(name);
        variables(into, name,
                  band ? QStringList{"{nom}", "{n}", "{total}", "{tranche}"} : QStringList{"{nom}", "{n}", "{total}"});
        if (sisters.size() > 1) {
            auto *all = new QPushButton(tr("Donner ce titre aux %1 bandes").arg(sisters.size()));
            all->setObjectName("maquette-band-title-all");
            all->setToolTip(tr("Avec {nom} ou {n}, chaque bande garde son propre titre"));
            connect(all, &QPushButton::clicked, this, [this, name, sisters] {
                document.editUi([&](QJsonObject &ui) {
                    auto blocks = ui["blocks"].toObject();
                    for (const auto &sister : sisters) {
                        auto block = blocks[sister].toObject();
                        block["label"] = name->text().trimmed();
                        blocks[sister] = block;
                    }
                    ui["blocks"] = blocks;
                });
                refresh();
            });
            into->addWidget(all);
        }
        if (!band) {
            laneTab(into, key);
            measures(into, key);
        }
        blockColor(into, key);
        pageCells(into);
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
        if (instances && instances->explicitMode()) {
            const auto *area = Mixer::Surface::scrollOf(surface_->tabWidget()->currentWidget());
            needed = area ? area->widget()->minimumSizeHint() : QSize();
            room = area ? area->maximumViewportSize() : QSize();
            if (changed)
                changed();
            return;
        }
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
        column->addWidget(new QPushButton("Journal"));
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
            if (columnIndex == 1 && !document.presentationOnly() && document.frozen(key)
                && !MaquetteValues::describe(setup.graph, key).boolean)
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
                document.rename(part.id, item->text(2).left(48));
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
        : document(catalog, strips, given.presentationOnly)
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
        legacyStructure = new QWidget;
        auto *legacyLayout = new QVBoxLayout(legacyStructure);
        legacyLayout->setContentsMargins(0, 0, 0, 0);
        buildStructure(legacyLayout);
        if (setup.presentationOnly && !setup.publicInterface.isEmpty()) {
            instances = new MaquetteInstances(document, setup.theme, setup.graph, setup.publicInterface,
                                              setup.graph.contains("host"));
            instances->changed = [this] {
                refresh();
            };
            instances->editTheme = [this] {
                editTheme();
            };
            instances->openSheet = setup.openSheet;
            instances->message = [this](const QString &text) {
                if (message)
                    message(text);
            };
            instances->picked = [this](const QString &id) {
                pick = {Pick::Element, id};
                overlay->mark(pick);
            };
            instances->pageChanged = [this](int page) {
                if (surface_ && page < surface_->tabWidget()->count())
                    surface_->tabWidget()->setCurrentIndex(page);
            };
            instances->shapes = [](const QString &kind) {
                return kind == "switch" ? switchShapes() : kind == "fader" ? faderShapes() : knobShapes();
            };
            leftColumn->addWidget(instances, 1);
            left->setMinimumWidth(380);
        }
        leftColumn->addWidget(legacyStructure, 1);
        left->setMinimumWidth(instances ? 380 : 240);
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
            if (part.kind == Pick::Element && instances && instances->explicitMode())
                instances->select(part.id);
            else
                choose(part, true);
        };
        overlay->hovered = [this](const Pick &part) {
            structure->hover = part;
            structure->viewport()->update();
        };
        overlay->context = [this](QWidget *target, QPoint pos) {
            if (!(instances && instances->explicitMode()))
                stackMenu(target, pos);
        };
        overlay->unfolded = [this](int strip) {
            unfold(strip);
        };
        overlay->draggable = [this](const Pick &part) {
            return !(instances && instances->explicitMode()) && draggable(part);
        };
        overlay->accepts = [this](const Pick &what, const Pick &target) {
            return !(instances && instances->explicitMode()) && droppable(what, target);
        };
        overlay->dropped = [this](const Pick &what, const Pick &target) {
            if (!blockOf(what).isEmpty())
                dropBlock(what, target);
            else if (document.place(what.id, target.id))
                refresh();
        };
        // While a processing is held, the tabs that take it stand out.
        overlay->dragging = [this](const Pick &part) {
            auto *bar = surface_->tabWidget()->tabBar();
            for (int i = 0; i <= document.tabs().size() && i < bar->count(); ++i)
                bar->setTabTextColor(i, changesTab(part) ? colors.ok : QColor());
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
    void choose(const Pick &part, bool onSurface = false)
    {
        if (part == pick || part.kind == Pick::None)
            return;
        pick = part;
        overlay->mark(pick);
        if (const int page = pageOf(pick, onSurface); page >= 0 && page < surface_->tabWidget()->count())
            surface_->tabWidget()->setCurrentIndex(page);
        if (const auto key = blockOf(pick); !key.isEmpty())
            surface_->selectView(shownPage(), key);
        else
            overlay->selectHolder(pick);
        overlay->follow();
        // The bands of a folded strip have no stand-in of their own.
        if (pick.kind == Pick::Block && pick.id.startsWith('s') && !overlay->shows(pick)) {
            revealing = true;
            unfold(pick.id.mid(1).section('.', 0, 0).toInt());
        }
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
        if (instances && instances->explicitMode()) {
            instances->setVisible(on && editing);
            views->setCurrentIndex(0);
            return;
        }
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
        if (instances && instances->explicitMode())
            instances->setVisible(on);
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
