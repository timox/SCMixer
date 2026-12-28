// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Devices.h"
#include "../Driver.h"

namespace Wasapi {
struct Stream
{
    Driver &d;
    PaStream *stream = nullptr;
    int captureChannels = 0, renderChannels = 0;
    bool initialized = false;
    bool reportedXrun = false, reportedInvalidSample = false;

    explicit Stream(Driver &driver)
        : d(driver)
    { }

    static int process(const void *in, void *out, unsigned long frames, const PaStreamCallbackTimeInfo *,
                       PaStreamCallbackFlags flags, void *context)
    {
        auto &self = *static_cast<Stream *>(context);
        self.render(static_cast<const float *>(in), static_cast<float *>(out), frames);
        if (flags && !self.reportedXrun)
            self.reportedXrun = self.report(9);
        return paContinue;
    }

    bool report(int issue)
    {
        int empty = 0;
        if (!d.issue.compare_exchange_strong(empty, issue))
            return false;
        SetEvent(d.event);
        return true;
    }

    void render(const float *in, float *out, unsigned long frames)
    {
        const auto start=d.renderTime();
        if (!d.received.exchange(true, std::memory_order_relaxed))
            SetEvent(d.event);
        bool invalidSample = false;
        for (unsigned long offset = 0; offset < frames;) {
            const int count = int(std::min<unsigned long>(64 - d.filled, frames - offset));
            for (int c = 0; c < Driver::ins; ++c) {
                const int channel = d.routing.physical(true, c);
                for (int j = 0; j < count; ++j) {
                    float value = channel && in ? in[(offset + j) * captureChannels + channel - 1] : 0.f;
                    if (!std::isfinite(value)) {
                        invalidSample = true;
                        value = 0.f;
                    }
                    d.input[c][j] = value;
                }
            }
            d.process(*d.audio, d.input, d.output, d.filled, count,start+int64_t(offset)*1000000/48000);
            std::fill_n(out + offset * renderChannels, count * renderChannels, 0.f);
            for (int c = 0; c < Driver::outs; ++c) {
                const int channel = d.routing.physical(false, c);
                if (!channel)
                    continue;
                for (int j = 0; j < count; ++j) {
                    float value = d.output[c][j];
                    if (!std::isfinite(value)) {
                        invalidSample = true;
                        value = 0.f;
                    }
                    out[(offset + j) * renderChannels + channel - 1] = value;
                }
            }
            d.filled = (d.filled + count) % 64;
            offset += count;
        }
        if (invalidSample && !reportedInvalidSample)
            reportedInvalidSample = report(8);
    }

    QString open(const QString &input, const QString &output, bool exclusive, long requested, Factory factory)
    {
        auto fail = [this](const QString &reason) {
            const auto cleanup = close();
            return cleanup.isEmpty() ? reason : reason + QStringLiteral(" · ") + cleanup;
        };
        auto code = Pa_Initialize();
        if (code != paNoError)
            return error(code);
        initialized = true;
        const auto all = devices();
        const bool captureNeeded = graph::inputCount > 0;
        const auto capture
            = std::find_if(all.begin(), all.end(), [&](const auto &dev) { return dev.id == input && dev.inputs; });
        const auto renderDevice
            = std::find_if(all.begin(), all.end(), [&](const auto &dev) { return dev.id == output && dev.outputs; });
        if ((captureNeeded && capture == all.end()) || renderDevice == all.end())
            return fail(QStringLiteral("WASAPI · Entrée ou sortie absente. Relisez les périphériques."));
        if (captureNeeded && (capture->container.isEmpty() || capture->container != renderDevice->container))
            return fail(QStringLiteral("WASAPI · L’entrée et la sortie doivent appartenir à la même interface."));
        captureChannels = captureNeeded ? capture->inputs : 0;
        renderChannels = renderDevice->outputs;
        if (captureChannels < d.routing.last(true) || renderChannels < d.routing.last())
            return fail(QStringLiteral("WASAPI · %1 entrées et %2 sorties disponibles. Vérifiez les paires.")
                            .arg(captureChannels)
                            .arg(renderChannels));

        PaWasapiStreamInfo mode{};
        mode.size = sizeof(mode);
        mode.hostApiType = paWASAPI;
        mode.version = 1;
        mode.flags = exclusive ? paWinWasapiExclusive : 0;
        PaStreamParameters in{};
        if(captureNeeded)in={capture->index, captureChannels, paFloat32,
                            requested ? requested / 48000. : capture->inputLatency, &mode};
        // PortAudio's output-only contract is a null input parameter, not a
        // zero-channel capture endpoint. Both admission and opening use it.
        const auto *inputParameters=captureNeeded ? &in : nullptr;
        PaStreamParameters out{renderDevice->index, renderChannels, paFloat32,
                               requested ? requested / 48000. : renderDevice->outputLatency, &mode};

        if ((code = Pa_IsFormatSupported(inputParameters, &out, 48000)) != paNoError)
            return fail(error(code) + QStringLiteral(" · La console demande 48 kHz. Vérifiez le format Windows."));
        if ((code = Pa_OpenStream(&stream, inputParameters, &out, 48000, requested, paNoFlag, process, this)) != paNoError)
            return fail(error(code));
        unsigned int frames = 0;
        if ((code = PaWasapi_GetFramesPerHostBuffer(stream, nullptr, &frames)) != paNoError)
            return fail(error(code));
        d.frames = frames;
        d.received = false;
        d.issue = 0;
        d.filled = 0;
        d.data.pending = false;
        reportedXrun = reportedInvalidSample = false;
        d.audio = factory(&d.data);
        if (!d.audio)
            return fail(QString("WASAPI · Échec de création du DSP · %1").arg(QString::fromUtf8(d.data.error)));
        if ((code = Pa_StartStream(stream)) != paNoError)
            return fail(error(code));
        return {};
    }

    QString close()
    {
        if (stream) {
            const auto code = Pa_CloseStream(stream);
            if (code != paNoError)
                return error(code);
            stream = nullptr;
        }
        if (d.audio) {
            d.audio->destroy();
            d.audio = nullptr;
        }
        if (initialized) {
            initialized = false;
            return error(Pa_Terminate());
        }
        return {};
    }
};
} // namespace Wasapi
