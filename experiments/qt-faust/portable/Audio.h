#pragma once
#include "../Probe.h"
#include <faust/dsp/dsp.h>
#include "Routing.h"
#include "GraphValues.h"
#include "FileResources.h"
#include <atomic>
using Routing = PortRouting;
// Ports of the model with the channels saved in SCMixer.
inline Routing defaultRouting()
{
    std::vector<Routing::Spec> specs;
    std::vector<int> first;
    for (const auto &port : graph::ports) {
        if (!port.width)
            continue;
        specs.push_back({port.width, port.input});
        first.push_back(port.first);
    }
    return {specs, first};
}
struct Data
{
#if SCMIXER_LINK_FILES
    // One session/transport for every reader, owned outside the render DLL.
    ableton::LinkAudio link{120,"SCMixer"};
    Data() {link.enableStartStopSync(true);link.enableLinkAudio(true);link.enable(true);}
#endif
    graph::Values values;
    graph::FileResources files;
    graph::FileObservation file[graph::opCount ? graph::opCount : 1]{};
    // One probe per lane: the stereo after Mix for a source, the whole bus otherwise.
    StereoProbe::Frame frame[graph::laneCount]{};
    // Probes placed on the way of a lane, in the order of graph::opPoint.
    StereoProbe::Frame point[graph::pointCount ? graph::pointCount : 1]{};
    std::atomic<bool> pending{false};
    // Cause of the last DSP creation failure, written by the audio DLL (empty on success).
    char error[256]{};
};
static_assert(std::atomic<float>::is_always_lock_free);
struct Audio
{
    // True only when this call publishes a new probe frame.
    virtual bool process(float in[][64], float out[][64], int offset, int frames, int64_t renderTimeUs) = 0;
    virtual void destroy() = 0;

protected:
    ~Audio() = default;
};
using Factory = Audio *(*)(Data *);

using FilePreparationFactory = dsp *(*)();
