// SPDX-License-Identifier: GPL-3.0-or-later
// Prefabricated controls of the portable mixer. Header only, without moc: callbacks replace signals.
#pragma once
#include "../Probe.h"
#include <QtWidgets>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <functional>

namespace Mixer {
struct Colors
{
    QColor accent{"#8fd3dc"}, track{"#354550"}, text{"#dce7ed"}, muted{"#879299"}, inset{"#0e161b"}, surface{"#1b242b"},
        danger{"#ff967d"}, warn{"#e0b354"}, ok{"#65cf9a"}, low{"#d9845a"}, mid{"#6cc08b"}, high{"#5aa9e6"};
    static Colors from(QObject *theme)
    {
        Colors c;
        if (!theme)
            return c;
        auto take = [theme](QColor &color, const char *role) {
            const auto value = theme->property(role).toString();
            if (QColor::isValidColorName(value))
                color = QColor::fromString(value);
        };
        take(c.accent, "accent");
        take(c.track, "borderStrong");
        take(c.text, "textPrimary");
        take(c.muted, "textSecondary");
        take(c.inset, "bgInset");
        take(c.surface, "bgSurface");
        take(c.danger, "stateDangerText");
        take(c.warn, "warn");
        take(c.ok, "ok");
        take(c.low, "bandLow");
        take(c.mid, "bandMid");
        take(c.high, "bandHigh");
        return c;
    }
};

// Value range of a control. The origin is the value saved in the model, restored by a double click.
struct Scale
{
    double min = 0, max = 1;
    bool log = false;
    int decimals = 1;
    QString unit;
    double origin = 0;
    bool infiniteAtMin = false;
    double toUnit(double v) const
    {
        v = std::clamp(v, min, max);
        return log ? std::log(v / min) / std::log(max / min) : (v - min) / (max - min);
    }
    double fromUnit(double u) const
    {
        u = std::clamp(u, 0., 1.);
        return log ? min * std::pow(max / min, u) : min + (max - min) * u;
    }
    QString text(double v) const
    {
        if (infiniteAtMin && v <= min)
            return QStringLiteral("−∞");
        auto number = QString::number(v, 'f', decimals);
        if (number.startsWith('-'))
            number.replace(0, 1, QChar(0x2212));
        return unit.isEmpty() ? number : number + QChar(0x202f) + unit;
    }
};

// Presentation chosen in the maquette: scale of the control, size and place of its label, cells it takes in the grid
// of its panel. A look by default draws the control as it was before these choices existed.
struct Look
{
    double scale = 1;
    int labelSize = 0;
    bool below = false;
    int columns = 1, rows = 1;
    static double scaleOf(const QString &name)
    {
        return name == "small" ? .8 : name == "medium" ? 1.25 : name == "large" ? 1.5 : 1.;
    }
    // Font of a label, or the one the control has always used.
    QFont label(const QFont &base, const QFont &standard) const
    {
        if (!labelSize)
            return standard;
        auto font = base;
        font.setPixelSize(labelSize);
        return font;
    }
    // The value is never printed smaller than its label.
    QFont value(QFont base) const
    {
        if (labelSize && base.pixelSize() < labelSize)
            base.setPixelSize(labelSize);
        return base;
    }
    QString styleSheet() const { return labelSize ? QString("font-size:%1px").arg(labelSize) : QString(); }
};

// Shared mouse and keyboard behaviour: drag over 200 px for the whole range, Shift for fine moves, wheel,
// double click to return to the model value, arrows and page keys, typing a number to enter it.
class ValueControl : public QWidget
{
protected:
    Scale scale;
    double current = 0;
    Colors colors;
    QString name;
    bool horizontal = false;
    QPoint anchor;
    double anchorUnit = 0;
    QLineEdit *entry = nullptr;

