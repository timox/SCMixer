// SPDX-License-Identifier: GPL-3.0-or-later
#include "PortableWindow.h"
#include "Profile.h"
#include "DevicePanel.h"
#include "Timox.h"
#include "TestPublish.h"
#include <QtWidgets>
#include <QWinEventNotifier>
#include <cstdio>
class Dial : public QDial
{
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing);
        QRectF box(4, 4, width() - 8, height() - 8);
        p.setPen(QPen(QColor("#3a4b54"), 3));
        p.drawArc(box, 225 * 16, -270 * 16);
        double f = double(value() - minimum()) / (maximum() - minimum());
        p.setPen(QPen(accent, 3));
        p.drawArc(box, 225 * 16, -int(270 * 16 * f));
        p.translate(box.center());
        p.rotate(-135 + 270 * f);
        p.drawLine(0, -6, 0, -13);
    }

public:
    QColor accent;
};
class Scope : public QWidget
{
    QImage image{200, 31, QImage::Format_RGB32};
    double lr[2]{};
    int clips = 0;
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.drawImage(QRect(0, 0, width(), height() - 22), image);
        p.setPen(clips ? QColor("#ff967d") : QColor("#c0d3de"));
        p.drawText(0, height() - 5, QString("G %1    D %2    Clip %3").arg(db(lr[0]), db(lr[1])).arg(clips));
    }
    static QString db(double v) { return v > 1e-5 ? QString::number(20 * log10(v), 'f', 1) : QString("−∞"); }

