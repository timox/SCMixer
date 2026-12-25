// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// SuperCollider as the engine of a portable: starts sclang on scengine/player.scd, which plays the graph in scsynth and
// answers to MIDI and OSC. The two processes talk in OSC on the loopback interface, by index of the value in the graph.
#include <QDir>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QHostAddress>
#include <QList>
#include <QObject>
#include <QProcess>
#include <QSaveFile>
#include <QStringList>
#include <QTimer>
#include <QUdpSocket>
#include <QVariant>
#include <QtEndian>
#include <cstring>
#include <functional>
#include <vector>

class ScEngine : public QObject
{
public:
    struct Setup
    {
        // Program sclang, folder of player.scd (which holds the model when `plan` is empty), class library to use alone
        // (every one known to sclang when it is empty), folder of the console's own files.
        QString language, script, plan, device, classes, state;
        int buffer = 0;
        // Physical channel of each logical one, 0 when it is not used.
        QList<int> inputs, outputs;
    };
    std::function<void(int buffer)> ready;
    // The engine is stopped after this call: `error` is empty for a stop that was asked for.
    std::function<void(const QString &error)> ended;
    std::function<void(int index, float value)> changed;
    std::function<void(int rank, const std::vector<double> &values)> measured;
    std::function<void(const QStringList &inputs, const QStringList &outputs)> ports;
    std::function<void(const QString &type, int channel, int number)> seen;
    std::function<void(const QString &text)> notice, log;
    // Ports that could not be opened, after each choice: empty when all of them are.
    std::function<void(const QString &ports)> opening;
    // Reader of a lane that is an audio file: position and length in seconds, or why the file was refused.
    std::function<void(int lane, double position, double duration, bool playing)> read;
    std::function<void(int lane, const QString &why)> unread;
    // An output of the list was opened, or another program holds it.
    std::function<void(int output, bool done)> opened;

