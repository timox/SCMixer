#pragma once
#include "../Probe.h"
#include "Routing.h"
#include "Profile.h"
using Routing = StereoRouting<inputStrips, 2>;
#include <atomic>
#include <windows.h>
#include "Strip.h"
struct Data
{
    Strip strip[inputStrips + 2];
    StereoProbe::Frame frame[inputStrips + 2]{};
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
