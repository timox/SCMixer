// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Links the surface to the engine: moves of the console to SuperCollider, moves of the controllers to the console, and
// the map of the controls with the travel of each one.
#include "MidiDevice.h"
#include "MixerSurface.h"
#include "ScEngine.h"

namespace Mixer {
class ScDesk
{
    ScEngine &engine;
    Surface &surface;
    std::function<float(int)> read;
    std::function<void(int, float)> write;
    std::function<int(const QString &)> indexOf;
    std::vector<float> sent;
    QHash<QString, const Binding *> byKey;
    QHash<int, const Binding *> byIndex;
    QJsonObject used;
    // Outputs of the computer, and the ranks another program holds.
    QStringList outputs;
    QSet<int> busy;
    // Ports the player could not open.
    QString missing;
    // The console seen as a MIDI device, and its name.
    MidiDevice device;
    QString own;

    // Outputs before the chosen ones are opened with them: only those chosen are worth a word.
    void warn()
    {
        QStringList names;
        const auto chosen = panel().state()["outputs"].toArray();
        for (const int rank : std::as_const(busy))
            if (const auto name = outputs.value(rank); !name.isEmpty() && chosen.contains(name))
                names << QObject::tr("%1 (occupé)").arg(name);
        if (!missing.isEmpty())
            names.prepend(missing);
        panel().setPortState(names.isEmpty() ? QString() : QObject::tr("Non ouvert : %1").arg(names.join(", ")));
    }

