// SPDX-License-Identifier: GPL-3.0-or-later
#include "AuditionPlayback.h"
#include <thread>

#ifdef _WIN32
int wmain(int argc, wchar_t **argv)
#else
int main(int argc, char **argv)
#endif
{
    PaStream *stream = nullptr;
    std::thread reporter;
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
        reporter = std::thread([&] {
            playback->notice.wait(0);
            if (playback->notice.load() == 1)
                std::cout << "xrun" << std::endl;
        });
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
    if (reporter.joinable()) {
        playback->notice.store(2);
        playback->notice.notify_one();
        reporter.join();
    }
    if (initialized)
        close(Pa_Terminate());
    return result;
}
