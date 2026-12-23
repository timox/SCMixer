#include "Presets.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <utility>

Presets::Presets(ApiClient *client, QObject *parent)
    : QObject(parent)
    , m_client(client)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (m_client->isConnected()) {
            refresh();
        } else {
            ++m_read;
            m_list.clear();
            emit listChanged();
        }
    });
    // Pilotage par les événements : la liste suit presets.changed, quelle que soit l'origine du changement.
    connect(client, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &data) {
        if (type == "modelProbes" && data.value("probes").isArray())
            emit probesLoaded(data.value("probes").toVariant().toList());
        if (type == QStringLiteral("presets.changed"))
            refresh();
        if (type == QStringLiteral("models.changed") && !m_pendingModel.isEmpty()
            && data["id"].toString() == m_pendingModel)
            m_pendingModelEvent = data;
    });
}

void Presets::setError(const QString &message)
{
    if (m_error != message) {
        m_error = message;
        emit errorChanged();
    }
}

void Presets::refresh()
{
    if (!m_client->isConnected())
        return;
    m_client->request(ApiRoutes::getPresets(), this, [this, read = ++m_read](const auto &result) {
        if (read != m_read)
            return;
        if (!result.code.isEmpty()) {
            setError(result.message);
            return;
        }
        m_list = result.body.toList();
        emit listChanged();
    });
}

quint64 Presets::save(const QString &name)
{
    const quint64 request = ++m_save;
    mutate(ApiRoutes::postPresets(), {{"name", name}}, request);
    return request;
}

quint64 Presets::saveModel(const QString &name, bool mixxx, const QVariantList &probes)
{
    const quint64 request = ++m_save;
    const auto kind = mixxx ? QStringLiteral("fourStereo") : QStringLiteral("session");
    QVariantMap fields{{"name", name}, {"template", kind}};
    if (!mixxx)
        fields.insert("probes", probes);
    mutate(ApiRoutes::postPresets(), fields, request);
    return request;
}

quint64 Presets::saveMixer(const QString &name, const QString &sourceId)
{
    const quint64 request = ++m_save;
    mutate(ApiRoutes::postPresets(), {{"name", name}, {"template", "pairStrips"}, {"sourceId", sourceId}}, request);
    return request;
}

void Presets::load(const QString &id)
{
    mutate(ApiRoutes::postPresetsByIdApply(id));
}
void Presets::remove(const QString &id)
{
    mutate(ApiRoutes::deletePresetsById(id));
}

void Presets::mutate(const ApiRoutes::Operation &route, const QVariantMap &body, quint64 request)
{
    setError({});
    if (!m_modelNotice.isEmpty()) {
        m_modelNotice.clear();
        m_modelNoticeDetails.clear();
        emit modelNoticeChanged();
    }
    const auto kind = body.value("template").toString();
    const bool mixer = kind == QStringLiteral("fourStereo") || kind == QStringLiteral("pairStrips");
    m_client->request(
        route, this,
        [this, request, mixer, kind, ticket = m_ticket, name = body.value("name").toString()](const auto &result) {
            if (!result.code.isEmpty()) {
                setError(result.message);
                return;
            }
            const auto response = result.body.toMap();
            if (request && request == m_save && !kind.isEmpty()) {
                // A model saved after a compatibility check is a different snapshot.
                if (ticket == m_ticket && !m_portable.isEmpty())
                    dismissPortable();
                const auto id = response.value("id").toString();
                const auto omitted = response.value("omittedProbes").toStringList();
                m_modelNoticeDetails = omitted.join("\n");
                if (!omitted.isEmpty())
                    m_modelNotice = tr("Modèle enregistré · %1 (%2). %n sonde(s) non enregistrée(s) : point de mesure "
                                       "absent ou incompatible.",
                                       nullptr, omitted.size())
                                        .arg(name, id);
                else if (mixer && response.value("reused").toBool())
                    m_modelNotice = tr("Modèle de départ déjà enregistré · %1 (%2)").arg(name, id);
                else if (mixer)
                    m_modelNotice = tr("Modèle de départ ajouté · %1 (%2)").arg(name, id);
                else
                    m_modelNotice = tr("Modèle enregistré · %1 (%2)").arg(name, id);
                emit modelNoticeChanged();
            }
            if (request)
                emit saved(request, name);
        },
        body);
}

