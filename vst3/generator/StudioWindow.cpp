// SPDX-License-Identifier: GPL-3.0-or-later
#include "MixerSurface.h"
#include <bit>
#ifdef _WIN32
#include <windows.h>
#include "Messages.h"
#include "MeterLink.h"
#endif

namespace {
QJsonObject document(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        throw std::runtime_error("Missing studio resource");
    const auto object = QJsonDocument::fromJson(file.readAll()).object();
    if (object.isEmpty())
        throw std::runtime_error("Invalid studio resource");
    return object;
}

class Panel final : public QWidget
{
    Mixer::ValueStore store;
    QStringList keys;
    bool explicitInterface = false;
    QHash<QString, int> visible;
    std::unique_ptr<Mixer::Surface> surface;
#ifdef _WIN32
    HWND bridge = nullptr;
    studio::MeterLink link;
    QTimer silence;
    bool nativeEvent(const QByteArray &, void *message, qintptr *result) override
    {
        const auto &m = *static_cast<MSG *>(message);
        if (m.message == studio::levels) {
            link.consume([&](const studio::Frames &frames) {
                for (const auto &frame : frames)
                    if (frame.channels < 1 || frame.channels > StereoProbe::maxChannels || !std::isfinite(frame.peak))
                        return false;
                surface->feed(studio::outputStrip, frames[0]);
                for (int i = 0; i < studio::stripCount - 1; ++i)
                    surface->feed(studio::stripAt(i), frames[1 + studio::meterPoints + i]);
                for (int i = 0; i < studio::meterPoints; ++i)
                    surface->feedPoint(i, frames[i + 1]);
                auto *meter = surface->meter[studio::outputStrip];
                if (meter->channelCount() != frames[0].channels)
                    return false;
                if (meter->drawnAs() == Mixer::Meter::Peak) {
                    if (meter->samplePeak() != frames[0].peak)
                        return false;
                } else if (meter->drawnAs() != Mixer::Meter::Signal) {
                    for (int c = 0; c < frames[0].channels; ++c)
                        if (meter->channelLevel(c) != frames[0].levels[c])
                            return false;
                }
                silence.start(500);
                return true;
            });
            *result = 0;
            return true;
        }
        if (m.message == studio::resetLevels) {
            silence.stop();
            surface->resetMeters();
            *result = 0;
            return true;
        }
        if (m.message == studio::update && m.wParam < WPARAM(keys.size())) {
            observe(int(m.wParam), std::bit_cast<float>(uint32_t(m.lParam)));
            *result = 0;
            return true;
        }
        return false;
    }
#endif
    void observe(int i, float value)
    {
        if (!visible.contains(keys[i]))
            return; // A frozen control has no widget.
        QString error;
        if (!surface->observeHostValues({{keys[i], value}}, error))
            qWarning() << error;
    }

public:
    explicit Panel(const QJsonObject &model)
        : store(model["graph"].toObject()), explicitInterface(model["explicitInterface"].toBool())
    {
        Mixer::Options options;
        options.modelName = model["modelName"].toString();
        options.graph = model["graph"].toObject();
        options.layout = model["layout"].toObject();
        options.parameterSlots = model["parameterSlots"].toArray();
        options.eqContract = model["eq"].toObject();
        options.bind = [this](const QString &key) { return store.bind(key); };
        for (auto item : model["keys"].toArray())
            keys.append(item.toString());
        surface = std::make_unique<Mixer::Surface>([] {}, options);
        for (const auto &binding : surface->controlBindings()) {
            int index = keys.indexOf(binding.key);
            if (index < 0 || !store.bind(binding.key))
                throw std::runtime_error(("Unmapped studio control: " + binding.key).toStdString());
            visible.insert(binding.key, index);
        }
        auto layout = new QVBoxLayout(this);
        layout->setContentsMargins(0, 0, 0, 0);
        layout->addWidget(surface.get());
    }

