#include "Presets.h"
#include <QJsonArray>
#include <QFile>
#include <QFileInfo>
#include <QDir>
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
            interruptAudition(tr("Écoute interrompue · moteur déconnecté."));
            ++m_read;
            m_list.clear();
            emit listChanged();
        }
    });
    // Pilotage par les événements : la liste suit presets.changed, quelle que soit l'origine du changement.
    connect(client, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &data) {
        if (!m_auditionId.isEmpty()
            && ((type == "lanes.changed" && data["modelId"].toString() == m_auditionId)
                || (type == "models.changed" && data["id"].toString() == m_auditionId && data["removed"].toBool())))
            interruptAudition(tr("Circuit modifié ou retiré. Relancez l’écoute depuis l’éditeur."));
        if (type == "modelProbes" && data.value("probes").isArray())
            emit probesLoaded(data.value("probes").toVariant().toList());
        if (type == QStringLiteral("presets.changed"))
            refresh();
        if (type == QStringLiteral("models.changed") && !m_pendingModel.isEmpty()
            && data["id"].toString() == m_pendingModel)
            m_pendingModelEvent = data;
    });
    m_deadline.setSingleShot(true);
    connect(&m_deadline, &QTimer::timeout, this, [this] {
        m_aborted = tr("Délai dépassé · %1").arg(m_audition["message"].toString());
        if (m_process.state() == QProcess::NotRunning)
            finishAudition(m_aborted);
        else if (m_compiling)
            interruptAudition(m_aborted);
        else
            m_process.kill();
    });
    connect(&m_process, &QProcess::started, this, [this] {
        if (m_compiling && m_audition["phase"] == "stopping")
            terminateCompiler();
    });
    connect(&m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            finishAudition(m_process.errorString());
        else if (error != QProcess::Crashed)
            interruptAudition(m_process.errorString());
    });
    connect(&m_process, &QProcess::readyReadStandardOutput, this, [this] {
        while (m_process.canReadLine()) {
            const auto line = m_process.readLine().trimmed();
            if (m_audition["phase"] != "loading" && m_audition["phase"] != "playing")
                continue;
            if (line == "playing") {
                m_deadline.stop();
                auditionState("playing", tr("Écoute active · sortie stéréo par défaut"));
            } else if (line == "xrun" && m_audition["phase"] == "playing")
                auditionState("playing", tr("Décrochage audio détecté · écoute maintenue"));
            else if (line == "failed")
                interruptAudition(tr("Le flux audio s’est interrompu."));
        }
    });
    connect(&m_process, &QProcess::finished, this, [this](int code, QProcess::ExitStatus exit) {
        const bool cancelled = m_compiling && m_audition["phase"] == "stopping";
        m_compiling = false;
        if (cancelled) {
            m_process.readAllStandardError();
            finishAudition(m_aborted);
        } else if (exit != QProcess::NormalExit || code || !m_aborted.isEmpty()) {
            auto error = QString::fromUtf8(m_process.readAllStandardError()).trimmed();
            if (error.isEmpty() && m_aborted.isEmpty())
                error = tr("Arrêt inattendu du processus · code %1").arg(code);
            finishAudition((m_aborted + " " + error.right(600)).trimmed());
        } else if (m_audition["phase"] == "compiling") {
            const auto request = m_auditionRequest;
            auditionState("loading", tr("Ouverture des sources audio…"));
            if (request != m_auditionRequest)
                return;
            m_deadline.start(120000);
            m_process.start(m_directory->filePath("audition.exe"), m_files);
        } else
            finishAudition({});
    });
}

Presets::~Presets()
{
    m_process.disconnect(this);
    if (m_compiling && m_process.state() != QProcess::NotRunning) {
        if (m_process.state() == QProcess::Starting)
            m_process.waitForStarted(5000);
        terminateCompiler();
        m_process.waitForFinished(5000);
    }
}

void Presets::terminateCompiler()
{
    if (m_process.state() != QProcess::Running)
        return;
#ifdef Q_OS_LINUX
    // SIGTERM asks the supervisor to kill and reap its dedicated process group.
    m_process.terminate();
#else
    // Closing the Windows driver's only job handle terminates its tools.
    m_process.kill();
#endif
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
    QVariantMap fields{{"name", name}, {"draft", true}};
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
    mutate(ApiRoutes::postPresets(),
           {{"name", name}, {"template", "circuitCopy"}, {"presetId", presetId}, {"draft", true}}, request);
    return request;
}

quint64 Presets::openCircuit(const QString &id)
{
    const quint64 request = ++m_save;
    mutate(ApiRoutes::postPresetsByIdSession(id), {{"action", "open"}}, request);
    return request;
}