    void commit(double v)
    {
        // A non-finite value would poison the recursive filters of the audio thread.
        if (!std::isfinite(v))
            return;
        v = std::clamp(v, scale.min, scale.max);
        if (v == current)
            return;
        current = v;
        update();
        setToolTip(name + " · " + scale.text(current));
        if (changed)
            changed(current);
    }
    void nudge(double units) { commit(scale.fromUnit(scale.toUnit(current) + units)); }
    void mousePressEvent(QMouseEvent *event) override
    {
        if (event->button() != Qt::LeftButton)
            return QWidget::mousePressEvent(event);
        setFocus(Qt::MouseFocusReason);
        anchor = event->position().toPoint();
        anchorUnit = scale.toUnit(current);
        pressed(event->position());
    }
    virtual void pressed(QPointF) { }
    void mouseMoveEvent(QMouseEvent *event) override
    {
        if (!(event->buttons() & Qt::LeftButton))
            return;
        const auto delta = event->position().toPoint() - anchor;
        const double travel = horizontal ? delta.x() : -delta.y();
        const double span = (event->modifiers() & Qt::ShiftModifier) ? 2000. : dragSpan();
        commit(scale.fromUnit(anchorUnit + travel / span));
    }
    virtual double dragSpan() const { return 200; }
    void mouseDoubleClickEvent(QMouseEvent *) override { commit(scale.origin); }
    void wheelEvent(QWheelEvent *event) override
    {
        const double notches = event->angleDelta().y() / 120.;
        nudge(notches * ((event->modifiers() & Qt::ShiftModifier) ? .001 : .01));
        event->accept();
    }
    void keyPressEvent(QKeyEvent *event) override
    {
        switch (event->key()) {
        case Qt::Key_Up:
        case Qt::Key_Right:
            return nudge(.01);
        case Qt::Key_Down:
        case Qt::Key_Left:
            return nudge(-.01);
        case Qt::Key_PageUp:
            return nudge(.1);
        case Qt::Key_PageDown:
            return nudge(-.1);
        case Qt::Key_Home:
            return commit(scale.min);
        case Qt::Key_End:
            return commit(scale.max);
        case Qt::Key_Return:
        case Qt::Key_Enter:
        case Qt::Key_F2:
            return edit({});
        default:
            break;
        }
        const auto text = event->text();
        if (!text.isEmpty() && (text.at(0).isDigit() || text == "-" || text == "." || text == ","))
            return edit(text);
        QWidget::keyPressEvent(event);
    }
    void edit(const QString &start)
    {
        if (entry)
            return;
        entry = new QLineEdit(this);
        entry->setObjectName("brick-entry");
        entry->setAlignment(Qt::AlignCenter);
        entry->setText(start.isEmpty() ? QString::number(current, 'f', scale.decimals) : start);
        entry->setGeometry(rect().adjusted(0, height() / 2 - 12, 0, -(height() / 2 - 12)));
        entry->show();
        entry->setFocus();
        if (start.isEmpty())
            entry->selectAll();
        connect(entry, &QLineEdit::editingFinished, this, [this] {
            if (!entry)
                return;
            bool ok = false;
            const double value = entry->text().replace(',', '.').replace(QChar(0x2212), '-').toDouble(&ok);
            entry->deleteLater();
            entry = nullptr;
            if (ok && std::isfinite(value))
                commit(value);
            setFocus();
        });
    }
    QString valueText() const { return scale.text(current); }

public:
    std::function<void(double)> changed;
    ValueControl(const QString &title, Scale range, double start, const Colors &palette)
        : scale(std::move(range))
        , current(std::clamp(start, scale.min, scale.max))
        , colors(palette)
        , name(title)
    {
        setFocusPolicy(Qt::StrongFocus);
        setAccessibleName(title);
        setProperty("brickAccent", palette.accent.name());
        setToolTip(title + " · " + scale.text(current));
        setCursor(Qt::SizeVerCursor);
    }
    double value() const { return current; }
    // Synchronizes the display without calling the change callback.
    void setValue(double v)
    {
        current = std::clamp(v, scale.min, scale.max);
        setToolTip(name + " · " + scale.text(current));
        update();
    }
    void setValueNotify(double v) { commit(v); }
    void setScale(const Scale &next)
    {
        scale = next;
        setValue(current);
    }
    const Scale &range() const { return scale; }
};

class Knob : public ValueControl
{
public:
    enum Style { Classic, Drag, Stepper, Arc, Dots, Needle };
    static Style styleOf(const QString &name)
    {
        return name == "drag"   ? Drag
            : name == "stepper" ? Stepper
            : name == "arc"     ? Arc
            : name == "dots"    ? Dots
            : name == "needle"  ? Needle
                                : Classic;
    }

private:
    Style style;
    bool large;
    Look look;
    QToolButton *minus = nullptr, *plus = nullptr;

    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        const double u = scale.toUnit(current), zero = scale.toUnit(std::clamp(0., scale.min, scale.max));
        const QRectF area = rect();
        const QFont label = labelFont();
        // A name wider than its control was cut on both sides; with a chosen size it is shortened at its end.
        const auto title
            = look.labelSize ? QFontMetrics(label).elidedText(name, Qt::ElideRight, int(area.width()) - 8) : name;
        if (style == Drag || style == Stepper) {
            const QRectF box
                = style == Stepper ? area.adjusted(buttonWidth(), 0, -buttonWidth(), 0) : area.adjusted(1, 1, -1, -1);
            p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
            p.setBrush(colors.inset);
            p.drawRoundedRect(box, 4, 4);
            QRectF fill = box.adjusted(1, box.height() - 4, -1, -1);
            fill.setWidth(fill.width() * u);
            p.fillRect(fill, colors.accent);
            p.setPen(colors.muted);
            p.setFont(label);
            p.drawText(box.adjusted(4, 1, -4, 0), Qt::AlignLeft | Qt::AlignTop, title);
            p.setPen(colors.text);
            p.setFont(valueFont());
            p.drawText(box.adjusted(4, 0, -4, -4), Qt::AlignRight | Qt::AlignBottom, valueText());
            return;
        }
        const double textHeight = QFontMetricsF(valueFont()).height();
        const double labelHeight = look.labelSize ? QFontMetricsF(label).height() : textHeight;
        const double size = std::min(area.width(), area.height() - textHeight - labelHeight) - 4;
        const QRectF dial(area.center().x() - size / 2, (look.below ? textHeight : labelHeight) + 2, size, size);
        // The label and the value change places when the label stands below.
        const QRectF above(area.left(), 0, area.width(), look.below ? textHeight : labelHeight);
        const QRectF under(area.left(), dial.bottom(), area.width(), look.below ? labelHeight : textHeight);
        const QRectF &labelBox = look.below ? under : above, &valueBox = look.below ? above : under;
        const double start = 225, sweep = -270;
        auto caption = [&] {
            p.setPen(colors.muted);
            p.setFont(label);
            p.drawText(labelBox, Qt::AlignCenter, title);
            p.setPen(colors.text);
            p.setFont(valueFont());
            p.drawText(valueBox, Qt::AlignCenter, valueText());
        };
        if (style == Dots) {
            // Ring of points lit from the origin of the scale to the value.
            constexpr int count = 15;
            const double radius = size / 2 - 3, dot = std::max(2.5, size / 18);
            const double lo = std::min(zero, u), hi = std::max(zero, u);
            p.setPen(Qt::NoPen);
            for (int i = 0; i < count; ++i) {
                const double at = double(i) / (count - 1);
                const double angle = qDegreesToRadians(start + sweep * at);
                const bool lit = at >= lo - 1e-9 && at <= hi + 1e-9;
                p.setBrush(lit ? colors.accent : colors.track);
                p.drawEllipse(dial.center() + QPointF(std::cos(angle), -std::sin(angle)) * radius, dot, dot);
            }
            p.setBrush(hasFocus() ? colors.accent : colors.surface);
            p.drawEllipse(dial.center(), size * .12, size * .12);
            caption();
            return;
        }
        if (style == Needle) {
            // Gauge: graduated half-circle and a needle, as on a VU meter.
            const QRectF gauge = dial.adjusted(2, size * .15, -2, size * .15);
            p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
            p.setBrush(colors.inset);
            p.drawChord(gauge, 0, 180 * 16);
            p.setPen(QPen(colors.muted, 1));
            for (int i = 0; i <= 10; ++i) {
                const double angle = qDegreesToRadians(170. - 160. * i / 10);
                const QPointF dir(std::cos(angle), -std::sin(angle));
                const double r = gauge.width() / 2;
                p.drawLine(gauge.center() + dir * r * (i % 5 ? .85 : .75), gauge.center() + dir * r * .95);
            }
            const double angle = qDegreesToRadians(170. - 160. * u);
            p.setPen(QPen(colors.accent, 2, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(gauge.center(),
                       gauge.center() + QPointF(std::cos(angle), -std::sin(angle)) * gauge.width() * .45);
            caption();
            return;
        }
        const double thickness = style == Arc ? std::max(5., size / 8) : 3;
        p.setPen(QPen(colors.track, thickness, Qt::SolidLine, Qt::RoundCap));
        p.drawArc(dial.adjusted(thickness, thickness, -thickness, -thickness), int(start * 16), int(sweep * 16));
        p.setPen(QPen(colors.accent, thickness, Qt::SolidLine, Qt::RoundCap));
        p.drawArc(dial.adjusted(thickness, thickness, -thickness, -thickness), int((start + sweep * zero) * 16),
                  int(sweep * (u - zero) * 16));
        if (style == Classic) {
            const QRectF body = dial.adjusted(size * .22, size * .22, -size * .22, -size * .22);
            p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
            p.setBrush(colors.surface);
            p.drawEllipse(body);
            const double angle = qDegreesToRadians(start + sweep * u);
            const QPointF c = body.center();
            p.setPen(QPen(colors.text, 2, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(c + QPointF(std::cos(angle), -std::sin(angle)) * body.width() * .15,
                       c + QPointF(std::cos(angle), -std::sin(angle)) * body.width() * .45);
        } else if (hasFocus()) {
            p.setPen(QPen(colors.accent, 1, Qt::DotLine));
            p.setBrush(Qt::NoBrush);
            p.drawEllipse(dial);
        }
        p.setPen(colors.muted);
        p.setFont(label);
        p.drawText(labelBox, Qt::AlignCenter, title);
        p.setPen(colors.text);
        QFont value = valueFont();
        if (style == Arc && !large)
            value.setPointSizeF(std::max(7., value.pointSizeF() * std::min(1., size / 90.)));
        p.setFont(value);
        p.drawText(style == Arc ? dial : valueBox, Qt::AlignCenter, valueText());
    }
    // A large control prints its value half as big again.
    QFont valueFont() const
    {
        auto value = look.value(font());
        // A style sheet sets the font in pixels: its point size is then negative.
        if (large && value.pixelSize() > 0)
            value.setPixelSize(value.pixelSize() * 3 / 2);
        else if (large)
            value.setPointSizeF(value.pointSizeF() * 1.5);
        return value;
    }
    QFont labelFont() const
    {
        auto standard = font();
        standard.setPointSizeF(std::max(7., standard.pointSizeF() * .9));
        return look.label(font(), standard);
    }
    // A control over several cells: dials grow with them, value boxes grow in height and take the width given.
    QSize sizeHint() const override
    {
        const auto normal = normalSize();
        return isBox() ? QSize(normal.width(), look.rows * normal.height())
                       : QSize(look.columns * normal.width(), look.rows * normal.height());
    }
    bool isBox() const { return style == Drag || style == Stepper; }
    QSize normalSize() const
    {
        const int line = fontMetrics().height();
        const int value = look.labelSize ? QFontMetrics(look.value(font())).height() : line;
        const int label = look.labelSize ? QFontMetrics(labelFont()).height() : line;
        const auto sized = [this](int pixels) {
            return qRound(pixels * look.scale);
        };
        const int box = label + value + sized(8), text = labelWidth();
        if (style == Drag)
            return {std::max(sized(96), text), box};
        if (style == Stepper)
            return {std::max(sized(96), text) + 2 * box, box};
        if (style == Needle)
            return {std::max(sized(88), text), sized(56) + label + value};
        return style == Arc ? QSize(std::max(sized(96), text), sized(88) + label)
                            : QSize(std::max(sized(64), text), sized(44) + label + value);
    }
    // Share of a cell the name asks for, once its size has been chosen. Longer names are shortened.
    int labelWidth() const
    {
        return look.labelSize ? std::min(12 * look.labelSize, QFontMetrics(labelFont()).horizontalAdvance(name) + 12)
                / look.columns
                              : 0;
    }
    QSize minimumSizeHint() const override { return look.labelSize ? sizeHint() : sizeHint() * .8; }
    void resizeEvent(QResizeEvent *) override
    {
        if (!minus)
            return;
        minus->setGeometry(0, 0, buttonWidth(), height());
        plus->setGeometry(width() - buttonWidth(), 0, buttonWidth(), height());
    }
    // Square as long as the name and the value keep their room, then narrower, down to the buttons of a single cell.
    int buttonWidth() const
    {
        const int free = (width() - std::max(qRound(96 * look.scale), labelWidth())) / 2;
        return std::min(height(), std::max(height() / look.rows, free));
    }

public:
    Knob(const QString &title, Scale range, double start, const Colors &palette, Style shape, Look chosen = {})
        : ValueControl(title, std::move(range), start, palette)
        , style(shape)
        , large(chosen.rows > 1)
        , look(chosen)
    {
        setObjectName("brick-knob");
        setProperty("brickSpan", QSize(look.columns, look.rows));
        setProperty("brickStyle", int(style));
        if (style != Stepper)
            return;
        setCursor(Qt::IBeamCursor);
        for (auto *button : {minus = new QToolButton(this), plus = new QToolButton(this)}) {
            const bool up = button == plus;
            button->setText(up ? "+" : QString(QChar(0x2212)));
            button->setAccessibleName((up ? QObject::tr("Augmenter ") : QObject::tr("Diminuer ")) + title);
            button->setAutoRepeat(true);
            button->setFocusPolicy(Qt::NoFocus);
            connect(button, &QToolButton::clicked, this, [this, up] {
                nudge((QApplication::keyboardModifiers() & Qt::ShiftModifier ? .001 : .01) * (up ? 1 : -1));
            });
        }
    }
};

class Fader : public ValueControl
{
public:
    enum Style { Classic, Wide, Bars, Slim, Led };
    static Style styleOf(const QString &name)
    {
        return name == "wide" ? Wide : name == "bars" ? Bars : name == "slim" ? Slim : name == "led" ? Led : Classic;
    }

private:
    Style style;
    Look look;
    double dragSpan() const override { return std::max(80, horizontal ? width() - 8 : height() - 8); }
    QRectF groove() const
    {
        const auto r = QRectF(rect()).adjusted(2, 2, -2, -2);
        if (style == Bars)
            return r.adjusted(0, nameHeight(), 0, 0);
        const double w = (style == Wide ? 10 : style == Led ? 14 : style == Slim ? 2 : 5) * look.scale;
        return {r.center().x() - w / 2 + (style == Wide ? 8 : 0), r.top() + 8, w, r.height() - 16};
    }
    void pressed(QPointF at) override
    {
        // A click on the groove moves the fader there. Dragging the handle keeps its offset.
        const auto g = groove();
        const double u = horizontal ? (at.x() - g.left()) / g.width() : (g.bottom() - at.y()) / g.height();
        if (std::abs(u - scale.toUnit(current)) > .06) {
            commit(scale.fromUnit(u));
            anchorUnit = scale.toUnit(current);
        }
    }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        const auto g = groove();
        const double u = scale.toUnit(current);
        if (style == Bars) {
            p.setPen(colors.muted);
            if (look.labelSize)
                p.setFont(look.label(font(), font()));
            p.drawText(QRectF(0, 0, width(), g.top()), Qt::AlignLeft | Qt::AlignVCenter, name);
            p.setPen(colors.text);
            p.drawText(QRectF(0, 0, width() - 2, g.top()), Qt::AlignRight | Qt::AlignVCenter, valueText());
            p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
            p.setBrush(colors.inset);
            p.drawRoundedRect(g, 3, 3);
            QRectF fill = g.adjusted(2, 2, -2, -2);
            fill.setWidth(fill.width() * u);
            p.fillRect(fill, colors.accent);
            return;
        }
        if (style == Led) {
            // Column of segments lit up to the value, without handle.
            constexpr int segments = 16;
            const double step = g.height() / segments;
            p.setPen(Qt::NoPen);
            for (int i = 0; i < segments; ++i) {
                const QRectF cell(g.left(), g.bottom() - (i + 1) * step + 1, g.width(), step - 2);
                p.setBrush((i + .5) / segments <= u ? colors.accent : colors.track);
                p.drawRoundedRect(cell, 1.5, 1.5);
            }
            if (hasFocus()) {
                p.setPen(QPen(colors.accent, 1, Qt::DotLine));
                p.setBrush(Qt::NoBrush);
                p.drawRect(g.adjusted(-3, -3, 3, 3));
            }
            return;
        }
        if (style == Slim) {
            // Thin line and round handle.
            p.setPen(Qt::NoPen);
            p.setBrush(colors.track);
            p.drawRect(g);
            QRectF lit = g;
            lit.setTop(g.bottom() - g.height() * u);
            p.setBrush(colors.accent);
            p.drawRect(lit);
            p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
            p.setBrush(colors.text);
            p.drawEllipse(QPointF(g.center().x(), lit.top()), 7 * look.scale, 7 * look.scale);
            return;
        }
        p.setPen(Qt::NoPen);
        p.setBrush(colors.track);
        p.drawRoundedRect(g, g.width() / 2, g.width() / 2);
        QRectF fill = g;
        fill.setTop(g.bottom() - g.height() * u);
        p.setBrush(colors.accent);
        p.drawRoundedRect(fill, g.width() / 2, g.width() / 2);
        if (style == Wide) {
            p.setPen(colors.muted);
            QFont small = font();
            small.setPointSizeF(std::max(6.5, small.pointSizeF() * .8));
            p.setFont(small);
            for (double mark : {6., 0., -6., -12., -24., -40.}) {
                if (mark < scale.min || mark > scale.max)
                    continue;
                const double y = g.bottom() - g.height() * scale.toUnit(mark);
                p.drawLine(QPointF(g.left() - 5, y), QPointF(g.left() - 1, y));
                p.drawText(QRectF(0, y - 7, g.left() - 7, 14), Qt::AlignRight | Qt::AlignVCenter,
                           QString::number(mark, 'f', 0).replace('-', QChar(0x2212)));
            }
            p.setFont(font());
        }
        const double y = g.bottom() - g.height() * u;
        const double handleWidth = (style == Wide ? 34 : 24) * look.scale, handleHeight = 12 * look.scale;
        const QRectF handle(g.center().x() - handleWidth / 2, y - handleHeight / 2, handleWidth, handleHeight);
        p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
        p.setBrush(colors.text);
        p.drawRoundedRect(handle, 3, 3);
        p.setPen(QPen(colors.inset, 1));
        p.drawLine(QPointF(handle.left() + 4, y), QPointF(handle.right() - 4, y));
    }
    QSize sizeHint() const override
    {
        if (style == Bars)
            return {sized(120), nameHeight() + sized(22)};
        return {sized(style == Wide ? 64 : 40), sized(180)};
    }
    QSize minimumSizeHint() const override
    {
        return style == Bars ? QSize(sized(80), nameHeight() + sized(16))
                             : QSize(sized(style == Wide ? 56 : 32), sized(110));
    }
    int sized(int pixels) const { return qRound(pixels * look.scale); }
    int nameHeight() const { return look.labelSize ? QFontMetrics(look.label(font(), font())).height() : fontMetrics().height(); }

public:
    Fader(const QString &title, Scale range, double start, const Colors &palette, Style shape, Look chosen = {})
        : ValueControl(title, std::move(range), start, palette)
        , style(shape)
        , look(chosen)
    {
        setObjectName("brick-fader");
        setProperty("brickStyle", int(style));
        horizontal = style == Bars;
        setCursor(horizontal ? Qt::SizeHorCursor : Qt::SizeVerCursor);
        setSizePolicy(horizontal ? QSizePolicy::Expanding : QSizePolicy::Fixed,
                      horizontal ? QSizePolicy::Fixed : QSizePolicy::Expanding);
    }
    // The fader shows its value under itself, except for the horizontal bar that already prints it.
    bool printsValue() const { return style == Bars; }
    bool printsName() const { return style == Bars; }
    QString text() const { return valueText(); }
};

// Two-state selector drawn as a slide switch: never a push button, as asked for the portable.
class Switch : public QAbstractButton
{
    Colors colors;
    QString on, off;
    Look look;
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        const double h = 16 * look.scale, w = 30 * look.scale;
        const QRectF track(1, (height() - h) / 2, w, h);
        p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
        p.setBrush(isChecked() ? colors.accent : colors.inset);
        p.drawRoundedRect(track, h / 2, h / 2);
        const double x = isChecked() ? track.right() - h + 2 : track.left() + 2;
        p.setPen(Qt::NoPen);
        p.setBrush(isChecked() ? colors.inset : colors.muted);
        p.drawEllipse(QRectF(x, track.top() + 2, h - 4, h - 4));
        p.setPen(isChecked() ? colors.text : colors.muted);
        if (look.labelSize)
            p.setFont(look.label(font(), font()));
        p.drawText(QRectF(w + 7, 0, width() - w - 7, height()), Qt::AlignLeft | Qt::AlignVCenter,
                   isChecked() ? on : off);
    }
    QSize sizeHint() const override
    {
        const QFontMetrics fm(look.label(font(), font()));
        return {qRound(30 * look.scale) + 8 + std::max(fm.horizontalAdvance(on), fm.horizontalAdvance(off)), std::max(qRound(22 * look.scale), fm.height() + 6)};
    }
    void nextCheckState() override { setChecked(!isChecked()); }

public:
    Switch(const QString &title, const QString &onText, const QString &offText, bool checked, const Colors &palette,
           Look chosen = {})
        : colors(palette)
        , on(onText)
        , off(offText)
        , look(chosen)
    {
        setObjectName("brick-switch");
        setCheckable(true);
        setChecked(checked);
        setAccessibleName(title);
        setToolTip(title);
        setFocusPolicy(Qt::StrongFocus);
        setCursor(Qt::PointingHandCursor);
        setSizePolicy(QSizePolicy::Preferred, QSizePolicy::Fixed);
    }
};

// Stereo level meter with peak hold and clip counter. A click on the counter clears it.
class Meter : public QWidget
{
    Colors colors;
    double level[2]{}, held[2]{};
    int hold[2]{}, clips = 0;
    static double position(double v) { return std::clamp((20 * std::log10(std::max(1e-6, v)) + 60) / 60, 0., 1.); }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        const int line = fontMetrics().height();
        const QRect bars = rect().adjusted(0, 0, 0, -line - 2);
        const int w = (bars.width() - 3) / 2;
        for (int c = 0; c < 2; ++c) {
            const QRect bar(bars.left() + c * (w + 3), bars.top(), w, bars.height());
            p.fillRect(bar, colors.inset);
            const int filled = int(bar.height() * position(level[c]));
            QLinearGradient gradient(bar.bottomLeft(), bar.topLeft());
            gradient.setColorAt(0, colors.ok);
            gradient.setColorAt(.85, colors.warn);
            gradient.setColorAt(1, colors.danger);
            p.fillRect(QRect(bar.left(), bar.bottom() - filled, bar.width(), filled), gradient);
            const int peak = bar.bottom() - int(bar.height() * position(held[c]));
            p.fillRect(QRect(bar.left(), peak, bar.width(), 2), colors.text);
        }
        p.setPen(clips ? colors.danger : colors.muted);
        p.drawText(QRect(0, height() - line, width(), line), Qt::AlignCenter,
                   clips ? QString::number(clips) : QStringLiteral("0"));
    }
    void mousePressEvent(QMouseEvent *event) override
    {
        if (event->position().y() > height() - fontMetrics().height() - 2) {
            clips = 0;
            update();
        }
    }
    QSize sizeHint() const override { return {24, 160}; }
    QSize minimumSizeHint() const override { return {18, 90}; }

public:
    explicit Meter(const Colors &palette)
        : colors(palette)
    {
        setObjectName("brick-meter");
        setAccessibleName(QObject::tr("Niveaux gauche et droit"));
        setToolTip(
            QObject::tr("Niveaux gauche et droit, crêtes et nombre de clips. Clic sur le nombre : remise à zéro."));
        setSizePolicy(QSizePolicy::Fixed, QSizePolicy::Expanding);
    }
    void feed(double left, double right, double peak)
    {
        const double values[2]{left, right};
        for (int c = 0; c < 2; ++c) {
            level[c] = values[c];
            if (values[c] >= held[c] || ++hold[c] > 15) {
                held[c] = values[c];
                hold[c] = 0;
            }
        }
        if (peak >= 1)
            ++clips;
        update();
    }
    void reset()
    {
        std::fill(std::begin(level), std::end(level), 0.);
        std::fill(std::begin(held), std::end(held), 0.);
        clips = 0;
        update();
    }
    int clipCount() const { return clips; }
    double left() const { return level[0]; }
};

// Probe: scrolling spectrogram or instant spectrum of the 31 third-octave bands.
class Scope : public QWidget
{
    QImage image{200, 31, QImage::Format_RGB32};
    double bands[31]{}, lr[2]{};
    int clips = 0;
    bool spectrum;
    Colors colors;
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        const int line = fontMetrics().height();
        const QRect plot(0, 0, width(), height() - line - 4);
        if (spectrum) {
            p.fillRect(plot, colors.inset);
            const double w = plot.width() / 31.;
            for (int j = 0; j < 31; ++j) {
                const double x = std::clamp((20 * std::log10(std::max(1e-6, bands[j])) + 90) / 90, 0., 1.);
                p.fillRect(QRectF(plot.left() + j * w + 1, plot.bottom() - plot.height() * x, w - 2, plot.height() * x),
                           colors.accent);
            }
        } else {
            p.drawImage(plot, image);
        }
        p.setPen(clips ? colors.danger : colors.muted);
        p.drawText(QRect(0, height() - line, width(), line), Qt::AlignLeft | Qt::AlignVCenter,
                   QString("G %1    D %2    Clip %3").arg(db(lr[0]), db(lr[1])).arg(clips));
    }
    static QString db(double v)
    {
        return v > 1e-5 ? QString::number(20 * std::log10(v), 'f', 1).replace('-', QChar(0x2212)) : QString("−∞");
    }

public:
    Scope(const Colors &palette, bool instant, int height)
        : spectrum(instant)
        , colors(palette)
    {
        setObjectName(instant ? "brick-spectrum" : "brick-spectrogram");
        setFixedHeight(height);
        image.fill(colors.inset);
        setAccessibleName(instant ? QObject::tr("Spectre instantané") : QObject::tr("Spectrographe"));
    }
    void feed(const StereoProbe::Frame &f)
    {
        std::copy(std::begin(f.bands), std::end(f.bands), std::begin(bands));
        for (int j = 0; j < 31; j++) {
            auto row = (QRgb *)image.scanLine(30 - j);
            std::memmove(row, row + 1, 199 * sizeof(QRgb));
            double x = std::clamp((20 * std::log10(std::max(1e-6, f.bands[j])) + 90) / 90, 0., 1.);
            row[199] = qRgb(14 + 125 * x, 22 + 198 * x, 27 + 193 * x);
        }
        lr[0] = f.left;
        lr[1] = f.right;
        if (f.peak >= 1)
            clips++;
        update();
    }
    void reset()
    {
        image.fill(colors.inset);
        std::fill(std::begin(bands), std::end(bands), 0.);
        lr[0] = lr[1] = 0;
        clips = 0;
        update();
    }
};

// One frame per DSP: title, its Actif/Contourné switch when the state is not a constant, then the controls.
class Panel : public QFrame
{
    QVBoxLayout *stack;
    QHBoxLayout *head;

public:
    QGridLayout *grid;
    Panel(const QString &title, const Colors &colors)
    {
        setObjectName("brick-panel");
        setFrameShape(QFrame::StyledPanel);
        setProperty("brickPanel", true);
        stack = new QVBoxLayout(this);
        stack->setContentsMargins(6, 4, 6, 6);
        stack->setSpacing(4);
        head = new QHBoxLayout;
        auto label = new QLabel(title);
        label->setObjectName("brick-panel-title");
        label->setTextFormat(Qt::PlainText);
        auto font = label->font();
        font.setBold(true);
        label->setFont(font);
        auto palette = label->palette();
        palette.setColor(QPalette::WindowText, colors.text);
        label->setPalette(palette);
        head->addWidget(label, 1);
        stack->addLayout(head);
        grid = new QGridLayout;
        grid->setSpacing(4);
        stack->addLayout(grid);
    }
    void addHeader(QWidget *widget) { head->addWidget(widget); }
    void addRow(QWidget *widget) { stack->addWidget(widget); }
};
} // namespace Mixer
