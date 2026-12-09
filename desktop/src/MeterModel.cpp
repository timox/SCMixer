#include "MeterModel.h"

void MeterModel::clear()
{
    if (!m_levels.isEmpty()) {
        m_levels.clear();
        emit levelsChanged();
    }
}

void MeterModel::update(const QString &channel, double peak, double rms)
{
    const auto previous = m_levels.value(channel).toMap();
    const double held = previous.value("heldPeakDb", peak).toDouble();
    const QVariantMap reading{{"peakDb", peak}, {"rmsDb", rms}, {"heldPeakDb", m_peakHold ? qMax(held, peak) : peak}};
    if (previous != reading) {
        m_levels.insert(channel, reading);
        emit levelsChanged();
    }
}

void MeterModel::setPeakHold(bool enabled)
{
    if (m_peakHold == enabled)
        return;
    m_peakHold = enabled;
    if (!enabled) {
        for (auto &value : m_levels) {
            auto reading = value.toMap();
            reading.insert("heldPeakDb", reading.value("peakDb"));
            value = reading;
        }
        emit levelsChanged();
    }
    emit peakHoldChanged();
}
