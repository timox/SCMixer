// SPDX-License-Identifier: GPL-3.0-or-later
#include "Audition.h"
#include <portaudio.h>
#include <cstdio>
#include <iostream>

struct Playback
{
    Audition &host;
    int inputs;
    std::atomic<bool> connected{true};
    std::atomic<bool> failed{false};

    static int render(const void *input, void *output, unsigned long frames, const PaStreamCallbackTimeInfo *,
                      PaStreamCallbackFlags flags, void *owner)
    {
        auto &self = *static_cast<Playback *>(owner);
        const auto source = static_cast<const float *const *>(input);
        auto channels = static_cast<float **>(output);
        for (unsigned long offset = 0; offset < frames;) {
            const int count = int(std::min<unsigned long>(graph::Frames, frames - offset));
            float *out[] = {channels[0] + offset, channels[1] + offset};
            const auto left = source ? source[0] + offset : nullptr;
            const auto right = source && self.inputs == 2 ? source[1] + offset : left;
            if ((flags & (paOutputUnderflow | paInputOverflow))
                || !self.host.process(out, count, self.connected.load(), left, right)) {
                self.failed = true;
                return paAbort;
            }
            offset += count;
        }
        return paContinue;
    }
    static void finished(void *owner)
    {
        if (static_cast<Playback *>(owner)->failed.load()) {
            std::fputs("Flux interrompu · décrochage ou refus du graphe\n", stderr);
            std::fflush(stderr);
            std::cout << "failed" << std::endl;
        }
    }
};

#ifdef _WIN32
int wmain(int argc, wchar_t **argv)
#else
int main(int argc, char **argv)
#endif
{
    PaStream *stream = nullptr;
    bool initialized = false, started = false;
    int result = 0;
    auto check = [](PaError code) {
        if (code != paNoError)
            throw std::runtime_error(Pa_GetErrorText(code));
    };
    std::unique_ptr<Audition> host;
    std::unique_ptr<Playback> playback;
    try {
        if (argc != 2 && argc != 3)
            throw std::runtime_error("Source hôte requise, sidechain facultatif");
        check(Pa_Initialize());
        initialized = true;
        const auto device = Pa_GetDefaultOutputDevice();
        const auto info = Pa_GetDeviceInfo(device);
        if (!info || info->maxOutputChannels < 2)
            throw std::runtime_error("Sortie stéréo par défaut indisponible");
        const int rate = int(info->defaultSampleRate);
        PaStreamParameters out{device, 2, paFloat32 | paNonInterleaved, info->defaultHighOutputLatency, nullptr};
        const std::filesystem::path source(argv[1]);
        const int inputs = source == "--live-mono" ? 1 : source == "--live-stereo" ? 2 : 0;
        PaStreamParameters in{};
        if (inputs) {
            const auto capture = Pa_GetDefaultInputDevice();
            const auto mic = Pa_GetDeviceInfo(capture);
            if (!mic || mic->maxInputChannels < inputs)
                throw std::runtime_error("Entrée audio par défaut indisponible ou nombre de canaux insuffisant");
            in = {capture, inputs, paFloat32 | paNonInterleaved, mic->defaultLowInputLatency, nullptr};
            out.suggestedLatency = info->defaultLowOutputLatency;
            check(Pa_IsFormatSupported(&in, &out, rate));
        }
        host = std::make_unique<Audition>(rate, inputs ? std::filesystem::path{} : source,
                                          argc == 3 ? std::filesystem::path(argv[2]) : std::filesystem::path{});
        playback.reset(new Playback{*host, inputs});
        check(Pa_OpenStream(&stream, inputs ? &in : nullptr, &out, rate, paFramesPerBufferUnspecified,
                            paClipOff | paDitherOff, Playback::render, playback.get()));
        check(Pa_SetStreamFinishedCallback(stream, Playback::finished));
        check(Pa_StartStream(stream));
        started = true;
        std::cout << "playing" << std::endl;
        std::string command;
        while (std::getline(std::cin, command)) {
            if (command != "on" && command != "off")
                throw std::runtime_error("Commande d’écoute inconnue");
            playback->connected = command == "on";
        }
        if (playback->failed)
            result = 1;
    } catch (const std::exception &error) {
        std::cerr << error.what() << std::endl;
        result = 1;
    }
    auto close = [&](PaError code) {
        if (code != paNoError) {
            std::cerr << Pa_GetErrorText(code) << std::endl;
            result = 1;
        }
    };
    if (started && !playback->failed)
        close(Pa_StopStream(stream));
    if (stream)
        close(Pa_CloseStream(stream));
    if (initialized)
        close(Pa_Terminate());
    return result;
}