void Presets::resolveCircuit(const QString &id, const QString &action)
{
    m_client->request(ApiRoutes::postPresetsByIdSession(id), this,
                      [this, id, action](const auto &result) {
                          const auto body = result.body.toMap();
                          const auto savedId = body.value("savedId").toString();
                          QString error;
                          // An explicitly discarded working copy can already be gone after a restart.
                          if (action == "discard" && result.code == "NOT_FOUND") {
                              emit circuitResolved(id, action, {}, {});
                              return;
                          }
                          if (!result.code.isEmpty())
                              error = result.message.isEmpty() ? result.code : result.message;
                          else if (body.value("id") != id || (action != "discard" && savedId.isEmpty()))
                              error = tr("Réponse incompatible avec la session de circuit.");
                          emit circuitResolved(id, action, savedId, error);
                      },
                      {{"action", action}});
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
            if (request && request == m_save && !kind.isEmpty() && !response.value("circuit").toBool()) {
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
                    emit circuitCreated(request, id, target, response.value("name", name).toString());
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

void Presets::auditionState(const QString &phase, const QString &message)
{
    m_audition = {{"phase", phase}, {"message", message}};
    emit auditionChanged();
}

void Presets::finishAudition(const QString &reason)
{
    QString message = reason;
    ++m_auditionRequest;
    m_deadline.stop();
    m_compiling = false;
    m_auditionId.clear();
    m_files.clear();
    m_aborted.clear();
    if (m_directory && m_directory->isValid() && !m_directory->remove())
        message += tr(" Nettoyage impossible · %1").arg(m_directory->path());
    m_directory.reset();
    auditionState(message.isEmpty() ? QString() : QStringLiteral("error"), message);
}

void Presets::interruptAudition(const QString &reason)
{
    if (m_auditionId.isEmpty() || m_audition["phase"] == "stopping")
        return;
    if (m_process.state() == QProcess::NotRunning)
        return finishAudition(reason);
    m_aborted = reason;
    auditionState("stopping", reason.isEmpty() ? tr("Arrêt de l’écoute…") : reason);
    if (m_compiling) {
        m_deadline.stop();
        terminateCompiler();
    } else {
        m_process.closeWriteChannel();
        m_deadline.start(5000);
    }
}

void Presets::stopAudition()
{
    if (m_audition["phase"] == "error")
        auditionState({}, {});
    else
        interruptAudition({});
}

void Presets::connectAuditionKey(bool connected)
{
    if (m_audition["phase"] == "playing" && m_process.write(connected ? "on\n" : "off\n") < 0)
        interruptAudition(m_process.errorString());
}

void Presets::startAudition(const QString &id, const QString &host, const QString &key, int channels)
{
    if (!m_auditionId.isEmpty())
        return;
    if (channels < 0 || channels > 2 || (channels == 0 && !QDir::isAbsolutePath(host)))
        return finishAudition(tr("Sélectionnez un fichier ou une entrée audio."));
    const auto settings = auditionSettings();
    if (settings.contains("error"))
        return finishAudition(settings["error"].toString());
    const auto config = QJsonObject::fromVariantMap(settings["tools"].toMap());
    const auto python = config["python"].toString(), root = config["scmixer"].toString();
    m_directory = std::make_unique<QTemporaryDir>();
    if (!m_directory->isValid())
        return finishAudition(m_directory->errorString());
    QFile tools(m_directory->filePath("vst-audition.json"));
    const auto data = QJsonDocument(config).toJson();
    if (!tools.open(QIODevice::WriteOnly) || tools.write(data) != data.size() || !tools.flush()) {
        const auto error = tools.errorString();
        tools.close();
        return finishAudition(tr("Écriture de la configuration impossible · %1").arg(error));
    }
    tools.close();
    m_auditionId = id;
    m_files = {channels == 1 ? QStringLiteral("--live-mono") : channels == 2 ? QStringLiteral("--live-stereo") : host};
    QStringList args{QDir(root).filePath("experiments/qt-faust/portable/audition.py"),
                     QFileInfo(tools).absoluteFilePath()};
    if (!key.isEmpty()) {
        m_files.append(key);
        args.append("--sidechain");
    }
    auditionState("reading", tr("Lecture du circuit…"));
    m_client->request(
        ApiRoutes::getModelsById(id), this, [this, request = ++m_auditionRequest, args, python](const auto &result) {
            if (request != m_auditionRequest)
                return;
            if (!result.code.isEmpty())
                return finishAudition(result.message);
            auto model = result.body.toMap();
            if (model["id"] != m_auditionId || !model["circuit"].toBool() || model["deliveryTarget"] != "vst3")
                return finishAudition(tr("Réponse incompatible avec le circuit VST3 demandé."));
            m_process.setWorkingDirectory(m_directory->path());
            m_compiling = true;
            m_deadline.start(600000);
            m_process.start(python, args);
            if (request != m_auditionRequest)
                return;
            auditionState("compiling", tr("Compilation locale du circuit et des lecteurs Faust…"));
            if (m_audition["phase"] != "compiling")
                return;
            if (m_process.write(QJsonDocument::fromVariant(model["graph"]).toJson(QJsonDocument::Compact)) < 0)
                return interruptAudition(m_process.errorString());
            m_process.closeWriteChannel();
        });
}
