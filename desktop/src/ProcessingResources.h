#pragma once

#include <optional>
#include "ApiClient.h"
#include "ProbeLog.h"
#include "SourceListModel.h"

class ProcessingTarget : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString targetId READ id CONSTANT)
    Q_PROPERTY(QString scope READ scope CONSTANT)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    Q_PROPERTY(bool isSource READ isSource CONSTANT)
    Q_PROPERTY(QVariantList graph READ graph NOTIFY graphChanged)
public:
    ProcessingTarget(ApiClient *client, QString id, bool source, QObject *parent);
    QString scope() const { return m_source ? QStringLiteral("source") : QStringLiteral("output"); }
    QString id() const { return m_id; }
    bool connected() const { return m_client->isConnected(); }
    bool isSource() const { return m_source; }
    QVariantList graph() const { return m_graph; }
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void readCurve(const QString &stage, int points, QObject *owner, QJSValue done);
    Q_INVOKABLE void readCurvePreview(const QString &stage, int points, const QVariantMap &overrides, QObject *owner,
                                      QJSValue done);
    Q_INVOKABLE void readResponse(int points, const QVariantMap &overrides, QObject *owner, QJSValue done);
    Q_INVOKABLE void setVariantValues(const QString &stage, const QString &id, const QString &def,
                                      const QVariantMap &values);
    Q_INVOKABLE void setFields(const QString &stage, const QVariantMap &fields);
    Q_INVOKABLE void setField(const QString &stage, const QString &key, const QVariant &value);
    Q_INVOKABLE void setEnabled(const QString &stage, bool enabled);
    Q_INVOKABLE void resetLowPassState();
    Q_INVOKABLE void reset();
    Q_INVOKABLE void setVizEnabled(bool enabled);
    Q_INVOKABLE void resetStage(const QString &stage);
    Q_INVOKABLE void setFirstChannel(int channel);
    Q_INVOKABLE void copyMasterToCue();

signals:
    void connectedChanged();
    void graphChanged();
    void responseChanged(qint64 revision);
    void failed(const QString &stage, const QString &message);

private:
    ApiClient *m_client;
    const QString m_id;
    const bool m_source;
    QVariantList m_graph;
    quint64 m_read = 0;
    void putLatest(ApiRoutes::Operation route, QString field, QVariant value, QString stage);
    bool m_putPending = false;
    std::optional<QVariant> m_nextValue;
};

