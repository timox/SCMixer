// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <faust/gui/MapUI.h>
#include <faust/gui/Soundfile.h>
#include <cstring>
#include <stdexcept>
namespace graph {
struct ResourceUI : MapUI
{
    Soundfile **resource = nullptr;
    void addSoundfile(const char *label, const char *, Soundfile **zone) override
    {
        if (std::strcmp(label, "file") || resource)
            throw std::runtime_error("Ressource Faust inconnue ou dupliquée");
        resource = zone;
    }
};
}
