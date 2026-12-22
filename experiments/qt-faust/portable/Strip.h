#pragma once
#include <atomic>
enum Param { Gain, Air, Presence, Body, Bass, Frequency, Resonance, Filter, Level, Mute, Cue, Count };
struct Strip
{
    std::atomic<float> p[Count]{};
    Strip()
    {
        p[Frequency] = 1000;
        p[Resonance] = .707f;
    }
};
