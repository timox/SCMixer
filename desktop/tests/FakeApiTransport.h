#pragma once
#include "EventChannel.h"
#include "HttpTransport.h"
#include <utility>

// Faux transport : garde les requêtes ; le test décide quand et comment chacune répond.
class FakeTransport : public HttpTransport
{
public:
    struct Request
    {
        QString method;
        QUrl url;
        QByteArray body;
        Callback done;
    };
    QList<Request> requests;
    void send(const QString &method, const QUrl &url, const QByteArray &body, Callback done) override
    {
        requests.append({method, url, body, std::move(done)});
    }
    void reply(int index, int status, const QByteArray &body)
    {
        HttpReply r;
        r.status = status;
        r.body = body;
        const auto done = requests.at(index).done;
        done(r);
    }
};

class FakeChannel : public EventChannel
{
public:
    using EventChannel::EventChannel;
    QList<QUrl> opened;
    void open(const QUrl &url) override { opened.append(url); }
};