    void table(const Binding &one)
    {
        QVariantList arguments{indexOf(one.key)};
        // Two points for a switch: it has no value in between.
        const int steps = one.toggle ? 1 : 128;
        for (int i = 0; i <= steps; ++i)
            arguments << one.audio(double(i) / steps);
        engine.add("/mx/map/table", arguments);
    }

public:
    ScDesk(ScEngine &sc, Surface &shown, std::vector<float> initial, std::function<int(const QString &)> index,
           std::function<float(int)> get, std::function<void(int, float)> put)
        : engine(sc)
        , surface(shown)
        , read(std::move(get))
        , write(std::move(put))
        , indexOf(std::move(index))
        , sent(std::move(initial))
    {
        for (const auto &one : panel().controls().bindings()) {
            byKey.insert(one.key, &one);
            byIndex.insert(indexOf(one.key), &one);
        }
        surface.rescaled = [this](const QString &key) {
            if (const auto *one = byKey.value(key); one && engine.running())
                table(*one);
        };
        engine.changed = [this](int index, float value) {
            if (index < 0 || index >= int(sent.size()) || !std::isfinite(value))
                return;
            sent[size_t(index)] = value;
            write(index, value);
            if (const auto *one = byIndex.value(index))
                one->refresh();
            // A move can carry another value with it: the mute of a Mix and the one of its lane.
            sync();
        };
        engine.ports = [this](const QStringList &in, const QStringList &out) {
            // The console would hear itself through its own device.
            auto others = [this](QStringList names) {
                names.removeAll(own);
                return names;
            };
            panel().setPorts(others(in), others(out));
            outputs = out;
            openMidi();
            warn();
        };
        engine.seen = [this](const QString &type, int channel, int number) { panel().learned(type, channel, number); };
        device.state = [this](const QString &text, bool present) { panel().setDeviceState(text, present); };
        device.reachable = [this](int) { meet(); };
        engine.opening = [this](const QString &ports) {
            missing = ports;
            warn();
        };
        engine.opened = [this](int output, bool done) {
            done ? void(busy.remove(output)) : void(busy.insert(output));
            warn();
        };
        for (auto file = surface.files.cbegin(); file != surface.files.cend(); ++file) {
            const int lane = file.key();
            auto *player = file.value();
            player->chosen = [this, lane, player](const QString &path) {
                player->setFile(path);
                open(lane);
                filed();
            };
            player->looped = [this, lane](bool on) {
                engine.send("/mx/file/loop", {lane, int(on)});
                filed();
            };
            player->played = [this, lane](bool on) { engine.send("/mx/file/play", {lane, int(on)}); };
            player->sought = [this, lane](double seconds) { engine.send("/mx/file/seek", {lane, seconds}); };
        }
        engine.read = [this](int lane, double position, double duration, bool playing) {
            if (auto *player = surface.files.value(lane))
                player->at(position, duration, playing);
        };
        engine.unread = [this](int lane, const QString &why) {
            if (auto *player = surface.files.value(lane))
                player->fail(why);
        };
        engine.notice = [this](const QString &text) { panel().notice(text); };
        panel().learning = [this](bool on) { engine.send("/mx/midi/learn", {int(on)}); };
    }
    // Told when a file or its loop is chosen, to keep them on this computer.
    std::function<void()> filed = [] { };
    void open(int lane)
    {
        const auto *player = surface.files.value(lane);
        if (!engine.running() || player->file().isEmpty())
            return;
        engine.send("/mx/file/loop", {lane, int(player->loops())});
        engine.send("/mx/file/open", {lane, player->file()});
    }
    // Joins SuperCollider and the device once both are there, in any order.
    void meet()
    {
        if (!engine.running())
            return;
        device.aim(device.running() ? engine.port() : 0);
        engine.add("/mx/device/open", {device.sendPort()});
    }
    // The device follows the choice of the panel, sound or not: the other programs keep it when the sound stops.
    void present(const QString &program, const QString &name)
    {
        const bool wished = on("midi") && panel().state()["device"].toBool();
        if (wished && own.isEmpty()) {
            own = name;
            device.start(program, name);
        } else if (!wished && !own.isEmpty()) {
            device.stop();
            own.clear();
        }
    }
    MidiDevice &midiDevice() { return device; }
    ControlPanel &panel() const { return *surface.controlPanel(); }
    // Sends what changed since the last call.
    void sync()
    {
        if (!engine.running())
            return;
        QList<std::pair<int, float>> values;
        for (int i = 0; i < int(sent.size()); ++i)
            if (const float now = read(i); now != sent[size_t(i)]) {
                values.append({i, now});
                sent[size_t(i)] = now;
            }
        engine.set(values);
    }
    // The engine starts from the values of the model.
    void started(const std::vector<float> &initial)
    {
        sent = initial;
        used = {};
        busy.clear();
        missing.clear();
        warn();
        panel().setRunning(true);
        sync();
        if (on("midi"))
            engine.send("/mx/midi/list");
        map();
        meet();
        for (auto file = surface.files.cbegin(); file != surface.files.cend(); ++file) {
            file.value()->setEngine(true);
            open(file.key());
        }
    }
    void stopped()
    {
        panel().setRunning(false);
        device.aim(0);
        for (auto *player : std::as_const(surface.files))
            player->setEngine(false);
        busy.clear();
        missing.clear();
        warn();
    }
    bool on(const char *name) const { return panel().state()["engines"].toArray().contains(QLatin1String(name)); }
    void openMidi()
    {
        QVariantList arguments;
        const auto in = panel().state()["inputs"].toArray(), out = panel().state()["outputs"].toArray();
        arguments << int(in.size());
        for (const auto &list : {in, out})
            for (const auto &name : list)
                arguments << name.toString();
        engine.send("/mx/midi/open", arguments);
    }
    // After a change of the panel: only what is different is sent again.
    void configured()
    {
        const auto now = panel().state();
        if (!engine.running())
            return;
        const auto before = used;
        if (now["map"] != before["map"] || now["port"] != before["port"] || now["reply"] != before["reply"])
            map();
        if (now["inputs"] != before["inputs"] || now["outputs"] != before["outputs"]) {
            openMidi();
            warn();
        }
        used = now;
    }
    void map()
    {
        used = panel().state();
        const auto reply = used["reply"].toObject();
        engine.add("/mx/map/clear");
        if (on("osc"))
            engine.add("/mx/osc/open", {used["port"].toInt(9000), reply["host"].toString(), reply["port"].toInt()});
        const auto &controls = panel().controls();
        for (const auto &one : controls.bindings()) {
            const auto link = controls.at(one.name);
            const bool midi = on("midi") && !link.midi.empty(), osc = on("osc") && !link.osc.isEmpty();
            if (!midi && !osc)
                continue;
            const int index = indexOf(one.key);
            table(one);
            if (midi)
                engine.add("/mx/map/midi", {index, link.midi.type, link.midi.channel, link.midi.number, link.midi.mode});
            if (osc)
                engine.add("/mx/map/osc", {index, link.osc});
        }
        if (on("midi"))
            engine.add("/mx/map/show");
    }
};
} // namespace Mixer
