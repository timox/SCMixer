#pragma once
#include "Multiband.h"
#include <memory>
#include <vector>
enum Param { Gain, Air, Presence, Body, Bass, Frequency, Resonance, Filter, Level, Mute, Cue, Count };
struct Strip
{
    std::atomic<float> p[Count]{};
    std::vector<std::unique_ptr<MultibandControls>> dynamics;
    Strip()
    {
        p[Frequency] = 1000;
        p[Resonance] = .707f;
    }
};