    explicit ScEngine(QObject *parent = nullptr)
        : QObject(parent)
    {
        connect(&socket, &QUdpSocket::readyRead, this, [this] { receive(); });
        process.setProcessChannelMode(QProcess::MergedChannels);
        connect(&process, &QProcess::readyRead, this, [this] {
            while (process.canReadLine())
                hear(QString::fromUtf8(process.readLine().trimmed()));
        });
        connect(&process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart)
                finish(tr("SuperCollider n’a pas démarré · %1").arg(process.errorString()));
        });
        connect(&process, &QProcess::finished, this, [this](int code) {
            finish(stopping ? QString() : failure.isEmpty() ? tr("SuperCollider s’est arrêté (code %1).").arg(code) : failure);
        });
        deadline.setSingleShot(true);
        connect(&deadline, &QTimer::timeout, this, [this] {
            if (!stopping && failure.isEmpty())
                return abandon(tr("SuperCollider ne répond pas après %1 s.").arg(deadline.interval() / 1000));
            process.kill();
        });
    }
    ~ScEngine() override
    {
        ended = {};
        log = {};
        if (process.state() == QProcess::NotRunning)
            return;
        // The language stops the server before it leaves: killed at once, it would leave the driver open.
        stop();
        if (!process.waitForFinished(4000)) {
            process.kill();
            process.waitForFinished(1000);
        }
    }
    bool running() const { return live; }
    bool active() const { return process.state() != QProcess::NotRunning; }
    // Port of the language, 0 when it does not run.
    int port() const { return live ? language : 0; }
    qint64 pid() const { return process.processId(); }
    void start(const Setup &setup)
    {
        if (active())
            return;
        failure.clear();
        wanted = setup.device;
        stopping = live = false;
        queue.clear();
        waiting = false;
        socket.close();
        // Only this computer can reach the console.
        if (!socket.bind(QHostAddress::LocalHost, 0))
            return finish(tr("Port local indisponible · %1").arg(socket.errorString()));
        // A free port for scsynth, asked to the system.
        QUdpSocket probe;
        probe.bind(QHostAddress::LocalHost, 0);
        const auto server = probe.localPort();
        probe.close();
        auto list = [](const QList<int> &channels) {
            QStringList text;
            for (const int channel : channels)
                text << QString::number(channel);
            return text.join(',');
        };
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert("SCMIXER_UI_PORT", QString::number(socket.localPort()));
        env.insert("SCMIXER_PLAN", QDir::fromNativeSeparators(setup.plan));
        env.insert("SCMIXER_DEVICE", setup.device);
        env.insert("SCMIXER_BUFFER", QString::number(setup.buffer));
        env.insert("SCMIXER_INPUTS", list(setup.inputs));
        env.insert("SCMIXER_OUTPUTS", list(setup.outputs));
        env.insert("SCMIXER_PORT", QString::number(server));
        process.setProcessEnvironment(env);
        QStringList arguments{"-D"};
        // The classes embedded with the console, and nothing of an installation of SuperCollider.
        if (!setup.classes.isEmpty()) {
            QSaveFile config(setup.state + "/sclang.yaml");
            const auto quoted = QDir::fromNativeSeparators(setup.classes).replace("'", "''");
            const auto text = QString("includePaths:\n    - '%1'\nexcludePaths:\n    []\npostInlineWarnings: false\n"
                                      "excludeDefaultPaths: true\n").arg(quoted);
            if (!QDir().mkpath(setup.state) || !config.open(QIODevice::WriteOnly) || config.write(text.toUtf8()) < 0
                || !config.commit())
                return finish(tr("Configuration de SuperCollider non enregistrée · %1").arg(config.errorString()));
            arguments << "-l" << QFileInfo(config.fileName()).absoluteFilePath();
        }
        arguments << QFileInfo(setup.script + "/player.scd").absoluteFilePath();
        if (QFileInfo(setup.language).isAbsolute())
            process.setWorkingDirectory(QFileInfo(setup.language).absolutePath());
        process.start(setup.language, arguments);
        deadline.start(45000);
    }
    void stop()
    {
        if (!active())
            return;
        stopping = true;
        live = false;
        queue.clear();
        if (language)
            send("/mx/quit");
        deadline.start(language ? 5000 : 1);
    }
    // A move of a control, at once.
    void set(int index, float value) { set({{index, value}}); }
    void set(const QList<std::pair<int, float>> &values)
    {
        for (qsizetype from = 0; live && from < values.size(); from += 100) {
            QVariantList arguments;
            for (const auto &[index, value] : values.mid(from, 100))
                arguments << index << value;
            send("/mx/set", arguments);
        }
    }
    void send(const QByteArray &path, const QVariantList &arguments = {})
    {
        if (language)
            socket.writeDatagram(encode(path, arguments), QHostAddress::LocalHost, language);
    }
    // One of many messages: sent by groups, each one after the answer to the former, so that none is lost.
    void add(const QByteArray &path, const QVariantList &arguments = {})
    {
        queue.append(encode(path, arguments));
        if (!waiting)
            QMetaObject::invokeMethod(this, [this] { flush(); }, Qt::QueuedConnection);
    }

    static QByteArray encode(const QByteArray &path, const QVariantList &arguments)
    {
        auto padded = [](QByteArray text) { return text.append(4 - text.size() % 4, '\0'); };
        QByteArray types = ",", data;
        for (const auto &argument : arguments) {
            char word[4];
            if (argument.typeId() == QMetaType::Int || argument.typeId() == QMetaType::Bool) {
                types += 'i';
                qToBigEndian<qint32>(argument.toInt(), word);
                data.append(word, 4);
            } else if (argument.typeId() == QMetaType::QString) {
                types += 's';
                data += padded(argument.toString().toUtf8());
            } else {
                types += 'f';
                qToBigEndian<float>(argument.toFloat(), word);
                data.append(word, 4);
            }
        }
        return padded(path) + padded(types) + data;
    }
    // Address and arguments of a message; false when it is cut or holds an unknown type.
    static bool decode(const QByteArray &bytes, QByteArray &path, QVariantList &arguments)
    {
        qsizetype at = 0;
        auto text = [&](QByteArray &into) {
            const auto end = bytes.indexOf('\0', at);
            if (end < 0)
                return false;
            into = bytes.mid(at, end - at);
            at = (end / 4 + 1) * 4;
            return true;
        };
        QByteArray types;
        if (!text(path) || !text(types) || !types.startsWith(','))
            return false;
        for (const char type : types.mid(1)) {
            const auto *word = bytes.constData() + at;
            const bool wide = type == 'd';
            if (type == 's') {
                QByteArray value;
                if (!text(value))
                    return false;
                arguments << QString::fromUtf8(value);
                continue;
            }
            if ((type != 'i' && type != 'f' && !wide) || at + (wide ? 8 : 4) > bytes.size())
                return false;
            if (type == 'i')
                arguments << qFromBigEndian<qint32>(word);
            else if (wide)
                arguments << qFromBigEndian<double>(word);
            else
                arguments << qFromBigEndian<float>(word);
            at += wide ? 8 : 4;
        }
        return true;
    }

