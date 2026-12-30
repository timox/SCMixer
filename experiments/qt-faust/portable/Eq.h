// SPDX-License-Identifier: GPL-3.0-or-later
// Master and Cue equalizer: the editor of SCMixer's EqPage redrawn with Qt Widgets. The curve uses the formulas
// of ~mxEqChain and ~mxEqPointCoefs (engine/sc/source-defs.scd), the sound comes from the same code compiled
// by FaustCollision.
#pragma once
#include "Bricks.h"
#include "NativeBiquad.h"
#include <QJsonArray>
#include <QJsonObject>
#include <atomic>
#include <complex>
#include <functional>
#include <string>
#include <utility>

// Master or Cue equalizer bound to the audio thread: the atomic value of a field of portable-eq.json, by name.
struct BusEqControls
{
    std::function<std::atomic<float> *(const std::string &)> find;
    // Fields kept as constants by the maquette: no widget and no curve gesture changes them.
    std::function<bool(const std::string &)> locked;
};

namespace Mixer {
namespace EqMath {
using Complex = std::complex<double>;
constexpr double rate = 48000;
struct Section
{
    double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
    Complex at(double hz) const
    {
        const Complex z1 = std::polar(1., -2 * M_PI * hz / rate), z2 = z1 * z1;
        return (b0 + b1 * z1 + b2 * z2) / (1. + a1 * z1 + a2 * z2);
    }
};
inline Section normalize(double n0, double n1, double n2, double d0, double d1, double d2)
{
    return {n0 / d0, n1 / d0, n2 / d0, d1 / d0, d2 / d0};
}
inline double omega(double hz)
{
    return 2 * M_PI * std::min(hz, rate * .45) / rate;
}
// BLowShelf and BHiShelf (rs = 1/S), as in BEQSuite.
inline Section shelf(double hz, double rs, double db, bool high)
{
    const double w = omega(hz), c = std::cos(w), s = std::sin(w), a = std::pow(10., db / 40);
    const double alpha = s * .5 * std::sqrt(std::max(0., (a + 1 / a) * (rs - 1) + 2));
    const double k = 2 * std::sqrt(a) * alpha, up = a + 1, down = a - 1, sign = high ? -1 : 1;
    const double edge = up - sign * down * c, other = up + sign * down * c;
    return normalize(a * (edge + k), 2 * sign * a * (down - sign * up * c), a * (edge - k), other + k,
                     -2 * sign * (down + sign * up * c), other - k);
}
inline Section peak(double hz, double rq, double db)
{
    // BPeakEQ uses reciprocal Q. Only the separate SOS points use octave bandwidth.
    // The audio recurrence adds feedback whereas Section::at uses a denominator.
    const auto b = mxbiquad::design(mxbiquad::Kind::Peak, hz, rq, db);
    return {b[0], b[1], b[2], -b[3], -b[4]};
}
// LPF and HPF of SuperCollider: second-order Butterworth by bilinear transform.
inline Section butterworth(double hz, bool high)
{
    const double t = std::tan(M_PI * hz / rate), c = high ? t : 1 / t, c2 = c * c, r = std::sqrt(2.) * c;
    const double a0 = 1 / (1 + r + c2);
    return {a0, (high ? -2 : 2) * a0, a0, (high ? -2 : 2) * (1 - c2) * a0, (1 - r + c2) * a0};
}
inline Section allpass(double hz, double rq)
{
    const double w = omega(hz), c = std::cos(w), alpha = std::sin(w) * .5 * rq;
    return normalize(1 - alpha, -2 * c, 1 + alpha, 1 + alpha, -2 * c, 1 - alpha);
}
// ~mxEqPointCoefs: shape 0 bell, 1 notch, 2 band-pass, 3 high-pass, 4 low-pass, 5 low shelf, 6 high shelf.
inline std::pair<Section, Section> point(int shape, double hz, double bw, double q, double gain, bool steep)
{
    const double w = omega(hz), c = std::cos(w), s = std::sin(w);
    const double octaves = .34657359028 * bw * w / s;
    const double alpha = s * .5 * (std::exp(octaves) - std::exp(-octaves));
    const double a = std::pow(10., gain / 40);
    const bool pass = shape == 3 || shape == 4;
    const double passQ = std::pow(std::max(q, .01), 1 - .5 * (steep && pass));
    const double alphaQ = s / (2 * passQ);
    const double shelfRs = std::max(1 / std::max(q, .01), 1 - 1.96 / (a + 1 / a));
    const double alphaS = s * .5 * std::sqrt((a + 1 / a) * (shelfRs - 1) + 2);
    const double k = 2 * std::sqrt(a) * alphaS, cos2 = -2 * c, up = a + 1, down = a - 1;
    const double lowEdge = up - down * c, highEdge = up + down * c, lowSlope = down - up * c, highSlope = down + up * c;
    const double sets[7][6]
        = {{1 + alpha * a, cos2, 1 - alpha * a, 1 + alpha / a, cos2, 1 - alpha / a},
           {1, cos2, 1, 1 + alpha, cos2, 1 - alpha},
           {alpha, 0, -alpha, 1 + alpha, cos2, 1 - alpha},
           {(1 + c) * .5, -(1 + c), (1 + c) * .5, 1 + alphaQ, cos2, 1 - alphaQ},
           {(1 - c) * .5, 1 - c, (1 - c) * .5, 1 + alphaQ, cos2, 1 - alphaQ},
           {a * (lowEdge + k), 2 * a * lowSlope, a * (lowEdge - k), highEdge + k, -2 * highSlope, highEdge - k},
           {a * (highEdge + k), -2 * a * highSlope, a * (highEdge - k), lowEdge + k, 2 * lowSlope, lowEdge - k}};
    const auto &x = sets[std::clamp(shape, 0, 6)];
    const auto first = normalize(x[0], x[1], x[2], x[3], x[4], x[5]);
    return {first, steep && pass ? first : Section{}};
}
} // namespace EqMath

// Trace bornée en dB sur une échelle logarithmique. Le moteur du filtre fournit la réponse,
// tandis que la vue choisit l'intervalle, l'échelle verticale et la résolution du tracé.
template<class Response>
QPainterPath frequencyTrace(const QRectF &area, double lowHz, double highHz, double bottomDb, double topDb, int steps,
                            Response response)
{
    QPainterPath path;
    for (int i = 0; i <= steps; ++i) {
        const double ratio = double(i) / steps;
        const double hz = lowHz * std::pow(highHz / lowHz, ratio);
        const double db = std::clamp(20 * std::log10(std::max(1e-9, std::abs(response(hz)))), bottomDb, topDb);
        const QPointF point(area.left() + area.width() * ratio,
                            area.top() + area.height() * (topDb - db) / (topDb - bottomDb));
        if (i == 0)
            path.moveTo(point);
        else
            path.lineTo(point);
    }
    return path;
}

// Field descriptions published by the API (engine/src/contract/portable-eq.json) and the current values.
struct EqModel
{
    QJsonObject contract;
    QJsonObject value;
    double number(const QString &key) const
    {
        const auto v = value.value(key);
        if (v.isBool())
            return v.toBool();
        if (v.isDouble())
            return v.toDouble();
        return contract["controls"][key]["default"].toDouble();
    }
    bool flag(const QString &key) const { return number(key) != 0; }
    QJsonObject spec(const QString &key) const { return contract["controls"][key].toObject(); }
    QString label(const QString &key) const { return contract["labels"][key]["label"].toString(key); }
    QStringList points() const
    {
        QStringList list;
        for (const auto &name : contract["names"].toArray())
            list.append(name.toString().chopped(4));
        return list;
    }
    static constexpr const char *shapes[] = {"", "Notch", "BandPass", "HighPass", "LowPass", "LowShelf", "HighShelf"};
    static QStringList shapeLabels()
    {
        return {QObject::tr("Cloche"),      QObject::tr("Coupe-bande"), QObject::tr("Passe-bande"),
                QObject::tr("Passe-haut"),  QObject::tr("Passe-bas"),   QObject::tr("Plateau grave"),
                QObject::tr("Plateau aigu")};
    }
    static void setShapeFields(QJsonObject &change, const QString &band, int shape)
    {
        for (int i = 1; i < 7; ++i)
            change[band + shapes[i]] = i == shape;
    }
    int shape(const QString &band) const
    {
        for (int i = 1; i < 7; ++i)
            if (flag(band + shapes[i]))
                return i;
        return 0;
    }
    static bool hasGain(int shape) { return shape == 0 || shape >= 5; }
    static QString widthKey(int shape) { return shape >= 3 ? "Q" : "Bandwidth"; }
    double range() const { return number("rangeDb"); }
    double gainDb(const QString &band) const { return (number(band) * 2 - 1) * range(); }
    std::complex<double> band(const QString &name, double hz) const
    {
        using namespace EqMath;
        const double db = gainDb(name), mul = number(name + "Mul");
        if (name == "low")
            return mul * shelf(number("lowFreq"), number("lowRs"), db, false).at(hz);
        if (name == "high")
            return mul * shelf(number("highFreq"), number("highRs"), db, true).at(hz);
        return mul * peak(number("midFreq"), number("midRq"), db).at(hz);
    }
    std::complex<double> pointAt(const QString &band, double hz) const
    {
        const auto [first, second] = EqMath::point(shape(band), number(band + "Freq"), number(band + "Bandwidth"),
                                                   number(band + "Q"), number(band + "Gain"), flag(band + "Steep"));
        return first.at(hz) * second.at(hz);
    }
    // Same composition as ~mxEqChain: series bands, or the LR4 split when a band is muted or soloed.
    std::complex<double> total(double hz) const
    {
        using namespace EqMath;
        if (flag("bypass"))
            return 1;
        const bool solo = flag("lowSolo") || flag("midSolo") || flag("highSolo");
        const bool isolated = solo || flag("lowMute") || flag("midMute") || flag("highMute");
        std::complex<double> sum;
        if (!isolated) {
            sum = band("low", hz) * band("mid", hz) * band("high", hz);
        } else {
            const double lm = number("lowMidFreq"), mh = number("midHighFreq");
            const auto lp = butterworth(lm, false).at(hz), hp = butterworth(lm, true).at(hz);
            const auto lp2 = butterworth(mh, false).at(hz), hp2 = butterworth(mh, true).at(hz);
            const std::complex<double> split[3]{lp * lp * allpass(mh, std::sqrt(2.)).at(hz), hp * hp * lp2 * lp2,
                                                hp * hp * hp2 * hp2};
            const char *names[] = {"low", "mid", "high"};
            for (int i = 0; i < 3; ++i) {
                const QString name = names[i];
                const double gate = ((solo ? 0 : 1) + flag(name + "Solo")) * (1 - flag(name + "Mute"));
                sum += band(name, hz) * split[i] * gate;
            }
        }
        for (const auto &point : points())
            if (flag(point + "Enabled"))
                sum *= pointAt(point, hz);
        return sum;
    }
};

class EqCurve : public QWidget
{
    const EqModel &model;
    Colors colors;
    QString selected;
    QString dragging;
    QPointF preview;
    // Keep a right click pending until the pointer crosses the vertical drag threshold.
    QString widthBand;
    QPointF widthAnchor;
    double widthOrigin = 0;
    bool widthDragging = false;
    const QStringList bands{"low", "mid", "high"};
    std::function<void(const QJsonObject &)> apply;
    std::function<void(const QString &)> select;