void Presets::portableState(const QString &phase, const QString &message)
{
    m_portable = {{"phase", phase}, {"message", message}, {"name", m_selected}};
    emit portableChanged();
}

void Presets::dismissPortable()
{
    ++m_ticket;
    m_portable.clear();
    m_pendingModel.clear();
    m_pendingModelEvent = {};
    emit portableChanged();
}

void Presets::preparePortable(const QString &id)
{
    m_selected.clear();
    m_pendingModel.clear();
    m_pendingModelEvent = {};
    for (auto &entry : std::as_const(m_list)) {
        auto row = entry.toMap();
        if (row["id"] == id && row["withOutputs"].toBool())
            m_selected = row["name"].toString();
    }
    const auto ticket = ++m_ticket;
    if (m_selected.isEmpty()) {
        portableState("error", tr("Modèle absent. Actualisez la liste."));
        return;
    }
    m_pendingModel = id;
    portableState("reading", tr("Vérification du modèle…"));
    m_client->request(ApiRoutes::getModelsById(id), this, [this, ticket, id](const auto &result) {
        if (ticket != m_ticket)
            return;
        m_pendingModel.clear();
        const auto intervening = std::exchange(m_pendingModelEvent, {});
        if (!result.code.isEmpty()) {
            portableState("error", result.message);
            return;
        }
        auto obj = QJsonObject::fromVariantMap(result.body.toMap());
        auto profile = obj["profile"].toObject();
        auto first = profile["first"].toArray(), rows = profile["strips"].toArray();
        const auto revision = obj["revision"].toString();
        if (!QRegularExpression("^[a-f0-9]{64}$").match(revision).hasMatch() || !obj["columns"].isArray()
            || obj["id"].toString() != id || !obj["maquette"].isObject()) {
            portableState("error", tr("Contrat de maquette incomplet. Mettez à jour le moteur SCMixer."));
            return;
        }
        if (intervening["revision"].toInteger() > obj["eventRevision"].toInteger()) {
            const auto maquette = intervening["maquette"].toObject();
            if (intervening["removed"].toBool() || maquette["revision"].toString() != revision) {
                portableState("error", tr("Le modèle a changé pendant l’ouverture. Rouvrez-le depuis la liste."));
                return;
            }
            obj["maquette"] = maquette;
            obj["executable"] = intervening["executable"];
        }
        if (!profile.isEmpty()) {
            bool valid = first.size() >= 3 && first.size() <= 130 && rows.size() == first.size();
            for (qsizetype i = 0; valid && i < first.size(); ++i) {
                const auto row = rows.at(i).toArray();
                const auto channel = first.at(i).toInt();
                valid = channel >= 1 && channel <= 255 && row.size() == 11
                    && std::all_of(row.constBegin(), row.constEnd(), [](QJsonValue v) { return v.isDouble(); });
            }
            if (!valid) {
                portableState("error", tr("Profil Windows incorrect. Vérifiez la version du moteur."));
                return;
            }
        }
        const auto constants = profile.take("constants").toArray();
        // Preserve the export contract even when the preview comes from a remote engine.
        QJsonObject recipe;
        for (const auto *key : {"first", "strips", "program", "stripScales", "stripOptions"})
            if (profile[key].isArray())
                recipe.insert(key, profile[key]);
        obj["profile"] = recipe;
        portableState(recipe.isEmpty() ? "layout" : "ready",
                      tr("%1 tranche(s) stéréo · %2")
                          .arg(obj["columns"].toArray().size())
                          .arg(recipe.isEmpty() ? tr("maquette disponible · compilation à qualifier")
                                                : tr("profil Windows compilable")));
        emit previewRequested(m_selected, QJsonDocument(obj).toJson(QJsonDocument::Compact), revision, constants, id);
    });
}
