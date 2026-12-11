#pragma once

#include <QJsonObject>
#include <QObject>
#include <QVariantMap>

#include "SourceListModel.h"
#include "MeterModel.h"

class ApiClient;

// État affiché, exposé à QML sous le nom `Engine`. Il n'est modifié que par une réponse de l'API ou un
// événement WebSocket : aucune valeur n'est calculée ni supposée côté interface (pas d'état optimiste).
class StateStore : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap engine READ engine NOTIFY engineChanged)
    Q_PROPERTY(QVariantMap inputDevice READ inputDevice NOTIFY inputDeviceChanged)
    Q_PROPERTY(QVariantMap master READ master NOTIFY outputsChanged)
    Q_PROPERTY(QVariantMap cue READ cue NOTIFY outputsChanged)
    Q_PROPERTY(QVariantMap outputChannels READ outputChannels NOTIFY outputsChanged)
    // Paires physiques choisies pour Master et Cue (identifiant TimoxVasio du canal gauche, ou null).
    Q_PROPERTY(QVariantMap outputDestinations READ outputDestinations NOTIFY outputsChanged)
    Q_PROPERTY(SourceListModel *sources READ sources CONSTANT)
    Q_PROPERTY(QVariantMap outputMeters READ outputMeters NOTIFY outputMetersChanged)
    Q_PROPERTY(QVariantMap runtime READ runtime NOTIFY runtimeChanged)
    Q_PROPERTY(QString parametersOperation READ parametersOperation CONSTANT)
    Q_PROPERTY(QVariantMap parameters READ parameters NOTIFY parametersChanged)
    Q_PROPERTY(QVariantMap recording READ recording NOTIFY recordingChanged)
    Q_PROPERTY(QVariantMap analyzer READ analyzer NOTIFY analyzerChanged)
    Q_PROPERTY(QVariantMap masterSpectrum READ masterSpectrum NOTIFY masterSpectrumChanged)
    Q_PROPERTY(QVariantList insertFailures READ insertFailures NOTIFY insertFailuresChanged)

public:
    explicit StateStore(QObject *parent = nullptr);

    QVariantMap inputDevice() const { return m_inputDevice; }
    QVariantMap engine() const { return m_engine; }
    QVariantMap master() const { return m_master; }
    QVariantMap cue() const { return m_cue; }
    QVariantMap outputChannels() const { return m_outputChannels; }
    QVariantMap outputDestinations() const { return m_outputDestinations; }
    SourceListModel *sources() { return &m_sources; }
    QVariantMap outputMeters() const { return m_outputMeters; }
    QVariantMap runtime() const { return m_runtime; }
    QString parametersOperation() const;
    QVariantMap parameters() const { return m_parameters; }
    QVariantMap recording() const { return m_recording; }
    QVariantMap analyzer() const { return m_analyzer; }
    QVariantMap masterSpectrum() const { return m_masterSpectrum; }
    QVariantList insertFailures() const { return m_insertFailures; }

    Q_INVOKABLE MeterModel *meterModel(const QString &key);
    void applyState(const QJsonObject &state);
    void applyEvent(const QString &type, const QJsonObject &data);
    void applyParameters(const QJsonObject &catalog);

    // Branche le magasin sur les réponses et les événements du client.
    void attach(ApiClient *api);

signals:
    void inputDeviceChanged();
    void engineChanged();
    void outputsChanged();
    void outputMetersChanged();
    void outputClipped(const QString &output);
    void runtimeChanged();
    void parametersChanged();
    void recordingChanged();
    void analyzerChanged();
    void masterSpectrumChanged();
    void insertFailuresChanged();

private:
    void updateInsertFailures();
    void clearMeters();

    QHash<QString, MeterModel *> m_meterModels;
    QVariantMap m_inputDevice;
    QVariantMap m_engine;
    QVariantMap m_master;
    QVariantMap m_cue;
    QVariantMap m_outputChannels;
    QVariantMap m_outputDestinations;
    SourceListModel m_sources;
    QVariantMap m_outputMeters;
    QVariantMap m_runtime;
    QVariantMap m_parameters;
    QVariantMap m_recording;
    QVariantMap m_analyzer;
    QVariantMap m_masterSpectrum;
    QVariantList m_insertFailures;
};
