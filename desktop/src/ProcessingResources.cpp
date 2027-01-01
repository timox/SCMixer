#include "ProcessingResources.h"
#include <utility>
#include <QQmlEngine>
#include <QUrlQuery>
#include <chrono>
#ifdef Q_OS_WIN
#include <windows.h>
#else
#include <time.h>
#endif

// Deux lectures à la demande sur le fil Qt. CPU du processus entier en ms, pas du moteur audio.
QVariantMap ProcessingResources::processTimes() const
{
    const auto now
        = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count();
#ifdef Q_OS_WIN
    FILETIME creation, exitTime, kernel, user;
    if (!GetProcessTimes(GetCurrentProcess(), &creation, &exitTime, &kernel, &user))
        return {};
    const auto ms = [](FILETIME t) {
        return ((quint64(t.dwHighDateTime) << 32) | t.dwLowDateTime) / 10000.;
    };
    const double cpu = ms(kernel) + ms(user);
#else
    timespec t{};
    if (clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t) != 0)
        return {};
    const double cpu = t.tv_sec * 1000. + t.tv_nsec / 1000000.;
#endif
    return {{"elapsed", now}, {"cpu", cpu}};
}

ProcessingTarget::ProcessingTarget(ApiClient *client, QString id, bool source, QObject *parent)
    : QObject(parent)
    , m_client(client)
    , m_id(std::move(id))
    , m_source(source)
{
    connect(client, &ApiClient::connectedChanged, this, &ProcessingTarget::connectedChanged);
    connect(client, &ApiClient::eventReceived, this, [this](const QString &type, const QJsonObject &data) {
        if (type == "response.changed" && data.value("target").toString() == m_id)
            emit responseChanged(data.value("revision").toInteger());
    });
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (!m_client->isConnected()) {
            ++m_read;
            m_nextValue.reset();
            m_graph.clear();
            emit graphChanged();
        }
    });
}

void ProcessingTarget::refresh()
{
    if (!m_client->isConnected())
        return;
    const auto route = m_source ? ApiRoutes::getSourcesByIdProcessingGraph(m_id)
                                : ApiRoutes::getOutputsByOutputProcessingGraph(m_id);
    m_client->request(route, this, [this, revision = ++m_read](const ApiClient::Result &result) {
        if (revision != m_read)
            return;
        if (!result.code.isEmpty()) {
            emit failed({}, result.message);
            return;
        }
        const auto graph = result.body.toList();
        if (graph != m_graph) {
            m_graph = graph;
            emit graphChanged();
        }
    });
}

void ProcessingTarget::readCurve(const QString &stage, int points, QObject *owner, QJSValue done)
{
    readCurvePreview(stage, points, {}, owner, std::move(done));
}

void ProcessingTarget::readCurvePreview(const QString &stage, int points, const QVariantMap &overrides, QObject *owner,
                                        QJSValue done)
{
    if (!owner || !done.isCallable())
        return;
    const bool preview = !overrides.isEmpty();
    auto route = m_source ? (preview ? ApiRoutes::postSourcesByIdProcessingGraphResponsePreview(m_id)
                                     : ApiRoutes::getSourcesByIdProcessingGraphResponse(m_id))
                          : (preview ? ApiRoutes::postOutputsByOutputProcessingGraphResponsePreview(m_id)
                                     : ApiRoutes::getOutputsByOutputProcessingGraphResponse(m_id));
    QVariantMap body;
    if (preview) {
        body = {{"stage", stage}, {"points", points}, {"overrides", overrides}};
    } else {
        QUrlQuery query;
        if (!stage.isEmpty())
            query.addQueryItem("stage", stage);
        query.addQueryItem("points", QString::number(points));
        route.path += "?" + query.toString(QUrl::FullyEncoded);
    }
    m_client->request(
        route, owner,
        [owner, done = std::move(done)](const ApiClient::Result &result) {
            if (auto *engine = qmlEngine(owner)) {
                const auto response = result.body.toMap();
                done.call({engine->toScriptValue(response.value("points").toList()), result.message,
                           engine->toScriptValue(response.value("markers").toList())});
            }
        },
        body);
}