public:
    Scope()
    {
        setFixedHeight(104);
        image.fill(QColor("#0e161b"));
    }
    void feed(const StereoProbe::Frame &f)
    {
        for (int j = 0; j < 31; j++) {
            auto row = (QRgb *)image.scanLine(30 - j);
            std::memmove(row, row + 1, 199 * sizeof(QRgb));
            double x = std::clamp((20 * log10(std::max(1e-6, f.bands[j])) + 90) / 90, 0., 1.);
            row[199] = qRgb(14 + 125 * x, 22 + 198 * x, 27 + 193 * x);
        }
        lr[0] = f.left;
        lr[1] = f.right;
        if (f.peak >= 1)
            clips++;
        update();
    }
};
static void mixxxPorts(const Data &data, const Routing &routing, QJsonArray &sources, QJsonArray &outputs,
                       QJsonArray &routes)
{

    for (int i = 0; i < 6; i++) {
        auto &p = data.strip[i].p;
        auto amp = [](float v) {
            return v <= -60 ? 0. : pow(10., v / 20.);
        };
        const int first = routing.channel(i);
        if (!first)
            continue;
        QJsonArray pair{first, first + 1};
        if (i < 4) {
            auto id = QString("deck-%1").arg(i + 1);
            sources.append(QJsonObject{{"id", id},
                                       {"name", QString("Platine %1").arg(i + 1)},
                                       {"inputChannels", pair},
                                       {"gain", amp(p[Gain]) * amp(p[Level])},
                                       {"mute", bool(p[Mute].load())}});
            if (routing.first[4])
                routes.append(QJsonObject{{"sourceId", id}, {"outputId", "master"}, {"gain", 1}});
            if (routing.first[5])
                routes.append(QJsonObject{{"sourceId", id}, {"outputId", "cue"}, {"gain", double(p[Cue].load())}});
        } else
            outputs.append(QJsonObject{{"id", i == 4 ? "master" : "cue"},
                                       {"name", i == 4 ? "Master" : "Cue"},
                                       {"outputChannels", pair},
                                       {"gain", p[Mute] ? 0. : amp(p[Level])}});
    }
}
struct Window : PortableWindow
{
    Scope *scope[6];
    QProgressBar *meters[12];
    void resetMeters() override
    {
        for (auto m : meters)
            m->setValue(0);
    }
    void rotary(QGridLayout *grid, int row, int col, Strip &s, int param, QString label, int low, int high,
                QString color)
    {
        auto d = new Dial;
        d->accent = QColor(color);
        d->setFixedSize(40, 40);
        d->setAccessibleName(label);
        auto text = new QLabel;
        text->setAlignment(Qt::AlignCenter);
        auto &value = s.p[param];
        d->setRange(low, high);
        float start = value.load();
        d->setValue(qRound(param == Frequency       ? 1000 * log(start / 30.) / log(10000. / 30)
                               : param == Resonance ? start * 1000
                                                    : start * 10));
        auto change = [text, &value, param, label](int i) {
            value = param == Frequency ? 30 * pow(10000. / 30, i / 1000.) : param == Resonance ? i / 1000. : i / 10.;
            text->setText(QString::number(value.load(), 'f',
                                          param == Frequency       ? 0
                                              : param == Resonance ? 3
                                                                   : 1)
                          + (param == Frequency       ? " Hz"
                                 : param == Resonance ? ""
                                                      : " dB")
                          + "\n" + label);
        };
        change(d->value());
        value = start;
        connect(d, &Dial::valueChanged, this, change);
        if (param == Gain)
            connect(d, &Dial::valueChanged, this, [this] { timox.edited(); });
        int span = col == 2 ? 2 : 1;
        grid->addWidget(d, row, col % 2, 1, span, Qt::AlignCenter);
        grid->addWidget(text, row + 1, col % 2, 1, span);
    }
    QWidget *column(int i)
    {
        auto box = new QGroupBox;
        auto title = [this, i, box] {
            QString name = i < 4 ? QString("Platine %1").arg(i + 1) : i == 4 ? "Master" : "Cue";
            box->setTitle(name + " · " + panel->pairs[i]->currentText());
        };
        title();
        connect(panel->pairs[i], &QComboBox::currentIndexChanged, box, title);
        if (i >= 4)
            box->setStyleSheet("QGroupBox{border-top:3px solid #65cf9a}");
        auto g = new QGridLayout(box);
        auto &s = driver.data.strip[i];
        g->addWidget(scope[i] = new Scope, 0, 0, 1, 2);
        g->addWidget(new QLabel(i < 4 ? "Avant gain · dBFS" : "Après traitement · dBFS"), 1, 0, 1, 2);
        auto action = [&](int row, int col, int span, QString name, int key) {
            auto b = new QPushButton(name);
            b->setCheckable(true);
            connect(b, &QPushButton::toggled, this, [&s, key, b](bool on) {
                s.p[key] = on;
                if (key == Filter)
                    b->setText(on ? "VCF · Actif" : "VCF · Contourné");
            });
            if (key != Filter)
                connect(b, &QPushButton::toggled, this, [this] { timox.edited(); });
            b->setChecked(s.p[key].load() != 0);
            g->addWidget(b, row, col, 1, span);
        };
        if (i < 4) {
            rotary(g, 2, 2, s, Gain, "Gain", -600, 120, "#8fd3dc");
            rotary(g, 4, 0, s, Air, "Air", -300, 60, "#68d89b");
            rotary(g, 4, 1, s, Presence, "Présence", -300, 60, "#68d89b");
            rotary(g, 6, 0, s, Body, "Corps", -300, 60, "#ffcc75");
            rotary(g, 6, 1, s, Bass, "Grave", -300, 60, "#ffcc75");
            action(8, 0, 2, "VCF · Contourné", Filter);
            rotary(g, 9, 0, s, Frequency, "Fréquence", 0, 1000, "#8fd3dc");
            rotary(g, 9, 1, s, Resonance, "Résonance", 500, 6000, "#8fd3dc");
            action(13, 1, 1, "Cue", Cue);
        } else {
            rotary(g, 2, 2, s, Bass, "Grave", -120, 120, "#ffcc75");
            rotary(g, 5, 2, s, Presence, "Médium", -120, 120, "#68d89b");
            rotary(g, 9, 2, s, Air, "Aigu", -120, 120, "#8fd3dc");
        }
        for (int k = 2; k < 11; k++)
            g->setRowMinimumHeight(k, k == 8 ? 30 : k % 2 ? 38 : 40);
        auto f = new QSlider(Qt::Vertical);
        f->setRange(-600, 0);
        f->setValue(qRound(10 * s.p[Level].load()));
        f->setAccessibleName("Volume");
        auto value = new QLabel(f->value() == -600 ? "−∞" : QString::number(s.p[Level].load(), 'f', 1) + " dB");
        g->addWidget(value, 11, 0);
        g->addWidget(f, 12, 0, Qt::AlignHCenter);
        connect(f, &QSlider::valueChanged, this, [value, &s](int v) {
            s.p[Level] = v / 10.f;
            value->setText(v == -600 ? "−∞" : QString::number(v / 10., 'f', 1) + " dB");
        });
        connect(f, &QSlider::valueChanged, this, [this] { timox.edited(); });
        auto bars = new QHBoxLayout;
        for (int k = 0; k < 2; k++) {
            auto b = meters[i * 2 + k] = new QProgressBar;
            b->setOrientation(Qt::Vertical);
            b->setTextVisible(false);
            b->setFixedWidth(13);
            b->setValue(0);
            bars->addWidget(b);
        }
        g->addWidget(new QLabel("G      D"), 11, 1, Qt::AlignCenter);
        g->addLayout(bars, 12, 1);
        g->setRowStretch(12, 1);
        action(13, 0, i < 4 ? 1 : 2, "Muet", Mute);
        return box;
    }
    Window(Factory make, bool fast)
        : PortableWindow(make, fast, modelName, firstChannel, {"1", "2", "3", "4", "Master", "Cue"}, mixxxPorts)
    {
        for (int i = 0; i < 6; i++)
            for (int k = 0; k < Count; k++)
                driver.data.strip[i].p[k] = initial[i][k];
        setWindowTitle(QString::fromUtf8(modelName) + "  |  SCMixer");
        resize(1330, 850);
        setStyleSheet(
            "QWidget{background:#11191e;color:#dce7ed;font:12px 'Segoe UI'}QGroupBox{border:1px solid "
            "#354550;border-top:3px solid "
            "#8fd3dc;margin-top:8px;padding-top:23px;background:#1b242b;font-weight:bold}QGroupBox::title{top:9px;left:"
            "8px}QLabel,QDial,QSlider{background:transparent}QPushButton,QComboBox{background:#283641;border:1px solid "
            "#51616c;border-radius:5px;padding:5px}QPushButton:checked{background:#8fd3dc;color:#0c1419}QPushButton:"
            "disabled{color:#879299}QProgressBar{border:0;background:#111a21}QProgressBar::chunk{background:"
            "qlineargradient(x1:0,y1:1,x2:0,y2:0,stop:0 #23af86,stop:0.87 #a3d48f,stop:1 #ffbb55)}");
        auto row = new QHBoxLayout;
        for (int i = 0; i < 6; i++)
            row->addWidget(column(i), 1);
        root->insertLayout(2, row);
    }
    void updateMeters() override
    {
        for (int i = 0; i < 6; i++) {
            auto &f = driver.data.frame[i];
            scope[i]->feed(f);
            for (int k = 0; k < 2; k++)
                meters[i * 2 + k]->setValue(
                    std::clamp(int(100 + 33.33 * log10(std::max(1e-6, k ? f.right : f.left))), 0, 100));
        }
    }
};
int test(Window &w)
{
    auto &d = w.driver;
    auto &t = w.timox;
    if (!w.panel->apply(d.routing).isEmpty())
        return 21;
    d.prepare();
    t.active = true;
    QJsonObject state{
        {"engine",
         QJsonObject{{"physicalDriverId", "test"}, {"sampleRate", 48000}, {"bufferFrames", 256}, {"state", "running"}}},
        {"physicalDrivers", QJsonArray{QJsonObject{{"id", "test"}, {"name", "SSL test"}}}}};
    if (t.inspect(state, false).isEmpty() || !t.description.contains("SSL test"))
        return 14;
    QJsonArray inputs, outputs;
    for (int k = 0; k < 6; k++)
        for (int j = 0; j < 2; j++)
            (k < 4 ? inputs : outputs).append(firstChannel[k] + j);
    auto attached = [&] {
        QJsonObject client{
            {"pid", t.pid}, {"processStart", "1234"}, {"inputChannels", inputs}, {"outputChannels", outputs}};
        state["virtualDrivers"] = QJsonArray{QJsonObject{{"id", "TimoxVasio"}, {"clients", QJsonArray{client}}}};
    };
    attached();
    if (!t.inspect(state, false).isEmpty() || t.inspect(state, true).isEmpty())
        return 15;
    auto payload = t.report();
    if (payload["displayName"] != modelName || !w.windowTitle().contains(modelName))
        return 30;
    if (payload["routes"].toArray().size() != 8 || payload["sources"].toArray().size() != 4
        || payload["outputs"].toArray().size() != 2)
        return 16;
    auto stale = payload;
    stale["revision"] = t.revision + 1;
    if (!Timox::handshake().subprotocols().contains("vasio.api.v1") || t.matches({stale}) || !t.matches({payload}))
        return 19;
    auto rejected = payload;
    rejected["error"] = QJsonObject{{"code", "INVALID_CLIENT_ROUTING"}, {"message", "test refus"}};
    state["clientRoutingErrors"] = QJsonArray{rejected};
    t.pending = true;
    if (!t.inspect(state, true).contains("test refus") || t.pending || t.retry->isHidden())
        return 20;
    state["clientRoutingErrors"] = QJsonArray{stale};
    state["clientRoutings"] = QJsonArray{payload};
    if (!t.inspect(state, true).isEmpty())
        return 17;
    auto wrong = payload;
    wrong["outputs"] = QJsonArray{};
    state["clientRoutings"] = QJsonArray{wrong};
    if (t.inspect(state, true).isEmpty())
        return 29;
    t.reset();
    if (!testPublish(t, inputs, outputs))
        return 28;
    t.active = true;
    t.start = "1234";
    auto original = d.routing;
    state.remove("clientRoutingErrors");
    d.routing = {{1, 3, 5, 7, 0, 1}};
    outputs = QJsonArray{1, 2};
    inputs = QJsonArray{1, 2, 3, 4, 5, 6, 7, 8};
    attached();
    auto cueOnly = t.report();
    state["clientRoutings"] = QJsonArray{cueOnly};
    if (cueOnly["outputs"].toArray().size() != 1 || cueOnly["outputs"].toArray().first().toObject()["id"] != "cue"
        || cueOnly["routes"].toArray().size() != 4 || !t.inspect(state, true).isEmpty())
        return 22;
    inputs.removeLast();
    attached();
    if (t.inspect(state, true).isEmpty())
        return 18;
    d.routing = original;
    t.reset();
    Strip neutral;
    for (int i = 0; i < 6; i++)
        for (int k = 0; k < Count; k++) {
            auto &v = d.data.strip[i].p[k];
            if (v.load() != float(initial[i][k]))
                return 13;
            v = neutral.p[k].load();
        }
    d.audio = w.factory(&d.data);
    if (!d.audio)
        return 2;
    float in[8][256], out[4][256];
    // Exercise both halves of the driver's float32 buffers without hardware.
    for (int c = 0; c < 12; c++) {
        d.format[c] = 19;
        d.buffers[c].page[0] = c < 8 ? in[c] : out[c - 8];
        d.buffers[c].page[1] = d.buffers[c].page[0];
    }
    Driver::current = &d;

    auto play = [&] {
        for (int n = 0; n < 100; n++) {
            for (auto &ch : in)
                for (int j = 0; j < 256; j++)
                    ch[j] = .02f * sin(2 * M_PI * j / 32);
            d.callbacks.swap(n % 2, 0);
            QCoreApplication::processEvents();
        }
    };
    play();
    if (std::abs(out[0][8] - .05656854) > .0001 || out[2][8] != 0)
        return 3;
    d.data.strip[0].p[Cue] = 1;
    for (int k = 1; k < 4; k++)
        d.data.strip[k].p[Mute] = 1;
    play();
    if (std::abs(out[0][8] - .014142) > .0001 || out[2][8] != out[0][8])
        return 4;
    for (auto &f : d.data.frame)
        if (!(f.left > 0 && f.right > 0))
            return 5;
    d.data.strip[0].p[Filter] = 1;
    d.data.strip[0].p[Frequency] = 100;
    play();
    if (!(std::abs(out[0][8]) < .003))
        return 6;
    d.close();
    // A restart must never leak even one sample through a closed strip or bus.
    for (int mode = 0; mode < 3; mode++) {
        for (int i = 0; i < 6; i++) {
            auto &s = d.data.strip[i];
            s.p[Filter] = 0;
            s.p[Mute] = mode == 0 ? i < 4 : mode == 1 && i >= 4;
            s.p[Level] = mode == 2 ? -60 : 0;
        }
        d.audio = w.factory(&d.data);
        if (!d.audio)
            return 2;
        Driver::current = &d;
        d.callbacks.swap(0, 0);
        for (auto &channel : out)
            for (float sample : channel)
                if (sample != 0)
                    return 10 + mode;
        d.close();
    }
    if (!Driver::supported(480, 480, 480, 0) || Driver::supported(256, 480, 480, 0)
        || !Driver::supported(512, 64, 2048, 8) || Driver::supported(513, 64, 2048, 8))
        return 23;
    StereoRouting<1, 1> other{{5, 3}};
    if (other.count(true) != 2 || other.last() != 4 || other.last(true) != 6)
        return 24;
    for (int frames : {256, 480, 512, 127})
        for (int bus : {0, 1}) {
            d.routing = {{1, 3, 5, 7, bus ? 0 : 3, bus ? 1 : 0}};
            d.frames = frames;
            if (d.prepare() != 10 || d.buffers[8].index != (bus ? 0 : 2))
                return 25;
            float samples[10][513]{};
            for (int c = 0; c < 10; c++) {
                d.buffers[c].page[0] = samples[c];
                d.format[c] = 19;
            }
            for (auto &strip : d.data.strip) {
                strip.p[Level] = 0;
                strip.p[Mute] = 0;
                strip.p[Cue] = 0;
            }
            d.audio = w.factory(&d.data);
            if (!d.audio)
                return 2;
            Driver::current = &d;
            for (int k = 0; k < 4; k++) {
                for (int j = 0; j < frames; j++)
                    samples[0][j] = .01f * (1 + (j % 8));
                std::fill_n(samples[8], 513, -1.f);
                d.callbacks.swap(0, 0);
                for (int j = 0; j < frames; j++)
                    if (!(std::abs(samples[8][j] - (bus ? 0.f : samples[0][j] * .70710678f)) < .0001f))
                        return 26;
                if (samples[8][frames] != -1.f)
                    return 27;
            }
            d.close();
        }
    if (!w.grab().save("console.png"))
        return 7;
    // Test a missing driver without instantiating any registered device.
    if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED)))
        return 8;
    auto error = d.open(QUuid{}, w.factory, (HWND)w.winId());
    CoUninitialize();
    QFile log(journalPath());
    if (!log.open(QIODevice::ReadOnly) || !log.readAll().contains("HRESULT"))
        return 19;
    if (!error.contains("HRESULT") || d.asio || d.audio)
        return 9;
    return 0;
}
int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    bool check = app.arguments().contains("--test");
    app.setApplicationName("Mixxx");
    syntheticTest = check;
    journal("Ouverture " + QString::fromUtf8(modelName));
    bool fast
        = __builtin_cpu_supports("fma") && __builtin_cpu_supports("avx") && !app.arguments().contains("--generic");
    QLibrary lib(app.applicationDirPath() + (fast ? "/mix-fma.dll" : "/mix-x64.dll"));
    journal("Chargement " + lib.fileName());
    auto factory = reinterpret_cast<Factory>(lib.resolve("createAudioFrames"));
    if (!factory) {
        journal(lib.errorString());
        if (!check)
            QMessageBox::critical(nullptr, "DSP", lib.errorString());
        return 1;
    }
    Window w(factory, fast);
    w.show();
    if (check)
        return test(w);
    return app.exec();
}
