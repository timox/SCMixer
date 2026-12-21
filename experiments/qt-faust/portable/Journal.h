#pragma once
#include <QtCore/QFileInfo>
#include <QCoreApplication>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QMutex>
#include <windows.h>
inline bool syntheticTest = false;
inline QString journalPath()
{
    return QDir(qEnvironmentVariable("LOCALAPPDATA"))
        .absoluteFilePath("SCMixer/" + QCoreApplication::applicationName()
                          + (syntheticTest ? "/test.log" : "/console.log"));
}
// Only called from the control and GUI threads.
inline bool journal(QString text)
{
    static QMutex mutex;
    QMutexLocker lock(&mutex);
    QFile f(journalPath());
    auto line = QString("%1 PID %2 · %3\n")
                    .arg(QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs))
                    .arg(GetCurrentProcessId())
                    .arg(text)
                    .toUtf8();
    return QDir().mkpath(QFileInfo(f).absolutePath()) && f.open(QIODevice::Append) && f.write(line) == line.size()
        && f.flush();
}
