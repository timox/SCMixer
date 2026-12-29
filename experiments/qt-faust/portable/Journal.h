#pragma once
#include <QtCore/QFileInfo>
#include <QCoreApplication>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QMutex>
#include <windows.h>
#include <functional>
inline bool syntheticTest = false;
inline QString journalPath()
{
    return QDir(qEnvironmentVariable("LOCALAPPDATA"))
        .absoluteFilePath("SCMixer/" + QCoreApplication::applicationName()
                          + (syntheticTest ? "/test.log" : "/console.log"));
}
inline QMutex journalMutex;
inline std::function<void(const QString &)> journalView;
// Only called from the control and GUI threads.
inline bool journal(QString text)
{
    QMutexLocker lock(&journalMutex);
    QFile f(journalPath());
    auto line = QString("%1 PID %2 · %3\n")
                    .arg(QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs))
                    .arg(GetCurrentProcessId())
                    .arg(text)
                    .toUtf8();
    const bool saved = QDir().mkpath(QFileInfo(f).absolutePath()) && f.open(QIODevice::Append) && f.write(line) == line.size()
        && f.flush();
    if (journalView)
        journalView((saved ? QString() : QString("[Écriture impossible] ")) + QString::fromUtf8(line.chopped(1)));
    return saved;
}
