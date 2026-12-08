#include "VstInserts.h"
#include <QJSEngine>

void VstInserts::readControls(const ApiRoutes::Operation &route, QObject *owner, QJSValue done,
                              const QVariantMap &fields)
{
    if (!owner || !done.isCallable())
        return;
    m_client->request(
        route, owner,
        [owner, done](const ApiClient::Result &result) {
            if (auto *js = qjsEngine(owner))
                done.call({js->toScriptValue(result.body), result.message});
        },
        fields);
}

void VstInserts::controls(const QString &source, const QString &instance, qint64 generation, QObject *owner,
                          QJSValue done)
{
    auto route = ApiRoutes::getSourcesByIdInsertsByInstanceIdControls(source, instance);
    route.path += QStringLiteral("?generation=") + QString::number(generation);
    readControls(route, owner, done);
}

void VstInserts::setControl(const QString &source, const QString &instance, qint64 generation, int index, double value,
                            QObject *owner, QJSValue done)
{
    readControls(ApiRoutes::putSourcesByIdInsertsByInstanceIdControlsByIndex(source, instance, index), owner, done,
                 {{"generation", generation}, {"value", value}});
}