void ProcessingTarget::readResponse(int points, const QVariantMap &overrides, QObject *owner, QJSValue done)
{
    if (!owner || !done.isCallable())
        return;
    const bool preview = !overrides.isEmpty();
    auto route = m_source
        ? (preview ? ApiRoutes::postSourcesByIdResponsePreview(m_id) : ApiRoutes::getSourcesByIdResponse(m_id))
        : (preview ? ApiRoutes::postOutputsByOutputResponsePreview(m_id) : ApiRoutes::getOutputsByOutputResponse(m_id));
    QVariantMap body;
    if (preview)
        body = {{"points", points}, {"overrides", overrides}};
    else
        route.path += "?points=" + QString::number(points);
    m_client->request(
        route, owner,
        [owner, done = std::move(done)](const ApiClient::Result &result) {
            if (auto *engine = qmlEngine(owner))
                done.call({engine->toScriptValue(result.body.toMap()), result.message});
        },
        body);
}

void ProcessingTarget::setVariantValues(const QString &stage, const QString &id, const QString &def,
                                        const QVariantMap &values)
{
    if (!m_client->isConnected())
        return;
    QVariantMap patch{{"target", m_id}, {"values", values}};
    if (!def.isEmpty())
        patch.insert("def", def);
    m_client->request(
        ApiRoutes::patchProcessingVariantsByIdValues(id), this,
        [this, stage](const ApiClient::Result &result) {
            if (!result.code.isEmpty())
                emit failed(stage, result.message);
        },
        patch);
}

void ProcessingTarget::setFields(const QString &stage, const QVariantMap &fields)
{
    if (!m_client->isConnected())
        return;
    const QString prefix = QStringLiteral("bandCompressor/");
    const auto route = m_source && stage.startsWith(prefix)
        ? ApiRoutes::patchSourcesByIdProcessingBandCompressorByBand(m_id, stage.sliced(prefix.size()))
        : m_source ? ApiRoutes::patchSourcesByIdProcessingByStage(m_id, stage)
                   : ApiRoutes::patchOutputsByOutputByStage(m_id, stage);
    m_client->patchStage(route, fields, this, [this, stage](const ApiClient::Result &result) {
        if (!result.code.isEmpty())
            emit failed(stage, result.message);
    });
}

void ProcessingTarget::setField(const QString &stage, const QString &key, const QVariant &value)
{
    setFields(stage, {{key, value}});
}

void ProcessingTarget::setEnabled(const QString &stage, bool enabled)
{
    setField(stage, "enabled", enabled);
}

void ProcessingTarget::resetStage(const QString &stage)
{
    if (!m_client->isConnected())
        return;
    const QString prefix = QStringLiteral("bandCompressor/");
    const auto route = m_source && stage.startsWith(prefix)
        ? ApiRoutes::postSourcesByIdProcessingBandCompressorByBandReset(m_id, stage.sliced(prefix.size()))
        : m_source ? ApiRoutes::postSourcesByIdProcessingByStageReset(m_id, stage)
                   : ApiRoutes::postOutputsByOutputByStageReset(m_id, stage);
    m_client->request(route, this, [this, stage](const ApiClient::Result &result) {
        if (!result.code.isEmpty())
            emit failed(stage, result.message);
    });
}

void ProcessingTarget::resetLowPassState()
{
    if (!m_source || !m_client->isConnected())
        return;
    m_client->request(ApiRoutes::postSourcesByIdProcessingLpResetState(m_id), this,
                      [this](const ApiClient::Result &result) {
                          if (!result.code.isEmpty())
                              emit failed("lp", result.message);
                      });
}

void ProcessingTarget::reset()
{
    const auto route
        = m_source ? ApiRoutes::postSourcesByIdProcessingReset(m_id) : ApiRoutes::postOutputsByOutputReset(m_id);
    m_client->request(route, this, [this](const ApiClient::Result &result) {
        if (!result.code.isEmpty())
            emit failed({}, result.message);
    });
}

