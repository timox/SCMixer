#pragma once

#include <QObject>
#include <QVariantMap>
#include "StateStore.h"

class GlobalActions : public QObject {
    Q_OBJECT
public:
    explicit GlobalActions(StateStore *store, QObject *parent = nullptr) : QObject(parent), m_store(store) {}

    Q_INVOKABLE void panic() {
        const auto engine = m_store->engine();
        if (engine.value("status") == "running")
            emit postRequested("/api/processing/panic", {{"enabled", !engine.value("panic").toBool()}});
    }
    Q_INVOKABLE void stopRecording() {
        const auto state = m_store->recording().value("state").toString();
        if (state == "recording" || state == "paused")
            emit postRequested("/api/recording/stop", {});
    }
    Q_INVOKABLE void pauseRecording() {
        if (m_store->recording().value("state") == "recording")
            emit postRequested("/api/recording/pause", {});
    }

signals:
    void postRequested(const QString &path, const QVariantMap &body);

private:
    StateStore *m_store;
};
