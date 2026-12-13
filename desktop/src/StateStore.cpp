#include "StateStore.h"

#include <utility>

#include <QJsonArray>

#include "ApiClient.h"

StateStore::StateStore(QObject *parent)
    : QObject(parent)
{ }

MeterModel *StateStore::meterModel(const QString &key)
{
    if (auto *existing = m_meterModels.value(key))
        return existing;
    if (key != "master" && key != "cue" && m_sources.indexOf(key) < 0)
        return nullptr;
    auto *model = new MeterModel(this);
    m_meterModels.insert(key, model);
    return model;
}

void StateStore::clearMeters()
{
    for (auto *model : std::as_const(m_meterModels))
        model->clear();
    if (!m_outputMeters.isEmpty()) {
        m_outputMeters.clear();
        emit outputMetersChanged();
    }
}

void StateStore::applyState(const QJsonObject &state)
{
    const auto device = state.value("inputDevice").toObject().toVariantMap();
    if (device != m_inputDevice) {
        m_inputDevice = device;
        emit inputDeviceChanged();
    }
    // Pilotage par les événements : un instantané ne réannonce que ce qui a changé (V1). Sinon chaque
    // changement de session relançait les abonnés de engineChanged (relecture du routage, V7).
    const auto engine = state.value(QStringLiteral("engine")).toObject().toVariantMap();
    if (engine != m_engine) {
        m_engine = engine;
        if (m_engine.value(QStringLiteral("status")).toString() != QStringLiteral("running"))
            clearMeters();
        emit engineChanged();
    }
    const QJsonObject outputs = state.value(QStringLiteral("outputs")).toObject();
    const auto master = outputs.value(QStringLiteral("master")).toObject().toVariantMap();
    const auto cue = outputs.value(QStringLiteral("cue")).toObject().toVariantMap();
    const auto channels = state.value(QStringLiteral("outputChannels")).toObject().toVariantMap();
    const auto destinations = state.value(QStringLiteral("outputDestinations")).toObject().toVariantMap();
    if (master != m_master || cue != m_cue || channels != m_outputChannels || destinations != m_outputDestinations) {
        m_master = master;
        m_cue = cue;
        m_outputChannels = channels;
        m_outputDestinations = destinations;
        emit outputsChanged();
    }
    m_sources.setSources(state.value(QStringLiteral("sources")).toArray());
    for (auto it = m_meterModels.begin(); it != m_meterModels.end();) {
        if (it.key() != "master" && it.key() != "cue" && m_sources.indexOf(it.key()) < 0) {
            it.value()->deleteLater();
            it = m_meterModels.erase(it);
        } else {
            ++it;
        }
    }
    updateInsertFailures();
    const auto recording = state.value(QStringLiteral("recording")).toObject().toVariantMap();
    if (recording != m_recording) {
        m_recording = recording;
        emit recordingChanged();
    }
    const auto analyzer = state.value(QStringLiteral("analyzer")).toObject().toVariantMap();
    if (analyzer != m_analyzer) {
        m_analyzer = analyzer;
        emit analyzerChanged();
        if (m_analyzer.value(QStringLiteral("state")).toString() != QStringLiteral("running")) {
            m_masterSpectrum.clear();
            emit masterSpectrumChanged();
        }
    }
}

void StateStore::applyEvent(const QString &type, const QJsonObject &data)
{
    if (type == QStringLiteral("stateChanged")) {
        applyState(data);
    } else if (type == QStringLiteral("engineStateChanged")) {
        m_engine = data.toVariantMap();
        if (m_engine.value(QStringLiteral("status")).toString() != QStringLiteral("running"))
            clearMeters();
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
        const auto id = data.value("sourceId").toString();
        const double peak = data.value("peakDb").toDouble();
        const double rms = data.value("rmsDb").toDouble();
        if (auto *model = meterModel(id)) {
            model->update("source", peak, rms);
            for (const auto &value : data.value("inputs").toArray()) {
                const auto input = value.toObject();
                model->update(input.value("inputId").toString(), input.value("peakDb").toDouble(),
                              input.value("rmsDb").toDouble());
            }
        }
        m_sources.setMeter(id, peak, rms);
    } else if (type == QStringLiteral("outputClip")) {
        emit outputClipped(data.value(QStringLiteral("output")).toString());
    } else if (type == QStringLiteral("outputMeter")) {
        const QString output = data.value(QStringLiteral("output")).toString();
        const QString channel = data.value(QStringLiteral("channel")).toString();
        QVariantMap meters = m_outputMeters.value(output).toMap();
        meters.insert(channel,
                      QVariantMap{{QStringLiteral("peakDb"), data.value(QStringLiteral("peakDb")).toDouble()},
                                  {QStringLiteral("rmsDb"), data.value(QStringLiteral("rmsDb")).toDouble()}});
        m_outputMeters.insert(output, meters);
        if (auto *model = meterModel(output))
            model->update(channel, data.value("peakDb").toDouble(), data.value("rmsDb").toDouble());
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
            insert.insert(QStringLiteral("sourceName"), source.value("displayName", source.value("name")));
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
    connect(api, &ApiClient::connectedChanged, this, [this, api] {
        if (!api->isConnected())
            clearMeters();
    });
    connect(api, &ApiClient::eventReceived, this, &StateStore::applyEvent);
    connect(api, &ApiClient::initialStateReceived, this, &StateStore::applyState);
    connect(api, &ApiClient::parametersReceived, this, &StateStore::applyParameters);
}
