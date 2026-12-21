#include "Presets.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QProcess>
#include <QStandardPaths>
#include <QTimer>
#include <QUuid>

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
    m_client->request(
        route, this,
        [this, request, name = body.value("name").toString()](const auto &result) {
            if (!result.code.isEmpty()) {
                setError(result.message);
                return;
            }
            const auto response = result.body.toMap();
            if (response.contains("omittedProbes"))
                setError(tr("Modèle enregistré sans les sondes absentes ou incompatibles suivantes · %1")
                             .arg(response.value("omittedProbes").toStringList().join(", ")));
            if (request)
                emit saved(request, name);
        },
        body);
}

void Presets::portableState(const QString &phase, const QString &message, const QString &url)
{
    m_portable = {{"phase", phase}, {"message", message}, {"url", url}, {"name", m_selected}};
    emit portableChanged();
}

void Presets::dismissPortable()
{
    if (m_portable.value("phase") == "sending")
        return;
    ++m_ticket;
    m_profile.clear();
    m_portable.clear();
    emit portableChanged();
}

void Presets::preparePortable(const QString &id)
{
    if (m_portable.value("phase") == "sending")
        return;
    m_profile.clear();
    m_selected.clear();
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
    portableState("reading", tr("Vérification du modèle…"));
    m_client->request(ApiRoutes::getPresetsByIdPortable(id), this, [this, ticket](const auto &result) {
        if (ticket != m_ticket)
            return;
        if (!result.code.isEmpty()) {
            portableState("error", result.message);
            return;
        }
        auto obj = QJsonObject::fromVariantMap(result.body.toMap());
        auto first = obj["first"].toArray(), rows = obj["strips"].toArray();
        QStringList pairs;
        // Whitelist only the numeric matrix, even with a remote engine.
        for (int i = 0; i < 6; i++) {
            auto row = rows.at(i).toArray();
            int n = first.at(i).toInt();
            if (first.size() != 6 || rows.size() != 6 || n < 1 || n > 255 || row.size() != 11
                || !std::all_of(row.constBegin(), row.constEnd(), [](QJsonValue v) { return v.isDouble(); })) {
                portableState("error", tr("Profil Windows incorrect. Vérifiez la version du moteur."));
                return;
            }
            pairs << QString("%1–%2").arg(n).arg(n + 1);
        }
        m_profile = QJsonDocument(QJsonObject{{"first", first}, {"strips", rows}}).toJson(QJsonDocument::Compact);
        portableState("ready",
                      tr("Entrées %1 · Master %2 · Cue %3 · 48 kHz · tampon réglable · 6 sondes fixes. Seuls les "
                         "canaux et réglages "
                         "numériques seront transmis à timox/SCMixer sur GitHub Actions et visibles dans son archive.")
                          .arg(pairs.mid(0, 4).join(", "), pairs[4], pairs[5]));
        emit previewRequested(m_selected, m_profile);
    });
}

void Presets::dispatchPortable()
{
    if (m_portable.value("phase") != "ready" || m_profile.isEmpty())
        return;
    auto gh = QStandardPaths::findExecutable("gh");
    if (gh.isEmpty()) {
        portableState("error", tr("Installez GitHub CLI (gh), lancez gh auth login puis rouvrez SCMixer."));
        return;
    }
    const auto key = QUuid::createUuid().toString(QUuid::WithoutBraces);
    const QString workflow = "https://github.com/timox/SCMixer/actions/workflows/mixxx-portable.yml";
    const auto ticket = ++m_ticket;
    auto child = new QProcess(this);
    auto env = QProcessEnvironment::systemEnvironment();
    env.insert("GH_PROMPT_DISABLED", "1");
    env.remove("GH_DEBUG");
    child->setProcessEnvironment(env);
    const auto payload
        = QJsonDocument(QJsonObject{{"ref", "main"},
                                    {"return_run_details", true},
                                    {"inputs", QJsonObject{{"model", QString::fromUtf8(m_profile)}, {"request", key}}}})
              .toJson(QJsonDocument::Compact);
    m_profile.clear();
    portableState("sending", tr("Envoi à GitHub Actions…"));
    connect(child, &QProcess::started, child, [child, payload] {
        child->write(payload);
        child->closeWriteChannel();
    });
    connect(child, &QProcess::errorOccurred, this, [this, child, workflow](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            portableState("error", tr("Démarrage de GitHub CLI impossible · %1").arg(child->errorString()), workflow);
            child->deleteLater();
        }
    });
    QTimer::singleShot(15000, child, [this, ticket, workflow, key] {
        if (ticket == m_ticket && m_portable.value("phase") == "sending")
            portableState(
                "sending",
                tr("Réponse GitHub en attente. Vérifiez la demande %1 avant toute nouvelle tentative.").arg(key),
                workflow);
    });
    connect(child, &QProcess::finished, this, [this, child, workflow, key](int code, QProcess::ExitStatus exit) {
        child->deleteLater();
        if (code != 0 || exit != QProcess::NormalExit) {
            portableState("error",
                          tr("GitHub CLI · code %1 · %2. Vérifiez gh auth status et le droit Actions en écriture. "
                             "Vérifiez la demande %3 avant de relancer.")
                              .arg(code)
                              .arg(QString::fromUtf8(child->readAllStandardError()).trimmed().left(350), key),
                          workflow);
            return;
        }
        const auto id = QJsonDocument::fromJson(child->readAllStandardOutput()).object()["workflow_run_id"].toInteger();
        portableState(
            "sent",
            tr("Demande acceptée · %1. Ouvrez le résumé GitHub pour télécharger le ZIP du brouillon Mixxx.").arg(key),
            id > 0 ? QString("https://github.com/timox/SCMixer/actions/runs/%1").arg(id) : workflow);
    });
    child->start(gh,
                 {"api", "--hostname", "github.com", "--method", "POST",
                  "repos/timox/SCMixer/actions/workflows/mixxx-portable.yml/dispatches", "--input", "-"});
}
