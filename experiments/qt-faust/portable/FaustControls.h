// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "MixerSurface.h"
#include "ScEngine.h" // shared OSC packet codec
#include "MidiDevice.h"
#include "Journal.h"
#include <faust/midi/RtMidi.h>
#include <faust/midi/midi.h>
#include <QUdpSocket>
#include <QNetworkDatagram>
#include <QHostInfo>
#include <QElapsedTimer>
#include <QCoreApplication>
#include <QEventLoop>
#include <QScopedValueRollback>
#include <stdexcept>

namespace Mixer {
// Selected-port transport from Faust's RtMidi; mapping and the graph remain SCMixer's.
class FaustControls : public QObject, private midi
{
    enum class Source { Local, Osc, Physical, Virtual };
    struct Origin { Source kind = Source::Local; QString port; };
    struct Input : QObject
    {
        FaustControls &owner;
        QString name;
        unsigned index;
        RtMidiIn port;
        Input(FaustControls &c, QString n, unsigned i, RtMidi::Api api)
            : owner(c), name(std::move(n)), index(i), port(api) {}
        static void failed(RtMidiError::Type, const std::string &text, void *context)
        {
            auto *self = static_cast<Input *>(context);
            const auto reason = QString::fromStdString(text);
            QMetaObject::invokeMethod(self, [self, reason] {
                self->owner.error("MIDI · " + self->name + " · " + reason);
            }, Qt::QueuedConnection);
        }
        static void receive(double, std::vector<unsigned char> *message, void *context)
        {
            auto *self = static_cast<Input *>(context);
            if (message->size() != 3) return;
            const auto bytes = *message;
            // The context is the input itself: queued gestures disappear when this port is closed.
            QMetaObject::invokeMethod(self, [self, bytes] {
                self->owner.receive(bytes, {Source::Physical, self->name});
            }, Qt::QueuedConnection);
        }
    };
    struct Output
    {
        QString name;
        unsigned index;
        RtMidiOut port;
        Output(QString n, unsigned i, RtMidi::Api api) : name(std::move(n)), index(i), port(api) {}
    };
    ControlPanel &panel;
    std::function<std::atomic<float> *(const QString &)> bind;
    QUdpSocket osc, virtualPort;
    MidiDevice device;
    std::vector<std::unique_ptr<Input>> in;
    std::vector<std::unique_ptr<Output>> out;
    midi_handler decoder;
    QJsonObject configured;
    QHostAddress reply;
    quint16 replyPort = 0;
    bool presented = false, learning = false;
    Origin origin;
    QString program, name;
    bool on(const char *kind) const { return panel.state()["engines"].toArray().contains(QLatin1String(kind)); }
    void error(const QString &text)
    {
        panel.setPortState(text);
        journal(text);
    }
    void move(const Binding &b, double amount)
    {
        if (!bind(b.key) || !b.apply || !std::isfinite(amount)) {
            error("Commande invalide · " + b.key);
            return;
        }
        b.apply(std::clamp(amount, 0., 1.));
    }
    void mapped(const QString &type, int channel, int number, double amount)
    {
        if (learning) { panel.learned(type, channel + 1, number); return; }
        const auto &map = panel.controls();
        for (const auto &b : map.bindings()) {
            const auto link = map.at(b.name).midi;
            if (link.type != type || link.channel != channel + 1 || link.number != number) continue;
            if (link.mode == "toggle") { if (amount > 0) move(b, b.position() >= .5 ? 0 : 1); }
            else if (link.mode == "momentary") move(b, amount > 0 ? 1 : 0);
            else if (link.mode == "relative") {
                int n = qRound(amount * 127);
                move(b, b.position() + (n < 64 ? n : n - 128) / 128.);
            } else move(b, amount);
        }
    }
    MapUI *keyOn(int channel, int note, int velocity) override
    { mapped("note", channel, note, velocity / 127.); return nullptr; }
    void keyOff(int channel, int note, int) override { mapped("note", channel, note, 0); }
    void pitchWheel(int channel, int value) override { mapped("bend", channel, 0, value / 16383.); }
    void ctrlChange(int channel, int cc, int value) override { mapped("cc", channel, cc, value / 127.); }
    void receive(const std::vector<unsigned char> &message, Origin source)
    {
        if (message.size() != 3) return;
        const int type = message[0] & 0xf0, channel = message[0] & 0x0f;
        const QScopedValueRollback<Origin> event(origin, std::move(source));
        // SCMixer maps raw CC 0..127, including CCs consumed by Faust's RPN/NRPN interpreter.
        // Deliver that already framed RtMidi message to Faust's raw CC callback, not the NRPN interpreter.
        if (type == MIDI_CONTROL_CHANGE) ctrlChange(channel, message[1], message[2]);
        else decoder.handleData2(0, type, channel, message[1], message[2]);
    }
    // RtMidi 2.95.5 appends the zero-based Windows port index. Preserve SCMixer's saved port names,
    // including the existing collision-free Name (2) convention from player.scd::portNames.
    template<class Port> QStringList portNames(Port &probe, RtMidi::Api api) const
    {
        QStringList raw, shown, taken;
        const unsigned count = probe.getPortCount();
        for (unsigned i = 0; i < count; ++i) {
            auto n = QString::fromStdString(probe.getPortName(i));
            if (api == RtMidi::WINDOWS_MM) {
                const auto suffix = " " + QString::number(i);
                if (!n.endsWith(suffix)) throw std::runtime_error("Identité de port RtMidi incohérente");
                n.chop(suffix.size());
            }
            if (n.isEmpty()) throw std::runtime_error("Nom de port MIDI absent");
            raw << n;
        }
        for (const auto &n : raw) {
            // The virtual device uses its own existing endpoint; never connect its physical representation.
            if (presented && n == name) { shown << QString(); continue; }
            QString label = n;
            int rank = 1;
            while (taken.contains(label) || (rank > 1 && raw.contains(label)))
                label = n + " (" + QString::number(++rank) + ")";
            taken << label;
            shown << label;
        }
        return shown;
    }
    template<class Port> static void removeUnselected(std::vector<std::unique_ptr<Port>> &ports,
                                                      const QStringList &names, const QJsonArray &wanted)
    {
        ports.erase(std::remove_if(ports.begin(), ports.end(), [&](const auto &p) {
            return !wanted.contains(p->name) || int(p->index) >= names.size() || names[int(p->index)] != p->name;
        }), ports.end());
    }
    template<class Port> static bool selected(const std::vector<std::unique_ptr<Port>> &ports, const QString &name)
    {
        return std::any_of(ports.begin(), ports.end(), [&](const auto &p) { return p->name == name; });
    }
    void openMidi(bool explicitRefresh)
    {
        const auto state = panel.state();
        const auto wantedIn = state["inputs"].toArray(), wantedOut = state["outputs"].toArray();
        QString current = "énumération";
        try {
            std::vector<RtMidi::Api> apis;
            RtMidi::getCompiledApi(apis);
            if (apis.size() != 1 || apis.front() == RtMidi::RTMIDI_DUMMY)
                throw std::runtime_error("Une seule API MIDI native est requise");
            const auto api = apis.front();
            RtMidiIn inputProbe(api);
            RtMidiOut outputProbe(api);
            const auto inputs = portNames(inputProbe, api), outputs = portNames(outputProbe, api);
            auto visibleIn = inputs, visibleOut = outputs;
            visibleIn.removeAll(QString()); visibleOut.removeAll(QString());
            panel.setPorts(visibleIn, visibleOut);
            removeUnselected(in, inputs, wantedIn);
            removeUnselected(out, outputs, wantedOut);
            for (const auto &entry : wantedIn) {
                current = entry.toString();
                if (!visibleIn.contains(current)) throw std::runtime_error("entrée absente ou interdite");
                if (selected(in, current)) continue;
                if (!explicitRefresh && configured["inputs"].toArray().contains(current))
                    throw std::runtime_error("entrée non ouverte · nouvelle demande requise");
                auto p = std::make_unique<Input>(*this, current, unsigned(inputs.indexOf(current)), api);
                p->port.ignoreTypes(true, true, true);
                p->port.setCallback(&Input::receive, p.get());
                p->port.openPort(p->index);
                if (!p->port.isPortOpen()) throw std::runtime_error("entrée non ouverte");
                p->port.setErrorCallback(&Input::failed, p.get());
                in.push_back(std::move(p));
            }
            for (const auto &entry : wantedOut) {
                current = entry.toString();
                if (!visibleOut.contains(current)) throw std::runtime_error("sortie absente ou interdite");
                if (selected(out, current)) continue;
                if (!explicitRefresh && configured["outputs"].toArray().contains(current))
                    throw std::runtime_error("sortie non ouverte · nouvelle demande requise");
                auto p = std::make_unique<Output>(current, unsigned(outputs.indexOf(current)), api);
                p->port.openPort(p->index);
                if (!p->port.isPortOpen()) throw std::runtime_error("sortie non ouverte");
                // One initial publication, only to the newly opened output.
                for (const auto &b : panel.controls().bindings())
                    sendMidi(*p, b);
                out.push_back(std::move(p));
            }
            panel.setPortState({});
        } catch (const std::exception &e) {
            error("MIDI · " + current + " · " + QString::fromUtf8(e.what()));
        }
    }
    static MIDIMessage message(const MidiLink &m, double u)
    {
        const int channel = m.channel - 1;
        if (m.type == "bend") {
            const int n = qRound(u * 16383);
            return {0, ucast(MIDI_PITCH_BEND + channel), ucast(n & 127), ucast(n >> 7)};
        }
        if (m.type == "note") return {0, ucast(MIDI_NOTE_ON + channel), ucast(m.number), ucast(u >= .5 ? 127 : 0)};
        return {0, ucast(MIDI_CONTROL_CHANGE + channel), ucast(m.number), ucast(qRound(u * 127))};
    }
    bool feedbackTo(Source kind, const QString &port, const MidiLink &m) const
    {
        return !m.empty() && m.mode != "relative"
            && (m.type == "note" || origin.kind != kind || origin.port != port);
    }
    void sendMidi(Output &p, const Binding &b)
    {
        const auto m = panel.controls().at(b.name).midi;
        if (!feedbackTo(Source::Physical, p.name, m)) return;
        if (!bind(b.key)) throw std::runtime_error("contrôle absent");
        const auto bytes = message(m, b.position());
        if (!p.port.isPortOpen()) throw std::runtime_error("sortie fermée");
        const unsigned char data[]{bytes.byte0, bytes.byte1, bytes.byte2};
        p.port.sendMessage(data, sizeof data);
    }
    void sendVirtual(const Binding &b)
    {
        const auto m = panel.controls().at(b.name).midi;
        if (!device.running() || !feedbackTo(Source::Virtual, {}, m)) return;
        if (!bind(b.key)) { error("Contrôle absent · " + b.key); return; }
        const auto bytes = message(m, b.position());
        if (virtualPort.writeDatagram(ScEngine::encode("/mx/device/out", {bytes.byte0, bytes.byte1, bytes.byte2}),
                                      QHostAddress::LocalHost, quint16(device.sendPort())) < 0)
            error("MIDI virtuel · " + virtualPort.errorString());
    }
    void publish(const Binding &b, bool midiFeedback = true)
    {
        if (!bind(b.key)) { error("Contrôle absent · " + b.key); return; }
        const auto link = panel.controls().at(b.name);
        if (origin.kind != Source::Osc && replyPort && !reply.isNull() && !link.osc.isEmpty() && on("osc")) {
            if (osc.writeDatagram(ScEngine::encode(link.osc.toUtf8(), {b.position()}), reply, replyPort) < 0)
                error("OSC · " + osc.errorString());
        }
        if (!midiFeedback || !on("midi")) return;
        for (auto it = out.begin(); it != out.end();) {
            try {
                sendMidi(**it, b);
                ++it;
            } catch (const std::exception &e) {
                error("MIDI · " + (*it)->name + " · " + QString::fromUtf8(e.what()));
                // The failed output is no longer used. Only an explicit port selection or restart may reopen it.
                it = out.erase(it);
            }
        }
        sendVirtual(b);
    }
public:
    FaustControls(ControlPanel &p, decltype(bind) b, QString helper, QString deviceName)
        : panel(p), bind(std::move(b)), program(std::move(helper)), name(std::move(deviceName))
    {
        decoder.addMidiIn(this);
        connect(&osc, &QUdpSocket::readyRead, this, [this] {
            while (osc.hasPendingDatagrams()) {
                auto packet = osc.receiveDatagram();
                QByteArray path; QVariantList args;
                if (!ScEngine::decode(packet.data(), path, args) || args.isEmpty() || args[0].typeId() == QMetaType::QString) continue;
                const QScopedValueRollback<Origin> event(origin, Origin{Source::Osc, {}});
                const auto &map = panel.controls();
                for (const auto &one : map.bindings())
                    if (map.at(one.name).osc.toUtf8() == path) move(one, args[0].toDouble());
            }
        });
        connect(&virtualPort, &QUdpSocket::readyRead, this, [this] {
            while (virtualPort.hasPendingDatagrams()) {
                auto packet = virtualPort.receiveDatagram();
                QByteArray path; QVariantList args;
                if (packet.senderPort() == device.sendPort() && ScEngine::decode(packet.data(), path, args)
                    && path == "/mx/device/in" && args.size() == 3)
                    receive({ucast(args[0].toInt()), ucast(args[1].toInt()), ucast(args[2].toInt())}, {Source::Virtual, {}});
            }
        });
        device.state = [this](const QString &text, bool present) { panel.setDeviceState(text, present); };
        device.log = [](const QString &text) { journal("Périphérique MIDI · " + text); };
        device.reachable = [this](int port) {
            if (port)
                for (const auto &b : panel.controls().bindings()) sendVirtual(b);
        };
        panel.learning = [this](bool on) { learning = on; };
        panel.setRunning(true);
    }
    ~FaustControls() override
    {
        device.reachable = {};
        device.state = {};
        in.clear();
        out.clear();
    }
    void refreshMidi() { if (on("midi")) openMidi(true); }
    void configure()
    {
        const auto now = panel.state();
        if (on("osc") && (configured.isEmpty() || now["port"] != configured["port"])) {
            osc.close();
            if (!osc.bind(QHostAddress::AnyIPv4, quint16(now["port"].toInt(9000))))
                error("OSC · " + osc.errorString());
        }
        const bool replyChanged = now["reply"] != configured["reply"];
        if (replyChanged) {
            auto target = now["reply"].toObject();
            replyPort = quint16(target["port"].toInt());
            reply = QHostAddress(target["host"].toString());
            if (reply.isNull() && replyPort) {
                auto hosts = QHostInfo::fromName(target["host"].toString()).addresses();
                if (!hosts.isEmpty()) reply = hosts.first();
                else error("OSC · " + target["host"].toString() + " · adresse inconnue");
            }
        }
        if (on("midi")) {
            const bool offer = now["device"].toBool();
            const bool changed = offer != presented;
            presented = offer;
            if (configured.isEmpty() || changed || now["inputs"] != configured["inputs"] || now["outputs"] != configured["outputs"])
                openMidi(configured.isEmpty());
            if (changed) {
                if (offer) {
                    if (virtualPort.bind(QHostAddress::LocalHost, quint16(0))) {
                        device.aim(virtualPort.localPort());
                        device.start(program, name);
                    } else error(virtualPort.errorString());
                } else { device.stop(); virtualPort.close(); }
            }
        }
        const bool mapChanged = !configured.isEmpty() && now["map"] != configured["map"];
        if (replyChanged || mapChanged) {
            const auto prior = configured["map"].toObject(), next = now["map"].toObject();
            const QScopedValueRollback<Origin> local(origin, Origin{});
            for (const auto &b : panel.controls().bindings()) {
                const bool changed = mapChanged && prior.value(b.name) != next.value(b.name);
                if (replyChanged || changed) publish(b, changed);
            }
        }
        configured = now;
    }
    // A transport test uses one explicit admissible command from the reference fixture.
    bool testOsc(const Binding &one, double amount)
    {
        auto *v = bind(one.key);
        const auto path = panel.controls().at(one.name).osc;
        if (!v || path.isEmpty() || osc.state() != QAbstractSocket::BoundState) return false;
        const float old = *v;
        const double previous = one.position();
        const float target = one.audio(amount);
        if (old == target) return false;
        QUdpSocket sender;
        if (sender.writeDatagram(ScEngine::encode(path.toUtf8(), {amount}), QHostAddress::LocalHost, osc.localPort()) < 0)
            return false;
        QElapsedTimer clock; clock.start();
        while (*v == old && clock.elapsed() < 1000)
            QCoreApplication::processEvents(QEventLoop::AllEvents, 25);
        const bool ok = std::abs(*v - target) <= 1e-5f * std::max(1.f, std::abs(target));
        one.apply(previous);
        return ok;
    }
    // One controller-contract test on the existing reference executable, without claiming physical MIDI I/O.
    static bool testControllers(Surface &surface, decltype(bind) bind)
    {
        const auto &bindings = surface.controlBindings();
        const Binding *cc = nullptr, *bend = nullptr, *note = nullptr, *crossover = nullptr;
        QJsonObject rows;
        for (const auto &b : bindings) {
            rows[b.name] = QJsonObject{{"midi", QJsonValue::Null}, {"osc", ""}};
            if (b.toggle && !note) note = &b;
            if (b.key.endsWith(":eqLowMidFreq") && !crossover) crossover = &b;
            if (!b.toggle && !cc) cc = &b;
            else if (!b.toggle && !bend) bend = &b;
        }
        if (!cc || !bend || !note || !crossover) return false;
        rows[cc->name] = QJsonObject{{"midi", MidiLink{"cc", "absolute", 1, 101}.json()}, {"osc", ""}};
        rows[bend->name] = QJsonObject{{"midi", MidiLink{"bend", "absolute", 1, 0}.json()}, {"osc", ""}};
        rows[note->name] = QJsonObject{{"midi", MidiLink{"note", "toggle", 1, 36}.json()}, {"osc", "/scmixer/test-toggle"}};
        // The reference output EQ has 250/4000 Hz crossovers. An explicit low-frequency command is valid.
        auto row = rows[crossover->name].toObject();
        row["osc"] = "/scmixer/test-crossover";
        rows[crossover->name] = row;
        QUdpSocket first, second, listen;
        if (!first.bind(QHostAddress::LocalHost, quint16(0))
            || !second.bind(QHostAddress::LocalHost, quint16(0))
            || !listen.bind(QHostAddress::LocalHost, quint16(0))) return false;
        const int listenPort = listen.localPort();
        listen.close();
        // Direct decoded MIDI input below does not require opening physical ports in CI.
        ControlPanel controls(bindings, QJsonObject{{"engines", QJsonArray{"osc"}}, {"map", rows},
            {"port", listenPort}, {"reply", QJsonObject{{"host", "127.0.0.1"}, {"port", int(first.localPort())}}}},
            "MIDI/OSC", false);
        FaustControls fixture(controls, bind, {}, {});
        QStringList observed;
        const QScopedValueRollback<std::function<void(const QStringList &)>> events(
            surface.valuesEdited, [&](const QStringList &keys) { observed.append(keys); });
        auto exercise = [&](const Binding *b, const std::vector<unsigned char> &bytes, double target) {
            const float previous = *bind(b->key);
            observed.clear();
            fixture.receive(bytes, {Source::Physical, "Test"});
            const bool ok = *bind(b->key) == b->audio(target) && observed == QStringList{b->key};
            *bind(b->key) = previous;
            b->refresh();
            return ok;
        };
        const unsigned char ccValue = cc->position() < .5 ? 127 : 0;
        if (!exercise(cc, {MIDI_CONTROL_CHANGE, 101, ccValue}, ccValue / 127.)) return false;
        const int bendValue = bend->position() < .5 ? 12031 : 1234;
        if (!exercise(bend, {MIDI_PITCH_BEND, ucast(bendValue & 127), ucast(bendValue >> 7)}, bendValue / 16383.)) return false;
        if (!exercise(note, {MIDI_NOTE_ON, 36, 127}, note->position() < .5 ? 1. : 0.)) return false;
        observed.clear();
        fixture.receive({MIDI_NOTE_ON, 36, 0}, {Source::Physical, "Test"});
        if (!observed.isEmpty()) return false;
        // RtMidi frames its Windows names; same names and an actual name with a numeric suffix must not collide.
        struct Ports {
            unsigned getPortCount() const { return 4; }
            std::string getPortName(unsigned i) const {
                return std::vector<std::string>{"N 0", "N 1", "N (2) 2", "Other 3"}.at(i);
            }
        } ports;
        if (fixture.portNames(ports, RtMidi::WINDOWS_MM) != QStringList{"N", "N (3)", "N (2)", "Other"}) return false;
        fixture.presented = true; fixture.name = "Other";
        if (fixture.portNames(ports, RtMidi::WINDOWS_MM) != QStringList{"N", "N (3)", "N (2)", QString()}) return false;
        {
            const QScopedValueRollback<Origin> physical(fixture.origin, Origin{Source::Physical, "A"});
            const MidiLink continuous{"cc", "absolute", 1, 1}, lamp{"note", "toggle", 1, 36};
            if (fixture.feedbackTo(Source::Physical, "A", continuous)
                || !fixture.feedbackTo(Source::Physical, "B", continuous)
                || !fixture.feedbackTo(Source::Virtual, {}, continuous)
                || !fixture.feedbackTo(Source::Physical, "A", lamp)) return false;
        }
        // Each destination receives exactly the current mapped values, once on configuration.
        auto snapshot = [&](QUdpSocket &receiver) {
            QHash<QByteArray, double> expected{{"/scmixer/test-toggle", note->position()},
                                               {"/scmixer/test-crossover", crossover->position()}};
            while (!expected.isEmpty()) {
                if (!receiver.hasPendingDatagrams() && !receiver.waitForReadyRead(1000)) return false;
                QByteArray path; QVariantList args;
                if (!ScEngine::decode(receiver.receiveDatagram().data(), path, args) || args.size() != 1
                    || !expected.contains(path) || float(args[0].toDouble()) != float(expected.take(path))) return false;
            }
            return !receiver.hasPendingDatagrams();
        };
        fixture.configure();
        if (!snapshot(first)) return false;
        auto *destination = controls.findChild<QSpinBox *>("control-reply-port");
        if (!destination) return false;
        controls.changed = [&fixture](const QJsonObject &) { fixture.configure(); };
        destination->setValue(second.localPort());
        if (!QMetaObject::invokeMethod(destination, "editingFinished") || !snapshot(second)
            || first.hasPendingDatagrams()) return false;
        // The actual toggle and relational EQ binding are exercised once, with known admissible values.
        return fixture.testOsc(*note, note->position() < .5 ? 1. : 0.)
            && fixture.testOsc(*crossover, .1);
    }
    void edited(const QStringList &keys)
    {
        for (const auto &b : panel.controls().bindings())
            if (keys.contains(b.key)) publish(b);
    }
};
}
