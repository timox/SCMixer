#pragma once
#include "Multiband.h"
#include <memory>
#include <string>
#include <vector>
enum Param { Gain, Air, Presence, Body, Bass, Frequency, Resonance, Filter, Level, Mute, Cue, Count };
// Controls of one DJ EQ or DJ VCF occurrence. Every occurrence of the program keeps its own values.
struct EffectControls
{
    enum { Enabled = 4 };
    std::atomic<float> v[5]{};
};
// Master or Cue equalizer: one value per numeric or boolean field of SCMixer's output EQ, by control name.
struct BusEqControls
{
    std::vector<std::string> keys;
    std::unique_ptr<std::atomic<float>[]> values;
    explicit BusEqControls(std::vector<std::string> names)
        : keys(std::move(names))
        , values(new std::atomic<float>[keys.size()]())
    { }
    std::atomic<float> *find(const std::string &key) const
    {
        for (size_t i = 0; i < keys.size(); ++i)
            if (keys[i] == key)
                return &values[i];
        return nullptr;
    }
};
struct Strip
{
    std::atomic<float> p[Count]{};
    std::vector<std::unique_ptr<MultibandControls>> dynamics;
    std::vector<std::unique_ptr<EffectControls>> effects;
    std::unique_ptr<BusEqControls> eq;
    Strip()
    {
        p[Frequency] = 1000;
        p[Resonance] = .707f;
    }
};
