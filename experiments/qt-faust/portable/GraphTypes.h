// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Tables of the portable graph, filled by graph_data.py in GraphData.h. Indices are -1 when absent.
namespace graph {
enum LaneKind { Source, Bus, Output, Host, HostOutput };
// Input, Tap, Sum, Select, Meter, Skip and Sidechain are computed by the executor; the others run a Faust class.
enum OpKind { Input, Dsp, Split, Mix, Tap, Sum, Select, Meter, Skip, Sidechain };
struct Lane
{
    int kind, width, buses, ops, opCount, sends, sendCount, inputs, mute;
    const char *id, *name;
};
struct Op
{
    // a, b, aux: Input mul/add, Mix volume/mute/controlLag value indices; Split low/high buses; Tap target bus;
    // Sum left/right buses; Select point B bus; Meter meter index.
    int kind, lane, def, bus, a, b, aux, values, count, bypass, key, family;
};
struct Send
{
    // Target lane, or first logical output channel; width of a direct send; first channel-map entry or -1.
    int lane, physical, width, gain, mute, map, mapCount;
};
struct Value
{
    const char *control;
    float initial;
};
// A control shown by the interface: value index, family and the API descriptor (bounds, scale, unit).
struct Control
{
    int value, op, family;
    const char *label, *unit, *display;
    float min, max;
    bool boolean, log;
};
struct Family
{
    const char *id, *name;
};
// Physical port: a run of contiguous channels that the device panel can move (one-based first channel).
struct Port
{
    int lane, width, first;
    bool input;
};
} // namespace graph
