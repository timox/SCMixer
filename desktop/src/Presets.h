#pragma once

#include "ApiClient.h"
#include <QJsonArray>
#include <QProcess>
#include <QTemporaryDir>
#include <QTimer>
#include <memory>

class Presets : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList list READ list NOTIFY listChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(QString modelNotice READ modelNotice NOTIFY modelNoticeChanged)
    Q_PROPERTY(QString modelNoticeDetails READ modelNoticeDetails NOTIFY modelNoticeChanged)
    Q_PROPERTY(QVariantMap portable READ portable NOTIFY portableChanged)
    Q_PROPERTY(QVariantMap audition READ audition NOTIFY auditionChanged)
public:
    Q_INVOKABLE QVariantMap auditionSettings() const;
    Q_INVOKABLE QString saveAuditionSettings(const QVariantMap &paths);
    QVariantMap audition() const { return m_audition; }
    Q_INVOKABLE QString auditionPath(const QUrl &file) const { return m_client->localPath(file); }
    Q_INVOKABLE void startAudition(const QString &id, const QString &host, const QString &key, int channels);
    Q_INVOKABLE void connectAuditionKey(bool connected);
    Q_INVOKABLE void stopAudition();
    QVariantMap portable() const { return m_portable; }
    Q_INVOKABLE void preparePortable(const QString &id);
    Q_INVOKABLE void dismissPortable();
    ~Presets() override;
    explicit Presets(ApiClient *client, QObject *parent = nullptr);
    QVariantList list() const { return m_list; }
    QString error() const { return m_error; }
    QString modelNotice() const { return m_modelNotice; }
    QString modelNoticeDetails() const { return m_modelNoticeDetails; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE quint64 save(const QString &name);
    Q_INVOKABLE quint64 saveModel(const QString &name, bool decks, const QVariantList &probes = {});
    Q_INVOKABLE quint64 saveEffects(const QString &name, int width, const QVariantList &effects, bool standalone);
    Q_INVOKABLE quint64 saveCircuit(const QString &name, const QString &target, const QString &sourceId = {},
                                    const QVariantList &outputPorts = {});
    Q_INVOKABLE quint64 openCircuit(const QString &id);
    Q_INVOKABLE void resolveCircuit(const QString &id, const QString &action);
    Q_INVOKABLE quint64 copyCircuit(const QString &name, const QString &presetId);
    Q_INVOKABLE quint64 saveMixer(const QString &name, const QString &sourceId);
    Q_INVOKABLE void load(const QString &id);
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void dismissError() { setError({}); }

signals:
    void auditionChanged();
    void auditionSettingsChanged();
    void portableChanged();
    void previewRequested(const QString &name, const QByteArray &profile, const QString &revision, const QString &id);
    void probesLoaded(const QVariantList &probes);
    void listChanged();
    void errorChanged();
    void modelNoticeChanged();
    void saved(quint64 request, const QString &name);
    void circuitResolved(const QString &id, const QString &action, const QString &savedId, const QString &error);
    void circuitCreated(quint64 request, const QString &id, const QString &target, const QString &name);

private:
    void auditionState(const QString &phase, const QString &message);
    void finishAudition(const QString &reason);
    void terminateCompiler();
    bool m_compiling = false;
    void interruptAudition(const QString &reason);
    QVariantMap m_audition;
    QString m_auditionId, m_aborted;
    QStringList m_files;
    std::unique_ptr<QTemporaryDir> m_directory;
    QProcess m_process;
    QTimer m_deadline;
    quint64 m_auditionRequest = 0;
    void portableState(const QString &phase, const QString &message);
    QVariantMap m_portable;
    QString m_selected, m_selectedId, m_pendingModel;
    QJsonObject m_pendingModelEvent;
    quint64 m_ticket = 0;
    void setError(const QString &message);
    void mutate(const ApiRoutes::Operation &route, const QVariantMap &body = {}, quint64 request = 0);
    ApiClient *m_client;
    QVariantList m_list;
    QString m_error;
    QString m_modelNotice;
    QString m_modelNoticeDetails;
    quint64 m_read = 0;
    quint64 m_save = 0;
};
