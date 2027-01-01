#pragma once
#include "../../experiments/qt-faust/portable/MixerSurface.h"

// The part of the maquette being worked on, shared by the structure, the surface and the settings table.
struct MaquettePick
{
    // Block: a band of a strip, a bus or an output (blockKey of MixerSurface.h).
    enum Kind { None, All, Family, Setting, Strip, Block, Element } kind = None;
    QString id;
    bool operator==(const MaquettePick &other) const { return kind == other.kind && id == other.id; }
    bool operator!=(const MaquettePick &other) const { return !(*this == other); }
    QByteArray encode() const { return QByteArray::number(int(kind)) + ' ' + id.toUtf8(); }
    static MaquettePick decode(const QByteArray &bytes)
    {
        const int at = bytes.indexOf(' ');
        return at < 0 ? MaquettePick{}
                      : MaquettePick{Kind(bytes.left(at).toInt()), QString::fromUtf8(bytes.mid(at + 1))};
    }
};
constexpr const char *maquetteMime = "application/x-scmixer-maquette";

// Names of the frozen settings at the foot of a panel. They have no control in the compiled console: this list exists
// in the editor only, so that a frozen setting can still be found on the surface.
class FrozenChips : public QWidget
{
    QStringList keys, names;
    QColor text, line;
    QList<QRect> chips(int width, int *height = nullptr) const
    {
        const auto metrics = fontMetrics();
        const int h = metrics.height() + 4, gap = 4;
        int x = 0, y = h + gap;
        QList<QRect> list;
        for (const auto &name : names) {
            const int w = std::min(width, metrics.horizontalAdvance(name) + 12);
            if (x && x + w > width) {
                x = 0;
                y += h + gap;
            }
            list << QRect(x, y, w, h);
            x += w + gap;
        }
        if (height)
            *height = y + h + 1;
        return list;
    }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setPen(text);
        p.drawText(QRect(0, 0, width(), fontMetrics().height() + 4), Qt::AlignVCenter, QObject::tr("Figés"));
        const auto list = chips(width());
        for (int i = 0; i < list.size(); ++i) {
            p.setPen(QPen(line, 1, Qt::DashLine));
            p.drawRoundedRect(list[i].adjusted(0, 0, -1, -1), 4, 4);
            p.setPen(text);
            p.drawText(list[i].adjusted(6, 0, -6, 0), Qt::AlignVCenter,
                       fontMetrics().elidedText(names[i], Qt::ElideRight, list[i].width() - 12));
        }
    }
    bool hasHeightForWidth() const override { return true; }
    int heightForWidth(int width) const override
    {
        int height = 0;
        chips(std::max(1, width), &height);
        return height;
    }
    QSize sizeHint() const override { return {160, heightForWidth(160)}; }
    QSize minimumSizeHint() const override { return {60, 2 * fontMetrics().height() + 13}; }

public:
    FrozenChips(QStringList settings, QStringList labels, const QColor &color, const QColor &outline)
        : keys(std::move(settings))
        , names(std::move(labels))
        , text(color)
        , line(outline)
    {
        setObjectName("frozen-chips");
        auto policy = QSizePolicy(QSizePolicy::Preferred, QSizePolicy::Minimum);
        policy.setHeightForWidth(true);
        setSizePolicy(policy);
        setToolTip(QObject::tr("Réglages figés à la valeur du modèle : ils n’ont pas de commande dans le portable."));
    }
    QString keyAt(const QPoint &at) const
    {
        const auto list = chips(width());
        for (int i = 0; i < list.size(); ++i)
            if (list[i].contains(at))
                return keys[i];
        return {};
    }
    QRect rectOf(const QString &key) const { return chips(width()).value(keys.indexOf(key)); }
};

