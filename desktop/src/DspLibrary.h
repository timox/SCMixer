#pragma once

#include "ApiDocument.h"

class DspLibrary : public QObject {
    Q_OBJECT
public:
    explicit DspLibrary(ApiClient *client, QObject *parent = nullptr) : QObject(parent), m_client(client) {}
    Q_INVOKABLE QObject *graph(const QString &name, QObject *owner) {
        if (!owner || name.isEmpty()) return nullptr;
        return new ApiDocument(m_client, ApiRoutes::getSynthdefsByNameGraph(name), owner);
    }
private:
    ApiClient *m_client;
};
