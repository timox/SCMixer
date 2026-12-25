#pragma once
#include "MaquetteOverlay.h"

// Choices offered by the editor for the colors and the places of a maquette. Accents stay readable on the panels of
// the portable (3:1 at least, checked by tst_mixerpreview).
namespace MaquettePalettes {
// Six hues by row, from warm to cold, then neutral.
inline const QStringList &shades()
{
    static const QStringList list{"#ffb59e", "#ffc46b", "#f0df8a", "#b9dda6", "#a5dfe0", "#b9cdf7", //
                                  "#ee8a5f", "#e69f00", "#e8d44d", "#7ed67e", "#4fc3d0", "#7fa6f8", //
                                  "#e5678a", "#d98a3d", "#b8b24a", "#3fbf9f", "#4aa3df", "#a78bfa", //
                                  "#f2a3c7", "#cc79a7", "#d3a6f0", "#d3dee6", "#a4b2be", "#ffffff"};
    return list;
}
struct Harmony
{
    QString id, name;
    QStringList colors;
};
// Each processing takes the next color, in the order of the catalog.
inline const QList<Harmony> &harmonies()
{
    static const QList<Harmony> list{
        {"console", QObject::tr("Console"), {"#e0b354", "#5aa9e6", "#6cc08b", "#8fd3dc", "#a78bfa", "#d9845a"}},
        {"cold", QObject::tr("Froide"), {"#8fd3dc", "#5aa9e6", "#8f9ff5", "#4fb5ae", "#b39dfa", "#b9cdf7"}},
        {"warm", QObject::tr("Chaude"), {"#ffc46b", "#ee8a5f", "#e5678a", "#f0df8a", "#f2a3c7", "#d98a3d"}},
        {"neon", QObject::tr("Néon"), {"#3df5c4", "#ff6ad5", "#ffe14d", "#5cc8ff", "#b388ff", "#7dff6a"}},
        {"pastel", QObject::tr("Pastel"), {"#a5dfe0", "#f3c5a5", "#c9b8ea", "#b9dda6", "#f2b8c6", "#f0df8a"}},
        // Okabe and Ito: told apart with the usual color vision deficiencies.
        {"distinct", QObject::tr("Daltonisme"), {"#e69f00", "#56b4e9", "#009e73", "#f0e442", "#cc79a7", "#d55e00"}},
    };
    return list;
}
inline QPixmap strip(const QStringList &colors, QSize size, qreal ratio)
{
    QPixmap sample(size * ratio);
    sample.setDevicePixelRatio(ratio);
    sample.fill(Qt::transparent);
    QPainter p(&sample);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(Qt::NoPen);
    const double step = double(size.width()) / std::max<qsizetype>(1, colors.size());
    for (qsizetype i = 0; i < colors.size(); ++i) {
        p.setBrush(QColor(colors[i]));
        p.drawRoundedRect(QRectF(i * step + 1, 1, step - 2, size.height() - 2), 3, 3);
    }
    return sample;
}
// Cells a control takes in a three by three corner of its panel.
inline QPixmap span(QSize cells, bool reduced, const QColor &accent, const QColor &line, qreal ratio)
{
    QPixmap sample(QSize(44, 44) * ratio);
    sample.setDevicePixelRatio(ratio);
    sample.fill(Qt::transparent);
    QPainter p(&sample);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(QPen(line, 1));
    for (int i = 0; i < 9; ++i)
        p.drawRoundedRect(QRectF(1.5 + i % 3 * 14, 1.5 + i / 3 * 14, 12, 12), 2, 2);
    p.setPen(Qt::NoPen);
    p.setBrush(accent);
    p.drawRoundedRect(QRectF(1.5, 1.5, cells.width() * 14 - 2, cells.height() * 14 - 2)
                          .adjusted(reduced ? 3 : 0, reduced ? 3 : 0, reduced ? -3 : 0, reduced ? -3 : 0),
                      2, 2);
    return sample;
}

// Row or column of a table, or none with -1.
struct TableLine
{
    bool row = true;
    int at = -1;
    bool operator==(const TableLine &other) const { return row == other.row && at == other.at; }
};
// Table of a panel or of a page: its cells, its elements, and one spare row. An element is dragged to a cell, or picked
// then sent there by a click. The headers choose a line; the sign between two of them inserts an empty one.
class CellMap : public QWidget
{
public:
    struct Item
    {
        QString key, name;
        QRect cell;
        bool pinned = false;
        QString hint;
    };
    struct Theme
    {
        QColor accent, onAccent, line, fill, text, focus, muted;
    };
    using Line = TableLine;
    // The picked element goes to a cell, or an occupied cell is chosen.
    std::function<void(int cell, const QString &occupant)> chosen;
    std::function<void(const QString &key, int cell)> moved;
    // Free cells drawn with the mouse, or one of them double-clicked: a caption goes there.
    std::function<void(const QRect &cells)> drawn;
    std::function<void(Line)> lineChosen, inserted;
    static constexpr int cellHeight = 34, header = 22;

private:
    QList<Item> items;
    QString picked, dragged;
    int columns, rows = 1, hover = -1;
    Theme theme;
    Line line;
    QJsonObject heights, widths;
    Line hoverInsert, hoverLine;
    QPointF anchor;
    int pressedCell = -1;
    QRect sketch;

