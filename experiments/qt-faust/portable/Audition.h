// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "Graph.h"
#include <algorithm>
#include "FileLoader.h"

// The two instances advance together, even while the auxiliary bus is disconnected.
struct Audition
{
    static_assert(graph::hostLane >= 0 && graph::outputCount == 2);
    static_assert(graph::hostAuxWidth == 0 || graph::hostAuxWidth == 2);
    struct Reader
    {
        std::unique_ptr<dsp> player{makeDef(defCount - 1)};
        std::unique_ptr<Soundfile> resource;
        graph::ResourceUI ui;
        Reader(const std::filesystem::path &path, int rate, dsp &preparation)
            : resource(loadFileResource(path, 2, preparation))
        {
            player->init(rate);
            player->buildUserInterface(&ui);
            if (!ui.resource || player->getNumInputs() || player->getNumOutputs() != 2)
                throw std::runtime_error("Lecteur stéréo Faust incompatible");
            *ui.resource = resource.get();
            for (auto key : {"ready", "playing", "loop"}) {
                auto zone = ui.getParamZone(key);
                if (!zone)
                    throw std::runtime_error(std::string("Commande du lecteur absente · ") + key);
                *zone = 1;
            }
        }
    };
    graph::Values values;
    graph::Executor executor;
    std::unique_ptr<Reader> main, key;
    float samples[graph::inputCount][graph::Frames]{};
    Audition(int rate, const std::filesystem::path &host, const std::filesystem::path &aux)
        : executor(values, rate)
    {
        std::unique_ptr<dsp> preparation(makeFilePreparation());
        if (!host.empty())
            main = std::make_unique<Reader>(host, rate, *preparation);
        if (!aux.empty()) {
            if (!graph::hostAuxWidth)
                throw std::runtime_error("Bus auxiliaire absent");
            key = std::make_unique<Reader>(aux, rate, *preparation);
        }
    }
    bool process(float **output, int count, bool connected, const float *left = nullptr, const float *right = nullptr)
    {
        float *input[graph::inputCount];
        for (int c = 0; c < graph::inputCount; ++c)
            input[c] = samples[c];
        if (count < 1 || count > graph::Frames)
            return false;
        if (main) {
            main->player->compute(count, nullptr, input);
        } else {
            if (!left || !right)
                return false;
            std::copy_n(left, count, input[0]);
            std::copy_n(right, count, input[1]);
        }
        if constexpr (graph::hostAuxWidth) {
            if (key)
                key->player->compute(count, nullptr, input + 2);
            if (!key || !connected)
                input[2] = input[3] = nullptr;
        }
        const float transport[3]{};
        return executor.process(input, output, graph::outputCount, count, transport);
    }
};
