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

// Map of a panel: its cells, its controls, and one spare row. A free cell takes the picked control, an occupied one
// exchanges with it. Without a picked control, a click picks the one under the mouse.
class CellMap : public QWidget
{
public:
    struct Item
    {
        QString key, name;
        QRect cell;
        bool pinned = false;
    };
    struct Theme
    {
        QColor accent, onAccent, line, fill, text, focus;
    };
    std::function<void(int cell, const QString &occupant)> chosen;
    static constexpr int cellHeight = 34;

private:
    QList<Item> items;
    QString picked;
    int columns, rows = 1, hover = -1;
    Theme theme;
    QRectF rectOf(const QRect &cell) const
    {
        const double w = double(width()) / columns;
        return QRectF(cell.x() * w, cell.y() * cellHeight, cell.width() * w, cell.height() * cellHeight)
            .adjusted(2, 2, -2, -2);
    }
    int cellAt(QPointF at) const
    {
        const int column = int(at.x() * columns / std::max(1, width())), row = int(at.y() / cellHeight);
        return column < 0 || column >= columns || row < 0 || row >= rows ? -1 : row * columns + column;
    }
    const Item *itemAt(int cell) const
    {
        for (const auto &item : items)
            if (cell >= 0 && item.cell.contains(cell % columns, cell / columns))
                return &item;
        return nullptr;
    }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        p.setBrush(Qt::NoBrush);
        for (int i = 0; i < rows * columns; ++i) {
            p.setPen(QPen(i == hover ? theme.accent : theme.line, 1, Qt::DotLine));
            p.drawRoundedRect(rectOf({i % columns, i / columns, 1, 1}), 3, 3);
        }
        for (const auto &item : items) {
            const auto box = rectOf(item.cell);
            const bool on = item.key == picked;
            p.setPen(QPen(on || itemAt(hover) == &item ? theme.accent : theme.line, 1));
            p.setBrush(on ? theme.accent : theme.fill);
            p.drawRoundedRect(box, 3, 3);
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
        if (hasFocus()) {
            p.setBrush(Qt::NoBrush);
            p.setPen(QPen(theme.focus, 1, Qt::DashLine));
            p.drawRect(rect().adjusted(0, 0, -1, -1));
        }
    }
    void mouseMoveEvent(QMouseEvent *event) override
    {
        hover = cellAt(event->position());
        const auto *item = itemAt(hover);
        setToolTip(item ? item->name : picked.isEmpty() ? QString() : QObject::tr("Placer ici"));
        update();
    }
    void leaveEvent(QEvent *) override
    {
        hover = -1;
        update();
    }
    void mousePressEvent(QMouseEvent *event) override
    {
        if (event->button() == Qt::LeftButton)
            choose(cellAt(event->position()));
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
        if (QRect(0, 0, columns, rows).contains(to))
            choose(to.y() * columns + to.x());
    }

public:
    CellMap(QList<Item> controls, QString key, int count, const Theme &look)
        : items(std::move(controls))
        , picked(std::move(key))
        , columns(count)
        , theme(look)
    {
        for (const auto &item : items)
            rows = std::max(rows, item.cell.y() + item.cell.height());
        rows += !picked.isEmpty();
        setObjectName("maquette-cells");
        setAccessibleName(QObject::tr("Cases du panneau"));
        setMouseTracking(true);
        setFocusPolicy(Qt::StrongFocus);
        setCursor(Qt::PointingHandCursor);
        setFixedHeight(rows * cellHeight);
    }
    QPoint centreOf(int cell) const { return rectOf({cell % columns, cell / columns, 1, 1}).center().toPoint(); }
};
} // namespace MaquettePalettes
