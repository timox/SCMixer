#include "TimoxVasioClient.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QMap>
#include <QRegularExpression>
#include <QSet>

namespace {
// Versions du contrat api-v1.json acceptées (enum apiVersion de definitions.state).
const QStringList kApiVersions{QStringLiteral("2.0")};
} // namespace

TimoxVasioClient::TimoxVasioClient(HttpTransport *transport, QObject *parent)
    : QObject(parent)
    , m_transport(transport)
{ }

void TimoxVasioClient::fail(const QString &message)
{
    m_inputs.clear();
    m_outputs.clear();
    m_error = message;
    emit changed();
}

void TimoxVasioClient::refresh(const QString &apiUrl, int processId)
{
    QUrl url(apiUrl);
    url.setPath(QStringLiteral("/api/v1/state"));
    m_transport->send(QStringLiteral("GET"), url, QByteArray(), [this, url, processId](const HttpReply &reply) {
        if (reply.status == 0) {
            fail(QStringLiteral("TimoxVasio injoignable (%1) : %2").arg(url.toString(), reply.networkError));
            return;
        }
        if (reply.status >= 400) {
            fail(QStringLiteral("TimoxVasio a répondu %1.").arg(reply.status));
            return;
        }
        applyState(QJsonDocument::fromJson(reply.body).object(), processId);
    });
}

void TimoxVasioClient::refreshFromEngine(const QUrl &engineUrl)
{
    QUrl url(engineUrl);
    url.setPath(QStringLiteral("/api/routing"));
    m_transport->send(QStringLiteral("GET"), url, QByteArray(), [this](const HttpReply &reply) {
        const QJsonObject body = QJsonDocument::fromJson(reply.body).object();
        if (reply.status == 0) {
            fail(QStringLiteral("Moteur SCMixer injoignable : %1").arg(reply.networkError));
            return;
        }
        if (reply.status >= 400) {
            fail(body.value(QStringLiteral("error"))
                     .toObject()
                     .value(QStringLiteral("message"))
                     .toString(QStringLiteral("Routage indisponible (%1).").arg(reply.status)));
            return;
        }
        applyState(body.value(QStringLiteral("state")).toObject(), body.value(QStringLiteral("processId")).toInt());
    });
}