// Narrow stand-in for a folded source strip. Folding is a choice of the editor, never saved in the maquette.
class FoldedStrip : public QAbstractButton
{
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.fillRect(rect(), palette().color(QPalette::Button));
        p.setPen(palette().color(QPalette::Mid));
        p.drawRect(rect().adjusted(0, 0, -1, -1));
        p.setPen(palette().color(QPalette::WindowText));
        p.translate(width(), 0);
        p.rotate(90);
        p.drawText(QRect(12, 0, height() - 24, width()), Qt::AlignVCenter | Qt::AlignLeft,
                   fontMetrics().elidedText(text(), Qt::ElideRight, height() - 24));
        if (hasFocus())
            p.drawRect(QRect(3, 3, height() - 7, width() - 7));
    }
    QSize sizeHint() const override { return {fontMetrics().height() + 16, 320}; }

public:
    FoldedStrip(int strip, const QString &name)
    {
        setObjectName("folded-strip");
        setProperty("foldedStrip", strip);
        setText(name);
        setAccessibleName(QObject::tr("Déplier %1").arg(name));
        setToolTip(accessibleName());
        setCursor(Qt::PointingHandCursor);
        setSizePolicy(QSizePolicy::Fixed, QSizePolicy::Fixed);
    }
};

// Layer over the visible page of the surface. In edit mode it marks the picked part and turns the mouse into picking,
// so that the surface code, shared with the compiled console, knows nothing about the editor.
class MaquetteOverlay : public QWidget
{
public:
    struct Theme
    {
        QColor accent, canvas, onAccent;
        QFont font;
    };
    std::function<void(const MaquettePick &)> picked, hovered;
    std::function<void(int)> unfolded;
    std::function<void(QWidget *, QPoint)> context;
    std::function<QColor(const MaquettePick &)> accentOf;
    std::function<bool(const MaquettePick &)> draggable;
    // Whether `what` may be dropped on `target`, and the drop itself.
    std::function<bool(const MaquettePick &what, const MaquettePick &target)> accepts;
    std::function<void(const MaquettePick &what, const MaquettePick &target)> dropped;
    std::function<void(const MaquettePick &)> dragging;

private:
    Theme theme;
    QPointer<Mixer::Surface> surface;
    MaquettePick pick, hover, pressed;
    QPoint anchor;
    bool editing = true;
    // Rank of each source strip by lane: buses and outputs are absent, and cannot be picked as strips.
    QHash<int, int> sources;
    int sourceOf(const QWidget *box, const char *name = "mixerStrip") const
    {
        return sources.value(box->property(name).toInt(), -1);
    }

