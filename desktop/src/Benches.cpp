#include "Benches.h"
#include <utility>

Benches::Benches(ApiClient *client, StateStore *store, QObject *parent)
    : QObject(parent)
    , m_client(client)
    , m_store(store)
{
    connect(client, &ApiClient::connectedChanged, this, &Benches::syncAvailability);
    connect(store, &StateStore::engineChanged, this, &Benches::syncAvailability);
    syncAvailability();
}

void Benches::syncAvailability()
{
    const bool available = m_client->isConnected() && m_store->engine().value("status") == "running";
    if (available == m_available)
        return;
    m_available = available;
    ++m_generation;
    m_eq.clear();
    m_compressor.clear();
    m_edits.clear();
    m_error.clear();
    m_eqBusy = m_stopPending = m_measuring = false;
    emit changed();
    if (available)
        refresh();
}

void Benches::dismissError()
{
    if (!m_error.isEmpty()) {
        m_error.clear();
        emit changed();
    }
}

void Benches::runCompressor()
{
    if (!m_available || m_measuring)
        return;
    m_measuring = true;
    m_error.clear();
    emit changed();
    m_client->request(ApiRoutes::postBenchesCompressorRun(), this, [this, gen = m_generation](const auto &result) {
        if (gen != m_generation)
            return;
        m_measuring = false;
        if (result.code.isEmpty())
            m_compressor = result.body.toMap();
        else
            m_error = result.message;
        emit changed();
    });
}

void Benches::refresh()
{
    if (m_available && !m_eqBusy)
        sendEq(ApiRoutes::getBenchesEq());
}

void Benches::startEq()
{
    if (!m_available || m_eqBusy || m_eq.value("running").toBool())
        return;
    const auto fields = m_store->parameters().value("bench").toMap().value("eq").toMap().value("fields").toList();
    QVariantMap parameters;
    QVariant method;
    for (const auto &entry : fields) {
        const auto field = entry.toMap();
        const auto key = field.value("key").toString();
        if (key == "method")
            method = field.value("default");
        else
            parameters.insert(key, field.value("default"));
    }
    if (method.isValid() && !parameters.isEmpty())
        sendEq(ApiRoutes::postBenchesEqStart(), {{"method", method}, {"parameters", parameters}});
}

void Benches::stopEq()
{
    if (!m_available || !m_eq.value("running").toBool())
        return;
    m_edits.clear();
    if (m_eqBusy)
        m_stopPending = true;
    else
        sendEq(ApiRoutes::postBenchesEqStop());
}

void Benches::setEq(const QString &key, const QVariant &value)
{
    if (!m_available || m_stopPending || !m_eq.value("running").toBool())
        return;
    m_edits.insert(key, value);
    if (!m_eqBusy)
        sendChanges();
}

void Benches::sendChanges()
{
    QVariantMap parameters = m_eq.value("parameters").toMap();
    QVariant method = m_eq.value("method");
    const auto edits = std::exchange(m_edits, {});
    for (auto it = edits.begin(); it != edits.end(); ++it) {
        if (it.key() == "method")
            method = it.value();
        else
            parameters.insert(it.key(), it.value());
    }
    sendEq(ApiRoutes::putBenchesEq(), {{"method", method}, {"parameters", parameters}});
}

void Benches::sendEq(const ApiRoutes::Operation &route, const QVariantMap &body)
{
    m_eqBusy = true;
    dismissError();
    m_client->request(
        route, this,
        [this, gen = m_generation](const auto &result) {
            if (gen != m_generation)
                return;
            m_eqBusy = false;
            if (result.code.isEmpty())
                m_eq = result.body.toMap();
            else
                m_error = result.message;
            if (std::exchange(m_stopPending, false) && m_eq.value("running").toBool())
                stopEq();
            else if (!m_edits.isEmpty() && m_eq.value("running").toBool())
                sendChanges();
            else
                m_edits.clear();
            emit changed();
        },
        body);
}
