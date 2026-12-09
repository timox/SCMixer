#include "Recording.h"

Recording::Recording(ApiClient *client, StateStore *store, QObject *parent)
    : QObject(parent)
    , m_client(client)
    , m_store(store)
{
    connect(store, &StateStore::recordingChanged, this, &Recording::stateChanged);
}

void Recording::setError(const QString &message)
{
    if (m_error != message) {
        m_error = message;
        emit errorChanged();
    }
}

void Recording::command(const ApiRoutes::Operation &route, const QVariantMap &body)
{
    if (!m_client->isConnected())
        return;
    setError({});
    m_client->request(
        route, this,
        [this, revision = ++m_revision,
         stopping = route.path == ApiRoutes::postRecordingStop().path](const ApiClient::Result &result) {
            if (revision != m_revision)
                return;
            setError(result.message);
            if (stopping && !result.code.isEmpty())
                emit stopFailed(result.message);
        },
        body);
}

void Recording::start(const QString &format)
{
    command(ApiRoutes::postRecordingStart(), {{"sampleFormat", format}});
}

void Recording::pause()
{
    command(ApiRoutes::postRecordingPause());
}

void Recording::resume()
{
    command(ApiRoutes::postRecordingResume());
}

void Recording::stop()
{
    command(ApiRoutes::postRecordingStop());
}