    QRectF plot() const { return QRectF(rect()).adjusted(40, 8, -8, -20); }
    double span() const { return std::max(12., std::ceil((model.range() + 3) / 6) * 6); }
    double bottom() const
    {
        for (const auto &band : model.points())
            if (model.flag(band + "Enabled") && model.shape(band) != 0)
                return std::min(-48., -span());
        return -span();
    }
    double xOf(double hz) const
    {
        const auto p = plot();
        return p.left() + p.width() * std::log(std::clamp(hz, 20., 20000.) / 20) / std::log(1000.);
    }
    double hzAt(double x) const
    {
        const auto p = plot();
        return 20 * std::pow(1000., std::clamp((x - p.left()) / p.width(), 0., 1.));
    }
    double yOf(double db) const
    {
        const auto p = plot();
        return p.top() + p.height() * (span() - std::clamp(db, bottom(), span())) / (span() - bottom());
    }
    double dbAt(double y) const
    {
        const auto p = plot();
        return span() - (std::clamp(y, p.top(), p.bottom()) - p.top()) / p.height() * (span() - bottom());
    }
    QColor bandColor(const QString &band) const
    {
        return band == "low" ? colors.low : band == "mid" ? colors.mid : band == "high" ? colors.high : colors.warn;
    }
    QPointF handleOf(const QString &band) const
    {
        if (dragging == band)
            return preview;
        if (bands.contains(band))
            return {xOf(model.number(band + "Freq")), yOf(model.gainDb(band))};
        const bool gain = EqModel::hasGain(model.shape(band));
        return {xOf(model.number(band + "Freq")), yOf(gain ? model.number(band + "Gain") : 0)};
    }
    QString hit(QPointF at) const
    {
        for (const auto &band : model.points())
            if (model.flag(band + "Enabled") && QLineF(at, handleOf(band)).length() < 10)
                return band;
        for (const auto &band : bands)
            if (QLineF(at, handleOf(band)).length() < 10)
                return band;
        return {};
    }
    void curve(QPainter &p, const std::function<std::complex<double>(double)> &response, QPen pen)
    {
        p.setPen(pen);
        p.drawPath(frequencyTrace(plot(), 20, 20000, bottom(), span(), 160, response));
    }
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        const auto area = plot();
        p.fillRect(area, colors.inset);
        QFont small = font();
        small.setPointSizeF(std::max(6.5, small.pointSizeF() * .8));
        p.setFont(small);
        p.setPen(QPen(colors.track, 1));
        for (double hz : {50., 100., 200., 500., 1000., 2000., 5000., 10000.}) {
            p.drawLine(QPointF(xOf(hz), area.top()), QPointF(xOf(hz), area.bottom()));
            p.drawText(QRectF(xOf(hz) - 20, area.bottom() + 2, 40, 16), Qt::AlignCenter,
                       hz >= 1000 ? QString::number(hz / 1000) + "k" : QString::number(hz));
        }
        const double step = span() > 12 ? 6 : 3;
        for (double db = std::floor(bottom() / step) * step; db <= span(); db += step) {
            p.setPen(QPen(db == 0 ? colors.muted : colors.track, 1));
            p.drawLine(QPointF(area.left(), yOf(db)), QPointF(area.right(), yOf(db)));
            p.drawText(QRectF(0, yOf(db) - 7, area.left() - 4, 14), Qt::AlignRight | Qt::AlignVCenter,
                       QString::number(db, 'f', 0).replace('-', QChar(0x2212)));
        }
        for (const auto &band : bands)
            curve(p, [&](double hz) { return model.band(band, hz); }, QPen(bandColor(band), 1.5, Qt::DashLine));
        for (const auto &band : model.points())
            if (model.flag(band + "Enabled"))
                curve(p, [&](double hz) { return model.pointAt(band, hz); }, QPen(colors.warn, 1));
        curve(
            p, [&](double hz) { return model.total(hz); },
            QPen(model.flag("bypass") ? colors.muted : colors.text, 2.5));
        p.setFont(font());
        auto handle = [&](const QString &band, const QString &text, const QColor &color) {
            const auto c = handleOf(band);
            p.setPen(QPen(band == selected ? colors.text : colors.inset, 2));
            p.setBrush(color);
            p.drawEllipse(c, 9, 9);
            p.setPen(colors.inset);
            p.drawText(QRectF(c.x() - 9, c.y() - 9, 18, 18), Qt::AlignCenter, text);
        };
        handle("low", "G", colors.low);
        handle("mid", "M", colors.mid);
        handle("high", "A", colors.high);
        const auto points = model.points();
        for (int i = 0; i < points.size(); ++i)
            if (model.flag(points[i] + "Enabled"))
                handle(points[i], QString::number(i + 1), colors.warn);
        if (!selected.isEmpty()) {
            const bool fixed = bands.contains(selected);
            const double hz = model.number(selected + "Freq");
            const double db = fixed ? model.gainDb(selected) : model.number(selected + "Gain");
            const bool gain = fixed || EqModel::hasGain(model.shape(selected));
            p.setPen(colors.text);
            p.drawText(area.adjusted(6, 4, -6, -4), Qt::AlignTop | Qt::AlignRight,
                       QString("%1 · %2 Hz%3")
                           .arg(fixed ? model.label(selected) : name(selected))
                           .arg(QString::number(hz, 'f', 0))
                           .arg(gain ? QString(" · %1 dB").arg(QString::number(db, 'f', 1).replace('-', QChar(0x2212)))
                                     : QString()));
        }
    }
    void mousePressEvent(QMouseEvent *event) override
    {
        setFocus(Qt::MouseFocusReason);
        const auto at = event->position();
        const auto band = hit(at);
        if (band.isEmpty()) {
            if (event->button() == Qt::RightButton && plot().contains(at) && !freeBand().isEmpty()) {
                const double hz = hzAt(at.x()), db = dbAt(at.y());
                QMenu menu(this);
                menu.setObjectName("eq-add-point-menu");
                const auto labels = EqModel::shapeLabels();
                for (int i = 0; i < labels.size(); ++i)
                    menu.addAction(labels[i], this, [this, hz, db, i] { addPoint(hz, db, i); });
                menu.exec(event->globalPosition().toPoint());
            }
            return;
        }
        selected = band;
        if (select)
            select(band);
        if (event->button() == Qt::RightButton && !bands.contains(band)) {
            widthBand = band;
            widthAnchor = at;
            widthOrigin = model.number(band + EqModel::widthKey(model.shape(band)));
            widthDragging = false;
        }
        update();
    }
    void mouseMoveEvent(QMouseEvent *event) override
    {
        if ((event->buttons() & Qt::RightButton) && !widthBand.isEmpty()) {
            const double dy = event->position().y() - widthAnchor.y();
            if (!widthDragging && std::abs(dy) < QApplication::startDragDistance())
                return;
            widthDragging = true;
            setWidth(widthBand, widthOrigin, dy / 12.);
            return;
        }
        if (!(event->buttons() & Qt::LeftButton) || selected.isEmpty())
            return;
        const auto area = plot();
        const bool gain = bands.contains(selected) || EqModel::hasGain(model.shape(selected));
        const auto at = event->position();
        preview = {std::clamp(at.x(), area.left(), area.right()),
                   gain ? std::clamp(at.y(), area.top(), area.bottom()) : yOf(0)};
        dragging = selected;
        update();
    }
    void mouseReleaseEvent(QMouseEvent *event) override
    {
        if (event->button() == Qt::RightButton) {
            const auto band = std::exchange(widthBand, QString{});
            const bool clicked = !std::exchange(widthDragging, false);
            if (!band.isEmpty() && clicked)
                menu(band, event->globalPosition().toPoint());
            return;
        }
        if (event->button() != Qt::LeftButton || dragging.isEmpty())
            return;
        const auto band = dragging;
        dragging.clear();
        QJsonObject change{{band + "Freq", clamp(band + "Freq", hzAt(preview.x()))}};
        if (bands.contains(band))
            change[band] = std::clamp((dbAt(preview.y()) / std::max(1e-6, model.range()) + 1) / 2, 0., 1.);
        else if (EqModel::hasGain(model.shape(band)))
            change[band + "Gain"] = clamp(band + "Gain", dbAt(preview.y()));
        apply(change);
    }
    void mouseDoubleClickEvent(QMouseEvent *event) override
    {
        if (event->button() != Qt::LeftButton || !hit(event->position()).isEmpty()
            || !plot().contains(event->position()))
            return;
        addPoint(hzAt(event->position().x()), dbAt(event->position().y()));
    }
    void wheelEvent(QWheelEvent *event) override
    {
        const auto band = hit(event->position());
        if (band.isEmpty() || bands.contains(band))
            return QWidget::wheelEvent(event);
        // Preserve the existing wheel direction in the stored width parameter.
        const auto sign = EqModel::widthKey(model.shape(band)) == "Q" ? -1 : 1;
        nudgeWidth(band, sign * event->angleDelta().y() / 120.);
        event->accept();
    }
    void keyPressEvent(QKeyEvent *event) override
    {
        if (selected.isEmpty() || bands.contains(selected))
            return QWidget::keyPressEvent(event);
        if (event->key() == Qt::Key_Delete)
            return remove(selected);
        if (event->key() == Qt::Key_Menu || (event->key() == Qt::Key_F10 && event->modifiers() & Qt::ShiftModifier))
            return menu(selected, mapToGlobal(handleOf(selected).toPoint()));
        QWidget::keyPressEvent(event);
    }
    double clamp(const QString &key, double v) const
    {
        const auto s = model.spec(key);
        return std::clamp(v, s["min"].toDouble(), s["max"].toDouble());
    }

public:
    EqCurve(const EqModel &eq, const Colors &palette, std::function<void(const QJsonObject &)> change,
            std::function<void(const QString &)> chosen)
        : model(eq)
        , colors(palette)
        , apply(std::move(change))
        , select(std::move(chosen))
    {
        setObjectName("eq-curve");
        setFocusPolicy(Qt::StrongFocus);
        setMinimumSize(320, 180);
        setAccessibleName(QObject::tr("Réponse en fréquence de l’égaliseur"));
        setToolTip(QObject::tr("Glisser une poignée : fréquence et gain. Glisser un point avec le bouton droit : "
                               "haut pour resserrer, bas pour élargir. Molette sur un point : largeur ou Q. "
                               "Double-clic : poser un point. Clic droit : choisir une forme. Suppr : retirer le point."));
    }
    QString name(const QString &band) const
    {
        const auto text = model.value[band + "Name"].toString();
        return text.isEmpty() ? QObject::tr("Point %1").arg(model.points().indexOf(band) + 1) : text;
    }
    void setSelected(const QString &band)
    {
        selected = band;
        update();
    }
    QString freeBand() const
    {
        for (const auto &band : model.points())
            if (!model.flag(band + "Enabled"))
                return band;
        return {};
    }
    void addPoint(double hz, double db, int shape = 0)
    {
        const auto band = freeBand();
        if (band.isEmpty())
            return;
        QJsonObject next;
        const auto controls = model.contract["controls"].toObject();
        for (auto it = controls.begin(); it != controls.end(); ++it)
            if (it.key().startsWith(band)) {
                const auto spec = it.value().toObject();
                next[it.key()] = spec["boolean"].toBool() ? QJsonValue(spec["default"].toDouble() != 0)
                                                          : QJsonValue(spec["default"].toDouble());
            }
        next[band + "Freq"] = clamp(band + "Freq", hz);
        next[band + "Gain"] = clamp(band + "Gain", db);
        EqModel::setShapeFields(next, band, shape);
        next[band + "Enabled"] = true;
        selected = band;
        apply(next);
        if (select)
            select(band);
    }
    void remove(const QString &band)
    {
        if (selected == band)
            selected.clear();
        apply({{band + "Enabled", false}});
        if (select)
            select({});
    }
    void setWidth(const QString &band, double from, double steps)
    {
        const auto field = EqModel::widthKey(model.shape(band));
        const auto key = band + field;
        // An octave bandwidth grows when widened; Q (or the shelf slope S) shrinks.
        apply({{key, clamp(key, from * std::pow(2., (field == "Q" ? -steps : steps) / 8))}});
    }
    void nudgeWidth(const QString &band, double steps)
    {
        const auto key = band + EqModel::widthKey(model.shape(band));
        setWidth(band, model.number(key), steps);
    }
    void setShape(const QString &band, int shape)
    {
        QJsonObject change;
        EqModel::setShapeFields(change, band, shape);
        apply(change);
    }
    void menu(const QString &band, QPoint at)
    {
        QMenu menu(this);
        menu.setObjectName("eq-point-menu");
        const auto labels = EqModel::shapeLabels();
        auto group = new QActionGroup(&menu);
        const int current = model.shape(band);
        for (int i = 0; i < labels.size(); ++i) {
            auto action = menu.addAction(labels[i], this, [this, band, i] { setShape(band, i); });
            action->setCheckable(true);
            action->setChecked(i == current);
            group->addAction(action);
        }
        menu.addSeparator();
        auto steep = menu.addAction(QObject::tr("Pente 24 dB/oct"), this,
                                    [this, band](bool on) { apply({{band + "Steep", on}}); });
        steep->setCheckable(true);
        steep->setChecked(model.flag(band + "Steep"));
        steep->setEnabled(current == 3 || current == 4);
        menu.addAction(QObject::tr("Élargir"), this, [this, band] { nudgeWidth(band, 1); });
        menu.addAction(QObject::tr("Resserrer"), this, [this, band] { nudgeWidth(band, -1); });
        menu.addSeparator();
        menu.addAction(QObject::tr("Retirer le point"), this, [this, band] { remove(band); });
        menu.exec(at);
    }
};

