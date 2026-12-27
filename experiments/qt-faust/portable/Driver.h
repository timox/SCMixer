#pragma once
#include <functional>
#include "Journal.h"
#include "Audio.h"
#include "Routing.h"
#include <QUuid>
#include <cstring>
#include <windows.h>
// Préfixe de la table COM IASIO x64, dans l'ordre de l'ABI ASIO 2.
// Les emplacements réservés ne sont jamais appelés.
struct Asio : IUnknown
{
    virtual long init(void *) = 0;
    virtual void name(char *) = 0;
    virtual long version() = 0;
    virtual void error(char *) = 0;
    virtual long start() = 0;
    virtual long stop() = 0;
    virtual long channels(long *, long *) = 0;
    virtual long latencies(long *, long *) = 0;
    virtual long buffers(long *, long *, long *, long *) = 0;
    virtual long canRate(double) = 0;
    virtual long rate(double *) = 0;
    virtual long setRate(double) = 0;
    virtual long clockSources(void *, long *) = 0;
    virtual long clockSource(long) = 0;
    virtual long position(void *, void *) = 0;
    virtual long channelInfo(void *) = 0;
    virtual long createBuffers(void *, long, long, void *) = 0;
    virtual long disposeBuffers() = 0;
    virtual long panel() = 0;
};
static_assert(sizeof(void *) == 8);
// Windows x64 ASIO ABI, little endian interop. Only one stream per process.
struct Info
{
    long channel, input, active, group, type;
    char name[32];
};
struct Buffer
{
    long input, index;
    void *page[2];
};
struct Callbacks
{
    void (*swap)(long, long);
    void (*change)(double);
    long (*message)(long, long, void *, double *);
    void *(*time)(void *, long, long);
};
static_assert(sizeof(Info) == 52 && sizeof(Buffer) == 24);
struct Driver
{
    Asio *asio = nullptr;
    static constexpr int ins = graph::inputCount ? graph::inputCount : 1, outs = graph::outputCount;
    Buffer buffers[ins + outs]{};
    int slot[ins + outs]{};
    int prepare()
    {
        std::fill_n(slot, ins + outs, -1);
        routing.map([this](int index, int logical, int physical, bool inputChannel) {
            slot[inputChannel ? logical : ins + logical] = index;
            buffers[index] = {inputChannel, physical, {}};
        });
        return routing.count(true) + routing.count();
    }
    long format[ins + outs]{};
    float input[ins][64], output[outs][64];
    long frames = 256;
    int filled = 0;
    std::atomic<bool> received{false};
    bool created = false, started = false;
    Audio *audio = nullptr;
    // Asks the driver for the inputs of the routing, when it can be asked (TimoxVasio).
    std::function<void()> widen;
    Data data;
    HANDLE event = nullptr;
    Routing routing = defaultRouting();
    std::atomic<int> issue{0};
    static inline Driver *current = nullptr;
    static void signal(int code)
    {
        current->issue = code;
        SetEvent(current->event);
    }
    static void callback(long page, long)
    {
        if (page == 0 || page == 1)
            current->run(page);
    }
    static long message(long kind, long value, void *, double *)
    {
        if (kind == 1)
            return value >= 2 && value <= 6;
        if (kind == 2)
            return 2;
        if (kind >= 3 && kind <= 6) {
            signal(int(kind));
            return 1;
        }
        return 0;
    }
    Callbacks callbacks{callback,
                        [](double rate) {
                            if (rate != 48000)
                                signal(7);
                        },
                        message, nullptr};
    static int bytes(long type) { return type == 16 ? 2 : type == 17 ? 3 : 4; }
    bool process(Audio &audio, float in[][64], float out[][64], int filled, int count)
    {
        const bool published = audio.process(in, out, filled, count);
        if (published)
            SetEvent(event);
        return published;
    }
    void run(int page)
    {
        for (long offset = 0; offset < frames;) {
            const int count = int(std::min<long>(64 - filled, frames - offset));
            slice(page, offset, count);
            filled = (filled + count) % 64;
            offset += count;
        }
    }
    void slice(int page, long offset, int count)
    {
        for (int c = 0; c < ins; c++) {
            if (slot[c] < 0) {
                std::fill_n(input[c], count, 0.f);
                continue;
            }
            auto ptr = (unsigned char *)buffers[slot[c]].page[page];
            long type = format[slot[c]];
            int n = bytes(type);
            ptr += size_t(offset) * n;
            for (int j = 0; j < count; j++) {
                auto &v = input[c][j];
                if (type == 19)
                    std::memcpy(&v, ptr, 4);
                else {
                    int32_t i = 0;
                    std::memcpy(reinterpret_cast<char *>(&i) + 4 - n, ptr, n);
                    v = i / 2147483648.f;
                }
                if (!std::isfinite(v)) {
                    v = 0;
                    issue = 8;
                }
                ptr += n;
            }
        }
        if (!received.load(std::memory_order_relaxed)) {
            received = true;
            SetEvent(event);
        }
        process(*audio, input, output, filled, count);
        for (int c = 0; c < outs; c++) {
            if (slot[ins + c] < 0)
                continue;
            auto ptr = (unsigned char *)buffers[slot[ins + c]].page[page];
            long type = format[slot[ins + c]];
            int n = bytes(type);
            ptr += size_t(offset) * n;
            for (int j = 0; j < count; j++) {
                float v = output[c][j];
                if (!std::isfinite(v)) {
                    v = 0;
                    issue = 8;
                }
                if (type == 19)
                    std::memcpy(ptr, &v, 4);
                else {
                    int32_t i = int32_t(std::clamp(double(v) * 2147483648., -2147483648., 2147483647.));
                    std::memcpy(ptr, reinterpret_cast<char *>(&i) + 4 - n, n);
                }
                ptr += n;
            }
        }
    }
    QString close()
    {
        if (started)
            journal("ASIO stop");
        if (started && asio->stop())
            return "Échec de l’arrêt ASIO. Vérifiez le pilote et réessayez.";
        started = false;
        if (created && asio->disposeBuffers())
            return "Libération des tampons ASIO impossible. Réessayez.";
        created = false;
        if (asio)
            asio->Release();
        asio = nullptr;
        current = nullptr;
        if (audio)
            audio->destroy();
        audio = nullptr;
        filled = 0;
        return {};
    }
    static bool supported(long n, long lo, long hi, long step)
    {
        if (n <= 0 || n < lo || n > hi)
            return false;
        if (lo == hi)
            return true;
        if (step == -1)
            return (n & (n - 1)) == 0;
        return step == 0 || (step > 0 && (n - lo) % step == 0);
    }
    QString open(QUuid id, Factory factory, HWND window, long requested = 0)
    {
        auto fail = [this](QString reason) {
            journal(reason);
            return reason + " " + close();
        };
        received = false;
        journal("Création DSP");
        audio = factory(&data);
        if (!audio)
            return QString("Échec de création du DSP · %1").arg(QString::fromUtf8(data.error));
        GUID guid = id;
        journal("ASIO CoCreateInstance " + id.toString());
        auto hr = CoCreateInstance(guid, nullptr, CLSCTX_INPROC_SERVER, guid, reinterpret_cast<void **>(&asio));
        if (FAILED(hr))
            return fail(QString("Ouverture ASIO impossible · HRESULT %1").arg(quint32(hr), 8, 16, QChar('0')));
        auto failed = [this, &fail](QString where, long code) {
            auto msg = where + " · ASIO " + QString::number(code);
            journal(msg);
            char detail[256]{};
            asio->error(detail);
            detail[255] = 0;
            return fail(msg + " · " + QString::fromLocal8Bit(detail));
        };
        journal("ASIO init");
        if (!asio->init(window))
            return failed("Initialisation impossible", 0);
        long in = 0, out = 0, lo = 0, hi = 0, size = 0, step = 0;
        double rate = 0;
        journal("ASIO getChannels");
        if (auto code = asio->channels(&in, &out))
            return failed("getChannels", code);
        // TimoxVasio announces 8 inputs to an application that did not ask for more. The request goes through its API,
        // then initializing again reads the new count (VASIODriver::init).
        if (in < routing.last(true) && widen) {
            journal(QString("ASIO %1 entrées · %2 demandées à TimoxVasio").arg(in).arg(routing.last(true)));
            widen();
            for (int wait = 0; wait < 60 && in < routing.last(true); ++wait) {
                Sleep(50);
                if (!asio->init(window))
                    return failed("Nouvelle initialisation impossible", 0);
                if (auto code = asio->channels(&in, &out))
                    return failed("getChannels", code);
            }
        }
        journal(QString("ASIO %1 in / %2 out · getSampleRate").arg(in).arg(out));
        if (auto code = asio->rate(&rate))
            return failed("getSampleRate", code);
        journal(QString("ASIO %1 Hz · getBufferSize").arg(rate));
        if (auto code = asio->buffers(&lo, &hi, &size, &step))
            return failed("getBufferSize", code);
        journal(QString("ASIO tampon %1 · min %2 · max %3 · pas %4").arg(size).arg(lo).arg(hi).arg(step));
        const int needIn = routing.last(true);
        const int needOut = routing.last();
        if (out < needOut)
            return fail(QString("Pilote · %1 sorties. Choisissez une paire disponible ou désactivez "
                                "la sortie inutilisée.")
                            .arg(out));
        if (in < needIn || rate != 48000)
            return fail(QString("Pilote · %1 entrées, %2 sorties, %3 Hz, %4 échantillons. Réglez 48 kHz, au moins "
                                "%5 entrées et %6 sorties.")
                            .arg(in)
                            .arg(out)
                            .arg(rate)
                            .arg(size)
                            .arg(needIn)
                            .arg(needOut));
        frames = requested ? requested : size;
        if (!supported(frames, lo, hi, step))
            return fail(QString("Tampon %1 refusé · pilote %2 · plage %3–%4 · %5")
                            .arg(frames)
                            .arg(size)
                            .arg(lo)
                            .arg(hi)
                            .arg(lo == hi         ? QString("taille fixe")
                                     : step == -1 ? QString("puissances de deux")
                                                  : QString("pas %1").arg(step)));
        current = this;
        const int channels = prepare();
        journal(QString("ASIO createBuffers · %1 in / %2 out · tampon %3")
                    .arg(routing.count(true))
                    .arg(routing.count())
                    .arg(frames));
        if (auto error = asio->createBuffers(buffers, channels, frames, &callbacks))
            return failed("createBuffers", error);
        created = true;
        for (int c = 0; c < channels; c++) {
            auto &b = buffers[c];
            Info info{b.index, b.input};
            if (auto code = asio->channelInfo(&info))
                return failed("getChannelInfo", code);
            journal(QString("ASIO %1 %2 · type %3").arg(b.input ? "In" : "Out").arg(b.index + 1).arg(info.type));
            if (!b.page[0] || !b.page[1])
                return fail("Canal ASIO indisponible.");
            if (info.type < 16 || info.type > 19)
                return fail(QString("Format ASIO non pris en charge · %1").arg(info.type));
            format[c] = info.type;
            if (!b.input)
                for (auto p : b.page)
                    std::memset(p, 0, size_t(bytes(info.type)) * frames);
        }
        journal("ASIO start");
        if (auto error = asio->start())
            return failed("start", error);
        started = true;
        return {};
    }
};
