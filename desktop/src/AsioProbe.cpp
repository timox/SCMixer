// Sonde Windows x64 hors processus. Aucun flux ouvert, aucune horloge modifiée.
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QUuid>
#include <cstdio>
#include <windows.h>
#include <objbase.h>
#include "../../experiments/qt-faust/portable/wasapi/Devices.h"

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

static QJsonObject inspect(Asio *driver, bool panel)
{
    long inputs = 0, outputs = 0, minSize = 0, maxSize = 0, preferred = 0, step = 0;
    double rate = 0;
    if (!driver->init(GetDesktopWindow()))
        return {{"error", "Initialisation ASIO impossible. Vérifiez si le pilote est déjà occupé."}};
    if (panel && driver->panel() != 0)
        return {{"error", "Panneau ASIO indisponible."}};
    if (driver->channels(&inputs, &outputs) != 0 || driver->rate(&rate) != 0
        || driver->buffers(&minSize, &maxSize, &preferred, &step) != 0)
        return {{"error", "Lecture des canaux, de la fréquence ou du tampon ASIO impossible."}};
    return {{"inputs", int(inputs)}, {"outputs", int(outputs)}, {"sampleRate", rate}, {"bufferFrames", int(preferred)}};
}

static QJsonObject probe(const QStringList &args)
{
    QSettings registry(QStringLiteral("HKEY_LOCAL_MACHINE\\SOFTWARE\\ASIO"), QSettings::NativeFormat);
    // PortAudio identifie un pilote par Description, sinon par le nom de la clé ASIO.
    QStringList names;
    QString key;
    for (const auto &group : registry.childGroups()) {
        auto label = registry.value(group + "/Description", group).toString();
        if (group.compare("TimoxVasio", Qt::CaseInsensitive) == 0)
            continue;
        names.append(label);
        if (label == args.value(2))
            key = group;
    }
    if (args.value(1) == "list")
        return {{"drivers", QJsonArray::fromStringList(names)}};
    const auto name = args.value(2);
    if (names.count(name) != 1 || key.isEmpty() || name.compare("TimoxVasio", Qt::CaseInsensitive) == 0)
        return {{"error", "Pilote ASIO absent."}};
    const GUID id = QUuid(registry.value(key + "/CLSID").toString());
    Asio *driver = nullptr;
    auto hr = CoCreateInstance(id, nullptr, CLSCTX_INPROC_SERVER, id, reinterpret_cast<void **>(&driver));
    if (FAILED(hr))
        return {
            {"error", QStringLiteral("Ouverture ASIO impossible (HRESULT 0x%1)").arg(quint32(hr), 8, 16, QChar('0'))}};
    auto result = inspect(driver, args.value(1) == "panel");
    driver->Release();
    return result;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED)))
        return 1;
    const auto args = app.arguments();
    auto data = QJsonDocument(args.value(1) == "wasapi-list" ? Wasapi::inventory() : probe(args))
                    .toJson(QJsonDocument::Compact);
    CoUninitialize();
    std::fwrite(data.constData(), 1, data.size(), stdout);
    return 0;
}