    double cellWidth() const { return double(width() - header) / columns; }
    QRectF rectOf(const QRect &cell) const
    {
        const double w = cellWidth();
        return QRectF(header + cell.x() * w, header + cell.y() * cellHeight, cell.width() * w,
                      cell.height() * cellHeight)
            .adjusted(2, 2, -2, -2);
    }
    int cellAt(QPointF at) const
    {
        if (at.x() < header || at.y() < header)
            return -1;
        const int column = int((at.x() - header) / cellWidth()), row = int((at.y() - header) / cellHeight);
        return column >= columns || row >= rows ? -1 : row * columns + column;
    }
    // Header under the mouse, and the boundary it is close to.
    Line lineAt(QPointF at) const
    {
        if (at.x() < header && at.y() >= header && at.y() < header + rows * cellHeight)
            return {true, int((at.y() - header) / cellHeight)};
        if (at.y() < header && at.x() >= header && at.x() < width())
            return {false, std::min(columns - 1, int((at.x() - header) / cellWidth()))};
        return {};
    }
    Line boundaryAt(QPointF at) const
    {
        const auto found = lineAt(at);
        if (found.at < 0)
            return {};
        const double step = found.row ? cellHeight : cellWidth();
        const double along = (found.row ? at.y() : at.x()) - header;
        const int near = qRound(along / step);
        return std::abs(along - near * step) <= 7 ? Line{found.row, near} : Line{};
    }
    const Item *itemAt(int cell) const
    {
        for (const auto &item : items)
            if (cell >= 0 && item.cell.contains(cell % columns, cell / columns))
                return &item;
        return nullptr;
    }
    bool freeCells(const QRect &cells) const
    {
        return std::none_of(items.begin(), items.end(), [&](const Item &item) { return item.cell.intersects(cells); });
    }
    bool empty(Line which) const
    {
        return std::none_of(items.begin(), items.end(), [&](const Item &item) {
            return which.row ? item.cell.top() <= which.at && which.at <= item.cell.bottom()
                             : item.cell.left() <= which.at && which.at <= item.cell.right();
        });
    }
    void paintHeader(QPainter &p, Line which)
    {
        const double w = cellWidth();
        const auto box = (which.row ? QRectF(0, header + which.at * cellHeight, header, cellHeight)
                                    : QRectF(header + which.at * w, 0, w, header))
                             .adjusted(1, 2, -2, -2);
        const bool on = which == line;
        p.setPen(QPen(on || which == hoverLine ? theme.accent : theme.line, 1));
        p.setBrush(on ? QBrush(theme.accent) : QBrush(Qt::NoBrush));
        p.drawRoundedRect(box, 3, 3);
        p.setPen(on ? theme.onAccent : theme.muted);
        const auto size = (which.row ? heights : widths).value(QString::number(which.at)).toInt();
        const auto name = QString::number(which.at + 1);
        p.drawText(box, Qt::AlignCenter, which.row || !size ? name : QString("%1 · %2 px").arg(name).arg(size));
        // A row with a size of its own carries a bar at its foot.
        if (size)
            p.fillRect(QRectF(box.left() + 4, box.bottom() - 2, box.width() - 8, 2),
                       on ? theme.onAccent : theme.accent);
    }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        for (int r = 0; r < rows; ++r)
            paintHeader(p, {true, r});
        for (int c = 0; c < columns; ++c)
            paintHeader(p, {false, c});
        p.setBrush(Qt::NoBrush);
        for (int i = 0; i < rows * columns; ++i) {
            const bool line = (this->line.at >= 0) && (this->line.row ? i / columns : i % columns) == this->line.at;
            p.setPen(QPen(i == hover || line ? theme.accent : theme.line, 1, Qt::DotLine));
            p.drawRoundedRect(rectOf({i % columns, i / columns, 1, 1}), 3, 3);
        }
        for (const auto &item : items) {
            const auto box = rectOf(item.cell);
            const bool on = item.key == picked, held = item.key == dragged;
            p.setOpacity(held ? .45 : 1);
            p.setPen(QPen(on || itemAt(hover) == &item ? theme.accent : theme.line, 1));
            // A caption is a text, not a control: its cell stays open.
            const bool caption = item.key.startsWith('#');
            p.setBrush(on ? QBrush(theme.accent) : caption ? QBrush(Qt::NoBrush) : QBrush(theme.fill));
            p.drawRoundedRect(box, 3, 3);
            auto letters = font();
            letters.setBold(caption);
            p.setFont(letters);
            p.setPen(on ? theme.onAccent : theme.text);
            p.drawText(box.adjusted(5, 0, -5, 0), Qt::AlignVCenter | Qt::AlignLeft,
                       fontMetrics().elidedText(item.name, Qt::ElideRight, int(box.width()) - 10));
            // A placed control carries a corner, so that the ones that follow the order are told apart.
            if (item.pinned) {
                QPainterPath corner(box.topRight());
                corner.lineTo(box.topRight() - QPointF(8, 0));
                corner.lineTo(box.topRight() + QPointF(0, 8));
                p.fillPath(corner, on ? theme.onAccent : theme.accent);
            }
        }
        p.setOpacity(1);
        p.setFont(font());
        if (!sketch.isEmpty()) {
            p.setBrush(Qt::NoBrush);
            p.setPen(QPen(freeCells(sketch) ? theme.accent : theme.line, 2));
            p.drawRoundedRect(rectOf(sketch), 3, 3);
        }
        if (!dragged.isEmpty() && hover >= 0) {
            p.setBrush(Qt::NoBrush);
            p.setPen(QPen(theme.accent, 2));
            p.drawRoundedRect(rectOf({hover % columns, hover / columns, 1, 1}), 3, 3);
        }
        if (hoverInsert.at >= 0) {
            const double at = header + hoverInsert.at * (hoverInsert.row ? cellHeight : cellWidth());
            p.setPen(QPen(theme.accent, 2));
            if (hoverInsert.row)
                p.drawLine(QPointF(header, at), QPointF(width(), at));
            else
                p.drawLine(QPointF(at, header), QPointF(at, height()));
            const double half = 7;
            const QPointF sign(hoverInsert.row ? header / 2. : std::clamp(at, half, width() - half),
                               hoverInsert.row ? std::clamp(at, half, height() - half) : header / 2.);
            p.setPen(Qt::NoPen);
            p.setBrush(theme.accent);
            p.drawEllipse(sign, half, half);
            p.setPen(QPen(theme.onAccent, 2));
            p.drawLine(sign - QPointF(4, 0), sign + QPointF(4, 0));
            p.drawLine(sign - QPointF(0, 4), sign + QPointF(0, 4));
        }
        if (hasFocus()) {
            p.setBrush(Qt::NoBrush);
            p.setPen(QPen(theme.focus, 1, Qt::DashLine));
            p.drawRect(rect().adjusted(0, 0, -1, -1));
        }
    }
    void mouseMoveEvent(QMouseEvent *event) override
    {
        const auto at = event->position();
        if (event->buttons() & Qt::LeftButton) {
            const auto *held = itemAt(pressedCell);
            if (held && dragged.isEmpty() && (at - anchor).manhattanLength() >= QApplication::startDragDistance())
                dragged = held->key;
            hover = cellAt(at);
            if (!held && pressedCell >= 0 && hover >= 0 && (hover != pressedCell || !sketch.isEmpty()))
                sketch = QRect(QPoint(pressedCell % columns, pressedCell / columns), QSize(1, 1))
                    | QRect(QPoint(hover % columns, hover / columns), QSize(1, 1));
            setCursor(dragged.isEmpty() ? Qt::PointingHandCursor : Qt::ClosedHandCursor);
            return update();
        }
        hover = cellAt(at);
        hoverInsert = boundaryAt(at);
        hoverLine = hoverInsert.at < 0 ? lineAt(at) : Line{};
        const auto *item = itemAt(hover);
        setToolTip(item                      ? item->hint.isEmpty() ? item->name : item->hint
                       : hoverInsert.at >= 0 ? hoverInsert.row ? QObject::tr("Insérer une ligne vide ici")
                                                               : QObject::tr("Insérer une colonne vide ici")
                       : hoverLine.at >= 0 ? hoverLine.row
                           ? QObject::tr("Ligne %1 : hauteur, insertion, suppression").arg(hoverLine.at + 1)
                           : QObject::tr("Colonne %1 : largeur, insertion, suppression").arg(hoverLine.at + 1)
                       : hover < 0 ? QString()
                       : picked.isEmpty()
                       ? QObject::tr("Double-cliquez pour poser une étiquette, ou tracez plusieurs cases")
                       : QObject::tr("Placer ici"));
        update();
    }
    void leaveEvent(QEvent *) override
    {
        hover = -1;
        hoverInsert = hoverLine = {};
        update();
    }
    void mousePressEvent(QMouseEvent *event) override
    {
        if (event->button() != Qt::LeftButton)
            return;
        anchor = event->position();
        pressedCell = cellAt(anchor);
    }
    void mouseReleaseEvent(QMouseEvent *event) override
    {
        if (event->button() != Qt::LeftButton)
            return;
        const auto at = event->position();
        const int cell = cellAt(at), from = std::exchange(pressedCell, -1);
        const auto held = std::exchange(dragged, {});
        if (const auto cells = std::exchange(sketch, {}); !cells.isEmpty()) {
            update();
            if (drawn && cells.size() != QSize(1, 1) && freeCells(cells))
                drawn(cells);
            return;
        }
        setCursor(Qt::PointingHandCursor);
        update();
        if (!held.isEmpty()) {
            const auto *under = itemAt(cell);
            if (cell >= 0 && moved && (!under || under->key != held))
                moved(held, cell);
            return;
        }
        if (from >= 0 && from == cell)
            return choose(cell);
        const auto boundary = boundaryAt(at);
        if (boundary.at >= 0 && boundary == boundaryAt(anchor)) {
            if (inserted)
                inserted(boundary);
        } else if (const auto which = lineAt(at); which.at >= 0 && which == lineAt(anchor) && lineChosen)
            lineChosen(which == line ? Line{} : which);
    }
    void mouseDoubleClickEvent(QMouseEvent *event) override
    {
        const int cell = cellAt(event->position());
        if (cell >= 0 && !itemAt(cell) && drawn)
            return drawn(QRect(cell % columns, cell / columns, 1, 1));
        mousePressEvent(event);
    }
    void choose(int cell)
    {
        const auto *item = itemAt(cell);
        if (cell >= 0 && chosen && (item ? item->key != picked : !picked.isEmpty()))
            chosen(cell, item ? item->key : QString());
    }
    void keyPressEvent(QKeyEvent *event) override
    {
        const auto mine = std::find_if(items.begin(), items.end(), [&](const Item &i) { return i.key == picked; });
        const QPoint step = event->key() == Qt::Key_Left ? QPoint(-1, 0)
            : event->key() == Qt::Key_Right              ? QPoint(mine == items.end() ? 1 : mine->cell.width(), 0)
            : event->key() == Qt::Key_Up                 ? QPoint(0, -1)
            : event->key() == Qt::Key_Down               ? QPoint(0, mine == items.end() ? 1 : mine->cell.height())
                                                         : QPoint();
        if (step.isNull() || mine == items.end())
            return QWidget::keyPressEvent(event);
        const auto to = mine->cell.topLeft() + step;
        if (QRect(0, 0, columns, rows).contains(to) && moved)
            moved(picked, to.y() * columns + to.x());
    }

public:
    CellMap(QList<Item> controls, QString key, int count, const Theme &look, Line shown = {},
            const QJsonObject &rowHeights = {}, const QJsonObject &columnWidths = {})
        : items(std::move(controls))
        , picked(std::move(key))
        , columns(count)
        , theme(look)
        , line(shown)
        , heights(rowHeights)
        , widths(columnWidths)
    {
        for (const auto &item : items)
            rows = std::max(rows, item.cell.y() + item.cell.height());
        rows = std::max(rows, Mixer::Table::last(heights)) + 1;
        setObjectName("maquette-cells");
        setAccessibleName(QObject::tr("Cases du tableau"));
        setMouseTracking(true);
        setFocusPolicy(Qt::StrongFocus);
        setCursor(Qt::PointingHandCursor);
        setFixedHeight(header + rows * cellHeight + 2);
    }
    bool lineIsEmpty(Line which) const { return empty(which); }
    int columnCount() const { return columns; }
    int rowCount() const { return rows; }
    QPoint centreOf(int cell) const { return rectOf({cell % columns, cell / columns, 1, 1}).center().toPoint(); }
    // Middle of a header, or of the boundary before it.
    QPoint headerOf(Line which, bool boundary = false) const
    {
        const double step = which.row ? cellHeight : cellWidth();
        const int along = int(header + step * (which.at + (boundary ? 0 : .5)));
        return which.row ? QPoint(header / 2, along) : QPoint(along, header / 2);
    }
};
} // namespace MaquettePalettes
