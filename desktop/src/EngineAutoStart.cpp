#include "EngineAutoStart.h"

#include <QPointer>

EngineAutoStart::EngineAutoStart(Starter start, QObject *parent)
    : QObject(parent)
    , m_start(std::move(start))
{ }

void EngineAutoStart::observe(const QString &status)
{
    if (m_decided || status.isEmpty())
        return;
    m_decided = true;
    if (status != QLatin1String("stopped"))
        return;
    QPointer<EngineAutoStart> self(this);
    m_start([self](const QString &error) {
        if (self && !error.isEmpty())
            emit self->failed(error);
    });
}
