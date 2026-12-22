// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QUuid>
#include <QtCore/QString>
#include <QtCore/QList>
#include <windows.h>
#include <mmdeviceapi.h>
#include <propsys.h>
#include <portaudio.h>
#include <pa_win_wasapi.h>

namespace Wasapi {
struct Device
{
    PaDeviceIndex index;
    QString id, name, container;
    int inputs, outputs, rate;
    double inputLatency, outputLatency;
};

inline QString error(PaError code)
{
    if (code == paNoError)
        return {};
    QString result = QStringLiteral("WASAPI · %1").arg(QString::fromUtf8(Pa_GetErrorText(code)));
    if (code == paUnanticipatedHostError) {
        const auto *host = Pa_GetLastHostErrorInfo();
        result += QStringLiteral(" · %1 · 0x%2")
                      .arg(QString::fromUtf8(host->errorText))
                      .arg(quint32(host->errorCode), 0, 16);
    }
    return result;
}

inline QList<Device> devices()
{
    // DEVPKEY_Device_ContainerId. Endpoints without a known container cannot be paired.
    constexpr PROPERTYKEY containerKey{{0x8c7ed206, 0x3f8a, 0x4827, {0xb3, 0xab, 0xae, 0x9e, 0x1f, 0xae, 0xfc, 0x6c}},
                                       2};
    QList<Device> result;
    for (PaDeviceIndex index = 0; index < Pa_GetDeviceCount(); ++index) {
        const auto *info = Pa_GetDeviceInfo(index);
        if (!info || Pa_GetHostApiInfo(info->hostApi)->type != paWASAPI)
            continue;
        void *native = nullptr;
        if (PaWasapi_GetIMMDevice(index, &native) != paNoError || !native)
            continue;
        auto *endpoint = static_cast<IMMDevice *>(native); // borrowed from PortAudio
        LPWSTR name = nullptr;
        if (FAILED(endpoint->GetId(&name)))
            continue;
        const QString id = QString::fromWCharArray(name);
        CoTaskMemFree(name);
        QString container;
        IPropertyStore *store = nullptr;
        if (SUCCEEDED(endpoint->OpenPropertyStore(STGM_READ, &store))) {
            PROPVARIANT value{};
            if (SUCCEEDED(store->GetValue(containerKey, &value)) && value.vt == VT_CLSID && value.puuid) {
                const QUuid uuid(*value.puuid);
                if (!uuid.isNull())
                    container = uuid.toString();
            }
            PropVariantClear(&value);
            store->Release();
        }
        result.append({index, id, QString::fromUtf8(info->name), container, info->maxInputChannels,
                       info->maxOutputChannels, int(info->defaultSampleRate), info->defaultLowInputLatency,
                       info->defaultLowOutputLatency});
    }
    return result;
}

inline QJsonObject inventory()
{
    const auto init = Pa_Initialize();
    if (init != paNoError)
        return {{"error", error(init)}};
    QJsonArray inputs, outputs;
    for (const auto &device : devices()) {
        QJsonObject row{
            {"id", device.id}, {"name", device.name}, {"interface", device.container}, {"sampleRate", device.rate}};
        if (device.inputs) {
            row["channels"] = device.inputs;
            inputs.append(row);
        }
        if (device.outputs) {
            row["channels"] = device.outputs;
            outputs.append(row);
        }
    }
    Pa_Terminate();
    return {{"inputs", inputs}, {"outputs", outputs}};
}
} // namespace Wasapi
