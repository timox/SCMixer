#pragma once
#include <algorithm>
#include <array>
#include <cstdlib>

// One-based stereo pairs. Zero disconnects a pair, without renumbering DSP buses.
template<int Inputs, int Outputs> struct StereoRouting
{
    static constexpr int inputs = Inputs, outputs = Outputs;
    int first[Inputs + Outputs]{};
    int channel(int strip) const { return first[strip]; }
    int begin(bool input) const { return input ? 0 : Inputs; }
    int end(bool input) const { return input ? Inputs : Inputs + Outputs; }
    int count(bool input = false) const
    {
        int n = 0;
        for (int i = begin(input); i < end(input); i++)
            if (first[i])
                n += 2;
        return n;
    }
    int last(bool input = false) const
    {
        int n = 0;
        for (int i = begin(input); i < end(input); i++)
            if (first[i])
                n = std::max(n, first[i] + 1);
        return n;
    }
    bool overlap(bool input = false) const
    {
        for (int i = begin(input); i < end(input); i++)
            for (int j = begin(input); j < i; j++)
                if (first[i] && first[j] && std::abs(first[i] - first[j]) < 2)
                    return true;
        return false;
    }
    // ASIO only receives enabled pairs. Each slot maps back to one DSP channel.
    template<class Assign> void map(Assign assign) const
    {
        int slot = 0;
        for (int i = 0; i < Inputs + Outputs; i++)
            if (first[i])
                for (int side = 0; side < 2; side++)
                    assign(slot++, i * 2 + side, first[i] - 1 + side, i < Inputs);
    }
};