    QWidget *page() const { return surface ? surface->tabWidget()->currentWidget() : nullptr; }
    // Only the scrolled content is covered: scroll bars, sheet and choice of the equalizer stay usable.
    QScrollArea *area() const { return Mixer::Surface::scrollOf(page()); }
    QWidget *canvas() const { return area() ? area()->viewport() : page(); }
    bool workable() const
    {
        const auto name = page() ? page()->objectName() : QString();
        return name.startsWith("mixer-tab-") || name == "mixer-eq-tab";
    }
    static QString familyOf(const QWidget *widget)
    {
        const auto family = widget->property("portableDsp").toString();
        return family.isEmpty() ? widget->property("portableFamily").toString() : family;
    }
    static bool inPanel(const QWidget *widget)
    {
        for (auto *parent = widget->parentWidget(); parent; parent = parent->parentWidget())
            if (parent->property("portableDsp").isValid())
                return true;
        return false;
    }
    // Area of a widget that shows a family or a setting, null when it shows neither.
    static QRect spot(const QWidget *widget, const MaquettePick &part)
    {
        const auto key = widget->property("brickKey").toString();
        const bool chips = widget->objectName() == "frozen-chips";
        // The equalizer is marked as a whole: its settings live in its own page.
        const bool equalizer = part.id.startsWith("output.eq");
        if (part.kind == MaquettePick::Setting && !equalizer)
            return key == part.id ? widget->rect()
                : chips           ? static_cast<const FrozenChips *>(widget)->rectOf(part.id)
                                  : QRect();
        const bool panel = widget->property("portableDsp").toString() == (equalizer ? QString("output.eq") : part.id);
        const bool foot = !key.isEmpty() && key.startsWith(part.id + ".") && !inPanel(widget);
        return panel || foot || (chips && part.id == "band" && !inPanel(widget)) ? widget->rect() : QRect();
    }
    // Folded strips that hold the part too: the choice applies to them as well.
    QList<const QWidget *> holders(const MaquettePick &part) const
    {
        QList<const QWidget *> list;
        if (!workable() || (part.kind != MaquettePick::Family && part.kind != MaquettePick::Setting))
            return list;
        const auto *view = canvas();
        const auto boxes = view->findChildren<QGroupBox *>();
        for (const auto *folded : view->findChildren<QWidget *>("folded-strip"))
            for (const auto *box : boxes) {
                if (box->property("mixerStrip") != folded->property("foldedStrip"))
                    continue;
                const auto inside = box->findChildren<QWidget *>();
                if (std::none_of(inside.begin(), inside.end(),
                                 [&](const QWidget *widget) { return !spot(widget, part).isNull(); }))
                    continue;
                list << folded;
                break;
            }
        return list;
    }
    QList<QRect> echoes(const MaquettePick &part) const
    {
        QList<QRect> list;
        for (const auto *folded : holders(part))
            list << QRect(folded->mapTo(canvas(), QPoint()), folded->size());
        return list;
    }
    // Where a part stands on the visible page. A strip-wide choice shows on every unfolded strip.
    QList<QRect> places(const MaquettePick &part) const
    {
        QList<QRect> list;
        if (!workable() || part.kind == MaquettePick::None || part.kind == MaquettePick::All)
            return list;
        const auto *view = canvas();
        auto add = [&](const QWidget *widget, QRect local = {}) {
            if (widget->isVisibleTo(page()))
                list << QRect(widget->mapTo(view, (local.isNull() ? widget->rect() : local).topLeft()),
                              (local.isNull() ? widget->rect() : local).size());
        };
        for (const auto *widget : view->findChildren<QWidget *>()) {
            if (part.kind == MaquettePick::Element) {
                if (widget->property("captionKey").toString() == part.id)
                    add(widget);
            } else if (part.kind == MaquettePick::Block) {
                if (widget->property("blockKey").toString() == part.id)
                    add(widget);
            } else if (part.kind == MaquettePick::Strip) {
                const auto name = widget->objectName();
                if ((name == "mixer-strip" || name == "mixer-band") && sourceOf(widget) == part.id.toInt())
                    add(widget);
                else if (name == "folded-strip" && sourceOf(widget, "foldedStrip") == part.id.toInt())
                    add(widget);
            } else if (const auto local = spot(widget, part); !local.isNull())
                add(widget, local);
        }
        return list;
    }
    MaquettePick partAt(const QPoint &at) const
    {
        if (!workable())
            return {};
        auto *view = canvas();
        const auto local = view->mapFrom(parentWidget(), mapToParent(at));
        auto *widget = view->childAt(local);
        for (; widget && widget != view; widget = widget->parentWidget()) {
            if (widget->property("explicitElement").toBool())
                return {MaquettePick::Element, widget->property("captionKey").toString()};
            if (widget->objectName() == "frozen-chips")
                if (const auto key = static_cast<FrozenChips *>(widget)->keyAt(widget->mapFrom(view, local));
                    !key.isEmpty())
                    return {MaquettePick::Setting, key};
            if (const auto key = widget->property("brickKey").toString(); !key.isEmpty())
                return {MaquettePick::Setting, key};
            if (const auto family = widget->property("portableDsp").toString(); !family.isEmpty())
                return {MaquettePick::Family, family};
            if (widget->objectName() == "folded-strip")
                return {MaquettePick::Strip, QString::number(sourceOf(widget, "foldedStrip"))};
            if (widget->objectName() == "mixer-strip" && sourceOf(widget) >= 0)
                return {MaquettePick::Strip, QString::number(sourceOf(widget))};
            if (widget->objectName() == "mixer-strip" || widget->objectName() == "mixer-band")
                return {MaquettePick::Block, widget->property("blockKey").toString()};
        }
        return {};
    }
    template<class T> T *widgetAt(const QPoint &at, const QString &name) const
    {
        auto *view = workable() ? canvas() : nullptr;
        for (auto *widget = view ? view->childAt(view->mapFrom(parentWidget(), mapToParent(at))) : nullptr;
             widget && widget != view; widget = widget->parentWidget())
            if (widget->objectName() == name)
                return static_cast<T *>(widget);
        return nullptr;
    }
    void setHover(const MaquettePick &part)
    {
        if (hover == part)
            return;
        hover = part;
        update();
        if (hovered)
            hovered(part);
    }