void ProcessingTarget::setVizEnabled(bool enabled)
{
    if (m_source)
        putLatest(ApiRoutes::putSourcesByIdViz(m_id), "enabled", enabled, "viz");
}

void ProcessingTarget::setFirstChannel(int channel)
{
    if (!m_source)
        putLatest(ApiRoutes::putOutputsByOutputChannels(m_id), "firstChannel", channel, "channels");
}

void ProcessingTarget::putLatest(ApiRoutes::Operation route, QString field, QVariant value, QString stage)
{
    if (!m_client->isConnected())
        return;
    if (m_putPending) {
        m_nextValue = value;
        return;
    }
    m_putPending = true;
    m_client->request(route, this,
                      [this, route, field, stage](const ApiClient::Result &result) {
                          if (!result.code.isEmpty())
                              emit failed(stage, result.message);
                          m_putPending = false;
                          if (const auto next = std::exchange(m_nextValue, {}))
                              putLatest(route, field, *next, stage);
                      },
                      {{field, value}});
}

void ProcessingTarget::copyMasterToCue()
{
    if (m_source || m_id != "cue" || !m_client->isConnected())
        return;
    m_client->request(ApiRoutes::postOutputsCueCopyMaster(), this, [this](const ApiClient::Result &result) {
        if (!result.code.isEmpty())
            emit failed({}, result.message);
    });
}

// A LaneView owns either the live session or a single saved circuit. All lane
// requests, including commands only valid live, carry that owner context.
static ApiRoutes::Operation laneRoute(ApiRoutes::Operation route, QObject *owner)
{
    const QString model = owner ? owner->property("modelId").toString() : QString();
    if (!model.isEmpty()) {
        route.path += route.path.contains('?') ? "&model=" : "?model=";
        route.path += QString::fromUtf8(QUrl::toPercentEncoding(model));
    }
    return route;
}

static ApiClient::Callback laneReply(QObject *owner, QJSValue done)
{
    return [owner, done = std::move(done)](const ApiClient::Result &result) {
        if (auto *engine = qmlEngine(owner))
            done.call({engine->toScriptValue(result.body), result.message});
    };
}

void ProcessingResources::readFaustPrimitives(QObject *owner, QJSValue done)
{
    m_client->request(ApiRoutes::listFaustPrimitives(), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::readComponentDefinition(const QString &id, QObject *owner, QJSValue done)
{
    m_client->request(ApiRoutes::readComponentDefinition(id), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::publishFaustComposition(const QVariantMap &body, QObject *owner, QJSValue done)
{
    m_client->request(ApiRoutes::publishFaustComposition(), owner, laneReply(owner, std::move(done)), body);
}

void ProcessingResources::editCircuitPublicInterface(const QString &id, const QVariantMap &body, QObject *owner,
                                                     QJSValue done)
{
    m_client->request(ApiRoutes::editCircuitPublicInterface(id), owner, laneReply(owner, std::move(done)), body);
}

void ProcessingResources::editCircuitRouting(const QString &id, const QVariantMap &body, QObject *owner, QJSValue done)
{
    m_client->request(ApiRoutes::editCircuitRouting(id), owner, laneReply(owner, std::move(done)), body);
}

void ProcessingResources::readCircuit(const QString &id, QObject *owner, QJSValue done)
{
    m_client->request(ApiRoutes::readCircuit(id), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::insertCircuitComponent(const QString &id, const QVariantMap &body, QObject *owner,
                                                 QJSValue done)
{
    m_client->request(ApiRoutes::insertCircuitComponent(id), owner, laneReply(owner, std::move(done)), body);
}

void ProcessingResources::editCircuitComponent(const QString &id, const QString &component, const QVariantMap &body,
                                               QObject *owner, QJSValue done)
{
    m_client->request(ApiRoutes::editCircuitComponent(id, component), owner, laneReply(owner, std::move(done)), body);
}

void ProcessingResources::removeCircuitComponent(const QString &id, const QString &component, const QString &revision,
                                                 QObject *owner, QJSValue done)
{
    auto route = ApiRoutes::removeCircuitComponent(id, component);
    route.path += "?revision=" + QString::fromLatin1(QUrl::toPercentEncoding(revision));
    m_client->request(route, owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::readLanes(QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::getLanes(), owner), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::readLane(const QString &lane, QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::getLanesById(lane), owner), owner,
                      [owner, done = std::move(done)](const ApiClient::Result &result) {
                          if (auto *engine = qmlEngine(owner))
                              done.call({engine->toScriptValue(result.body), result.message, result.code});
                      });
}

void ProcessingResources::readLaneLimits(QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::getLanesLimits(), owner), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::beatPorts(QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::getLanesBeat(), owner), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::setBeat(const QVariantMap &config, QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::putLanesBeat(), owner), owner, laneReply(owner, std::move(done)), config);
}

void ProcessingResources::setBeatWatch(bool watch, QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::putLanesBeatWatch(), owner), owner, laneReply(owner, std::move(done)),
                      {{"watch", watch}, {"client", m_client->clientId()}});
}

void ProcessingResources::setLaneSpectrum(const QStringList &points, QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::putLanesSpectrum(), owner), owner, laneReply(owner, std::move(done)),
                      {{"points", points}});
}

