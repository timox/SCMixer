#pragma once
#include "../Probe.h"
#include "Routing.h"
using Routing = StereoRouting<4, 2>;
#include <atomic>
#include <windows.h>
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
struct Data
{
    Strip strip[6];
    StereoProbe::Frame frame[6]{};
    std::atomic<bool> pending{false};
    HANDLE event;
};
static_assert(std::atomic<float>::is_always_lock_free);
struct Audio
{
    virtual void process(float in[][64], float out[][64], int offset, int frames) = 0;
    virtual void destroy() = 0;

protected:
    ~Audio() = default;
};
using Factory = Audio *(*)(Data *);
