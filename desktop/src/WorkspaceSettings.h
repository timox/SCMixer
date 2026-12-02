#pragma once

#include <QObject>
#include <QUrl>
#include <QVariantList>

class WorkspaceSettings : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    Q_INVOKABLE QString merge(const QUrl &location, const QVariantList &previous,
                              const QVariantList &updated) const;
};