class ProcessingResources : public QObject
{
    Q_OBJECT
public:
    Q_PROPERTY(QObject *probeLog READ probeLog CONSTANT)
    QObject *probeLog() { return &m_probeLog; }
    ProcessingResources(ApiClient *client, SourceListModel *sources, QObject *parent = nullptr);
    Q_INVOKABLE QVariantMap processTimes() const;
    Q_INVOKABLE void readFaustPrimitives(QObject *owner, QJSValue done);
    Q_INVOKABLE void readComponentDefinition(const QString &id, QObject *owner, QJSValue done);
    Q_INVOKABLE void publishFaustComposition(const QVariantMap &body, QObject *owner, QJSValue done);
    Q_INVOKABLE void editCircuitRouting(const QString &id, const QVariantMap &body, QObject *owner, QJSValue done);
    Q_INVOKABLE void editCircuitPublicInterface(const QString &id, const QVariantMap &body, QObject *owner,
                                                QJSValue done);
    Q_INVOKABLE void readCircuit(const QString &id, QObject *owner, QJSValue done);
    Q_INVOKABLE void insertCircuitComponent(const QString &id, const QVariantMap &body, QObject *owner, QJSValue done);
    Q_INVOKABLE void editCircuitComponent(const QString &id, const QString &component, const QVariantMap &body,
                                          QObject *owner, QJSValue done);
    Q_INVOKABLE void removeCircuitComponent(const QString &id, const QString &component, const QString &revision,
                                            QObject *owner, QJSValue done);
    Q_INVOKABLE void readLanes(QObject *owner, QJSValue done);
    // Un seul couloir (GET /api/lanes/:id), pour appliquer l'événement lanes.changed qui le désigne :
    // done(couloir, message, code) ; code NOT_FOUND quand le couloir a été retiré.
    Q_INVOKABLE void readLane(const QString &lane, QObject *owner, QJSValue done);
    Q_INVOKABLE void setDestinations(const QString &lane, const QVariantList &destinations, qint64 revision,
                                     QObject *owner, QJSValue done);
    Q_INVOKABLE void readLaneLimits(QObject *owner, QJSValue done);
    // Colonne Spectre : remplace l'ensemble des couloirs analysés par le moteur (vide = arrêt).
    Q_INVOKABLE void beatPorts(QObject *owner, QJSValue done);
    Q_INVOKABLE void setBeat(const QVariantMap &config, QObject *owner, QJSValue done);
    // Detail of the tempo detection (attacks, peaks, ticks), sent by the engine only while requested.
    Q_INVOKABLE void setBeatWatch(bool watch, QObject *owner, QJSValue done);
    Q_INVOKABLE void setLaneSpectrum(const QStringList &points, QObject *owner, QJSValue done);
    // Lecteur de fichier : relit le fichier depuis le début, sans modifier la session.
    Q_INVOKABLE void restartLaneFile(const QString &lane, const QString &step, QObject *owner, QJSValue done);
    Q_INVOKABLE void renderMaster(const QString &lane, bool start, QVariantMap options, QObject *owner, QJSValue done);
    Q_INVOKABLE void recordLaneStep(const QString &lane, const QString &step, bool start, bool offline, QObject *owner,
                                    QJSValue done);
    Q_INVOKABLE void editLaneStep(const QString &lane, const QString &step, QVariantMap edit, qint64 revision,
                                  QObject *owner, QJSValue done);
    Q_INVOKABLE void insertLaneStep(const QString &lane, QVariantMap insertion, qint64 revision, QObject *owner,
                                    QJSValue done);
    Q_INVOKABLE void removeLaneStep(const QString &lane, const QString &step, qint64 revision, QObject *owner,
                                    QJSValue done);
    // « Remplacer par » : nouvelle étape de la bibliothèque à la place d'une étape ajoutée, en une révision.
    Q_INVOKABLE void replaceLaneStep(const QString &lane, const QString &step, QVariantMap replacement, qint64 revision,
                                     QObject *owner, QJSValue done);
    // « Renommer… » : bus (nom du couloir) ou source (nom de la source).
    Q_INVOKABLE void renameLane(const QString &lane, const QString &name, qint64 revision, QObject *owner,
                                QJSValue done);
    Q_INVOKABLE void editLaneCut(const QString &lane, const QString &step, bool add, double hz, qint64 revision,
                                 QObject *owner, QJSValue done);
    Q_INVOKABLE void undoLane(const QString &lane, const QString &token, qint64 revision, QObject *owner,
                              QJSValue done);
    Q_INVOKABLE void monitorLane(const QString &lane, QVariantMap fields, qint64 revision, QObject *owner,
                                 QJSValue done);
    Q_INVOKABLE void createBus(const QString &name, int width, const QVariantList &destinations, QObject *owner,
                               QJSValue done);
    Q_INVOKABLE void removeBus(const QString &lane, qint64 revision, QObject *owner, QJSValue done);
    Q_INVOKABLE void moveStep(const QString &lane, const QString &step, const QVariant &after, qint64 revision,
                              QObject *owner, QJSValue done);
    Q_INVOKABLE QObject *source(const QString &id);
    Q_INVOKABLE QObject *output(const QString &id);

private:
    ApiClient *m_client;
    SourceListModel *m_sources;
    ProbeLog m_probeLog;
    QHash<QString, ProcessingTarget *> m_sourceTargets, m_outputTargets;
};