private:
    QProcess process;
    QUdpSocket socket;
    QTimer deadline;
    QString failure, wanted;
    QList<QByteArray> queue;
    // Port of the language, 0 until it answered.
    quint16 language = 0;
    bool live = false, stopping = false, waiting = false;
    int group = 0;

    void finish(const QString &error)
    {
        deadline.stop();
        live = false;
        language = 0;
        queue.clear();
        socket.close();
        if (ended)
            ended(error);
    }
    // The language closes the server, then leaves: killed first, it would leave the driver open.
    void abandon(const QString &why)
    {
        failure = why;
        live = false;
        if (language)
            send("/mx/quit");
        deadline.start(language ? 5000 : 1);
    }
    // The server says some things to its output only.
    void hear(const QString &line)
    {
        if (line.isEmpty())
            return;
        if (log)
            log(line);
        if (stopping || !failure.isEmpty())
            return;
        // Without the device asked for, the server would open the default one: another output, another level.
        if (line.contains("matching device NOT found"))
            abandon(tr("Périphérique audio introuvable pour SuperCollider · %1").arg(wanted));
        // « MIDI: device 2 5 … », then « MIDI: cannot open device 2 5 … » when another program holds it: the language goes
        // on without telling the player. The first number is the rank in the list of outputs.
        else if (line.startsWith("MIDI: device ") && opened)
            opened(line.section(' ', 2, 2).toInt(), true);
        else if (line.startsWith("MIDI: cannot open device ") && opened)
            opened(line.section(' ', 4, 4).toInt(), false);
        else if (line.contains("exited with exit code"))
            abandon(live ? tr("Le serveur audio s’est arrêté.") : tr("SuperCollider n’a pas ouvert le périphérique audio."));
    }
    void flush()
    {
        if (waiting || queue.isEmpty() || !language)
            return;
        for (int n = 0; n < 16 && !queue.isEmpty(); ++n)
            socket.writeDatagram(queue.takeFirst(), QHostAddress::LocalHost, language);
        waiting = true;
        send("/mx/sync", {++group});
    }
    void receive()
    {
        while (socket.hasPendingDatagrams()) {
            QByteArray bytes(int(socket.pendingDatagramSize()), Qt::Uninitialized);
            QHostAddress from;
            quint16 port = 0;
            socket.readDatagram(bytes.data(), bytes.size(), &from, &port);
            QByteArray path;
            QVariantList a;
            if (!decode(bytes, path, a))
                continue;
            // The first message gives the port of the language; it is the only one read from it then on.
            if (path == "/mx/hello" && !language) {
                language = port;
                continue;
            }
            if (path == "/mx/ready" && port == language) {
                if (stopping || !failure.isEmpty())
                    continue;
                live = true;
                deadline.stop();
                if (ready)
                    ready(a.value(2).toInt());
                continue;
            }
            if (port != language)
                continue;
            if (path == "/mx/fail" && failure.isEmpty()) {
                failure = a.value(0).toString();
                live = false;
                deadline.start(5000);
            }
            if (path == "/mx/changed" && changed)
                changed(a.value(0).toInt(), a.value(1).toFloat());
            else if (path == "/mx/frame" && measured && a.size() > 1) {
                std::vector<double> values;
                for (qsizetype i = 1; i < a.size(); ++i)
                    values.push_back(a[i].toDouble());
                measured(a[0].toInt(), values);
            } else if (path == "/mx/synced" && a.value(0).toInt() == group) {
                waiting = false;
                flush();
            } else if (path == "/mx/midi/devices" && ports) {
                QStringList names;
                for (qsizetype i = 1; i < a.size(); ++i)
                    names << a[i].toString();
                ports(names.mid(0, a[0].toInt()), names.mid(a[0].toInt()));
            } else if (path == "/mx/midi/seen" && seen)
                seen(a.value(0).toString(), a.value(1).toInt(), a.value(2).toInt());
            else if (path == "/mx/file/state" && read)
                read(a.value(0).toInt(), a.value(1).toDouble(), a.value(2).toDouble(), a.value(3).toInt() != 0);
            else if (path == "/mx/file/error" && unread)
                unread(a.value(0).toInt(), a.value(1).toString());
            else if (path == "/mx/midi/state" && opening)
                opening(a.value(0).toString());
            else if (path == "/mx/notice" && notice)
                notice(a.value(0).toString());
        }
    }
};
