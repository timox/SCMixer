#include "EventChannel.h"

#include <QWebSocket>

WebSocketChannel::WebSocketChannel(QObject *parent)
    : EventChannel(parent)
    , m_socket(new QWebSocket(QString(), QWebSocketProtocol::VersionLatest, this))
{
    connect(m_socket, &QWebSocket::connected, this, &EventChannel::connected);
    connect(m_socket, &QWebSocket::disconnected, this, &EventChannel::disconnected);
    connect(m_socket, &QWebSocket::errorOccurred, this, [this] {
        emit failed(tr("Échec du canal WebSocket : %1").arg(m_socket->errorString()));
        if (m_socket->state() != QAbstractSocket::UnconnectedState)
            m_socket->abort();
    });
    connect(m_socket, &QWebSocket::textMessageReceived, this, &EventChannel::textReceived);
}

void WebSocketChannel::open(const QUrl &url)
{
    if (m_socket->state() != QAbstractSocket::UnconnectedState) {
        emit failed(tr("Le canal précédent n’est pas encore fermé."));
        return;
    }
    m_socket->open(url);
}
