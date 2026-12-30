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

quint64 Presets::saveModel(const QString &name, bool decks, const QVariantList &probes)
{
    const quint64 request = ++m_save;
    const auto kind = decks ? QStringLiteral("fourStereo") : QStringLiteral("session");
    QVariantMap fields{{"name", name}, {"template", kind}};
    if (!decks)
        fields.insert("probes", probes);
    mutate(ApiRoutes::postPresets(), fields, request);
    return request;
}

quint64 Presets::saveEffects(const QString &name, int width, const QVariantList &effects, bool standalone)
{
    const quint64 request = ++m_save;
    mutate(ApiRoutes::postPresets(),
           {{"name", name},
            {"template", standalone ? "standaloneEffects" : "vst3"},
            {"width", width},
            {"effects", effects}},
           request);
    return request;
}

quint64 Presets::saveCircuit(const QString &name, const QString &target, const QString &sourceId,
                             const QVariantList &outputPorts)
{
    QVariantMap fields{{"name", name}};
    if (target == QStringLiteral("vst3")) {
        fields.insert("template", "vst3Circuit");
    } else if (target == QStringLiteral("standalone")) {
        fields.insert("template", "standaloneCircuit");
        fields.insert("sourceId", sourceId);
        fields.insert("outputPorts", outputPorts);
    } else {
        setError(tr("Cible de circuit inconnue."));
        return 0;
    }
    const quint64 request = ++m_save;
    mutate(ApiRoutes::postPresets(), fields, request);
    return request;
}

quint64 Presets::copyCircuit(const QString &name, const QString &presetId)
{
    const quint64 request = ++m_save;
    mutate(ApiRoutes::postPresets(), {{"name", name}, {"template", "circuitCopy"}, {"presetId", presetId}}, request);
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
            if (request && request == m_save && response.value("circuit").toBool()) {
                const auto id = response.value("id").toString();
                const auto target = response.value("deliveryTarget").toString();
                if (!id.isEmpty() && (target == QStringLiteral("vst3") || target == QStringLiteral("standalone")))
                    emit circuitCreated(request, id, target, name);
            }
        },
        body);
}

void Presets::portableState(const QString &phase, const QString &message)
{
    m_portable = {{"phase", phase}, {"message", message}, {"name", m_selected}, {"id", m_selectedId}};
    emit portableChanged();
}

void Presets::dismissPortable()
{
    ++m_ticket;
    m_portable.clear();
    m_selectedId.clear();
    m_pendingModel.clear();
    m_pendingModelEvent = {};
    emit portableChanged();
}

void Presets::preparePortable(const QString &id)
{
    m_selected.clear();
    m_selectedId = id;
    m_pendingModel.clear();
    m_pendingModelEvent = {};
    for (auto &entry : std::as_const(m_list)) {
        auto row = entry.toMap();
        if (row["id"] == id && (row["withOutputs"].toBool() || row["deliveryTarget"].toString() == "vst3"))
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
        const auto graph = obj["portable"].toObject();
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
        if (!graph.isEmpty() && (graph["format"].toString() != "scmixer.graph.v1" || !graph["lanes"].isArray())) {
            portableState("error", tr("Graphe portable incorrect. Vérifiez la version du moteur."));
            return;
        }
        if (obj["circuit"].toBool() && (graph.isEmpty() || graph["lanes"].toArray().size() < 2)) {
            QStringList problems;
            for (const auto &problem : obj["problems"].toArray())
                problems << problem.toString();
            if (problems.isEmpty())
                problems << tr("Le circuit doit être raccordé et compilable.");
            portableState("error", problems.join("\n"));
            return;
        }
        QString description;
        if (graph.isEmpty())
            description = tr("maquette disponible · compilation à qualifier");
        else if (obj["deliveryTarget"] == "vst3")
            description = tr("graphe VST3 · bus hôte");
        else
            description = tr("graphe portable compilable");
        portableState(graph.isEmpty() ? "layout" : "ready",
                      tr("%1 tranche(s) · %2").arg(obj["columns"].toArray().size()).arg(description));
        emit previewRequested(m_selected, QJsonDocument(obj).toJson(QJsonDocument::Compact), revision, id);
    });
}
