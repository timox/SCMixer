#pragma once

#include "ApiClient.h"

// Paires de sorties du pilote physique sélectionné dans TimoxVasio (GET /api/outputs/physical) et choix de
// celle de Master ou Cue (PUT /api/outputs/{output}/destination). Le moteur crée les routes correspondantes.
class PhysicalOutputs : public QObject
{
    Q_OBJECT
    // [{ endpointId, name, channels: [gauche, droite] }]
    Q_PROPERTY(QVariantList pairs READ pairs NOTIFY changed)
    Q_PROPERTY(QVariantList channels READ channels NOTIFY changed)
    Q_PROPERTY(QString driverName READ driverName NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    explicit PhysicalOutputs(ApiClient *client, QObject *parent = nullptr);
    QVariantList pairs() const { return m_pairs; }
    QVariantList channels() const { return m_channels; }
    QString driverName() const { return m_driverName; }
    QString error() const { return m_error; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void chooseAsio(const QString &output, int firstChannel);
    // endpointId vide : retire la paire de cette sortie (et ses routes).
    Q_INVOKABLE void choose(const QString &output, const QString &endpointId);

signals:
    void changed();

private:
    void setError(const QString &message);
    ApiClient *m_client;
    QVariantList m_pairs;
    QVariantList m_channels;
    QString m_driverName;
    QString m_error;
    quint64 m_read = 0;
};