void TimoxVasioClient::applyState(const QJsonObject &state, int processId)
{
    const QString version = state.value(QStringLiteral("apiVersion")).toString();
    if (!kApiVersions.contains(version)) {
        fail(QStringLiteral("Version d'API TimoxVasio non prise en charge : %1.").arg(version));
        return;
    }
    QString scsynthPid, scsynthStart;
    QMap<QString, QString> processStarts;
    for (const QJsonValue &driver : state.value(QStringLiteral("virtualDrivers")).toArray()) {
        if (driver.toObject().value(QStringLiteral("id")).toString() != QStringLiteral("TimoxVasio"))
            continue;
        for (const QJsonValue &clientValue : driver.toObject().value(QStringLiteral("clients")).toArray()) {
            const QJsonObject client = clientValue.toObject();
            const int pid = client.value(QStringLiteral("pid")).toInt();
            const QString start = client.value(QStringLiteral("processStart")).toString();
            processStarts.insert(QString::number(pid), start);
            if (client.value(QStringLiteral("processName"))
                        .toString()
                        .compare(QStringLiteral("scsynth.exe"), Qt::CaseInsensitive)
                    != 0
                || (processId && pid != processId) || start.isEmpty())
                continue;
            if (!scsynthPid.isEmpty()) {
                fail(QStringLiteral("Plusieurs processus scsynth : préciser le PID de SCMixer."));
                return;
            }
            scsynthPid = QString::number(pid);
            scsynthStart = start;
        }
    }
    const QString owner = scsynthPid.isEmpty()
        ? QStringLiteral("(?!)")
        : QStringLiteral("%1(?:@%2)?").arg(scsynthPid, QRegularExpression::escape(scsynthStart));
    const QRegularExpression endpoint(QStringLiteral("^virtual:TimoxVasio:%1:(input|output):(\\d+)$").arg(owner));
    const QRegularExpression scsynthOutput(QStringLiteral("^virtual:TimoxVasio:%1:output:\\d+$").arg(owner));
    const QRegularExpression scsynthInput(QStringLiteral("^virtual:TimoxVasio:%1:input:\\d+$").arg(owner));
    const QRegularExpression storedPort(QStringLiteral("^virtual:TimoxVasio:(\\d+)@(\\d+):(input|output):(\\d+)$"));
    const auto liveEndpoint = [&](const QString &id) {
        const auto match = storedPort.match(id);
        if (!match.hasMatch() || processStarts.value(match.captured(1)) != match.captured(2))
            return id;
        return QStringLiteral("virtual:TimoxVasio:%1:%2:%3")
            .arg(match.captured(1), match.captured(3), match.captured(4));
    };
    QMap<int, QVariantList> feeds;
    QMap<int, QVariantList> destinations;
    QSet<QString> activeRoutes;
    for (const QJsonValue &v : state.value(QStringLiteral("routes")).toArray()) {
        const QJsonObject route = v.toObject();
        const QString from = route.value(QStringLiteral("sourceEndpointId")).toString();
        const QString to = route.value(QStringLiteral("destinationEndpointId")).toString();
        if (endpoint.match(to).hasMatch() || endpoint.match(from).hasMatch())
            activeRoutes.insert(liveEndpoint(from) + QChar(0x1f) + liveEndpoint(to));
    }
    const QJsonArray configuredRoutes = state.value(QStringLiteral("configuredRoutes")).toArray();
    const QJsonArray routes = configuredRoutes.isEmpty() && !state.contains(QStringLiteral("configuredRoutes"))
        ? state.value(QStringLiteral("routes")).toArray()
        : configuredRoutes;
    for (const QJsonValue &v : routes) {
        const QJsonObject route = v.toObject();
        const QString from = route.value(QStringLiteral("sourceEndpointId")).toString();
        const QString to = route.value(QStringLiteral("destinationEndpointId")).toString();
        const QVariantMap info{{QStringLiteral("gainDb"), route.value(QStringLiteral("gainDb")).toDouble()},
                               {QStringLiteral("mute"), route.value(QStringLiteral("mute")).toBool()}};
        if (const auto m = endpoint.match(to);
            m.hasMatch() && m.captured(1) == QStringLiteral("input") && !scsynthOutput.match(from).hasMatch()) {
            QVariantMap entry = info;
            entry.insert(QStringLiteral("endpointId"), from);
            entry.insert(QStringLiteral("active"),
                         activeRoutes.contains(liveEndpoint(from) + QChar(0x1f) + liveEndpoint(to)));
            feeds[m.captured(2).toInt()].append(entry);
        }
        if (const auto m = endpoint.match(from);
            m.hasMatch() && m.captured(1) == QStringLiteral("output") && !scsynthInput.match(to).hasMatch()) {
            QVariantMap entry = info;
            entry.insert(QStringLiteral("endpointId"), to);
            entry.insert(QStringLiteral("active"),
                         activeRoutes.contains(liveEndpoint(from) + QChar(0x1f) + liveEndpoint(to)));
            destinations[m.captured(2).toInt()].append(entry);
        }
    }
    m_inputs.clear();
    for (auto it = feeds.cbegin(); it != feeds.cend(); ++it)
        m_inputs.append(QVariantMap{{QStringLiteral("channel"), it.key()}, {QStringLiteral("sources"), it.value()}});
    m_outputs.clear();
    for (int channel = 1; channel <= OutputChannels; ++channel)
        m_outputs.append(QVariantMap{{QStringLiteral("channel"), channel},
                                     {QStringLiteral("destinations"), destinations.value(channel)}});
    m_error.clear();
    emit changed();
}
