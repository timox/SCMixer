// SPDX-License-Identifier: GPL-3.0-or-later
// Prefabricated controls of the portable mixer. Header only, without moc: callbacks replace signals.
#pragma once
#include "../Probe.h"
#include <QtWidgets>
#include <QPointer>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <functional>
#include <initializer_list>
#include <utility>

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
        // A collapsed display range has no travel (e.g. the EQ with rangeDb == 0).
        if (min == max)
            return .5;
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
    // Shape of the two-state controls (Switch::Style).
    int toggle = 0;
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
        tell();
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
    void tell() const
    {
        for (const auto &watcher : watchers)
            watcher();
    }

public:
    std::function<void(double)> changed;
    // Told of every new value, whoever set it.
    QList<std::function<void()>> watchers;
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
        tell();
    }
    void setValueNotify(double v) { commit(v); }
    void setScale(const Scale &next)
    {
        scale = next;
        setValue(current);
    }
    void follow(const Scale &next, double value)
    {
        scale = next;
        setValue(value);
    }
    void follow(const ValueControl &control) { follow(control.range(), control.value()); }
    const Scale &range() const { return scale; }
};

// A linked presentation uses the original normalized binding; it does not own another audio value.
struct NumericView
{
    QString name;
    QPointer<ValueControl> primary;
    std::function<Scale()> range;
    std::function<double()> read;
    std::function<void(double)> write;
    std::function<void(std::function<void()>)> watch;
    std::function<bool()> available;

    explicit operator bool() const { return available && available(); }
    static NumericView from(ValueControl *control)
    {
        if (!control)
            return {};
        return {control->accessibleName(),
                control,
                [control] { return control->range(); },
                [control] { return control->value(); },
                [control](double value) { control->setValueNotify(value); },
                [control](std::function<void()> refresh) { control->watchers << std::move(refresh); },
                [guard = QPointer<ValueControl>(control)] { return !guard.isNull(); }};
    }
};

