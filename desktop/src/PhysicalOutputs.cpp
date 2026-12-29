#include "PhysicalOutputs.h"

PhysicalOutputs::PhysicalOutputs(ApiClient *client, QObject *parent)
    : QObject(parent)
    , m_client(client)
{
    connect(client, &ApiClient::connectedChanged, this, [this] {
        if (m_client->isConnected())
            return refresh();
        ++m_read;
        m_pairs.clear();
        m_channels.clear();
        m_driverName.clear();
        emit changed();
    });
}

void PhysicalOutputs::setError(const QString &message)
{
    if (m_error == message)
        return;
    m_error = message;
    emit changed();
}

void PhysicalOutputs::refresh()
{
    if (!m_client->isConnected())
        return;
    const auto read = ++m_read;
    if (!m_channels.isEmpty()) {
        m_channels.clear();
        emit changed();
    }
    m_client->request(ApiRoutes::getOutputsPhysical(), this, [this, read](const auto &result) {
        if (read != m_read)
            return;
        if (!result.code.isEmpty()) {
            m_pairs.clear();
            m_driverName.clear();
            m_error = result.message;
            emit changed();
            return;
        }
        const QVariantMap body = result.body.toMap();
        m_pairs = body.value(QStringLiteral("pairs")).toList();
        m_channels = body.value(QStringLiteral("channels")).toList();
        m_driverName = body.value(QStringLiteral("driverName")).toString();
        m_error.clear();
        emit changed();
    });
}

void PhysicalOutputs::choose(const QString &output, const QString &endpointId)
{
    setError({});
    m_client->request(
        ApiRoutes::putOutputsByOutputDestination(output), this,
        [this](const auto &result) {
            if (!result.code.isEmpty())
                setError(result.message);
        },
        {{QStringLiteral("endpointId"), endpointId.isEmpty() ? QVariant::fromValue(nullptr) : QVariant(endpointId)}});
}

void PhysicalOutputs::chooseAsio(const QString &output, int firstChannel)
{
    setError({});
    m_client->request(ApiRoutes::putOutputsByOutputChannels(output), this,
                      [this](const auto &result) {
                          if (!result.code.isEmpty())
                              setError(result.message);
                      },
                      {{QStringLiteral("firstChannel"), firstChannel}});
}