    bool test()
    {
        Mixer::Meter clip(Mixer::Colors{}, Mixer::Meter::styleOf("clip"));
        if (clip.drawnAs() != Mixer::Meter::Clip)
            return false;
        surface->laneMeters[studio::outputStrip].append(&clip);
        StereoProbe::Frame observation{};
        observation.truePeak = 1.25;
        surface->feed(studio::outputStrip, observation);
        bool correct = clip.clipCount() == 0;
        observation.peak = 1.;
        surface->feed(studio::outputStrip, observation);
        surface->feed(studio::outputStrip, StereoProbe::Frame{});
        correct &= clip.clipCount() == 1;
        surface->resetMeters();
        surface->laneMeters[studio::outputStrip].removeLast();
        if (!correct || clip.clipCount() != 0)
            return false;
        for (auto &key : keys)
            if (!explicitInterface && key.endsWith(":@bypass") && !visible.contains(key))
                return false;
        int edits = 0;
        surface->valuesEdited = [&](const QStringList &changed) { edits += changed.size(); };
        for (auto &binding : surface->controlBindings()) {
            auto *value = store.bind(binding.key);
            const float saved = value->load();
            const double position = binding.position() < .5 ? 1. : 0.;
            const float expected = binding.audio(position);
            observe(visible.value(binding.key), expected);
            if (edits || value->load() != expected)
                return false;
            observe(visible.value(binding.key), saved);
            if (edits || value->load() != saved)
                return false;
            binding.apply(position);
            if (binding.key.endsWith(":@bypass") &&
                (edits != 1 || value->load() != expected || binding.position() != position))
                return false;
            if (value->load() != saved && !edits)
                return false;
            edits = 0;
            observe(visible.value(binding.key), saved);
        }
        surface->valuesEdited = {};
        qInfo() << visible.size() << "studio bindings checked";
        return true;
    }

#ifdef _WIN32
    bool attach(QWindow *host)
    {
        bridge = HWND(host->winId());
        if (!link.open(bridge, false))
            return false;
        silence.setSingleShot(true);
        connect(&silence, &QTimer::timeout, surface.get(), &Mixer::Surface::resetMeters);
        setWindowFlags(Qt::FramelessWindowHint);
        winId();
        windowHandle()->setParent(host);
        auto fit = [this, host] { windowHandle()->setGeometry(QRect(QPoint(), host->size())); };
        connect(host, &QWindow::widthChanged, this, fit);
        connect(host, &QWindow::heightChanged, this, fit);
        fit();
        surface->valuesEdited = [this](const QStringList &changed) {
            for (const auto &key : changed) {
                const int i = visible.value(key, -1);
                if (i >= 0)
                    PostMessageW(bridge, studio::edit, i, std::bit_cast<uint32_t>(store.bind(key)->load()));
            }
        };
        show();
        return GetParent(HWND(winId())) == bridge && PostMessageW(bridge, studio::ready, 0, LPARAM(winId()));
    }
#endif
};
}

int main(int argc, char **argv)
try {
#ifdef _WIN32
    // A DAW may have its own, incompatible Qt plugin tree.
    qunsetenv("QT_PLUGIN_PATH");
    qunsetenv("QT_QPA_PLATFORM_PLUGIN_PATH");
    qputenv("QT_QPA_PLATFORM", "windows");
#endif
    QApplication app(argc, argv);
    app.setStyleSheet(Mixer::style());
    const auto args = app.arguments();
    if (args.size() != 2)
        return 2;
    const auto model = document(":/studio.json");
    if (args[1] == "--test") {
        Panel panel(model);
        panel.show();
        app.processEvents();
        return panel.test() ? 0 : 1;
    }
#ifdef _WIN32
    const auto parent = WId(args[1].toULongLong());
    if (!IsWindow(HWND(parent)))
        return 3;
    std::unique_ptr<QWindow> host(QWindow::fromWinId(parent));
    Panel panel(model);
    if (!host || !panel.attach(host.get()))
        return 4;
    return app.exec();
#else
    return 3;
#endif
} catch (const std::exception &error) {
    qCritical() << error.what();
    return 5;
}