void ProcessingResources::restartLaneFile(const QString &lane, const QString &step, QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::postLanesByIdStepsByStepIdRestart(lane, step), owner), owner,
                      laneReply(owner, std::move(done)));
}

void ProcessingResources::renderMaster(const QString &lane, bool start, QVariantMap options, QObject *owner,
                                       QJSValue done)
{
    const auto route = start ? ApiRoutes::postLanesByIdRenderStart(lane) : ApiRoutes::postLanesByIdRenderStop(lane);
    m_client->request(laneRoute(route, owner), owner, laneReply(owner, std::move(done)), options);
}

void ProcessingResources::recordLaneStep(const QString &lane, const QString &step, bool start, bool offline,
                                         QObject *owner, QJSValue done)
{
    const auto route = start ? ApiRoutes::postLanesByIdStepsByStepIdRecordStart(lane, step)
                             : ApiRoutes::postLanesByIdStepsByStepIdRecordStop(lane, step);
    m_client->request(laneRoute(route, owner), owner, laneReply(owner, std::move(done)),
                      offline ? QVariantMap{{QStringLiteral("offline"), true}} : QVariantMap{});
}

void ProcessingResources::editLaneStep(const QString &lane, const QString &step, QVariantMap edit, qint64 revision,
                                       QObject *owner, QJSValue done)
{
    edit.insert("revision", revision);
    m_client->request(laneRoute(ApiRoutes::patchLanesByIdStepsByStepId(lane, step), owner), owner,
                      laneReply(owner, std::move(done)), edit);
}

void ProcessingResources::insertLaneStep(const QString &lane, QVariantMap insertion, qint64 revision, QObject *owner,
                                         QJSValue done)
{
    insertion.insert("revision", revision);
    m_client->request(laneRoute(ApiRoutes::postLanesByIdSteps(lane), owner), owner, laneReply(owner, std::move(done)),
                      insertion);
}

void ProcessingResources::removeLaneStep(const QString &lane, const QString &step, qint64 revision, QObject *owner,
                                         QJSValue done)
{
    auto route = ApiRoutes::deleteLanesByIdStepsByStepId(lane, step);
    route.path += "?revision=" + QString::number(revision);
    m_client->request(laneRoute(route, owner), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::editLaneCut(const QString &lane, const QString &step, bool add, double hz, qint64 revision,
                                      QObject *owner, QJSValue done)
{
    const auto route = add ? ApiRoutes::postLanesByIdStepsByStepIdCuts(lane, step)
                           : ApiRoutes::deleteLanesByIdStepsByStepIdCuts(lane, step);
    m_client->request(laneRoute(route, owner), owner, laneReply(owner, std::move(done)),
                      {{"hz", hz}, {"revision", revision}});
}

void ProcessingResources::undoLane(const QString &lane, const QString &token, qint64 revision, QObject *owner,
                                   QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::postLanesByIdUndo(lane), owner), owner, laneReply(owner, std::move(done)),
                      {{"token", token}, {"revision", revision}});
}