    void paintEvent(QPaintEvent *) override
    {
        if (!editing || !workable())
            return;
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        auto marks = places(pick);
        // A part as wide as the page (the equalizer) keeps its frame inside.
        for (auto &mark : marks)
            if (mark.width() >= width())
                mark.adjust(4, 4, -4, -4);
        const auto others = echoes(pick), aims = hover == pick ? QList<QRect>{} : places(hover);
        // The rest of the page steps back; the panel around a picked setting stays halfway.
        if (!marks.isEmpty()) {
            QPainterPath rest;
            rest.addRect(rect());
            for (const auto &rects : {QList<QRect>(marks), others, aims})
                for (const auto &mark : rects)
                    rest = rest.subtracted(rounded(mark, 3));
            auto veil = theme.canvas;
            veil.setAlpha(pick.kind == MaquettePick::Setting ? 90 : 130);
            p.fillPath(rest, veil);
        }
        const auto accent = accentOf(pick);
        for (const auto &mark : marks) {
            auto halo = accent;
            halo.setAlpha(64);
            p.setBrush(Qt::NoBrush);
            p.setPen(QPen(halo, 5));
            p.drawPath(rounded(mark, 4));
            p.setPen(QPen(accent, 2));
            p.drawPath(rounded(mark, 1));
        }
        p.setBrush(Qt::NoBrush);
        p.setPen(QPen(accent, 1.5));
        for (const auto &other : others)
            p.drawPath(rounded(other, 0));
        p.setPen(QPen(accentOf(hover), 2, Qt::DashLine));
        for (const auto &aim : aims)
            p.drawPath(rounded(aim, 1));
        for (const auto &mark : marks)
            if (mark.width() >= 60 || pick.kind == MaquettePick::Setting)
                tag(p, mark, accent);
    }
    static QPainterPath rounded(const QRect &rect, int margin)
    {
        QPainterPath path;
        path.addRoundedRect(QRectF(rect).adjusted(-margin, -margin, margin, margin), 5, 5);
        return path;
    }
    void tag(QPainter &p, const QRect &mark, const QColor &accent) const
    {
        p.setFont(theme.font);
        const auto text = pick.kind == MaquettePick::Setting ? QObject::tr("Réglage en modification")
                                                             : QObject::tr("En modification");
        const QFontMetrics metrics(theme.font);
        QRect box(0, 0, metrics.horizontalAdvance(text) + 12, metrics.height() + 4);
        box.moveBottomRight(QPoint(std::max(mark.right() + 2, box.width()), mark.top() - 1));
        if (box.top() < 0)
            box.moveTop(std::max(0, mark.top() + 2));
        p.setPen(Qt::NoPen);
        p.setBrush(accent);
        p.drawRoundedRect(box, 4, 4);
        p.setPen(theme.onAccent);
        p.drawText(box, Qt::AlignCenter, text);
    }

