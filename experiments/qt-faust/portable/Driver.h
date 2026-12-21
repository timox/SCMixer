#pragma once
#include "Audio.h"
#include "Profile.h"
#include <QUuid>
#include <cstring>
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
    Buffer buffers[12]{};
    long format[12]{};
    float input[8][256], output[4][256];
    bool created = false, started = false;
    Audio *audio = nullptr;
    Data data;
    std::atomic<int> issue{0};
    static inline Driver *current = nullptr;
    static void signal(int code)
    {
        current->issue = code;
        SetEvent(current->data.event);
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
    void run(int page)
    {
        for (int c = 0; c < 8; c++) {
            auto ptr = (unsigned char *)buffers[c].page[page];
            long type = format[c];
            int n = bytes(type);
            for (auto &v : input[c]) {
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
        audio->process(input, output);
        for (int c = 0; c < 4; c++) {
            auto ptr = (unsigned char *)buffers[8 + c].page[page];
            long type = format[8 + c];
            int n = bytes(type);
            for (float v : output[c]) {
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
        return {};
    }
    QString open(QUuid id, Factory factory, HWND window)
    {
        auto fail = [this](QString reason) {
            return reason + " " + close();
        };
        audio = factory(&data);
        if (!audio)
            return "Échec de création du DSP. Vérifiez les paramètres Faust.";
        GUID guid = id;
        auto hr = CoCreateInstance(guid, nullptr, CLSCTX_INPROC_SERVER, guid, reinterpret_cast<void **>(&asio));
        if (FAILED(hr))
            return fail(QString("Ouverture ASIO impossible · HRESULT %1").arg(quint32(hr), 8, 16, QChar('0')));
        if (!asio->init(window))
            return fail("Initialisation impossible. Vérifiez si le pilote est occupé.");
        long in = 0, out = 0, lo = 0, hi = 0, size = 0, step = 0;
        double rate = 0;
        if (asio->channels(&in, &out) || asio->rate(&rate) || asio->buffers(&lo, &hi, &size, &step))
            return fail("Lecture des capacités ASIO impossible.");
        const int needIn = *std::max_element(firstChannel, firstChannel + 4) + 1;
        const int needOut = std::max(firstChannel[4], firstChannel[5]) + 1;
        if (in < needIn || out < needOut || rate != 48000 || size != 256)
            return fail(QString("Pilote · %1 entrées, %2 sorties, %3 Hz, %4 échantillons. Réglez 48 kHz, 256, au moins "
                                "%5 entrées et %6 sorties.")
                            .arg(in)
                            .arg(out)
                            .arg(rate)
                            .arg(size)
                            .arg(needIn)
                            .arg(needOut));
        current = this;
        for (int c = 0; c < 12; c++)
            buffers[c] = {c < 8, firstChannel[c / 2] - 1 + c % 2, {}};
        if (auto error = asio->createBuffers(buffers, 12, 256, &callbacks))
            return fail(QString("Création des tampons impossible · ASIO %1").arg(error));
        created = true;
        for (int c = 0; c < 12; c++) {
            auto &b = buffers[c];
            Info info{b.index, b.input};
            if (asio->channelInfo(&info) || !b.page[0] || !b.page[1])
                return fail("Canal ASIO indisponible.");
            if (info.type < 16 || info.type > 19)
                return fail(QString("Format ASIO non pris en charge · %1").arg(info.type));
            format[c] = info.type;
            if (c >= 8)
                for (auto p : b.page)
                    std::memset(p, 0, bytes(info.type) * 256);
        }
        if (auto error = asio->start())
            return fail(QString("Démarrage impossible · ASIO %1").arg(error));
        started = true;
        return {};
    }
};