void ProcessingResources::replaceLaneStep(const QString &lane, const QString &step, QVariantMap replacement,
                                          qint64 revision, QObject *owner, QJSValue done)
{
    replacement.insert("revision", revision);
    m_client->request(laneRoute(ApiRoutes::postLanesByIdStepsByStepIdReplace(lane, step), owner), owner,
                      laneReply(owner, std::move(done)), replacement);
}

void ProcessingResources::renameLane(const QString &lane, const QString &name, qint64 revision, QObject *owner,
                                     QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::patchLanesById(lane), owner), owner, laneReply(owner, std::move(done)),
                      {{"name", name}, {"revision", revision}});
}

void ProcessingResources::monitorLane(const QString &lane, QVariantMap fields, qint64 revision, QObject *owner,
                                      QJSValue done)
{
    fields.insert("revision", revision);
    const auto route = laneRoute(ApiRoutes::patchLanesByIdMonitor(lane), owner);
    m_client->request(route, owner, laneReply(owner, std::move(done)), fields);
}

void ProcessingResources::createBus(const QString &name, int width, const QVariantList &destinations, QObject *owner,
                                    QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::postLanes(), owner), owner, laneReply(owner, std::move(done)),
                      {{"name", name}, {"width", width}, {"destinations", destinations}});
}

void ProcessingResources::removeBus(const QString &lane, qint64 revision, QObject *owner, QJSValue done)
{
    auto route = ApiRoutes::deleteLanesById(lane);
    route.path += "?revision=" + QString::number(revision);
    m_client->request(laneRoute(route, owner), owner, laneReply(owner, std::move(done)));
}

void ProcessingResources::setDestinations(const QString &lane, const QVariantList &destinations, qint64 revision,
                                          QObject *owner, QJSValue done)
{
    const auto route = laneRoute(ApiRoutes::putLanesByIdDestinations(lane), owner);
    m_client->request(route, owner, laneReply(owner, std::move(done)),
                      {{"destinations", destinations}, {"revision", revision}});
}

void ProcessingResources::moveStep(const QString &lane, const QString &step, const QVariant &after, qint64 revision,
                                   QObject *owner, QJSValue done)
{
    m_client->request(laneRoute(ApiRoutes::patchLanesByIdStepsByStepId(lane, step), owner), owner,
                      laneReply(owner, std::move(done)),
                      {{"after", QJsonValue::fromVariant(after)}, {"revision", revision}});
}

ProcessingResources::ProcessingResources(ApiClient *client, SourceListModel *sources, QObject *parent)
    : QObject(parent)
    , m_client(client)
    , m_sources(sources)
{
    connect(client, &ApiClient::eventReceived, &m_probeLog, &ProbeLog::receive);
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (!m_client->isConnected())
            m_probeLog.finish(tr("Moteur déconnecté"));
    });
    connect(sources, &SourceListModel::rowsRemoved, this, [this] {
        for (auto it = m_sourceTargets.begin(); it != m_sourceTargets.end();) {
            if (m_sources->indexOf(it.key()) < 0) {
                it.value()->deleteLater();
                it = m_sourceTargets.erase(it);
            } else {
                ++it;
            }
        }
    });
}

QObject *ProcessingResources::source(const QString &id)
{
    if (m_sources->indexOf(id) < 0)
        return nullptr;
    auto &target = m_sourceTargets[id];
    if (!target)
        target = new ProcessingTarget(m_client, id, true, this);
    return target;
}

QObject *ProcessingResources::output(const QString &id)
{
    if (id != "master" && id != "cue")
        return nullptr;
    auto &target = m_outputTargets[id];
    if (!target)
        target = new ProcessingTarget(m_client, id, false, this);
    return target;
}