class Knob : public ValueControl
{
public:
    enum Style { Classic, Drag, Arc, Dots, Needle, Ticks, Cap, Blade, Machined, Halo, Slider, Column, Center };
    static Style styleOf(const QString &name)
    {
        return name == "drag"    ? Drag
            : name == "ticks"    ? Ticks
            : name == "cap"      ? Cap
            : name == "arc"      ? Arc
            : name == "dots"     ? Dots
            : name == "needle"   ? Needle
            : name == "blade"    ? Blade
            : name == "machined" ? Machined
            : name == "halo"     ? Halo
            : name == "slider"   ? Slider
            : name == "column"   ? Column
            : name == "center"   ? Center
                                 : Classic;
    }
    Style drawnAs() const { return style; }

private:
    Style style;
    bool large;
    Look look;
    // Height of its row chosen in the maquette, or 0.
    int rowHeight = 0;

    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        const double u = scale.toUnit(current), zero = scale.toUnit(std::clamp(0., scale.min, scale.max));
        const QRectF area = rect();
        switch (style) {
        case Blade:
            return paintBlade(p, area, zero, u);
        case Machined:
            return paintMachined(p, area, zero, u);
        case Halo:
            return paintHalo(p, area, zero, u);
        case Slider:
            return paintSlider(p, area, zero, u);
        case Column:
            return paintColumn(p, area, zero, u);
        default:
            break;
        }
        const QFont label = labelFont();
        // A name wider than its control was cut on both sides: it is shortened at its end.
        const bool wide = QFontMetrics(label).horizontalAdvance(name) > int(area.width());
        const auto title = look.labelSize || wide
            ? QFontMetrics(label).elidedText(name, Qt::ElideRight, int(area.width()) - (look.labelSize ? 8 : 0))
            : name;
        if (style == Drag) {
            const QRectF box = area.adjusted(1, 1, -1, -1);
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
        if (style == Center) {
            // Centre visuel de la course, sans modifier l'échelle ni sa conversion.
            const auto ring = dial.adjusted(4, 4, -4, -4);
            p.setBrush(colors.surface);
            p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
            p.drawEllipse(ring.adjusted(5, 5, -5, -5));
            p.setPen(QPen(colors.track, 4, Qt::SolidLine, Qt::RoundCap));
            p.drawArc(ring, int(start * 16), int(sweep * 16));
            p.setPen(QPen(colors.accent, 4, Qt::SolidLine, Qt::RoundCap));
            p.drawArc(ring, int((start + sweep * .5) * 16), int(sweep * (u - .5) * 16));
            const auto angle = qDegreesToRadians(start + sweep * u);
            const QPointF dir(std::cos(angle), -std::sin(angle));
            p.setPen(QPen(colors.text, 2));
            p.drawLine(ring.center() + dir * (size * .14), ring.center() + dir * (size * .29));
            p.drawLine(QPointF(ring.center().x(), ring.top() - 3), QPointF(ring.center().x(), ring.top() + 2));
            caption();
            return;
        }
        if (style == Ticks || style == Cap) {
            p.save();
            p.translate(dial.center());
            const double radius = size * .46;
            for (int i = 0; i <= 30; ++i) {
                const double t = i / 30.;
                p.save();
                p.rotate(-start - sweep * t);
                p.setPen(QPen(t >= std::min(zero, u) && t <= std::max(zero, u) ? colors.accent : colors.track,
                              std::max(1., size / 42.), Qt::SolidLine, Qt::RoundCap));
                p.drawLine(QPointF(radius * .82, 0), QPointF(radius * (i % 5 ? .91 : 1.), 0));
                p.restore();
            }
            QLinearGradient finish(0, -radius, 0, radius);
            finish.setColorAt(0, colors.track.lighter(160));
            finish.setColorAt(1, colors.inset);
            p.setBrush(finish);
            p.setPen(QPen(hasFocus() ? colors.accent : colors.inset, 1));
            p.drawEllipse(QPointF(), radius * .72, radius * .72);
            p.rotate(-start - sweep * u);
            if (style == Cap) {
                p.setBrush(colors.accent);
                p.drawRoundedRect(QRectF(-radius * .55, -radius * .22, radius * 1.25, radius * .44), 2, 2);
                p.setPen(QPen(colors.inset, 2));
                p.drawLine(QPointF(radius * .2, 0), QPointF(radius * .6, 0));
            } else {
                p.setPen(QPen(colors.text, 2, Qt::SolidLine, Qt::RoundCap));
                p.drawLine(QPointF(radius * .25, 0), QPointF(radius * .66, 0));
            }
            p.restore();
            caption();
            return;
        }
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
    // ---- Shapes of December 25, 2026: the value is read first, the fill starts from the zero of the scale.
    bool modern() const { return style >= Blade && style != Center; }
    int sized(double pixels) const { return qRound(pixels * look.scale); }
    QFont nameText() const
    {
        auto text = font();
        text.setPixelSize(look.labelSize ? look.labelSize : std::max(9, sized(large ? 14 : 12)));
        return text;
    }
    // Digits of `pixels` for a single cell, larger with the cells it takes, and never smaller than the name.
    QFont digitsText(double pixels) const
    {
        auto text = font();
        text.setPixelSize(std::max(nameText().pixelSize(), sized(pixels * (1 + .7 * (look.rows - 1)))));
        text.setWeight(QFont::Medium);
        return text;
    }
    static int lineOf(const QFont &text) { return QFontMetrics(text).height(); }
    static QFont fitted(QFont text, const QString &content, double width)
    {
        while (text.pixelSize() > 8 && QFontMetricsF(text).horizontalAdvance(content) > width)
            text.setPixelSize(text.pixelSize() - 1);
        return text;
    }
    // `ground` keeps a clear edge around the letters where a mark may pass under them.
    void write(QPainter &p, const QRectF &box, Qt::Alignment where, const QFont &text, const QColor &color,
               const QString &content, const QColor &ground = {}) const
    {
        const auto shown = QFontMetricsF(text).elidedText(content, Qt::ElideRight, box.width() + 1);
        p.setFont(text);
        if (ground.isValid()) {
            p.setPen(ground);
            for (int step = 0; step < 8; ++step) {
                const double angle = qDegreesToRadians(45. * step);
                p.drawText(box.translated(2 * std::cos(angle), 2 * std::sin(angle)), where, shown);
            }
        }
        p.setPen(color);
        p.drawText(box, where, shown);
    }
    static QPointF heading(double unit)
    {
        const double angle = qDegreesToRadians(225 - 270 * unit);
        return {std::cos(angle), -std::sin(angle)};
    }
    // Ground of the filled shapes, the part between the zero and the value, and the edge at the value.
    void fill(QPainter &p, const QRectF &box, double zero, double u, bool upright) const
    {
        QPainterPath outline;
        outline.addRoundedRect(box, 5, 5);
        p.save();
        p.fillPath(outline, colors.inset);
        p.setClipPath(outline);
        const double length = upright ? box.height() : box.width(), edge = 3;
        const double from = std::min(zero, u) * length, to = std::max(zero, u) * length;
        auto band = [&](double start, double size) {
            return upright ? QRectF(box.left(), box.bottom() - start - size, box.width(), size)
                           : QRectF(box.left() + start, box.top(), size, box.height());
        };
        auto shade = colors.accent;
        shade.setAlphaF(.27);
        p.fillRect(band(from, to - from), shade);
        if (zero > .01)
            p.fillRect(band(zero * length - .5, 1), colors.track);
        p.fillRect(band(std::clamp(u * length - edge / 2, 0., length - edge), edge), colors.accent);
        p.restore();
        if (hasFocus()) {
            p.setPen(QPen(colors.accent, 1));
            p.setBrush(Qt::NoBrush);
            p.drawRoundedRect(box.adjusted(.5, .5, -.5, -.5), 5, 5);
        }
    }
    void paintBlade(QPainter &p, const QRectF &area, double zero, double u) const
    {
        const auto box = area.adjusted(1, 1, -1, -1), text = box.adjusted(9, 4, -9, -4);
        fill(p, box, zero, u, false);
        const auto label = nameText();
        const auto value = fitted(digitsText(17), valueText(), text.width());
        if (box.height() < lineOf(label) + lineOf(value) + 6) {
            // One line: the value keeps its room, the name takes the rest.
            const double digits = QFontMetricsF(value).horizontalAdvance(valueText());
            write(p, text.adjusted(0, 0, -digits - 8, 0), Qt::AlignLeft | Qt::AlignVCenter, label, colors.muted, name,
                  colors.inset);
            return write(p, text, Qt::AlignRight | Qt::AlignVCenter, value, colors.text, valueText(), colors.inset);
        }
        write(p, text, Qt::AlignLeft | (look.below ? Qt::AlignBottom : Qt::AlignTop), label, colors.muted, name,
              colors.inset);
        write(p, text, Qt::AlignLeft | (look.below ? Qt::AlignTop : Qt::AlignBottom), value, colors.text, valueText(),
              colors.inset);
    }
    void paintMachined(QPainter &p, const QRectF &area, double zero, double u) const
    {
        const auto label = nameText(), value = fitted(digitsText(14), valueText(), area.width());
        const double top = lineOf(look.below ? value : label), bottom = lineOf(look.below ? label : value);
        const double size = std::min(area.width(), area.height() - top - bottom) - 4;
        const QRectF dial(area.center().x() - size / 2, area.top() + (area.height() - size - top - bottom) / 2 + top,
                          size, size);
        const QRectF above(area.left(), dial.top() - top - 1, area.width(), top);
        const QRectF under(area.left(), dial.bottom() - size * .04, area.width(), bottom);
        const int marks = large ? 31 : 11;
        for (int i = 0; i < marks; ++i) {
            const double at = double(i) / (marks - 1);
            const bool lit = at >= std::min(zero, u) - 1e-6 && at <= std::max(zero, u) + 1e-6;
            p.setPen(QPen(lit ? colors.accent : colors.track, large ? 2 : 1.6, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(dial.center() + heading(at) * size * .44, dial.center() + heading(at) * size * .5);
        }
        const auto body = dial.adjusted(size * .13, size * .13, -size * .13, -size * .13);
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(0, 0, 0, 110));
        p.drawEllipse(body.translated(0, size * .03));
        auto relief = [&](const QRectF &disc, const QColor &light, const QColor &dark) {
            QLinearGradient gradient(disc.topLeft(), disc.bottomLeft());
            gradient.setColorAt(0, light);
            gradient.setColorAt(1, dark);
            p.setBrush(gradient);
            p.drawEllipse(disc);
        };
        relief(body, colors.track.lighter(145), colors.surface);
        relief(body.adjusted(size * .045, size * .045, -size * .045, -size * .045), colors.surface.lighter(145),
               colors.track.lighter(108));
        if (hasFocus()) {
            p.setPen(QPen(colors.accent, 1));
            p.setBrush(Qt::NoBrush);
            p.drawEllipse(body);
        }
        p.setPen(QPen(colors.text, std::max(2.4, size * .025), Qt::SolidLine, Qt::RoundCap));
        p.drawLine(dial.center() + heading(u) * size * .17, dial.center() + heading(u) * size * .28);
        write(p, look.below ? under : above, Qt::AlignCenter, label, colors.muted, name);
        write(p, look.below ? above : under, Qt::AlignCenter, value, colors.text, valueText());
    }
    void paintHalo(QPainter &p, const QRectF &area, double zero, double u) const
    {
        const auto label = nameText();
        const double line = lineOf(label), size = std::min(area.width(), area.height() - line) - 4;
        const double thickness = std::max(5., size * .085);
        const double top = area.top() + (area.height() - size - line) / 2 + (look.below ? 0 : line);
        const QRectF dial(area.center().x() - size / 2, top, size, size);
        const auto ring = dial.adjusted(thickness / 2 + 2, thickness / 2 + 2, -thickness / 2 - 2, -thickness / 2 - 2);
        auto arc = [&](double from, double to, const QColor &color) {
            p.setPen(QPen(color, thickness, Qt::SolidLine, Qt::RoundCap));
            p.setBrush(Qt::NoBrush);
            p.drawArc(ring, int((225 - 270 * from) * 16), int(-270 * (to - from) * 16));
        };
        arc(0, 1, colors.track);
        if (std::abs(u - zero) > .004)
            arc(std::min(zero, u), std::max(zero, u), colors.accent);
        p.setPen(QPen(hasFocus() ? colors.accent : colors.surface, 2));
        p.setBrush(colors.text);
        p.drawEllipse(ring.center() + heading(u) * ring.width() / 2, thickness * .62 + 1, thickness * .62 + 1);
        // The number holds in the ring; its unit stands below it, smaller.
        const auto unit = scale.unit;
        auto number = valueText();
        if (!unit.isEmpty() && number.endsWith(unit))
            number.chop(unit.size() + 1);
        const auto value = fitted(digitsText(large ? 17 : 14), number, ring.width() - 2 * thickness);
        auto small = label;
        small.setPixelSize(std::max(8, label.pixelSize() * 9 / 10));
        const double digits = lineOf(value), rest = unit.isEmpty() ? 0 : lineOf(small) * .8;
        const double start = dial.center().y() - (digits + rest) / 2;
        write(p, {dial.left(), start, size, digits}, Qt::AlignCenter, value, colors.text, number);
        if (rest > 0)
            write(p, {dial.left(), start + digits - lineOf(small) * .2, size, double(lineOf(small))}, Qt::AlignCenter,
                  small, colors.muted, unit);
        const double place = look.below ? dial.bottom() - size * .1 : dial.top() - line;
        write(p, {area.left(), place, area.width(), line}, Qt::AlignCenter, label, colors.muted, name);
    }
    void paintSlider(QPainter &p, const QRectF &cell, double zero, double u) const
    {
        const auto area = cell.adjusted(5, 0, -5, 0);
        const auto label = nameText(), value = fitted(digitsText(13), valueText(), area.width() * .7);
        const double line = std::max(lineOf(label), lineOf(value)),
                     thumb = std::max(4., 6 * look.scale) + (large ? 2 : 0);
        const double top = area.center().y() - (line + 2 * thumb + 2) / 2;
        const double digits = QFontMetricsF(value).horizontalAdvance(valueText());
        const double text = look.below ? top + 2 * thumb + 2 : top,
                     y = look.below ? top + thumb : top + line + 2 + thumb;
        write(p, {area.left() + 1, text, area.width() - digits - 9, line}, Qt::AlignLeft | Qt::AlignVCenter, label,
              colors.muted, name);
        write(p, {area.left(), text, area.width() - 1, line}, Qt::AlignRight | Qt::AlignVCenter, value, colors.text,
              valueText());
        const QRectF groove(area.left() + thumb + 1, y - 1.5, area.width() - 2 * thumb - 2, 3);
        const double from = groove.left() + groove.width() * zero, to = groove.left() + groove.width() * u;
        p.setPen(Qt::NoPen);
        p.setBrush(colors.track);
        p.drawRoundedRect(groove, 1.5, 1.5);
        if (zero > .01)
            p.drawRect(QRectF(from - .5, y - 5, 1, 10));
        p.setBrush(colors.accent);
        p.drawRoundedRect(QRectF(std::min(from, to), groove.top(), std::abs(to - from), 3), 1.5, 1.5);
        p.setPen(hasFocus() ? QPen(colors.accent, 2) : QPen(Qt::NoPen));
        p.setBrush(colors.text);
        p.drawEllipse(QPointF(to, y), thumb, thumb);
    }
    void paintColumn(QPainter &p, const QRectF &area, double zero, double u) const
    {
        const auto label = nameText(), value = fitted(digitsText(14), valueText(), area.width());
        const double title = lineOf(label), digits = lineOf(value);
        const double width = std::min(area.width() - 2, 64 * look.scale * (large ? 1.9 : 1));
        const double top = area.top() + 1 + (look.below ? 0 : title + 2), foot = digits + (look.below ? title : 0) + 3;
        const QRectF box(area.center().x() - width / 2, top, width, area.bottom() - foot - top);
        fill(p, box, zero, u, true);
        write(p, {area.left(), box.bottom() + 2, area.width(), digits}, Qt::AlignCenter, value, colors.text,
              valueText());
        write(p, {area.left(), look.below ? box.bottom() + 2 + digits : area.top(), area.width(), title},
              Qt::AlignCenter, label, colors.muted, name);
    }
    QSize modernSize() const
    {
        const int label = lineOf(nameText()), text = labelWidth();
        const int digits = lineOf(digitsText(style == Blade ? 17 : style == Slider ? 13 : 14));
        const int w = look.columns, h = look.rows;
        // Two cells of width put the name and the value of a blade on one line.
        if (style == Blade)
            return {w * std::max(sized(104), text), w > h ? digits + 12 : std::max(h * sized(56), label + digits + 14)};
        if (style == Slider)
            return {w * std::max(sized(112), text), std::max(h * sized(34), std::max(label, digits) + sized(18))};
        if (style == Halo)
            return {w * std::max(sized(80), text), h * sized(78) + label};
        if (style == Column)
            return {w * std::max(sized(72), text), h * sized(76) + label + digits + 6};
        return {w * std::max(sized(80), text), h * sized(66) + label + digits};
    }
    // The filled and the ruled shapes follow the hand along their own length.
    double dragSpan() const override
    {
        return style == Blade || style == Slider ? std::max(80, width())
            : style == Column                    ? std::max(80, height())
                                                 : 200;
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
        auto size = freeSize();
        if (rowHeight)
            size.setHeight(std::max(rowHeight, lowest()));
        return size;
    }
    // Least height that keeps the name, the value and a readable mark apart, with the fonts in use.
    int lowest() const
    {
        const int label = lineOf(modern() ? nameText() : labelFont()), mark = 22;
        const int value = lineOf(style == Blade ? digitsText(17) : modern() ? digitsText(14) : valueFont());
        return style == Blade ? std::max(label, value) + 6
            : style == Slider ? std::max(label, value) + sized(18)
            : style == Halo   ? label + value + 2 * mark
            : style == Arc    ? label + 2 * mark
            : style == Drag   ? label + value + 4
                              : label + value + mark;
    }
    QSize freeSize() const
    {
        if (modern())
            return modernSize();
        const auto normal = normalSize();
        return style == Drag ? QSize(normal.width(), look.rows * normal.height())
                             : QSize(look.columns * normal.width(), look.rows * normal.height());
    }
    QSize normalSize() const
    {
        const int line = fontMetrics().height();
        const int value = look.labelSize ? QFontMetrics(look.value(font())).height() : line;
        const int label = look.labelSize ? QFontMetrics(labelFont()).height() : line;
        const int box = label + value + sized(8), text = labelWidth();
        if (style == Drag)
            return {std::max(sized(96), text), box};
        if (style == Needle)
            return {std::max(sized(88), text), sized(56) + label + value};
        return style == Arc ? QSize(std::max(sized(96), text), sized(88) + label)
                            : QSize(std::max(sized(64), text), sized(44) + label + value);
    }
    // Share of a cell the name asks for, once its size has been chosen. Longer names are shortened.
    int labelWidth() const
    {
        return look.labelSize
            ? std::min(12 * look.labelSize, QFontMetrics(labelFont()).horizontalAdvance(name) + 12) / look.columns
            : 0;
    }
    QSize minimumSizeHint() const override
    {
        return rowHeight || look.labelSize || modern() ? sizeHint() : sizeHint() * .8;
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
        horizontal = style == Blade || style == Slider;
        setCursor(horizontal ? Qt::SizeHorCursor : Qt::SizeVerCursor);
    }
    // The control follows the height of its row, as far as its texts allow: fonts are known when it is laid out.
    void setRowHeight(int pixels)
    {
        rowHeight = pixels;
        setSizePolicy(QSizePolicy::Preferred, QSizePolicy::Fixed);
    }
};

class Fader : public ValueControl
{
public:
    // The shapes from Bars on, except Console and Fill, lie down: they print their name and their value themselves.
    enum Style { Classic, Wide, Slim, Led, Console, Fill, Bars, FlatSlim, FlatLed, FlatConsole, Blade, Marker };
    static Style styleOf(const QString &name)
    {
        return name == "wide"      ? Wide
            : name == "slim"       ? Slim
            : name == "led"        ? Led
            : name == "console"    ? Console
            : name == "fill"       ? Fill
            : name == "bars"       ? Bars
            : name == "hslim"      ? FlatSlim
            : name == "hled"       ? FlatLed
            : name == "hconsole"   ? FlatConsole
            : name == "hblade"     ? Blade
            : name == "marker"     ? Marker
                                   : Classic;
    }
    static bool liesDown(Style style) { return style >= Bars && style != Marker; }

private:
    Style style;
    Look look;
    double dragSpan() const override { return std::max(80, horizontal ? width() - 8 : height() - 8); }
    QRectF groove() const
    {
        const auto r = QRectF(rect()).adjusted(2, 2, -2, -2);
        if (style == Bars)
            return r.adjusted(0, nameHeight(), 0, 0);
        if (style == Blade || style == Fill)
            return r;
        if (horizontal) {
            const double h = (style == FlatLed ? 12 : style == FlatConsole ? 5 : 3) * look.scale;
            const double end = style == FlatLed ? 1 : style == FlatConsole ? capLength() / 2 + 1 : 8 * look.scale;
            const double y = nameHeight() + 2 + (r.height() - nameHeight()) / 2;
            return {r.left() + end, y - h / 2, r.width() - 2 * end, h};
        }
        if (style == Console) {
            const double w = 5 * look.scale, end = capLength() / 2 + 1;
            return {r.center().x() - w / 2, r.top() + end, w, r.height() - 2 * end};
        }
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
        if (style == Fill || style == Blade)
            return paintFilled(p, g, u);
        if (style == Console || style == FlatConsole)
            return paintConsole(p, g, u);
        if (style == FlatSlim || style == FlatLed)
            return paintRuled(p, g, u);
        if (style == Bars) {
            p.setPen(colors.muted);
            if (look.labelSize)
                p.setFont(look.label(font(), font()));
            // The value keeps its room: a long name, or a large font, is cut before it.
            const double digits = p.fontMetrics().horizontalAdvance(valueText()) + 8;
            p.drawText(QRectF(0, 0, width(), g.top()), Qt::AlignLeft | Qt::AlignVCenter,
                       p.fontMetrics().elidedText(name, Qt::ElideRight, int(width() - digits)));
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
        if (style == Marker) {
            p.fillRect(g, colors.track);
            const double y = g.bottom() - g.height() * u;
            p.fillRect(QRectF(g.left(), y, g.width(), g.bottom() - y), colors.accent);
            p.setPen(QPen(colors.muted, 1));
            for (int i = 0; i <= 10; ++i) {
                const double at = g.bottom() - g.height() * i / 10.;
                p.drawLine(QPointF(g.left() - 7, at), QPointF(g.left() - 3, at));
            }
            p.setPen(QPen(hasFocus() ? colors.accent : colors.text, 3));
            p.drawLine(QPointF(g.left() - 6, y), QPointF(g.right() + 6, y));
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
    // ---- Shapes of December 25, 2026.
    double capLength() const { return 30 * look.scale; }
    QFont labels() const { return look.labelSize ? look.label(font(), font()) : font(); }
    void heading(QPainter &p) const
    {
        const QRectF line(1, 0, width() - 3, nameHeight());
        p.setFont(labels());
        const double digits = p.fontMetrics().horizontalAdvance(valueText());
        p.setPen(colors.muted);
        p.drawText(line.adjusted(0, 0, -digits - 6, 0), Qt::AlignLeft | Qt::AlignVCenter,
                   p.fontMetrics().elidedText(name, Qt::ElideRight, int(line.width() - digits) - 6));
        p.setPen(colors.text);
        p.drawText(line, Qt::AlignRight | Qt::AlignVCenter, valueText());
    }
    // The body of the control is its own level, with the value written on it.
    void paintFilled(QPainter &p, const QRectF &g, double u) const
    {
        QPainterPath outline;
        outline.addRoundedRect(g, 5, 5);
        p.fillPath(outline, colors.inset);
        p.save();
        p.setClipPath(outline);
        auto shade = colors.accent;
        shade.setAlphaF(.3);
        const double length = (horizontal ? g.width() : g.height()) * u;
        const double edge = std::clamp(length, 1.5, (horizontal ? g.width() : g.height()) - 1.5);
        if (horizontal) {
            p.fillRect(QRectF(g.left(), g.top(), length, g.height()), shade);
            p.fillRect(QRectF(g.left() + edge - 1.5, g.top(), 3, g.height()), colors.accent);
        } else {
            p.fillRect(QRectF(g.left(), g.bottom() - length, g.width(), length), shade);
            p.fillRect(QRectF(g.left(), g.bottom() - edge - 1.5, g.width(), 3), colors.accent);
        }
        p.restore();
        p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
        p.setBrush(Qt::NoBrush);
        p.drawRoundedRect(g.adjusted(.5, .5, -.5, -.5), 5, 5);
        p.setFont(labels());
        const auto metrics = p.fontMetrics();
        const auto text = g.adjusted(horizontal ? 8 : 2, 0, horizontal ? -8 : -2, horizontal ? 0 : -5);
        if (horizontal) {
            const double digits = metrics.horizontalAdvance(valueText());
            p.setPen(colors.text);
            p.drawText(text, Qt::AlignRight | Qt::AlignVCenter, valueText());
            p.drawText(text, Qt::AlignLeft | Qt::AlignVCenter,
                       metrics.elidedText(name, Qt::ElideRight, int(text.width() - digits) - 8));
        } else {
            p.setPen(colors.text);
            p.drawText(text, Qt::AlignHCenter | Qt::AlignBottom, valueText());
        }
    }
    // Slot, graduations and moulded cap of a mixing desk.
    void paintConsole(QPainter &p, const QRectF &g, double u) const
    {
        if (horizontal)
            heading(p);
        const double reach = (horizontal ? 9 : 13) * look.scale;
        for (int i = 0; i <= 10; ++i) {
            const double at = i / 10., side = i % 5 ? reach * .7 : reach;
            p.setPen(QPen(i % 5 ? colors.track : colors.muted, 1));
            for (const int way : {-1, 1})
                if (horizontal)
                    p.drawLine(QPointF(g.left() + g.width() * at, g.center().y() + way * 5 * look.scale),
                               QPointF(g.left() + g.width() * at, g.center().y() + way * side));
                else
                    p.drawLine(QPointF(g.center().x() + way * 6 * look.scale, g.bottom() - g.height() * at),
                               QPointF(g.center().x() + way * side, g.bottom() - g.height() * at));
        }
        p.setPen(QPen(colors.track, 1));
        p.setBrush(QColor(0, 0, 0, 150));
        p.drawRoundedRect(g, 2, 2);
        const double along = capLength(), across = (horizontal ? 18 : 24) * look.scale;
        const QPointF at(horizontal ? g.left() + g.width() * u : g.center().x(),
                         horizontal ? g.center().y() : g.bottom() - g.height() * u);
        const QSizeF size(horizontal ? along : across, horizontal ? across : along);
        const QRectF cap(at.x() - size.width() / 2, at.y() - size.height() / 2, size.width(), size.height());
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(0, 0, 0, 90));
        p.drawRoundedRect(cap.translated(0, 2), 3, 3);
        QLinearGradient body(cap.topLeft(), horizontal ? cap.topRight() : cap.bottomLeft());
        body.setColorAt(0, colors.track.lighter(170));
        body.setColorAt(.45, colors.track.darker(125));
        body.setColorAt(.55, colors.track.darker(125));
        body.setColorAt(1, colors.track.lighter(135));
        p.setPen(QPen(hasFocus() ? colors.accent : colors.inset, 1));
        p.setBrush(body);
        p.drawRoundedRect(cap, 3, 3);
        p.setPen(QPen(colors.accent, 2));
        if (horizontal)
            p.drawLine(QPointF(at.x(), cap.top() + 2), QPointF(at.x(), cap.bottom() - 2));
        else
            p.drawLine(QPointF(cap.left() + 2, at.y()), QPointF(cap.right() - 2, at.y()));
    }
    // Lying versions of the thin and of the segmented shapes.
    void paintRuled(QPainter &p, const QRectF &g, double u) const
    {
        heading(p);
        p.setPen(Qt::NoPen);
        if (style == FlatLed) {
            constexpr int segments = 24;
            const double step = g.width() / segments;
            for (int i = 0; i < segments; ++i) {
                p.setBrush((i + .5) / segments <= u ? colors.accent : colors.track);
                p.drawRoundedRect(QRectF(g.left() + i * step + .75, g.top(), step - 1.5, g.height()), 1.5, 1.5);
            }
            if (hasFocus()) {
                p.setPen(QPen(colors.accent, 1, Qt::DotLine));
                p.setBrush(Qt::NoBrush);
                p.drawRect(g.adjusted(0, -2, 0, 2));
            }
            return;
        }
        p.setBrush(colors.track);
        p.drawRoundedRect(g, 1.5, 1.5);
        p.setBrush(colors.accent);
        p.drawRoundedRect(QRectF(g.left(), g.top(), g.width() * u, g.height()), 1.5, 1.5);
        p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
        p.setBrush(colors.text);
        p.drawEllipse(QPointF(g.left() + g.width() * u, g.center().y()), 7 * look.scale, 7 * look.scale);
    }
    QSize sizeHint() const override
    {
        if (style == Blade)
            return {sized(120), std::max(sized(28), nameHeight() + 8)};
        if (horizontal)
            return {sized(120), nameHeight() + sized(style == FlatConsole ? 26 : 22)};
        if (style == Fill)
            return {std::max(sized(48), QFontMetrics(labels()).horizontalAdvance("−00.0 dB") + 8), sized(180)};
        return {sized(style == Wide ? 64 : 40), sized(180)};
    }
    QSize minimumSizeHint() const override
    {
        if (style == Fill)
            return {sizeHint().width(), sized(110)};
        if (horizontal && style != Bars)
            return {sized(80), sizeHint().height()};
        return style == Bars ? QSize(sized(80), nameHeight() + sized(16))
                             : QSize(sized(style == Wide ? 56 : 32), sized(110));
    }
    int sized(int pixels) const { return qRound(pixels * look.scale); }
    int nameHeight() const
    {
        return look.labelSize ? QFontMetrics(look.label(font(), font())).height() : fontMetrics().height();
    }

public:
    Fader(const QString &title, Scale range, double start, const Colors &palette, Style shape, Look chosen = {})
        : ValueControl(title, std::move(range), start, palette)
        , style(shape)
        , look(chosen)
    {
        setObjectName("brick-fader");
        setProperty("brickStyle", int(style));
        horizontal = liesDown(style);
        setCursor(horizontal ? Qt::SizeHorCursor : Qt::SizeVerCursor);
        setSizePolicy(horizontal ? QSizePolicy::Expanding : QSizePolicy::Fixed,
                      horizontal ? QSizePolicy::Fixed : QSizePolicy::Expanding);
    }
    // The fader shows its value under itself, except for the shapes that already print it.
    bool printsValue() const { return horizontal || style == Fill; }
    bool printsName() const { return horizontal; }
    QString text() const { return valueText(); }
};

// Two-state selector. The slide switch is the standard shape; the others are chosen in the maquette.
class Switch : public QAbstractButton
{
public:
    enum Style { Slide, Lamp, Segments, Key, Rocker, Power };
    static Style styleOf(const QString &name)
    {
        return name == "lamp"    ? Lamp
            : name == "segments" ? Segments
            : name == "key"      ? Key
            : name == "rocker"   ? Rocker
            : name == "power"    ? Power
                                 : Slide;
    }

private:
    Colors colors;
    QString on, off;
    Look look;
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        if (look.toggle)
            return paintShape(p);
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
    // A switch named after its setting prints that name; one named after its states prints the state.
    bool named() const { return on == off; }
    int markWidth() const
    {
        return qRound((look.toggle == Rocker ? 20 : look.toggle == Power ? 22 : 14) * look.scale);
    }
    int half() const
    {
        const QFontMetrics fm(look.label(font(), font()));
        const auto yes = named() ? QObject::tr("Oui") : on, no = named() ? QObject::tr("Non") : off;
        return std::max(fm.horizontalAdvance(yes), fm.horizontalAdvance(no)) + qRound(14 * look.scale);
    }
    void paintShape(QPainter &p) const
    {
        const bool lit = isChecked();
        const auto text = look.label(font(), font());
        const QRectF area = QRectF(rect()).adjusted(1, 1, -1, -1);
        const QPen edge(hasFocus() ? colors.accent : colors.track, 1);
        p.setFont(text);
        const auto shown = [&](const QString &content, double width) {
            return QFontMetrics(text).elidedText(content, Qt::ElideRight, int(width));
        };
        if (look.toggle == Segments) {
            // Both states stay written: the one in force is filled.
            const double w = half();
            const QRectF both(named() ? std::max(area.left(), area.right() - 2 * w) : area.left(), area.top(), 2 * w,
                              area.height());
            if (named()) {
                p.setPen(colors.muted);
                p.drawText(QRectF(area.left(), 0, both.left() - area.left() - 6, height()),
                           Qt::AlignLeft | Qt::AlignVCenter, shown(on, both.left() - area.left() - 6));
            }
            p.setPen(edge);
            p.setBrush(colors.inset);
            p.drawRoundedRect(both, 4, 4);
            const QRectF left(both.left(), both.top(), w, both.height()), right = left.translated(w, 0);
            p.setPen(Qt::NoPen);
            p.setBrush(lit ? colors.accent : colors.track);
            p.drawRoundedRect((lit ? left : right).adjusted(2, 2, -2, -2), 3, 3);
            p.setPen(lit ? colors.inset : colors.muted);
            p.drawText(left, Qt::AlignCenter, named() ? QObject::tr("Oui") : on);
            p.setPen(lit ? colors.muted : colors.text);
            p.drawText(right, Qt::AlignCenter, named() ? QObject::tr("Non") : off);
            return;
        }
        if (look.toggle == Key) {
            // Illuminated key of a DJ mixer.
            p.setPen(QPen(lit || hasFocus() ? colors.accent : colors.track, 1));
            QLinearGradient body(area.topLeft(), area.bottomLeft());
            body.setColorAt(0, lit ? colors.accent.lighter(112) : colors.surface.lighter(135));
            body.setColorAt(1, lit ? colors.accent.darker(112) : colors.surface);
            p.setBrush(body);
            p.drawRoundedRect(area, 4, 4);
            p.setPen(lit ? colors.inset : colors.muted);
            p.drawText(area, Qt::AlignCenter, shown(lit ? on : off, area.width() - 8));
            return;
        }
        const double w = markWidth(), s = look.scale;
        const QPointF centre(area.left() + w / 2, area.center().y());
        if (look.toggle == Lamp) {
            if (lit) {
                auto halo = colors.accent;
                halo.setAlphaF(.28);
                p.setPen(Qt::NoPen);
                p.setBrush(halo);
                p.drawEllipse(centre, 7 * s, 7 * s);
            }
            p.setPen(lit ? QPen(colors.accent, 1) : edge);
            p.setBrush(lit ? colors.accent : colors.inset);
            p.drawEllipse(centre, 4.5 * s, 4.5 * s);
        } else if (look.toggle == Rocker) {
            // Lever up when the state is on, down otherwise.
            const QRectF slot(centre.x() - 6 * s, centre.y() - 9 * s, 12 * s, 18 * s);
            p.setPen(edge);
            p.setBrush(colors.inset);
            p.drawRoundedRect(slot, 3, 3);
            const QRectF lever(slot.left() + 2, lit ? slot.top() + 2 : slot.center().y(), slot.width() - 4,
                               slot.height() / 2 - 2);
            p.setPen(Qt::NoPen);
            p.setBrush(lit ? colors.accent : colors.muted);
            p.drawRoundedRect(lever, 2, 2);
        } else {
            p.setPen(lit ? QPen(colors.accent, 1) : edge);
            p.setBrush(lit ? colors.accent : colors.inset);
            p.drawEllipse(centre, 9 * s, 9 * s);
            p.setPen(QPen(lit ? colors.inset : colors.muted, 1.8 * s, Qt::SolidLine, Qt::RoundCap));
            p.setBrush(Qt::NoBrush);
            const QRectF ring(centre.x() - 4.4 * s, centre.y() - 4 * s, 8.8 * s, 8.8 * s);
            p.drawArc(ring, 125 * 16, 290 * 16);
            p.drawLine(centre + QPointF(0, -5.4 * s), centre + QPointF(0, -.6 * s));
        }
        p.setPen(lit ? colors.text : colors.muted);
        p.drawText(QRectF(area.left() + w + 6, 0, area.width() - w - 6, height()), Qt::AlignLeft | Qt::AlignVCenter,
                   shown(lit ? on : off, area.width() - w - 6));
    }
    QSize sizeHint() const override
    {
        const QFontMetrics fm(look.label(font(), font()));
        const int words = std::max(fm.horizontalAdvance(on), fm.horizontalAdvance(off));
        const int tall = std::max(qRound(24 * look.scale), fm.height() + 6);
        if (look.toggle == Segments)
            return {2 * half() + 3 + (named() ? fm.horizontalAdvance(on) + 8 : 0), tall};
        if (look.toggle == Key)
            return {words + qRound(20 * look.scale), tall};
        if (look.toggle)
            return {markWidth() + 10 + words, tall};
        return {qRound(30 * look.scale) + 8 + std::max(fm.horizontalAdvance(on), fm.horizontalAdvance(off)),
                std::max(qRound(22 * look.scale), fm.height() + 6)};
    }
    void nextCheckState() override { setChecked(!isChecked()); }

public:
    QList<std::function<void(bool)>> watchers;
    // The primary switch may be refreshed from the model with signals blocked: its other views must still follow.
    void syncState(bool checked)
    {
        const bool changed = isChecked() != checked;
        const QSignalBlocker blocker(this);
        setChecked(checked);
        if (changed)
            for (const auto &watch : watchers)
                watch(checked);
    }
    Switch *linkedView(const Colors &palette, Style shape, const QString &label = {}) const
    {
        Look chosen;
        chosen.toggle = shape;
        return new Switch(label.isEmpty() ? accessibleName() : label, on, off, isChecked(), palette, chosen);
    }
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
        connect(this, &QAbstractButton::toggled, this, [this](bool on) {
            for (const auto &watch : watchers)
                watch(on);
        });
        setAccessibleName(title);
        setToolTip(title);
        setFocusPolicy(Qt::StrongFocus);
        setCursor(Qt::PointingHandCursor);
        setSizePolicy(QSizePolicy::Preferred, QSizePolicy::Fixed);
    }
};

// Readings of the same probe frame, with a counter of reports above full scale.
class Meter : public QWidget
{
public:
    enum Style { Bars, Leds, Needle, Numeric, Peak, Signal, Clip };
    static Style styleOf(const QString &name)
    {
        return name == "leds"   ? Leds
            : name == "needle"  ? Needle
            : name == "numeric" ? Numeric
            : name == "peak"    ? Peak
            : name == "signal"  ? Signal
            : name == "clip"    ? Clip
                                : Bars;
    }

private:
    Colors colors;
    Style style;
    double level[StereoProbe::maxChannels]{}, held[StereoProbe::maxChannels]{};
    int channels = 2;
    double sample = -1, interSample = -1;
    double rms = -1, offset = -1, correlation = -2, invalid = -1;
    int hold[StereoProbe::maxChannels]{}, clips = 0;
    static constexpr int marks[]{0, -6, -12, -24, -36, -48, -60};
    static double unit(double db) { return std::clamp((db + 60) / 60, 0., 1.); }
    static double decibels(double v) { return 20 * std::log10(std::max(1e-6, v)); }
    static double position(double v) { return unit(decibels(v)); }
    QColor zone(double at) const { return at > .95 ? colors.danger : at > .8 ? colors.warn : colors.ok; }
    // Lying down when its cells are wider than high.
    bool flat() const { return width() > height() * 3 / 2; }
    QFont small() const
    {
        auto letters = font();
        letters.setPixelSize(10);
        return letters;
    }
    // Room of the clip counter, which is also its reset button.
    QRect counter() const
    {
        if (style == Clip)
            return rect();
        const int line = QFontMetrics(small()).height() + 2;
        return flat() ? QRect(width() - 26, 0, 26, height()) : QRect(0, height() - line, width(), line);
    }
    void paintBars(QPainter &p, QRect area)
    {
        const bool lying = flat();
        const QFontMetrics text(small());
        const int across = lying ? area.height() : area.width();
        // The scale is written when the bars keep at least 8 pixels each.
        const int scale = lying ? text.height() + 2 : text.horizontalAdvance("-60") + 6;
        const bool graduated = across >= scale + channels * 9 + 1;
        if (graduated) {
            // Half a figure on each side, so that the ends of the scale can be read.
            lying ? area.adjust(8, 0, -8, -scale) : area.adjust(0, text.height() / 2, -scale, -text.height() / 2);
            int last = -1000;
            for (const int mark : marks) {
                const int at = lying ? area.left() + int(area.width() * unit(mark))
                                     : area.bottom() - int(area.height() * unit(mark));
                if (last != -1000 && std::abs(at - last) < (lying ? 24 : text.height()))
                    continue;
                last = at;
                p.setPen(colors.muted);
                const auto figure = QString::number(mark).replace('-', QChar(0x2212));
                if (lying)
                    p.drawText(QRect(at - 16, area.bottom() + 2, 32, text.height()), Qt::AlignCenter, figure);
                else
                    p.drawText(QRect(area.right() + 2, at - text.height() / 2, scale, text.height()),
                               Qt::AlignRight | Qt::AlignVCenter, figure);
            }
        }
        const int span = lying ? area.height() : area.width();
        const int gap = span >= channels * 4 ? 3 : 0;
        for (int c = 0; c < channels; ++c) {
            const int thick = std::max(0, (span - (channels - 1) * gap) / channels);
            const int start = c * (thick + gap);
            const QRect bar = lying ? QRect(area.left(), area.top() + start, area.width(), thick)
                                    : QRect(area.left() + start, area.top(), thick, area.height());
            const int length = lying ? bar.width() : bar.height();
            if (style == Leds) {
                const int count = std::max(6, length / 7);
                for (int i = 0; i < count; ++i) {
                    const double at = (i + 1.) / count;
                    const int from = i * length / count, size = std::max(2, length / count - 2);
                    const QRect led = lying ? QRect(bar.left() + from, bar.top(), size, thick)
                                            : QRect(bar.left(), bar.bottom() - from - size + 1, thick, size);
                    const double next = double(i) / count;
                    const bool lit = position(level[c]) > next || (held[c] > 0 && position(held[c]) > next && position(held[c]) <= at);
                    p.fillRect(led, lit ? zone(at) : colors.inset);
                }
                continue;
            }
            p.fillRect(bar, colors.inset);
            const int filled = int(length * position(level[c])), peak = int(length * position(held[c]));
            QLinearGradient gradient(lying ? bar.topLeft() : bar.bottomLeft(), lying ? bar.topRight() : bar.topLeft());
            gradient.setColorAt(0, colors.ok);
            gradient.setColorAt(.75, colors.ok);
            gradient.setColorAt(.9, colors.warn);
            gradient.setColorAt(1, colors.danger);
            p.fillRect(lying ? QRect(bar.left(), bar.top(), filled, thick)
                             : QRect(bar.left(), bar.bottom() - filled + 1, thick, filled),
                       gradient);
            if (peak > 0)
                p.fillRect(lying ? QRect(bar.left() + std::min(peak, length - 2), bar.top(), 2, thick)
                                 : QRect(bar.left(), bar.bottom() - std::min(peak, length - 2) - 1, thick, 2),
                           colors.text);
        }
    }
    QString channelLabel(int channel) const
    {
        return channels == 2 ? (channel ? tr("D") : tr("G")) : QString::number(channel + 1);
    }
    // One dial per observed channel; the stereo presentation is unchanged.
    void paintNeedles(QPainter &p, const QRect &area)
    {
        if (area.width() <= 0 || area.height() <= 0)
            return;
        p.setRenderHint(QPainter::Antialiasing);
        const bool beside = area.width() > area.height();
        const int columns = channels <= 2 ? (beside ? channels : 1)
                                            : std::clamp(int(std::sqrt(channels * double(area.width()) / std::max(1, area.height()))), 1, channels);
        const int rows = (channels + columns - 1) / columns;
        for (int c = 0; c < channels; ++c) {
            const QRect cell(area.left() + (c % columns) * area.width() / columns,
                             area.top() + (c / columns) * area.height() / rows,
                             area.width() / columns, area.height() / rows);
            const QRectF face = QRectF(cell).adjusted(2, 2, -2, -2);
            p.setPen(Qt::NoPen);
            p.setBrush(colors.inset);
            p.drawRoundedRect(face, 4, 4);
            if (face.width() <= 8 || face.height() <= 12)
                continue;
            // From 50 degrees on the left to 50 on the right, around a point at the bottom.
            const QPointF pivot(face.center().x(), face.bottom() - 2);
            const double radius = std::min(face.width() / 2 / std::sin(M_PI * 50 / 180) - 4, face.height() - 12);
            auto at = [&](double u, double r) {
                const double angle = M_PI * (140 - 100 * u) / 180;
                return pivot + QPointF(std::cos(angle), -std::sin(angle)) * r;
            };
            for (const int mark : marks) {
                p.setPen(QPen(mark >= -3 ? colors.danger : mark >= -12 ? colors.warn : colors.muted, 1.5));
                p.drawLine(at(unit(mark), radius * .86), at(unit(mark), radius));
            }
            p.setPen(QPen(position(held[c]) > .95 ? colors.danger : colors.warn, 1));
            p.drawLine(at(position(held[c]), radius * .7), at(position(held[c]), radius * .84));
            p.setPen(QPen(colors.text, 2, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(pivot, at(position(level[c]), radius * .82));
            p.setFont(small());
            p.setPen(colors.muted);
            p.drawText(face.adjusted(4, 2, -4, -2), Qt::AlignLeft | Qt::AlignTop, channelLabel(c));
        }
    }
    static QString display(double value)
    {
        if (!std::isfinite(value) || value < 0)
            return QStringLiteral("—");
        if (value == 0)
            return QStringLiteral("−∞");
        if (value < 1e-6)
            return QStringLiteral("≤−120");
        return QString::number(decibels(value), 'f', 1);
    }
    // Levels and maxima of these levels (not per-channel sample peaks).
    void paintNumbers(QPainter &p, const QRect &area)
    {
        const QRect face = area.adjusted(2, 2, -2, -2);
        if (face.width() <= 0 || face.height() <= 0)
            return;
        p.save();
        p.setClipRect(face);
        p.fillRect(face, colors.inset);
        const auto font = small();
        p.setFont(font);
        const int row = face.height() / (channels + 1);
        const int label = std::min(face.width() / 3, 32);
        const int column = (face.width() - label) / 2;
        const auto cell = [&](int c, int r) {
            const int start = c == 0 ? 0 : label + (c - 1) * column;
            return QRect(face.left() + start + 1, face.top() + r * row, (c == 0 ? label : column) - 2, row);
        };
        p.setPen(colors.muted);
        p.drawText(cell(0, 0), Qt::AlignCenter, tr("dBFS"));
        p.drawText(cell(1, 0), Qt::AlignCenter, tr("Niveau"));
        p.drawText(cell(2, 0), Qt::AlignCenter, tr("Max."));
        for (int c = 0; c < channels; ++c) {
            p.setPen(colors.muted);
            p.drawText(cell(0, c + 1), Qt::AlignCenter, channelLabel(c));
            auto digits = font;
            digits.setStyleHint(QFont::Monospace);
            digits.setBold(true);
            p.setFont(digits);
            p.setPen(zone(position(level[c])));
            p.drawText(cell(1, c + 1), Qt::AlignRight | Qt::AlignVCenter, display(level[c]));
            p.setPen(colors.text);
            p.drawText(cell(2, c + 1), Qt::AlignRight | Qt::AlignVCenter, display(held[c]));
            p.setFont(font);
        }
        p.restore();
    }
    struct Reading
    {
        QString label, value;
        QColor ink;
    };
    void paintReadings(QPainter &p, const QRect &area, std::initializer_list<Reading> readings)
    {
        const QRect face = area.adjusted(2, 2, -2, -2);
        if (face.width() <= 0 || face.height() <= 0)
            return;
        p.save();
        p.setClipRect(face);
        p.fillRect(face, colors.inset);
        const auto font = small();
        const int row = face.height() / int(readings.size());
        const int figures = std::min(face.width() / 2, 54);
        int i = 0;
        for (const auto &reading : readings) {
            const QRect line(face.left() + 3, face.top() + i++ * row, face.width() - 6, row);
            p.setFont(font);
            p.setPen(colors.muted);
            p.drawText(line.adjusted(0, 0, -figures, 0), Qt::AlignLeft | Qt::AlignVCenter, reading.label);
            auto digits = font;
            digits.setStyleHint(QFont::Monospace);
            digits.setBold(true);
            p.setFont(digits);
            p.setPen(reading.ink);
            p.drawText(line.adjusted(line.width() - figures, 0, 0, 0), Qt::AlignRight | Qt::AlignVCenter,
                       reading.value);
        }
        p.restore();
    }
    void paintPeaks(QPainter &p, const QRect &area)
    {
        const auto ink = [&](double value) {
            return value < 0 ? colors.muted : value >= 1 ? colors.danger : colors.text;
        };
        paintReadings(p, area,
                      {{tr("Crête dBFS"), display(sample), ink(sample)},
                       {tr("Estim. dBTP"), display(interSample), ink(interSample)}});
    }
    void paintSignal(QPainter &p, const QRect &area)
    {
        const auto values = signalReadings();
        const auto ink = [&](int i) {
            return values[i] == QStringLiteral("—") ? colors.muted : colors.text;
        };
        paintReadings(p, area,
                      {{tr("RMS dBFS"), values[0], ink(0)},
                       {tr("DC %"), values[1], ink(1)},
                       {tr("Corr. stéréo"), values[2], ink(2)},
                       {tr("Invalide"), values[3], std::isfinite(invalid) && invalid > 0 ? colors.warn : ink(3)}});
    }
    void paintClip(QPainter &p)
    {
        const auto face = rect().adjusted(3, 3, -3, -3);
        const int diameter = std::min({14, face.width(), face.height()});
        if (diameter <= 0)
            return;
        const QString label = tr("CLIP");
        const int textWidth = QFontMetrics(small()).horizontalAdvance(label);
        const bool labelled = face.width() >= diameter + textWidth + 4;
        const int x = labelled ? face.left() : face.center().x() - diameter / 2;
        const QRect light(x, face.center().y() - diameter / 2, diameter, diameter);
        p.setRenderHint(QPainter::Antialiasing);
        p.setPen(clips ? colors.danger : colors.muted);
        p.setBrush(clips ? colors.danger : colors.inset);
        p.drawEllipse(light);
        if (labelled) {
            p.setPen(clips ? colors.danger : colors.muted);
            p.drawText(face.adjusted(diameter + 4, 0, 0, 0), Qt::AlignVCenter | Qt::AlignLeft, label);
        }
    }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setFont(small());
        if (style == Clip) {
            paintClip(p);
            return;
        }
        const auto foot = counter();
        const QRect area
            = flat() ? rect().adjusted(0, 0, -foot.width() - 2, 0) : rect().adjusted(0, 0, 0, -foot.height());
        if (style == Peak)
            paintPeaks(p, area);
        else if (style == Signal)
            paintSignal(p, area);
        else if (style == Numeric)
            paintNumbers(p, area);
        else if (style == Needle)
            paintNeedles(p, area);
        else
            paintBars(p, area);
        p.setPen(clips ? colors.danger : colors.muted);
        p.drawText(foot, Qt::AlignCenter, QString::number(clips));
    }
    void mousePressEvent(QMouseEvent *event) override
    {
        if (counter().contains(event->position().toPoint())) {
            clips = 0;
            update();
        }
    }
    QSize sizeHint() const override
    {
        return style == Clip   ? QSize(64, 24)
            : style == Signal  ? QSize(180, 100)
            : style == Peak    ? QSize(180, 68)
            : style == Numeric ? QSize(156, 80)
                               : QSize(52, 160);
    }
    QSize minimumSizeHint() const override
    {
        return style == Clip   ? QSize(18, 18)
            : style == Signal  ? QSize(160, 84)
            : style == Peak    ? QSize(160, 62)
            : style == Numeric ? QSize(128, 62)
            : style == Needle  ? QSize(72, 72)
                               : QSize(18, 24);
    }

public:
    explicit Meter(const Colors &palette, Style drawn = Bars)
        : colors(palette)
        , style(drawn)
    {
        setObjectName("brick-meter");
        setAccessibleName(style == Clip         ? QObject::tr("Voyant de clip")
                              : style == Signal ? QObject::tr("Diagnostic du signal")
                              : style == Peak   ? QObject::tr("Crêtes du point de mesure")
                                                : QObject::tr("Niveaux des canaux mesurés"));
        const auto detail = style == Clip ? QObject::tr("Voyant rouge mémorisé à la crête d’échantillon ≥ 0 dBFS. Clic "
                                                        "pour réinitialiser. Aucun traitement du signal.")
            : style == Signal
            ? QObject::tr("RMS (dBFS) et maximum des composantes continues absolues des canaux (%) sur 400 ms à 48 "
                          "kHz, corrélation "
                          "stéréo et signal invalide détecté depuis la dernière lecture. Tiret : mesure indisponible.")
            : style == Peak ? QObject::tr("Crête d’échantillon (dBFS) et estimation inter-échantillons (dBTP), sur les "
                                          "canaux mesurés. Tiret : mesure indisponible.")
                            : QObject::tr("Niveaux des canaux mesurés, maxima de ces niveaux.");
        setToolTip(style == Clip ? detail
                                 : detail + " "
                           + QObject::tr("Le compteur indique les lectures avec crête d’échantillon ≥ 0 dBFS ; clic "
                                         "pour le remettre à zéro."));
        setSizePolicy(QSizePolicy::Fixed, QSizePolicy::Expanding);
    }
    void feed(const StereoProbe::Frame &frame)
    {
        if (channels != frame.channels) {
            channels = frame.channels;
            reset();
        }
        if (style == Peak) {
            sample = frame.peak;
            interSample = frame.truePeak;
        } else if (style == Signal) {
            rms = frame.rms;
            offset = frame.offset;
            correlation = frame.correlation;
            invalid = frame.invalid;
        } else if (style != Clip) {
            for (int c = 0; c < channels; ++c) {
                level[c] = frame.levels[c];
                if (level[c] >= held[c] || ++hold[c] > 15) {
                    held[c] = level[c];
                    hold[c] = 0;
                }
            }
        }
        if (frame.peak >= 1)
            ++clips;
        update();
    }
    void reset()
    {
        std::fill(std::begin(level), std::end(level), 0.);
        std::fill(std::begin(held), std::end(held), 0.);
        std::fill(std::begin(hold), std::end(hold), 0);
        sample = interSample = rms = offset = invalid = -1;
        correlation = -2;
        clips = 0;
        update();
    }
    QStringList signalReadings() const
    {
        const auto unavailable = QStringLiteral("—");
        return {display(rms).replace('-', QChar(0x2212)),
                std::isfinite(offset) && offset >= 0 ? QString::number(offset * 100, 'f', 2) : unavailable,
                channels == 2 && std::isfinite(correlation) && correlation >= -1 && correlation <= 1
                    ? QString::number(correlation, 'f', 2).replace('-', QChar(0x2212))
                    : unavailable,
                std::isfinite(invalid) && invalid >= 0 ? (invalid > 0 ? tr("Oui") : tr("Non")) : unavailable};
    }
    double samplePeak() const { return sample; }
    double estimatedPeak() const { return interSample; }
    int clipCount() const { return clips; }
    double left() const { return level[0]; }
    double channelLevel(int c) const { return level[c]; }
    int channelCount() const { return channels; }
    Style drawnAs() const { return style; }
};

// Surface with two axes, each one bound to a control of the maquette. It holds no value of its own: it moves the
// controls and shows where they are, so that a knob turned elsewhere moves the point.
class Pad : public QWidget
{
    Colors colors;
    QString title;
    NumericView axes[2];
    QPointF anchor;
    double from[2]{};
    bool fine = false;

    QRectF field() const
    {
        const int line = fontMetrics().height() + 2;
        return QRectF(rect()).adjusted(line, title.isEmpty() ? 2 : line, -2, -line);
    }
    double unit(int axis) const { return axes[axis] ? axes[axis].range().toUnit(axes[axis].read()) : .5; }
    void move(int axis, double at)
    {
        if (axes[axis])
            axes[axis].write(axes[axis].range().fromUnit(std::clamp(at, 0., 1.)));
    }
    void drag(QPointF at, bool slow)
    {
        const auto area = field();
        // Shift gives a movement ten times finer, from where the point is.
        if (slow != fine) {
            fine = slow;
            anchor = at;
            from[0] = unit(0);
            from[1] = unit(1);
        }
        if (fine) {
            move(0, from[0] + (at.x() - anchor.x()) / area.width() / 10);
            move(1, from[1] - (at.y() - anchor.y()) / area.height() / 10);
        } else {
            move(0, (at.x() - area.left()) / area.width());
            move(1, (area.bottom() - at.y()) / area.height());
        }
    }
    void mousePressEvent(QMouseEvent *event) override
    {
        if (event->button() != Qt::LeftButton)
            return QWidget::mousePressEvent(event);
        setFocus(Qt::MouseFocusReason);
        fine = false;
        drag(event->position(), event->modifiers() & Qt::ShiftModifier);
    }
    void mouseMoveEvent(QMouseEvent *event) override
    {
        if (event->buttons() & Qt::LeftButton)
            drag(event->position(), event->modifiers() & Qt::ShiftModifier);
    }
    // Both controls go back to the values of the model.
    void mouseDoubleClickEvent(QMouseEvent *) override
    {
        for (const auto &axis : axes)
            if (axis)
                axis.write(axis.range().origin);
    }
    void keyPressEvent(QKeyEvent *event) override
    {
        const double step = event->modifiers() & Qt::ShiftModifier ? .001 : .01;
        switch (event->key()) {
        case Qt::Key_Left:
            return move(0, unit(0) - step);
        case Qt::Key_Right:
            return move(0, unit(0) + step);
        case Qt::Key_Down:
            return move(1, unit(1) - step);
        case Qt::Key_Up:
            return move(1, unit(1) + step);
        default:
            QWidget::keyPressEvent(event);
        }
    }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        const auto area = field();
        p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
        p.setBrush(colors.inset);
        p.drawRoundedRect(area.adjusted(.5, .5, -.5, -.5), 4, 4);
        p.setPen(QPen(colors.track, 1, Qt::DotLine));
        for (int i = 1; i < 4; ++i) {
            p.drawLine(QPointF(area.left() + area.width() * i / 4, area.top()), QPointF(area.left() + area.width() * i / 4, area.bottom()));
            p.drawLine(QPointF(area.left(), area.top() + area.height() * i / 4), QPointF(area.right(), area.top() + area.height() * i / 4));
        }
        const QPointF at(area.left() + unit(0) * area.width(), area.bottom() - unit(1) * area.height());
        auto trace = colors.accent;
        trace.setAlpha(120);
        p.setPen(QPen(trace, 1));
        if (axes[0])
            p.drawLine(QPointF(at.x(), area.top()), QPointF(at.x(), area.bottom()));
        if (axes[1])
            p.drawLine(QPointF(area.left(), at.y()), QPointF(area.right(), at.y()));
        p.setPen(QPen(colors.text, 2));
        p.setBrush(axes[0] || axes[1] ? colors.accent : colors.muted);
        p.drawEllipse(at, 7, 7);
        const int line = fontMetrics().height() + 2;
        p.setPen(colors.text);
        if (!title.isEmpty())
            p.drawText(QRectF(area.left(), 0, area.width(), line), Qt::AlignCenter, fontMetrics().elidedText(title, Qt::ElideRight, int(area.width())));
        p.setPen(colors.muted);
        auto legend = [&](int axis, double room) {
            const auto text = axes[axis] ? axes[axis].name + " " + axes[axis].range().text(axes[axis].read())
                                         : tr("Réglage figé");
            return fontMetrics().elidedText(text, Qt::ElideRight, int(room));
        };
        p.drawText(QRectF(area.left(), area.bottom(), area.width(), line), Qt::AlignCenter, legend(0, area.width()));
        p.translate(0, area.bottom());
        p.rotate(-90);
        p.drawText(QRectF(0, 0, area.height(), line), Qt::AlignCenter, legend(1, area.height()));
    }
    QSize sizeHint() const override { return {176, 176}; }
    QSize minimumSizeHint() const override { return {120, 140}; }

public:
    Pad(const QString &name, const Colors &palette)
        : colors(palette)
        , title(name)
    {
        setObjectName("brick-pad");
        setAccessibleName(name.isEmpty() ? QObject::tr("Surface X/Y") : name);
        setProperty("brickAccent", palette.accent.name());
        setFocusPolicy(Qt::StrongFocus);
        setCursor(Qt::CrossCursor);
        setToolTip(QObject::tr("Glissez pour régler les deux axes. Maj : réglage fin. Double-clic : valeurs du modèle."));
        setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Expanding);
    }
    // 0 for the horizontal axis, 1 for the vertical one. No control: its setting is frozen in the maquette.
    void bind(int axis, NumericView control)
    {
        axes[axis] = std::move(control);
        if (axes[axis])
            axes[axis].watch([pad = QPointer<Pad>(this)] {
                if (pad)
                    pad->update();
            });
        update();
    }
    void bind(int axis, ValueControl *control) { bind(axis, NumericView::from(control)); }
    ValueControl *axis(int which) const { return axes[which].primary; }
    QPointF pointOf(double x, double y) const
    {
        const auto area = field();
        return {area.left() + x * area.width(), area.bottom() - y * area.height()};
    }
};

// Probe: scrolling spectrogram or instant spectrum of the 31 third-octave bands.
class Scope : public QWidget
{
    QImage image;
    double bands[31]{}, lr[2]{}, rms = 0;
    int channels = 2;
    int clips = 0;
    const bool spectrum;
    bool received = false;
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
            if (!received) {
                p.setPen(colors.text);
                p.drawText(plot, Qt::AlignCenter | Qt::TextWordWrap,
                           QObject::tr("Spectrographe\nEn attente du signal"));
            }
        }
        p.setPen(clips ? colors.danger : colors.muted);
        p.drawText(QRect(0, height() - line, width(), line), Qt::AlignLeft | Qt::AlignVCenter,
                   channels == 2 ? QString("G %1    D %2    Clip %3").arg(db(lr[0]), db(lr[1])).arg(clips)
                                 : QObject::tr("%1 voies · RMS %2 · Clip %3").arg(channels).arg(db(rms)).arg(clips));
    }
    static QString db(double v)
    {
        return v > 1e-5 ? QString::number(20 * std::log10(v), 'f', 1).replace('-', QChar(0x2212)) : QString("−∞");
    }

public:
    Scope(const Colors &palette, bool instant, int height)
        : image(instant ? QImage() : QImage(200, 31, QImage::Format_RGB32))
        , spectrum(instant)
        , colors(palette)
    {
        setObjectName(instant ? "brick-spectrum" : "brick-spectrogram");
        setFixedHeight(height);
        if (!spectrum)
            image.fill(colors.inset);
        setAccessibleName(instant ? QObject::tr("Spectre instantané") : QObject::tr("Spectrographe"));
    }
    void feed(const StereoProbe::Frame &f)
    {
        if (spectrum) {
            std::copy(std::begin(f.bands), std::end(f.bands), std::begin(bands));
        } else {
            received = true;
            for (int j = 0; j < 31; j++) {
                auto row = (QRgb *)image.scanLine(30 - j);
                std::memmove(row, row + 1, 199 * sizeof(QRgb));
                double x = std::clamp((20 * std::log10(std::max(1e-6, f.bands[j])) + 90) / 90, 0., 1.);
                row[199] = qRgb(14 + 125 * x, 22 + 198 * x, 27 + 193 * x);
            }
        }
        channels = f.channels;
        rms = f.rms;
        lr[0] = f.levels[0];
        lr[1] = f.levels[1];
        if (f.peak >= 1)
            clips++;
        update();
    }
    void reset()
    {
        if (spectrum) {
            std::fill(std::begin(bands), std::end(bands), 0.);
        } else {
            received = false;
            image.fill(colors.inset);
        }
        lr[0] = lr[1] = rms = 0;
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
