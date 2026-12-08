#pragma once

#include "ApiDocument.h"
#include "DspVariantsResource.h"

class DspLibrary : public QObject
{
    Q_OBJECT
public:
    explicit DspLibrary(ApiClient *client, QObject *parent = nullptr)
        : QObject(parent)
        , m_client(client)
    { }
    Q_INVOKABLE QObject *variants(const QString &scope, const QString &stage, QObject *owner)
    {
        if (!owner)
            return nullptr;
        return new DspVariantsResource(m_client, scope, stage, owner);
    }
    Q_INVOKABLE QObject *graph(const QString &name, QObject *owner)
    {
        if (!owner || name.isEmpty())
            return nullptr;
        return new ApiDocument(m_client, ApiRoutes::getSynthdefsByNameGraph(name), owner);
    }
    Q_INVOKABLE QObject *help(const QString &name, QObject *owner)
    {
        if (!owner || name.isEmpty())
            return nullptr;
        auto route = ApiRoutes::getSupercolliderHelpByName(name);
        route.path += QStringLiteral("?format=json");
        return new ApiDocument(m_client, route, owner);
    }
    Q_INVOKABLE QUrl helpUrl(const QString &name) const
    {
        QUrl url = m_client->baseUrl();
        url.setPath(ApiRoutes::getSupercolliderHelpByName(name).path, QUrl::TolerantMode);
        return url;
    }
    Q_INVOKABLE void readHelp(const QString &name, QObject *owner, QJSValue done)
    {
        if (!owner || !done.isCallable())
            return;
        m_client->request(
            ApiRoutes::getSupercolliderHelpByName(name), owner,
            [done](const ApiClient::Result &result) { done.call({result.code.isEmpty(), result.body.toString()}); }, {},
            ApiClient::Format::Text);
    }
signals:
    void sheetRequested(const QVariantMap &payload);

private:
    ApiClient *m_client;
};
