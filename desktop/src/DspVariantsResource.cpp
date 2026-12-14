#include "DspVariantsResource.h"
#include <algorithm>

DspVariantsResource::DspVariantsResource(ApiClient *api, QString scope, QString stage, QObject *parent)
    : QObject(parent)
    , m_api(api)
    , m_scope(scope)
    , m_stage(stage)
{
    connect(api, &ApiClient::connectedChanged, this, &DspVariantsResource::connectedChanged);
    // V9 : la bibliothèque de l'étage suit dspVariants.changed (autre fiche, autre client). Pendant une
    // commande de cette fiche, sa réponse fait foi.
    connect(api, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &data) {
        if (type == QStringLiteral("dspVariants.changed") && !m_pending
            && data.value(QStringLiteral("id")).toString() == m_scope + QLatin1Char('.') + m_stage)
            refresh();
    });
}

void DspVariantsResource::refresh()
{
    auto route = ApiRoutes::getProcessingVariants();
    route.path += "?scope=" + QUrl::toPercentEncoding(m_scope) + "&stage=" + QUrl::toPercentEncoding(m_stage);
    send("list", route);
}

void DspVariantsResource::copyCurrent(const QString &target)
{
    send("copy", ApiRoutes::postProcessingVariants(), {{"scope", m_scope}, {"stage", m_stage}, {"target", target}});
}

void DspVariantsResource::duplicate(const QString &id)
{
    send("copy", ApiRoutes::postProcessingVariants(), {{"variantId", id}});
}

void DspVariantsResource::validate(const QString &id, const QString &formula, const QVariantList &controls)
{
    send("validate", ApiRoutes::postProcessingVariantsByIdValidate(id), {{"formula", formula}, {"controls", controls}});
}

void DspVariantsResource::save(const QString &id, const QVariantMap &changes)
{
    send("save", ApiRoutes::patchProcessingVariantsById(id), changes, id);
}

void DspVariantsResource::apply(const QString &id, const QString &target)
{
    send("apply", ApiRoutes::postProcessingVariantsByIdApply(id), {{"target", target}});
}

void DspVariantsResource::remove(const QString &id)
{
    send("remove", ApiRoutes::deleteProcessingVariantsById(id), {}, id);
}

void DspVariantsResource::send(QString action, ApiRoutes::Operation route, QVariantMap fields, QString id)
{
    if (m_pending || !connected())
        return;
    m_pending = true;
    emit pendingChanged();
    m_api->request(
        route, this,
        [this, action, id](const ApiClient::Result &result) {
            const auto entry = result.body.toMap();
            QString error = result.message.isEmpty() ? result.code : result.message;
            if (result.code.isEmpty()) {
                if (action == "list") {
                    if (result.body.metaType().id() == QMetaType::QVariantList)
                        m_entries = result.body.toList();
                    else
                        error = tr("Liste de variantes invalide.");
                } else if (action == "copy") {
                    if (entry.value("scope") == m_scope && entry.value("stage") == m_stage
                        && !entry.value("id").toString().isEmpty())
                        m_entries.append(entry);
                    else
                        error = tr("La copie du traitement n’a pas été confirmée.");
                } else if (action == "save" || action == "remove") {
                    auto it = std::find_if(m_entries.begin(), m_entries.end(),
                                           [&id](const QVariant &item) { return item.toMap().value("id") == id; });
                    if (it == m_entries.end() || (action == "save" && entry.value("id") != id))
                        error = tr("Variante inconnue.");
                    else if (action == "remove")
                        m_entries.erase(it);
                    else
                        *it = entry;
                }
            }
            m_pending = false;
            emit pendingChanged();
            if (!error.isEmpty()) {
                emit failed(error);
                return;
            }
            if (action != "validate" && action != "apply")
                emit entriesChanged();
            emit completed(action, entry);
        },
        fields);
}
