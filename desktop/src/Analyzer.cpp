#include "Analyzer.h"

Analyzer::Analyzer(ApiClient *client, StateStore *store, QObject *parent)
    : QObject(parent)
    , m_client(client)
    , m_store(store)
{
    connect(store, &StateStore::analyzerChanged, this, &Analyzer::stateChanged);
    connect(store, &StateStore::masterSpectrumChanged, this, &Analyzer::spectrumChanged);
}

void Analyzer::start()
{
    setRunning(true);
}
void Analyzer::stop()
{
    setRunning(false);
}

void Analyzer::dismissError()
{
    m_error.clear();
    emit commandChanged();
}

void Analyzer::setRunning(bool running)
{
    if (m_pending || !m_client->isConnected())
        return;
    m_pending = true;
    m_error.clear();
    emit commandChanged();
    const auto route = running ? ApiRoutes::postAnalyzerStart() : ApiRoutes::postAnalyzerStop();
    m_client->request(route, this, [this, running](const ApiClient::Result &result) {
        m_pending = false;
        m_error = result.message;
        emit commandChanged();
        if (running && result.code.isEmpty())
            emit started();
    });
}
