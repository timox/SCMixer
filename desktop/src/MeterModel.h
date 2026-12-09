#pragma once

#include <QObject>
#include <QVariantMap>

class MeterModel : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap levels READ levels NOTIFY levelsChanged)
    Q_PROPERTY(bool peakHold READ peakHold WRITE setPeakHold NOTIFY peakHoldChanged)
public:
    using QObject::QObject;
    QVariantMap levels() const { return m_levels; }
    bool peakHold() const { return m_peakHold; }
    void setPeakHold(bool enabled);
    void clear();
    void update(const QString &channel, double peak, double rms);

signals:
    void levelsChanged();
    void peakHoldChanged();

private:
    QVariantMap m_levels;
    bool m_peakHold = false;
};
