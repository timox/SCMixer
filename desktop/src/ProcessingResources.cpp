#include "ProcessingResources.h"
#include <utility>

ProcessingTarget::ProcessingTarget(ApiClient *client, QString id, bool source, QObject *parent)
    : QObject(parent), m_client(client), m_id(std::move(id)), m_source(source)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (!m_client->isConnected()) {
            ++m_read;
            m_nextChannel.reset();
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
    m_client->request(ApiRoutes::postSourcesByIdProcessingLpResetState(m_id), this, [this](const ApiClient::Result &result) {
        if (!result.code.isEmpty())
            emit failed("lp", result.message);
    });
}

void ProcessingTarget::setFirstChannel(int channel)
{
    if (m_source || !m_client->isConnected())
        return;
    if (m_channelPending) {
        m_nextChannel = channel;
        return;
    }
    m_channelPending = true;
    m_client->request(ApiRoutes::putOutputsByOutputChannels(m_id), this, [this](const ApiClient::Result &result) {
        if (!result.code.isEmpty())
            emit failed("channels", result.message);
        m_channelPending = false;
        if (const auto next = std::exchange(m_nextChannel, {}))
            setFirstChannel(*next);
    }, {{"firstChannel", channel}});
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

ProcessingResources::ProcessingResources(ApiClient *client, SourceListModel *sources, QObject *parent)
    : QObject(parent), m_client(client), m_sources(sources)
{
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