// Full editor: curve, three band frames, the points and the common settings, as in EqPage.
class EqEditor : public QWidget
{
    EqModel model;
    QJsonObject origin;
    BusEqControls *live;
    Colors colors;
    Knob::Style look;
    EqCurve *curve;
    QWidget *pointArea;
    QHBoxLayout *pointRow;
    QWidget *pointEditor = nullptr;
    QVBoxLayout *pointHost;
    QString current;
    std::function<void(const QString &)> help;
    std::function<void(QWidget *, const QString &)> decorate;
    QList<std::function<void()>> viewObservers;
    // Every control re-reads the model after a change made elsewhere (curve, menu, reset).
    QList<std::function<void()>> sync;

    bool isLocked(const QString &key) const { return live && live->locked && live->locked(key.toStdString()); }
    void store(QJsonObject change, bool edit = true)
    {
        for (const auto &key : change.keys())
            if (isLocked(key) || model.value.value(key) == change.value(key))
                change.remove(key);
        if (change.isEmpty()) {
            for (const auto &refresh : std::as_const(sync))
                refresh();
            curve->update();
            for (const auto &refresh : std::as_const(viewObservers))
                refresh();
            return;
        }
        // Same rule as the engine schema and the generator: the low/mid crossover stays under the mid/high one.
        auto at = [&](const char *key) {
            return change.contains(key) ? change[key].toDouble() : model.number(key);
        };
        const bool crossed = at("lowMidFreq") >= at("midHighFreq");
        if (crossed) {
            if (warning) {
                warning->setText(edit ? QObject::tr("Le croisement grave / médium doit rester sous le croisement "
                                                    "médium / aigu. Valeur refusée.")
                                      : QObject::tr("L’hôte a transmis des fréquences de croisement inversées."));
                warning->show();
            }
            if (edit) {
                for (const auto &refresh : std::as_const(sync))
                    refresh();
                for (const auto &refresh : std::as_const(viewObservers))
                    refresh();
                return;
            }
        }
        if (warning && !crossed)
            warning->hide();
        bool points = false;
        for (auto it = change.begin(); it != change.end(); ++it) {
            model.value[it.key()] = it.value();
            if (auto *atomic = edit && live ? live->find(it.key().toStdString()) : nullptr)
                *atomic = it.value().isBool() ? float(it.value().toBool()) : float(it.value().toDouble());
            points |= it.key().endsWith("Enabled");
        }
        bool shape = false;
        for (auto it = change.begin(); it != change.end(); ++it)
            for (int i = 1; i < 7; ++i)
                shape |= it.key().endsWith(EqModel::shapes[i]) || it.key().endsWith("Steep");
        for (const auto &refresh : std::as_const(sync))
            refresh();
        // The widget that made the change may belong to the rebuilt area: rebuild after its event.
        if (points || shape)
            QMetaObject::invokeMethod(
                this, [this, points] { points ? rebuildPoints() : rebuildEditor(); }, Qt::QueuedConnection);
        curve->update();
        if (updated)
            updated();
        for (const auto &refresh : std::as_const(viewObservers))
            refresh();
        if (edit && changed)
            changed(change.keys());
    }
    Scale scaleOf(const QString &key) const
    {
        const auto spec = model.spec(key);
        Scale scale;
        scale.min = spec["min"].toDouble();
        scale.max = spec["max"].toDouble();
        scale.log = spec["warp"].toString() == "exp";
        scale.unit = model.contract["labels"][key]["unit"].toString();
        scale.decimals = scale.log ? 0 : scale.max - scale.min > 50 ? 1 : 2;
        scale.origin = origin.contains(key) ? origin[key].toDouble() : spec["default"].toDouble();
        return scale;
    }
    QWidget *knob(const QString &key, const QString &title = {})
    {
        auto control
            = new Knob(title.isEmpty() ? model.label(key) : title, scaleOf(key), model.number(key), colors, look);
        control->setObjectName("eq-" + key);
        if (decorate)
            decorate(control, key);
        control->setEnabled(!isLocked(key));
        control->changed = [this, key](double v) {
            store({{key, v}});
        };
        sync.append([this, control, key] { control->setValue(model.number(key)); });
        return control;
    }
    // Band gains are stored from 0 to 1 and shown in dB, like the bipolar fields of SCMixer.
    Scale gainScale(const QString &band) const
    {
        Scale range;
        range.min = -model.range();
        range.max = model.range();
        range.unit = "dB";
        range.origin = (origin.value(band).toDouble(.5) * 2 - 1) * origin.value("rangeDb").toDouble(model.range());
        return range;
    }
    QWidget *gainKnob(const QString &band)
    {
        auto control = new Knob(model.label(band), gainScale(band), model.gainDb(band), colors, look);
        control->setObjectName("eq-" + band);
        if (decorate)
            decorate(control, band);
        control->setEnabled(!isLocked(band));
        control->changed = [this, band](double db) {
            store({{band, std::clamp((db / std::max(1e-6, model.range()) + 1) / 2, 0., 1.)}});
        };
        sync.append([this, control, band] {
            control->setScale(gainScale(band));
            control->setValue(model.gainDb(band));
        });
        return control;
    }
    QWidget *toggle(const QString &key, const QString &title, const QString &on, const QString &off,
                    bool inverted = false)
    {
        auto control = new Switch(title, on, off, model.flag(key) != inverted, colors);
        control->setObjectName("eq-" + key);
        if (decorate)
            decorate(control, key);
        control->setEnabled(!isLocked(key));
        connect(control, &QAbstractButton::toggled, this,
                [this, key, inverted](bool checked) { store({{key, checked != inverted}}); });
        sync.append([this, control, key, inverted] {
            const QSignalBlocker blocker(control);
            control->setChecked(model.flag(key) != inverted);
        });
        return control;
    }
    QWidget *bandPanel(const QString &band, const QString &slope, const QColor &color)
    {
        auto panel = new Panel(model.label(band), colors);
        panel->setObjectName("eq-band-" + band);
        auto title = panel->findChild<QLabel *>("brick-panel-title");
        auto palette = title->palette();
        palette.setColor(QPalette::WindowText, color);
        title->setPalette(palette);
        panel->addHeader(toggle(band + "Mute", model.label(band + "Mute"), QObject::tr("Coupé"), QObject::tr("Coupé")));
        panel->addHeader(toggle(band + "Solo", model.label(band + "Solo"), QObject::tr("Solo"), QObject::tr("Solo")));
        panel->grid->addWidget(gainKnob(band), 0, 0);
        panel->grid->addWidget(knob(band + "Freq"), 0, 1);
        panel->grid->addWidget(knob(band + slope), 0, 2);
        panel->grid->addWidget(knob(band + "Mul"), 1, 0);
        panel->grid->addWidget(knob(band + "Add"), 1, 1);
        return panel;
    }
    void rebuildPoints()
    {
        while (auto *item = pointRow->takeAt(0)) {
            delete item->widget();
            delete item;
        }
        auto title = new QLabel(
            QObject::tr("Points (%1 au plus) · double-clic sur la courbe pour en poser un").arg(model.points().size()));
        pointRow->addWidget(title);
        for (const auto &band : model.points()) {
            if (!model.flag(band + "Enabled"))
                continue;
            auto chip = new QToolButton;
            chip->setObjectName("eq-chip-" + band);
            chip->setText(curve->name(band));
            chip->setCheckable(true);
            chip->setChecked(band == current);
            connect(chip, &QToolButton::clicked, this, [this, band] { choose(band); });
            pointRow->addWidget(chip);
        }
        auto add = new QPushButton(QObject::tr("Ajouter un point"));
        add->setObjectName("eq-add-band");
        add->setEnabled(!curve->freeBand().isEmpty());
        connect(add, &QPushButton::clicked, this, [this] { curve->addPoint(1000, 0); });
        pointRow->addWidget(add);
        pointRow->addStretch();
        if (!model.flag(current + "Enabled"))
            current.clear();
        rebuildEditor();
    }
    void rebuildEditor()
    {
        delete pointEditor;
        pointEditor = nullptr;
        // Controls of the previous point are gone: drop their synchronizers.
        sync = sync.mid(0, fixedSync);
        if (current.isEmpty())
            return;
        const int shape = model.shape(current);
        auto panel = new Panel(curve->name(current), colors);
        panel->setObjectName("eq-extra-band");
        auto shapes = new QComboBox;
        shapes->setObjectName("eq-point-shape");
        shapes->setAccessibleName(QObject::tr("Forme du point"));
        shapes->addItems(EqModel::shapeLabels());
        shapes->setCurrentIndex(shape);
        const auto band = current;
        connect(shapes, &QComboBox::activated, this, [this, band](int index) { curve->setShape(band, index); });
        panel->addHeader(shapes);
        if (shape == 3 || shape == 4)
            panel->addHeader(toggle(band + "Steep", model.label(band + "Steep"), QObject::tr("24 dB/oct"),
                                    QObject::tr("12 dB/oct")));
        auto remove = new QPushButton(QObject::tr("Retirer"));
        remove->setObjectName("eq-remove-band");
        connect(remove, &QPushButton::clicked, this, [this, band] { curve->remove(band); });
        panel->addHeader(remove);
        panel->grid->addWidget(knob(band + "Freq"), 0, 0);
        panel->grid->addWidget(knob(band + EqModel::widthKey(shape)), 0, 1);
        if (EqModel::hasGain(shape))
            panel->grid->addWidget(knob(band + "Gain"), 0, 2);
        pointEditor = panel;
        pointHost->addWidget(panel);
    }
    int fixedSync = 0;
    QLabel *warning = nullptr;

public:
    EqEditor(const QJsonObject &contract, const QJsonObject &settings, BusEqControls *controls, const Colors &palette,
             Knob::Style knobStyle, std::function<void(QWidget *, const QString &)> fieldDecoration = {})
        : origin(settings)
        , live(controls)
        , colors(palette)
        , look(knobStyle)
        , decorate(std::move(fieldDecoration))
    {
        setObjectName("eq-editor");
        model.contract = contract;
        model.value = settings;
        auto layout = new QVBoxLayout(this);
        layout->setContentsMargins(0, 0, 0, 0);
        curve = new EqCurve(
            model, colors, [this](const QJsonObject &change) { store(change); },
            [this](const QString &band) { choose(band); });
        layout->addWidget(curve, 1);
        auto bands = new QHBoxLayout;
        bands->addWidget(bandPanel("low", "Rs", colors.low));
        bands->addWidget(bandPanel("mid", "Rq", colors.mid));
        bands->addWidget(bandPanel("high", "Rs", colors.high));
        layout->addLayout(bands);
        pointArea = new QWidget;
        pointRow = new QHBoxLayout(pointArea);
        pointRow->setContentsMargins(0, 0, 0, 0);
        layout->addWidget(pointArea);
        pointHost = new QVBoxLayout;
        layout->addLayout(pointHost);
        auto common = new Panel(QObject::tr("Réglages communs"), colors);
        common->setObjectName("eq-common");
        common->addHeader(
            toggle("bypass", model.label("bypass"), QObject::tr("Actif"), QObject::tr("Contourné"), true));
        int column = 0;
        for (const char *key : {"rangeDb", "lowMidFreq", "midHighFreq", "controlLag"})
            common->grid->addWidget(knob(key), 0, column++);
        warning = new QLabel;
        warning->setObjectName("eq-warning");
        warning->setWordWrap(true);
        auto alert = warning->palette();
        alert.setColor(QPalette::WindowText, colors.danger);
        warning->setPalette(alert);
        warning->hide();
        common->addRow(warning);
        layout->addWidget(common);
        fixedSync = sync.size();
        rebuildPoints();
    }
    void choose(const QString &band)
    {
        const bool point = model.points().contains(band);
        curve->setSelected(band);
        if (point || band.isEmpty()) {
            current = point ? band : QString();
            QMetaObject::invokeMethod(this, [this] { rebuildPoints(); }, Qt::QueuedConnection);
        }
    }
    // Restores the values saved in the model.
    void reset()
    {
        current.clear();
        store(origin);
    }
    // Values tried in a preview before it was redrawn: the origin stays the model's.
    void apply(const QJsonObject &change) { store(change); }
    // Audio values already accepted by the host. Refresh the same view without writing them back.
    void observe(const QJsonObject &change) { store(change, false); }
    std::function<void()> updated;
    std::function<void(const QStringList &)> changed;
    const EqModel &state() const { return model; }
    Scale displayScale(const QString &field) const
    {
        return field == "low" || field == "mid" || field == "high" ? gainScale(field) : scaleOf(field);
    }
    double displayValue(const QString &field) const
    {
        // Observe the accepted editor state, including a rejected crossover before Binding::refresh restores the atomic.
        return field == "low" || field == "mid" || field == "high" ? model.gainDb(field) : model.number(field);
    }
    void watch(std::function<void()> refresh) { viewObservers << std::move(refresh); }
};

