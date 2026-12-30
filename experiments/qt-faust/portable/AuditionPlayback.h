#pragma once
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
    // One persistent warning per audition. Only the reporter touches stdout.
    std::atomic<int> notice{0};

    static int render(const void *input, void *output, unsigned long frames, const PaStreamCallbackTimeInfo *,
                      PaStreamCallbackFlags flags, void *owner)
    {
        auto &self = *static_cast<Playback *>(owner);
        if ((flags & (paOutputUnderflow | paInputOverflow)) && !self.notice.exchange(1))
            self.notice.notify_one();
        const auto source = static_cast<const float *const *>(input);
        auto channels = static_cast<float **>(output);
        for (unsigned long offset = 0; offset < frames;) {
            const int count = int(std::min<unsigned long>(graph::Frames, frames - offset));
            float *out[] = {channels[0] + offset, channels[1] + offset};
            const auto left = source ? source[0] + offset : nullptr;
            const auto right = source && self.inputs == 2 ? source[1] + offset : left;
            if (!self.host.process(out, count, self.connected.load(), left, right)) {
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
            std::fputs("Flux interrompu · refus du graphe\n", stderr);
            std::fflush(stderr);
            std::cout << "failed" << std::endl;
        }
    }
};
