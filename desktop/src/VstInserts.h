#pragma once

#include "ApiDocument.h"

class VstCatalog : public ApiDocument
{
    Q_OBJECT
public:
    explicit VstCatalog(ApiClient *client, QObject *parent)
        : ApiDocument(client, ApiRoutes::getPluginsCatalog(), parent)
    { }
    Q_INVOKABLE void save(const QStringList &directories, const QStringList &blacklist)
    {
        submit(ApiRoutes::putPluginsSettings(), {{"directories", directories}, {"blacklist", blacklist}});
    }
    Q_INVOKABLE void scan() { submit(ApiRoutes::postPluginsScan()); }
    Q_INVOKABLE void rescan(const QStringList &files)
    {
        submit(ApiRoutes::postPluginsCatalogRescan(), {{"files", files}});
    }
    Q_INVOKABLE void exclude(const QStringList &files)
    {
        submit(ApiRoutes::postPluginsBlacklist(), {{"files", files}});
    }
};

class VstInserts : public ApiDocument
{
    Q_OBJECT
public:
    Q_PROPERTY(VstCatalog *catalog READ catalog CONSTANT)
    Q_PROPERTY(QString beforeStage READ beforeStage CONSTANT)
    QString beforeStage() const { return ApiRoutes::vstBeforeStage(); }
    VstCatalog *catalog() { return &m_catalog; }
    explicit VstInserts(ApiClient *client, QObject *parent = nullptr)
        : ApiDocument(client, ApiRoutes::getPlugins(), parent)
        , m_client(client)
        , m_catalog(client, this)
    { }
    Q_INVOKABLE void add(const QString &source, const QString &plugin, QObject *owner, QJSValue done)
    {
        replace(source, m_client->newInsertId(), plugin, owner, done);
    }
    Q_INVOKABLE void replace(const QString &source, const QString &instance, const QString &plugin, QObject *owner,
                             QJSValue done)
    {
        const auto route = ApiRoutes::putSourcesByIdInsertsByInstanceId(source, instance);
        m_client->command(route, owner, done, {{"pluginPath", plugin}, {"beforeStage", beforeStage()}});
    }
    Q_INVOKABLE void addBefore(const QString &source, const QString &plugin, const QString &step, QObject *owner,
                               QJSValue done)
    {
        const auto route = ApiRoutes::putSourcesByIdInsertsByInstanceId(source, m_client->newInsertId());
        m_client->command(route, owner, done,
                          {{"pluginPath", plugin}, {"beforeStage", beforeStage()}, {"beforeStep", step}});
    }
    // Insertion avec le premier canal de la source envoyé à l'effet (1 : défaut) ; step vide : avant le mix.
    Q_INVOKABLE void insertOnChannels(const QString &source, const QString &plugin, const QString &step,
                                      int firstChannel, QObject *owner, QJSValue done)
    {
        QVariantMap body{{"pluginPath", plugin}, {"beforeStage", beforeStage()}};
        if (!step.isEmpty())
            body.insert("beforeStep", step);
        if (firstChannel > 1)
            body.insert("firstChannel", firstChannel);
        m_client->command(ApiRoutes::putSourcesByIdInsertsByInstanceId(source, m_client->newInsertId()), owner, done,
                          body);
    }
    Q_INVOKABLE void eject(const QString &source, const QString &instance, qint64 generation, QObject *owner,
                           QJSValue done)
    {
        m_client->command(ApiRoutes::postSourcesByIdInsertsByInstanceIdEject(source, instance), owner, done,
                          {{"generation", generation}});
    }
    Q_INVOKABLE void remove(const QString &source, const QString &instance, QObject *owner, QJSValue done)
    {
        m_client->command(ApiRoutes::deleteSourcesByIdInsertsByInstanceId(source, instance), owner, done);
    }
    Q_INVOKABLE void controls(const QString &source, const QString &instance, qint64 generation, QObject *owner,
                              QJSValue done);
    Q_INVOKABLE void setControl(const QString &source, const QString &instance, qint64 generation, int index,
                                double value, QObject *owner, QJSValue done);
    Q_INVOKABLE void editor(const QString &source, const QString &instance, qint64 generation, bool visible,
                            QObject *owner, QJSValue done)
    {
        m_client->command(ApiRoutes::postSourcesByIdInsertsByInstanceIdEditor(source, instance), owner, done,
                          {{"generation", generation}, {"visible", visible}});
    }

private:
    void readControls(const ApiRoutes::Operation &route, QObject *owner, QJSValue done, const QVariantMap &fields = {});
    ApiClient *m_client;
    VstCatalog m_catalog;
};