// Compact curve shown in the Master and Cue columns: a click opens the full editor.
class EqPreview : public QWidget
{
    const EqModel &model;
    Colors colors;
    std::function<void()> open;
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        const QRectF area = QRectF(rect()).adjusted(1, 1, -1, -1);
        p.setPen(QPen(hasFocus() ? colors.accent : colors.track, 1));
        p.setBrush(colors.inset);
        p.drawRoundedRect(area, 3, 3);
        const double span = std::max(12., std::ceil((model.range() + 3) / 6) * 6);
        p.setPen(QPen(colors.track, 1));
        p.drawLine(QPointF(area.left(), area.center().y()), QPointF(area.right(), area.center().y()));
        p.setPen(QPen(model.flag("bypass") ? colors.muted : colors.accent, 1.5));
        p.drawPath(frequencyTrace(area, 20, 20000, -span, span, 80, [this](double hz) { return model.total(hz); }));
    }
    void mousePressEvent(QMouseEvent *) override { open(); }
    void keyPressEvent(QKeyEvent *event) override
    {
        if (event->key() == Qt::Key_Return || event->key() == Qt::Key_Space)
            return open();
        QWidget::keyPressEvent(event);
    }

public:
    EqPreview(const EqModel &eq, const Colors &palette, std::function<void()> show)
        : model(eq)
        , colors(palette)
        , open(std::move(show))
    {
        setObjectName("eq-preview");
        setFocusPolicy(Qt::StrongFocus);
        setCursor(Qt::PointingHandCursor);
        setFixedHeight(48);
        setAccessibleName(QObject::tr("Égaliseur : ouvrir l’éditeur"));
        setToolTip(QObject::tr("Ouvrir l’égaliseur"));
    }
};
} // namespace Mixer
