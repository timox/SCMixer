// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "MixerSurface.h"
#include "ScEngine.h" // shared OSC packet codec
#include "MidiDevice.h"
#include <QUdpSocket>
#include <QNetworkDatagram>
#include <QHostInfo>
#include <QElapsedTimer>
#include <QCoreApplication>
#include <QEventLoop>
#include <mmsystem.h>

namespace Mixer {
// Controller I/O on the UI thread; the graph's atomic values are the audio controls.
class FaustControls : public QObject
{
    ControlPanel &panel;
    std::function<std::atomic<float> *(const QString &)> bind;
    std::function<void()> edited;
    QUdpSocket osc, virtualPort;
    MidiDevice device;
    QList<HMIDIIN> in;
    QList<HMIDIOUT> out;
    QHash<QString, float> published;
    QJsonObject configured;
    QHostAddress reply;
    quint16 replyPort = 0;
    bool receiving = false, presented = false, learning = false, receivingMidi = false;
    QString program, name;
    bool on(const char *kind) const { return panel.state()["engines"].toArray().contains(QLatin1String(kind)); }
    static double unit(const Binding &b, float value)
    {
        if (b.toggle)
            return std::abs(value - b.audio(1)) < std::abs(value - b.audio(0)) ? 1 : 0;
        double low = 0, high = 1;
        const bool ascending = b.audio(1) >= b.audio(0);
        for (int i = 0; i < 24; ++i) {
            double mid = (low + high) / 2;
            if ((b.audio(mid) < value) == ascending) low = mid; else high = mid;
        }
        return (low + high) / 2;
    }
    void move(const Binding &b, double amount)
    {
        if (auto *v = bind(b.key); v && std::isfinite(amount)) {
            *v = b.audio(std::clamp(amount, 0., 1.));
            b.refresh();
            edited();
        }
    }
    void midi(DWORD msg)
    {
        const int status = msg & 255, first = (msg >> 8) & 127, second = (msg >> 16) & 127;
        const int channel = (status & 15) + 1, code = status >> 4;
        const QString type = code == 11 ? "cc" : code == 8 || code == 9 ? "note" : code == 14 ? "bend" : "";
        if (type.isEmpty()) return;
        const int number = code == 14 ? 0 : first;
        const double amount = code == 8 ? 0 : code == 14 ? ((second << 7) + first) / 16383. : second / 127.;
        if (learning) { panel.learned(type, channel, number); return; }
        receivingMidi = true;
        const auto &map = panel.controls();
        for (const auto &b : map.bindings()) {
            auto link = map.at(b.name).midi;
            if (link.type != type || link.channel != channel || link.number != number) continue;
            auto *v = bind(b.key);
            if (!v) continue;
            if (link.mode == "toggle") { if (amount > 0) move(b, unit(b, *v) >= .5 ? 0 : 1); }
            else if (link.mode == "momentary") move(b, amount > 0 ? 1 : 0);
            else if (link.mode == "relative") {
                int n = qRound(amount * 127);
                move(b, unit(b, *v) + (n < 64 ? n : n - 128) / 128.);
            } else move(b, amount);
        }
        receivingMidi = false;
    }
    static void CALLBACK midiInput(HMIDIIN, UINT kind, DWORD_PTR context, DWORD_PTR message, DWORD_PTR)
    {
        if (kind != MIM_DATA) return;
        auto *self = reinterpret_cast<FaustControls *>(context);
        QMetaObject::invokeMethod(self, [self, message] { self->midi(DWORD(message)); }, Qt::QueuedConnection);
    }
    void closeMidi()
    {
        for (auto h : in) { midiInStop(h); midiInReset(h); midiInClose(h); }
        for (auto h : out) { midiOutReset(h); midiOutClose(h); }
        in.clear(); out.clear();
    }
    void openMidi()
    {
        closeMidi();
        QStringList inputs, outputs, missing;
        for (UINT i = 0; i < midiInGetNumDevs(); ++i) {
            MIDIINCAPSW cap{};
            if (midiInGetDevCapsW(i, &cap, sizeof cap)) continue;
            QString n = QString::fromWCharArray(cap.szPname); inputs << n;
            if (!panel.state()["inputs"].toArray().contains(n)) continue;
            HMIDIIN h{};
            if (midiInOpen(&h, i, reinterpret_cast<DWORD_PTR>(&midiInput), reinterpret_cast<DWORD_PTR>(this), CALLBACK_FUNCTION)) {
                missing << n; continue;
            }
            if (midiInStart(h)) { midiInClose(h); missing << n; } else in << h;
        }
        for (UINT i = 0; i < midiOutGetNumDevs(); ++i) {
            MIDIOUTCAPSW cap{};
            if (midiOutGetDevCapsW(i, &cap, sizeof cap)) continue;
            QString n = QString::fromWCharArray(cap.szPname); outputs << n;
            if (!panel.state()["outputs"].toArray().contains(n)) continue;
            HMIDIOUT h{};
            if (midiOutOpen(&h, i, 0, 0, CALLBACK_NULL)) missing << n; else out << h;
        }
        panel.setPorts(inputs, outputs);
        panel.setPortState(missing.join(", "));
    }
public:
    FaustControls(ControlPanel &p, decltype(bind) b, decltype(edited) e, QString helper, QString deviceName)
        : panel(p), bind(std::move(b)), edited(std::move(e)), program(std::move(helper)), name(std::move(deviceName))
    {
        connect(&osc, &QUdpSocket::readyRead, this, [this] {
            while (osc.hasPendingDatagrams()) {
                auto packet = osc.receiveDatagram();
                QByteArray path; QVariantList args;
                if (!ScEngine::decode(packet.data(), path, args) || args.isEmpty() || args[0].typeId() == QMetaType::QString) continue;
                receiving = true;
                const auto &map = panel.controls();
                for (const auto &one : map.bindings())
                    if (map.at(one.name).osc.toUtf8() == path) move(one, args[0].toDouble());
                receiving = false;
            }
        });
        connect(&virtualPort, &QUdpSocket::readyRead, this, [this] {
            while (virtualPort.hasPendingDatagrams()) {
                auto packet = virtualPort.receiveDatagram();
                QByteArray path; QVariantList args;
                if (packet.senderPort() == device.sendPort() && ScEngine::decode(packet.data(), path, args)
                    && path == "/mx/device/in" && args.size() == 3)
                    midi(DWORD(args[0].toInt() | (args[1].toInt() << 8) | (args[2].toInt() << 16)));
            }
        });
        device.state = [this](const QString &text, bool present) { panel.setDeviceState(text, present); };
        device.reachable = [this](int port) { if (port) { published.clear(); sync(); } };
        panel.learning = [this](bool on) { learning = on; };
        panel.setRunning(true);
        for (const auto &one : panel.controls().bindings())
            if (auto *v = bind(one.key)) published.insert(one.key, *v);
    }
    ~FaustControls() override { closeMidi(); }
    void configure()
    {
        const auto now = panel.state();
        if (on("osc") && (!osc.isValid() || now["port"] != configured["port"])) {
            osc.close();
            if (!osc.bind(QHostAddress::AnyIPv4, quint16(now["port"].toInt(9000))))
                panel.notice("OSC · " + osc.errorString());
        }
        if (now["reply"] != configured["reply"]) {
            auto target = now["reply"].toObject();
            replyPort = quint16(target["port"].toInt());
            reply = QHostAddress(target["host"].toString());
            if (reply.isNull() && replyPort) {
                auto hosts = QHostInfo::fromName(target["host"].toString()).addresses();
                if (!hosts.isEmpty()) reply = hosts.first();
            }
        }
        if (on("midi")) {
            if (configured.isEmpty() || now["inputs"] != configured["inputs"] || now["outputs"] != configured["outputs"])
                openMidi();
            bool offer = now["device"].toBool();
            if (offer != presented) {
                presented = offer;
                if (offer) {
                    if (virtualPort.bind(QHostAddress::LocalHost, quint16(0))) {
                        device.aim(virtualPort.localPort());
                        device.start(program, name);
                    } else panel.notice(virtualPort.errorString());
                } else { device.stop(); virtualPort.close(); }
            }
        }
        configured = now;
    }
    bool testOsc()
    {
        if (!on("osc")) return true;
        const auto &map = panel.controls();
        for (const auto &one : map.bindings()) {
            auto *v = bind(one.key);
            const auto path = map.at(one.name).osc;
            if (path.isEmpty()) continue;
            if (!v) return false;
            const float old = *v;
            const double amount = one.toggle ? (unit(one, old) < .5 ? 1. : 0.)
                                             : (unit(one, old) < .5 ? .9 : .1);
            const float target = one.audio(amount);
            if (old == target) return false;
            if (!osc.bind(QHostAddress::LocalHost, quint16(0))) return false;
            QUdpSocket sender;
            sender.writeDatagram(ScEngine::encode(path.toUtf8(), {amount}), QHostAddress::LocalHost, osc.localPort());
            QElapsedTimer clock; clock.start();
            while (*v == old && clock.elapsed() < 1000)
                QCoreApplication::processEvents(QEventLoop::AllEvents, 25);
            const bool ok = std::abs(*v - target) <= 1e-5f * std::max(1.f, std::abs(target));
            *v = old; one.refresh(); osc.close();
            return ok;
        }
        // No OSC address declared: there is no controller command to exercise.
        return true;
    }
    void sync()
    {
        const auto &map = panel.controls();
        for (const auto &one : map.bindings()) {
            auto *v = bind(one.key);
            if (!v) continue;
            float value = *v;
            if (published.contains(one.key) && published.value(one.key) == value) continue;
            published.insert(one.key, value);
            const auto link = map.at(one.name);
            double u = unit(one, value);
            if (!receiving && replyPort && !reply.isNull() && !link.osc.isEmpty() && on("osc"))
                osc.writeDatagram(ScEngine::encode(link.osc.toUtf8(), {u}), reply, replyPort);
            const auto m = link.midi;
            if (!on("midi") || m.empty() || m.mode == "relative") continue;
            int first = m.number, second = qRound(u * 127), status = m.channel - 1;
            if (m.type == "bend") { int n = qRound(u * 16383); status |= 224; first = n & 127; second = n >> 7; }
            else if (m.type == "note") { status |= 144; second = u >= .5 ? 127 : 0; }
            else status |= 176;
            if (!receivingMidi || m.type == "note")
                for (auto h : out) midiOutShortMsg(h, DWORD(status | (first << 8) | (second << 16)));
            if (device.running() && (!receivingMidi || m.type == "note"))
                virtualPort.writeDatagram(ScEngine::encode("/mx/device/out", {status, first, second}),
                                          QHostAddress::LocalHost, quint16(device.sendPort()));
        }
    }
};
}
