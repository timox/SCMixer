#pragma once

#include <QtWidgets>
#include <functional>

namespace Mixer {

inline constexpr int studioColumns = 8;
inline constexpr int studioRows = 2048;

struct StudioItem
{
    QString id, title;
    QWidget *widget;
    QStringList styles;
};

using StudioEdit = std::function<void(QJsonObject)>;

struct TouchOscControl
{
    QRectF frame;
    QString shape;
    QColor color;
    bool inverted = false;
};

struct TouchOscDecoration
{
    QRectF frame;
    QString text;
    int font;
    QColor color;
};

struct TouchOscLayout
{
    QSizeF size;
    QColor color;
    QHash<QString, TouchOscControl> items;
    QList<TouchOscDecoration> decorations;
};

// Desktop receives validated data from the API. The portable generates the same structure as C++.
inline TouchOscLayout previewTouchOsc(const QJsonObject &layout)
{
    auto rect = [](const QJsonValue &value) {
        const auto f = value.toArray();
        return QRectF(f.at(0).toDouble(), f.at(1).toDouble(), f.at(2).toDouble(), f.at(3).toDouble());
    };
    TouchOscLayout result{
        {layout["width"].toDouble(), layout["height"].toDouble()}, QColor(layout["color"].toString()), {}, {}};
    const auto items = layout["items"].toObject();
    for (auto it = items.begin(); it != items.end(); ++it) {
        const auto item = it.value().toObject();
        result.items.insert(it.key(),
                            {rect(item["frame"]), item["shape"].toString(), QColor(item["color"].toString()),
                             item["inverted"].toBool()});
    }
    for (const auto &entry : layout["decorations"].toArray()) {
        const auto item = entry.toObject();
        result.decorations.append({rect(item["frame"]), item["text"].toString(), qRound(item["font"].toDouble(14)),
                                   QColor(item["color"].toString())});
    }
    return result;
}

// Keep the same DSP widgets and place their containers on the imported canvas.
inline QScrollArea *touchOscPage(QList<StudioItem> &items, const TouchOscLayout &layout, QWidget *owner)
{
    auto scroll = new QScrollArea(owner);
    auto canvas = new QWidget;
    canvas->setObjectName("touchosc-canvas");
    canvas->setFixedSize(layout.size.toSize());
    if (layout.color.isValid()) {
        canvas->setAttribute(Qt::WA_StyledBackground);
        canvas->setStyleSheet("QWidget#touchosc-canvas { background:" + layout.color.name() + " }");
    }
    for (const auto &decoration : layout.decorations) {
        auto label = new QLabel(decoration.text, canvas);
        label->setTextFormat(Qt::PlainText);
        label->setAlignment(Qt::AlignCenter);
        label->setWordWrap(true);
        const auto mode = decoration.text.isEmpty() ? "background:" : "color:";
        if (decoration.color.isValid())
            label->setStyleSheet(QString::fromLatin1(mode) + decoration.color.name());
        auto font = label->font();
        font.setPixelSize(decoration.font);
        label->setFont(font);
        label->setGeometry(decoration.frame.toRect());
    }
    items.removeIf([&](const StudioItem &item) {
        const auto it = layout.items.constFind(item.id);
        if (it == layout.items.cend())
            return false;
        auto slot = new QWidget(canvas);
        slot->setProperty("touchoscBinding", item.id);
        auto contents = new QVBoxLayout(slot);
        contents->setSizeConstraint(QLayout::SetNoConstraint);
        contents->setContentsMargins(0, 0, 0, 0);
        contents->addWidget(item.widget);
        item.widget->show();
        for (auto *slider : item.widget->findChildren<QAbstractSlider *>()) {
            if (it->inverted) {
                slider->setInvertedAppearance(true);
                slider->setInvertedControls(true);
            }
            if (it->color.isValid()) {
                auto palette = slider->palette();
                palette.setColor(QPalette::Button, it->color);
                palette.setColor(QPalette::Highlight, it->color);
                slider->setPalette(palette);
                if (qobject_cast<QSlider *>(slider))
                    slider->setStyleSheet("QSlider::handle { background:" + it->color.name() + " }");
            }
        }
        slot->setGeometry(it->frame.toRect());
        return true;
    });
    scroll->setWidget(canvas);
    return scroll;
}

// The generated executable and the editor use the same positions and the same controls.
inline QWidget *studioPage(const QList<StudioItem> &items, const QJsonObject &layout, QWidget *owner,
                           const StudioEdit &edit, int columns = studioColumns,
                           const QHash<QString, QPoint> &defaults = {}, bool compactFader = false)
{
    auto scroll = new QScrollArea(owner);
    class Canvas : public QWidget
    {
        bool editing;
        int gap, cellWidth, cellHeight;
        void paintEvent(QPaintEvent *event) override
        {
            if (!editing)
                return;
            QPainter painter(this);
            painter.setPen(palette().color(QPalette::Mid));
            const int stride = cellHeight + gap;
            const int top = (event->rect().top() / stride) * stride + gap;
            for (int x = gap; x < width() - gap; x += cellWidth + gap)
                for (int y = top; y <= event->rect().bottom(); y += stride)
                    painter.drawRect(x, y, cellWidth - 1, cellHeight - 1);
        }

    public:
        Canvas(bool enabled, int gap, int width, int height)
            : editing(enabled)
            , gap(gap)
            , cellWidth(width)
            , cellHeight(height)
        { }
    };
    const bool console = columns == 2;
    const int gap = 5, width = console ? 91 : 145, height = console ? 105 : 160;
    auto canvas = new Canvas(bool(edit), gap, width, height);
    auto grid = new QGridLayout(canvas);
    grid->setContentsMargins(gap, gap, gap, gap);
    grid->setSpacing(gap);
    QHash<QString, QPoint> positions;
    QHash<QPoint, QString> occupied;
    for (const auto &item : items) {
        const auto coordinates = layout[item.id].toArray();
        const QPoint point(coordinates.at(0).toInt(-1), coordinates.at(1).toInt(-1));
        if (point.x() >= 0 && point.x() < columns && point.y() >= 0 && point.y() < studioRows
            && !occupied.contains(point)) {
            positions.insert(item.id, point);
            occupied.insert(point, item.id);
        }
    }
    for (const auto &item : items) {
        const auto point = defaults.value(item.id, {-1, -1});
        if (point.x() >= 0 && !positions.contains(item.id) && !occupied.contains(point)) {
            positions.insert(item.id, point);
            occupied.insert(point, item.id);
        }
    }
    int next = 0, last = 0;
    for (const auto &item : items) {
        if (!positions.contains(item.id)) {
            auto point = [&] {
                return QPoint(next % columns, next / columns);
            };
            while (occupied.contains(point()))
                ++next;
            positions.insert(item.id, point());
            occupied.insert(point(), item.id);
            ++next;
        }
        last = qMax(last, positions.value(item.id).y());
    }
    for (int col = 0; col < columns; ++col)
        grid->setColumnMinimumWidth(col, width);
    for (int row = 0; row <= last + (edit ? 1 : 0); ++row)
        grid->setRowMinimumHeight(row, height);
    QJsonObject placed;
    for (const auto &item : items) {
        const auto point = positions.value(item.id);
        auto cell = layout[item.id].toArray();
        auto entry = QJsonArray{point.x(), point.y(), cell.at(2).toString()};
        if (cell.size() == 4)
            entry.append(cell.at(3));
        placed[item.id] = entry;
    }
    const auto choosePosition = [positions, occupied, placed, edit, columns](const QString &id, QPoint target) {
        if (!edit || target.x() < 0 || target.x() >= columns || target.y() < 0 || target.y() >= studioRows
            || target == positions.value(id))
            return;
        auto updated = placed;
        const auto origin = positions.value(id);
        const auto swapped = occupied.value(target);
        auto set = [&](const QString &key, QPoint point) {
            auto cell = placed[key].toArray();
            cell[0] = point.x();
            cell[1] = point.y();
            updated[key] = cell;
        };
        if (!swapped.isEmpty())
            set(swapped, origin);
        set(id, target);
        edit(updated);
    };
    for (const auto &item : items) {
        const auto point = positions.value(item.id);
        auto tile = new QFrame;
        tile->setFrameShape(QFrame::StyledPanel);
        tile->setObjectName("studio-tile");
        tile->setProperty("studioTile", bool(edit) || !console);
        tile->setProperty("studioId", item.id);
        tile->setProperty("studioPosition", point);
        auto tileLayout = new QVBoxLayout(tile);
        tileLayout->setContentsMargins(5, 5, 5, 5);
        const int separator = item.title.lastIndexOf(" · ");
        auto baseName = separator < 0 ? item.title : item.title.mid(separator + 3);
        const auto identifiers = item.id.split('.');
        if (console && identifiers.size() >= 3 && identifiers.at(1).startsWith("c")) {
            const auto contextStart = item.title.indexOf(" · ");
            if (contextStart >= 0)
                baseName = item.title.mid(contextStart + 3);
        }
        const auto appearance = layout[item.id].toArray().at(3).toObject();
        const auto name = appearance.value("label").toString(baseName);
        if (separator >= 0 && !console) {
            auto context = new QLabel(item.title.left(separator));
            context->setTextFormat(Qt::PlainText);
            context->setWordWrap(true);
            tileLayout->addWidget(context);
        }
        auto label = new QLabel(name);
        label->setWordWrap(true);
        label->setTextFormat(Qt::PlainText);
        auto font = label->font();
        if (const auto pixels = appearance.value("font").toInt(); pixels >= 11 && pixels <= 16)
            font.setPixelSize(pixels);
        label->setFont(font);
        const QColor accent(appearance.value("color").toString());
        if (accent.isValid()) {
            const auto color = accent.name();
            label->setStyleSheet("color:" + color);
            for (auto slider : item.widget->findChildren<QAbstractSlider *>())
                slider->setStyleSheet("QSlider::handle{background:" + color + "} QDial{color:" + color + "}");
        }
        if (console) {
            const auto size = appearance.value("size").toString(
                item.id.endsWith(".level") ? (compactFader ? "small" : "large") : "normal");
            for (auto slider : item.widget->findChildren<QAbstractSlider *>()) {
                const int extent = size == "large" ? 67 : size == "small" ? 30 : 47;
                if (qobject_cast<QDial *>(slider))
                    slider->setFixedSize(extent, extent);
                else if (slider->orientation() == Qt::Vertical)
                    slider->setFixedHeight(extent);
            }
        }
        if (edit) {
            class Handle : public QPushButton
            {
                QPoint start;
                std::function<void(QPoint)> finish;

            public:
                Handle(const QString &title, std::function<void(QPoint)> move)
                    : QPushButton(title)
                    , finish(std::move(move))
                { }
                void mousePressEvent(QMouseEvent *e) override
                {
                    if (e->button() == Qt::LeftButton)
                        start = e->globalPosition().toPoint();
                    QPushButton::mousePressEvent(e);
                }
                void mouseReleaseEvent(QMouseEvent *e) override
                {
                    const auto end = e->globalPosition().toPoint();
                    if (e->button() == Qt::LeftButton
                        && (end - start).manhattanLength() >= QApplication::startDragDistance()) {
                        setDown(false);
                        finish(end);
                        return;
                    }
                    QPushButton::mouseReleaseEvent(e);
                }
            };
            auto header = new Handle(name, [canvas, choosePosition, id = item.id, gap, width, height](QPoint screen) {
                const auto p = canvas->mapFromGlobal(screen) - QPoint(gap, gap);
                if (p.x() >= 0 && p.y() >= 0 && p.x() < canvas->width() - gap && p.y() < canvas->height() - gap)
                    choosePosition(id, {p.x() / (width + gap), p.y() / (height + gap)});
            });
            header->setObjectName("studio-handle");
            header->setAccessibleName(item.title);
            header->setFont(font);
            if (accent.isValid())
                header->setStyleSheet("color:" + accent.name());
            header->setToolTip(item.title + "\n"
                               + QObject::tr("Glisser pour déplacer. Cliquer pour régler la présentation."));
            header->setCursor(Qt::OpenHandCursor);
            delete label;
            tileLayout->addWidget(header);
            auto menu = new QMenu(header);
            const auto directions = QList<QPair<QString, QPoint>>{{QObject::tr("Déplacer à gauche"), {-1, 0}},
                                                                  {QObject::tr("Déplacer à droite"), {1, 0}},
                                                                  {QObject::tr("Déplacer en haut"), {0, -1}},
                                                                  {QObject::tr("Déplacer en bas"), {0, 1}}};
            for (const auto &[title, delta] : directions)
                menu->addAction(title, header, [=] { choosePosition(item.id, point + delta); });
            const QHash<QString, QString> names{{"dial", QObject::tr("Potentiomètre")},
                                                {"vertical", QObject::tr("Fader vertical")},
                                                {"horizontal", QObject::tr("Fader horizontal")},
                                                {"number", QObject::tr("Champ numérique")}};
            if (!item.styles.isEmpty())
                menu->addSeparator();
            for (const auto &style : item.styles) {
                auto action = menu->addAction(names.value(style), header, [=] {
                    auto updated = placed;
                    auto cell = placed[item.id].toArray();
                    cell[2] = style;
                    updated[item.id] = cell;
                    edit(updated);
                });
                action->setObjectName("studio-kind-" + style);
                action->setCheckable(true);
                action->setChecked(layout[item.id].toArray().at(2).toString() == style);
            }
            if (console) {
                menu->addSeparator();
                menu->addAction(QObject::tr("Propriétés…"), header, [=] {
                    QDialog dialog(header);
                    dialog.setWindowTitle(QObject::tr("Propriétés · %1").arg(baseName));
                    auto form = new QFormLayout(&dialog);
                    auto title = new QLineEdit(appearance.value("label").toString());
                    title->setMaxLength(24);
                    title->setPlaceholderText(baseName);
                    form->addRow(QObject::tr("Libellé"), title);
                    auto size = new QComboBox;
                    size->addItem(QObject::tr("Petite"), "small");
                    size->addItem(QObject::tr("Normale"), "normal");
                    size->addItem(QObject::tr("Grande"), "large");
                    size->setCurrentIndex(
                        qMax(0,
                             size->findData(appearance.value("size").toString(
                                 item.id.endsWith(".level") ? (compactFader ? "small" : "large") : "normal"))));
                    form->addRow(QObject::tr("Taille de la commande"), size);
                    auto pixels = new QComboBox;
                    for (int n : {11, 12, 14, 16})
                        pixels->addItem(QString::number(n) + " px", n);
                    pixels->setCurrentIndex(qMax(0, pixels->findData(appearance.value("font").toInt(12))));
                    form->addRow(QObject::tr("Taille du libellé"), pixels);
                    auto color = new QPushButton(QObject::tr("Choisir…"));
                    QColor selected = accent;
                    QObject::connect(color, &QPushButton::clicked, &dialog, [&] {
                        const auto next
                            = QColorDialog::getColor(selected.isValid() ? selected : QColor("#8fd7e2"), &dialog);
                        if (next.isValid()) {
                            selected = next;
                            color->setText(next.name());
                        }
                    });
                    form->addRow(QObject::tr("Couleur"), color);
                    auto buttons = new QDialogButtonBox(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
                    form->addRow(buttons);
                    QObject::connect(buttons, &QDialogButtonBox::accepted, &dialog, &QDialog::accept);
                    QObject::connect(buttons, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
                    if (dialog.exec() != QDialog::Accepted)
                        return;
                    auto updated = placed;
                    auto cell = placed[item.id].toArray();
                    QJsonObject properties{{"size", size->currentData().toString()},
                                           {"font", pixels->currentData().toInt()}};
                    if (!title->text().trimmed().isEmpty())
                        properties["label"] = title->text().trimmed();
                    if (selected.isValid())
                        properties["color"] = selected.name();
                    if (cell.size() == 3)
                        cell.append(properties);
                    else
                        cell[3] = properties;
                    updated[item.id] = cell;
                    edit(updated);
                });
            }
            QObject::connect(header, &QPushButton::clicked, menu,
                             [=] { menu->popup(header->mapToGlobal(QPoint(0, header->height()))); });
        } else {
            tileLayout->addWidget(label);
        }
        tileLayout->addWidget(item.widget, 1);
        tile->setSizePolicy(QSizePolicy::Ignored, QSizePolicy::Ignored);
        grid->addWidget(tile, point.y(), point.x());
    }
    canvas->setFixedSize(columns * (width + gap) + gap, (last + 1 + (edit ? 1 : 0)) * (height + gap) + gap);
    scroll->setWidget(canvas);
    scroll->setAlignment(Qt::AlignHCenter | Qt::AlignTop);
    if (console) {
        auto direct = scroll->takeWidget();
        delete scroll;
        return direct;
    }
    return scroll;
}

} // namespace Mixer
