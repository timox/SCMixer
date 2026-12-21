#pragma once
#include <QQuickPaintedItem>
#include <QPainter>
#include <cmath>
#include <cstring>

class SpectrumHistory : public QQuickPaintedItem
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    static constexpr int Capacity = 96, Bands = 31;
    QImage history{Capacity, Bands, QImage::Format_ARGB32_Premultiplied};
    QImage flags{Capacity, 1, QImage::Format_ARGB32_Premultiplied};
    int used = 0;
    static void shift(QImage &image)
    {
        for (int i = 0; i < image.height(); ++i) {
            auto *row = reinterpret_cast<QRgb *>(image.scanLine(i));
            std::memmove(row, row + 1, (Capacity - 1) * sizeof(QRgb));
        }
    }

public:
    explicit SpectrumHistory(QQuickItem *parent = nullptr)
        : QQuickPaintedItem(parent)
    {
        clear();
    }
    int count() const { return used; }
    Q_INVOKABLE void clear()
    {
        history.fill(Qt::transparent);
        flags.fill(Qt::transparent);
        used = 0;
        emit countChanged();
        update();
    }
    Q_INVOKABLE void append(const QVariantList &bands, bool clip, QColor accent, QColor warning)
    {
        if (bands.size() != Bands) {
            clear();
            return;
        }
        shift(history);
        shift(flags);
        for (int i = 0; i < Bands; ++i) {
            double db = bands[i].toDouble();
            auto color = db >= 0 ? warning : accent;
            color.setAlphaF(std::isfinite(db) ? qBound(0., (db + 72) / 72, 1.) : 0.);
            history.setPixelColor(Capacity - 1, Bands - 1 - i, color);
        }
        flags.setPixelColor(Capacity - 1, 0, clip ? warning : QColor(Qt::transparent));
        if (used < Capacity) {
            ++used;
            emit countChanged();
        }
        update();
    }
    void paint(QPainter *painter) override
    {
        painter->drawImage(boundingRect(), history);
        painter->drawImage(QRectF(0, 0, width(), 4), flags);
    }
signals:
    void countChanged();
};
