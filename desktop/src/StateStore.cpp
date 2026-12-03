#include "StateStore.h"

#include <QJsonArray>

#include "ApiClient.h"

StateStore::StateStore(QObject *parent)
    : QObject(parent)
{
}

void StateStore::applyState(const QJsonObject &state)
{
    m_engine = state.value(QStringLiteral("engine")).toObject().toVariantMap();
    emit engineChanged();
    const QJsonObject outputs = state.value(QStringLiteral("outputs")).toObject();
    m_master = outputs.value(QStringLiteral("master")).toObject().toVariantMap();
    m_cue = outputs.value(QStringLiteral("cue")).toObject().toVariantMap();
    m_outputChannels = state.value(QStringLiteral("outputChannels")).toObject().toVariantMap();
    emit outputsChanged();
    m_sources.setSources(state.value(QStringLiteral("sources")).toArray());
    updateInsertFailures();
    m_recording = state.value(QStringLiteral("recording")).toObject().toVariantMap();
    emit recordingChanged();
    m_analyzer = state.value(QStringLiteral("analyzer")).toObject().toVariantMap();
    emit analyzerChanged();
    if (m_analyzer.value(QStringLiteral("state")).toString() != QStringLiteral("running")) {
        m_masterSpectrum.clear();
        emit masterSpectrumChanged();
    }
}

void StateStore::applyEvent(const QString &type, const QJsonObject &data)
{
    if (type == QStringLiteral("stateChanged")) {
        applyState(data);
    } else if (type == QStringLiteral("engineStateChanged")) {
        m_engine = data.toVariantMap();
        emit engineChanged();
    } else if (type == QStringLiteral("recordingChanged")) {
        m_recording = data.toVariantMap();
        emit recordingChanged();
    } else if (type == QStringLiteral("analyzerChanged")) {
        m_analyzer = data.toVariantMap();
        emit analyzerChanged();
        if (m_analyzer.value(QStringLiteral("state")).toString() != QStringLiteral("running")) {
            m_masterSpectrum.clear();
            emit masterSpectrumChanged();
        }
    } else if (type == QStringLiteral("masterSpectrum")) {
        m_masterSpectrum = data.toVariantMap();
        emit masterSpectrumChanged();
    } else if (type == QStringLiteral("engineRuntimeChanged")) {
        m_runtime = data.toVariantMap();
        emit runtimeChanged();
    } else if (type == QStringLiteral("sourceMeter")) {
        m_sources.setMeter(data.value(QStringLiteral("sourceId")).toString(), data.value(QStringLiteral("peakDb")).toDouble(),
                           data.value(QStringLiteral("rmsDb")).toDouble());
    } else if (type == QStringLiteral("outputClip")) {
        emit outputClipped(data.value(QStringLiteral("output")).toString());
    } else if (type == QStringLiteral("outputMeter")) {
        const QString output = data.value(QStringLiteral("output")).toString();
        const QString channel = data.value(QStringLiteral("channel")).toString();
        QVariantMap meters = m_outputMeters.value(output).toMap();
        meters.insert(channel, QVariantMap{{QStringLiteral("peakDb"), data.value(QStringLiteral("peakDb")).toDouble()},
                                           {QStringLiteral("rmsDb"), data.value(QStringLiteral("rmsDb")).toDouble()}});
        m_outputMeters.insert(output, meters);
        emit outputMetersChanged();
    }
}

void StateStore::updateInsertFailures()
{
    QVariantList failures;
    for (int i = 0; i < m_sources.rowCount(); ++i) {
        const auto source = m_sources.get(i);
        const auto inserts = source.value(QStringLiteral("inserts")).toList();
        for (const auto &value : inserts) {
            auto insert = value.toMap();
            const auto status = insert.value(QStringLiteral("status")).toString();
            if (status != QStringLiteral("failed") && status != QStringLiteral("missing")
                && status != QStringLiteral("unresponsive") && status != QStringLiteral("ejected"))
                continue;
            insert.insert(QStringLiteral("sourceId"), source.value(QStringLiteral("id")));
            insert.insert(QStringLiteral("sourceName"), source.value(QStringLiteral("name")));
            failures.append(insert);
        }
    }
    if (m_insertFailures != failures) {
        m_insertFailures = failures;
        emit insertFailuresChanged();
    }
}

QString StateStore::parametersOperation() const
{
    const auto route = ApiRoutes::getParameters();
    return route.method + " " + route.path;
}

void StateStore::applyParameters(const QJsonObject &catalog)
{
    m_parameters = catalog.toVariantMap();
    emit parametersChanged();
}

void StateStore::attach(ApiClient *api)
{
    connect(api, &ApiClient::eventReceived, this, &StateStore::applyEvent);
    connect(api, &ApiClient::initialStateReceived, this, &StateStore::applyState);
    connect(api, &ApiClient::parametersReceived, this, &StateStore::applyParameters);
}