    void contextMenuEvent(QContextMenuEvent *event) override
    {
        if (!context || !workable())
            return;
        auto *view = canvas();
        context(view->childAt(view->mapFromGlobal(event->globalPos())), event->globalPos());
        event->accept();
    }
    void mousePressEvent(QMouseEvent *event) override
    {
        if (event->button() != Qt::LeftButton)
            return;
        const auto at = event->position().toPoint();
        // The sheet of a processing stays one click away from its panel.
        if (auto *sheet = widgetAt<QToolButton>(at, "brick-sheet")) {
            sheet->click();
            return;
        }
        // A selector changes only presentation and stays operable while editing the surface.
        if (auto *choice = widgetAt<QTabBar>(at, "mixer-view-choice")) {
            const auto local = choice->mapFromGlobal(mapToGlobal(at));
            if (auto *button = qobject_cast<QAbstractButton *>(choice->childAt(local)))
                button->click();
            else if (const int index = choice->tabAt(local); index >= 0) {
                choice->setFocus(Qt::MouseFocusReason);
                choice->setCurrentIndex(index);
            }
            pressed = {};
            return;
        }
        anchor = at;
        pressed = partAt(at);
        if (pressed.kind == MaquettePick::None)
            return;
        if (const auto *folded = widgetAt<QWidget>(at, "folded-strip"))
            unfolded(sourceOf(folded, "foldedStrip"));
        picked(pressed);
    }
    void mouseMoveEvent(QMouseEvent *event) override
    {
        const auto at = event->position().toPoint();
        if (!(event->buttons() & Qt::LeftButton)) {
            setHover(partAt(at));
            return;
        }
        if (pressed.kind == MaquettePick::None || !draggable(pressed)
            || (at - anchor).manhattanLength() < QApplication::startDragDistance())
            return;
        const auto part = std::exchange(pressed, {});
        auto *drag = new QDrag(this);
        auto *data = new QMimeData;
        data->setData(maquetteMime, part.encode());
        drag->setMimeData(data);
        if (const auto spots = places(part); !spots.isEmpty() && surface)
            drag->setPixmap(canvas()->grab(spots.first()));
        if (dragging)
            dragging(part);
        drag->exec(Qt::MoveAction);
        if (dragging)
            dragging({});
    }
    void mouseReleaseEvent(QMouseEvent *) override { pressed = {}; }
    void leaveEvent(QEvent *) override { setHover({}); }
    void wheelEvent(QWheelEvent *event) override
    {
        if (auto *scroll = area()) {
            const bool across = event->modifiers() & Qt::ShiftModifier || event->angleDelta().y() == 0;
            auto *bar = across ? scroll->horizontalScrollBar() : scroll->verticalScrollBar();
            const auto delta = event->angleDelta();
            bar->setValue(bar->value() - (delta.y() ? delta.y() : delta.x()) / 2);
        }
        event->accept();
    }
    void dragEnterEvent(QDragEnterEvent *event) override
    {
        if (event->mimeData()->hasFormat(maquetteMime))
            event->acceptProposedAction();
    }
    void dragMoveEvent(QDragMoveEvent *event) override
    {
        const auto target = partAt(event->position().toPoint());
        const bool ok = accepts(MaquettePick::decode(event->mimeData()->data(maquetteMime)), target);
        setHover(ok ? target : MaquettePick{});
        event->setAccepted(ok);
    }
    void dragLeaveEvent(QDragLeaveEvent *) override { setHover({}); }
    void dropEvent(QDropEvent *event) override
    {
        const auto what = MaquettePick::decode(event->mimeData()->data(maquetteMime));
        const auto target = partAt(event->position().toPoint());
        setHover({});
        if (!accepts(what, target))
            return;
        event->acceptProposedAction();
        dropped(what, target);
    }
    // The overlay stops the mouse only: while editing, the keyboard must not move a control either. Moving the focus,
    // opening a sheet and choosing an output stay possible.
    bool swallows(const QWidget *target, const QKeyEvent *key) const
    {
        const auto *shown = page();
        if (!surface || !editing || !workable() || !shown->isAncestorOf(target) || key->key() == Qt::Key_Tab
            || key->key() == Qt::Key_Backtab)
            return false;
        return target->objectName() != "brick-sheet" && target->objectName() != "mixer-view-choice"
            && !target->objectName().startsWith("eq-choose-") && !qobject_cast<const QAbstractScrollArea *>(target);
    }
    struct KeyGuard : QObject
    {
        MaquetteOverlay *overlay;
        explicit KeyGuard(MaquetteOverlay *owner)
            : QObject(owner)
            , overlay(owner)
        {
            qApp->installEventFilter(this);
        }
        bool eventFilter(QObject *target, QEvent *event) override
        {
            if (event->type() != QEvent::KeyPress && event->type() != QEvent::KeyRelease)
                return false;
            const auto *widget = qobject_cast<QWidget *>(target);
            return widget && overlay->swallows(widget, static_cast<QKeyEvent *>(event));
        }
    };
    bool eventFilter(QObject *, QEvent *event) override
    {
        if (event->type() == QEvent::Resize || event->type() == QEvent::LayoutRequest || event->type() == QEvent::Show)
            QMetaObject::invokeMethod(this, [this] { follow(); }, Qt::QueuedConnection);
        return false;
    }

public:
    MaquetteOverlay(QWidget *parent, Theme look)
        : QWidget(parent)
        , theme(std::move(look))
    {
        setObjectName("maquette-overlay");
        setAttribute(Qt::WA_NoSystemBackground);
        setMouseTracking(true);
        setAcceptDrops(true);
        setCursor(Qt::PointingHandCursor);
        new KeyGuard(this);
    }
    // A redrawn surface replaces the previous one. Marks follow its scrolling, its tabs and its layout.
    void attach(Mixer::Surface *next, const QHash<int, int> &sourceByLane)
    {
        surface = next;
        sources = sourceByLane;
        surface->installEventFilter(this);
        connect(surface->tabWidget(), &QTabWidget::currentChanged, this, [this] { follow(); });
        for (auto *choice : surface->findChildren<QTabBar *>("mixer-view-choice"))
            connect(choice, &QTabBar::currentChanged, this, [this] { follow(); });
        for (auto *scroll : surface->findChildren<QScrollArea *>()) {
            scroll->viewport()->installEventFilter(this);
            if (scroll->widget())
                scroll->widget()->installEventFilter(this);
            for (auto *bar : {scroll->horizontalScrollBar(), scroll->verticalScrollBar()})
                connect(bar, &QScrollBar::valueChanged, this, qOverload<>(&QWidget::update));
        }
        follow();
    }
    void follow()
    {
        const bool shown = editing && workable();
        setVisible(shown);
        if (!shown)
            return;
        auto *view = canvas();
        setGeometry(QRect(view->mapTo(parentWidget(), QPoint()), view->size()));
        raise();
        update();
    }
    void setEditing(bool on)
    {
        editing = on;
        hover = {};
        follow();
    }
    void mark(const MaquettePick &part)
    {
        pick = part;
        update();
    }
    void aim(const MaquettePick &part)
    {
        hover = part;
        update();
    }
    // A family or setting can be present in a column hidden by the page's view selector.
    // Keep an already visible representation; otherwise reveal the first matching existing column.
    void selectHolder(const MaquettePick &part)
    {
        if (!workable() || (part.kind != MaquettePick::Family && part.kind != MaquettePick::Setting) || shows(part))
            return;
        auto *stack = canvas()->findChild<QStackedWidget *>("mixer-view-stack");
        if (!stack)
            return;
        for (int i = 0; i < stack->count(); ++i) {
            const auto *box = stack->widget(i);
            if (box == stack->currentWidget())
                continue;
            const auto inside = box->findChildren<QWidget *>();
            if (std::any_of(inside.begin(), inside.end(), [&](const QWidget *widget) {
                    return widget->isVisibleTo(box) && !spot(widget, part).isNull();
                })) {
                surface->selectView(surface->tabWidget()->currentIndex(), box->property("blockKey").toString());
                return;
            }
        }
    }
    // Brings the first place of a part into view; the horizontal offset moves only when it must.
    void reveal(const MaquettePick &part)
    {
        const auto spots = places(part);
        auto *scroll = area();
        if (spots.isEmpty() || !scroll)
            return;
        const auto spot = spots.first().translated(-scroll->widget()->pos());
        // The top left corner wins over the opposite one when the part is larger than the page.
        scroll->ensureVisible(spot.right(), spot.bottom(), 16, 16);
        scroll->ensureVisible(spot.left(), spot.top(), 16, 28);
    }
    QList<QRect> marked() const { return places(pick); }
    // First folded strip of the page that holds a part no unfolded one shows, or -1.
    int foldedHolder(const MaquettePick &part) const
    {
        const auto folded = shows(part) ? QList<const QWidget *>{} : holders(part);
        return folded.isEmpty() ? -1 : sourceOf(folded.first(), "foldedStrip");
    }
    bool shows(const MaquettePick &part) const { return !places(part).isEmpty(); }
    MaquettePick at(const QPoint &point) const { return partAt(point); }
};
