// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// The portable seen as a MIDI device by the other programs (midi/device.cpp). Optional: without Windows MIDI Services,
// the reason is shown and everything else plays.
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <functional>

class MidiDevice : public QObject
{
public:
    // Text to show, and whether the device is there.
    std::function<void(const QString &text, bool present)> state;
    // Port where SuperCollider sends to the device, 0 when it is gone.
    std::function<void(int port)> reachable;
    std::function<void(const QString &)> log;

    explicit MidiDevice(QObject *parent = nullptr)
        : QObject(parent)
    {
        connect(&process, &QProcess::readyReadStandardOutput, this, [this] {
            while (process.canReadLine())
                hear(QString::fromUtf8(process.readLine().trimmed()));
        });
        connect(&process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart)
                fail(tr("programme midi/midi-device absent ou bloqué"));
        });
        connect(&process, &QProcess::finished, this, [this] {
            patience.stop();
            if (again) {
                again = false;
                return start(program, name, limit);
            }
            if (wanted)
                fail(present ? tr("le périphérique s’est arrêté") : tr("arrêt inattendu"));
        });
        patience.setSingleShot(true);
        connect(&patience, &QTimer::timeout, this, [this] {
            // The console never waits for the MIDI service, neither to publish the device nor to remove it.
            if (wanted)
                fail(tr("Windows MIDI Services ne répond pas"));
            process.kill();
        });
    }
    ~MidiDevice() override
    {
        state = {};
        reachable = {};
        log = {};
        stop();
        if (!process.waitForFinished(3000)) {
            process.kill();
            process.waitForFinished(1000);
        }
    }
    void start(const QString &path, const QString &device, int wait = 20000)
    {
        program = path;
        name = device;
        limit = wait;
        // The option taken off and put back at once: the next one waits for the end of the last.
        if (process.state() != QProcess::NotRunning) {
            again = true;
            if (!patience.isActive())
                patience.start(leaving);
            return tell(tr("Périphérique MIDI « %1 » · fin du précédent…").arg(name), false);
        }
        wanted = true;
        present = false;
        port = 0;
        tell(tr("Périphérique MIDI « %1 » · vérification de Windows MIDI Services…").arg(name), false);
        process.start(program, {name});
        patience.start(wait);
    }
    void stop()
    {
        wanted = present = again = false;
        patience.stop();
        if (process.state() != QProcess::NotRunning)
            patience.start(leaving);
        if (reachable)
            reachable(0);
        // The program removes its device at the end of its input.
        process.closeWriteChannel();
        tell({}, false);
    }
    // Port of SuperCollider, 0 when the sound is stopped: the device stays, and says nothing.
    void aim(int language)
    {
        aimed = language;
        if (present)
            process.write("target " + QByteArray::number(language) + "\n");
    }
    bool running() const { return present; }
    int sendPort() const { return present ? port : 0; }

private:
    // Time given to the program to remove its device.
    static constexpr int leaving = 3000;
    QProcess process;
    QTimer patience;
    QString program, name;
    bool wanted = false, present = false, again = false;
    int port = 0, aimed = 0, limit = 0;

    QString shown() const { return tr("Périphérique MIDI « %1 » visible par les autres logiciels").arg(name); }
    void tell(const QString &text, bool there)
    {
        if (state)
            state(text, there);
    }
    void fail(const QString &why)
    {
        wanted = present = false;
        patience.stop();
        if (reachable)
            reachable(0);
        tell(tr("Pas de périphérique MIDI « %1 » · %2. Les entrées et les sorties choisies fonctionnent.")
                 .arg(name, why),
             false);
    }
    void hear(const QString &line)
    {
        if (log)
            log(line);
        if (!wanted)
            return;
        if (line.startsWith("port "))
            port = line.mid(5).toInt();
        else if (line == "ready") {
            patience.stop();
            present = true;
            aim(aimed);
            tell(shown(), true);
            if (reachable)
                reachable(port);
        } else if (line == "dropped" && present) {
            tell(shown() + tr(" · Windows MIDI Services refuse les retours"), true);
        } else if (line == "recovered" && present) {
            tell(shown(), true);
        } else if (line.startsWith("absent ")) {
            const auto why = line.mid(7);
            fail(why == "service"     ? tr("Windows MIDI Services absent. Mettez Windows 11 à jour")
                     : why == "state" ? tr("le service MIDI de Windows est bloqué. Redémarrez l’ordinateur")
                     : why == "transport"
                     ? tr("cette version de Windows MIDI Services ne crée pas de périphérique virtuel")
                     : why == "device" ? tr("Windows MIDI Services a refusé le périphérique")
                                       : tr("Windows MIDI Services a répondu : %1").arg(why));
        }
    }
};
