#pragma once
#include <algorithm>
#include <cstdlib>
#include <vector>

// Physical ports of the model (graph::ports): one-based first channel of each run of contiguous channels.
// Zero disconnects a port without renumbering the logical channels of the DSP.
struct PortRouting
{
    struct Spec
    {
        int width;
        bool input;
    };
    std::vector<Spec> specs;
    std::vector<int> first;
    PortRouting() = default;
    PortRouting(std::vector<Spec> ports, std::vector<int> start)
        : specs(std::move(ports))
        , first(std::move(start))
    {
        first.resize(specs.size());
    }
    int size() const { return int(specs.size()); }
    int channel(int port) const { return first[port]; }
    int width(int port) const { return specs[port].width; }
    bool input(int port) const { return specs[port].input; }
    // Logical channels of one direction, in port order: the DSP always sees every port.
    int logical(bool in) const
    {
        int n = 0;
        for (const auto &spec : specs)
            if (spec.input == in)
                n += spec.width;
        return n;
    }
    int count(bool in = false) const
    {
        int n = 0;
        for (int i = 0; i < size(); i++)
            if (specs[i].input == in && first[i])
                n += specs[i].width;
        return n;
    }
    int last(bool in = false) const
    {
        int n = 0;
        for (int i = 0; i < size(); i++)
            if (specs[i].input == in && first[i])
                n = std::max(n, first[i] + specs[i].width - 1);
        return n;
    }
    bool overlap(bool in = false) const
    {
        for (int i = 0; i < size(); i++)
            for (int j = 0; j < i; j++)
                if (specs[i].input == in && specs[j].input == in && first[i] && first[j]
                    && first[i] < first[j] + specs[j].width && first[j] < first[i] + specs[i].width)
                    return true;
        return false;
    }
    // One-based physical channel of a logical channel, or 0 when its port is disconnected.
    int physical(bool in, int logical) const
    {
        for (int i = 0; i < size(); i++) {
            if (specs[i].input != in)
                continue;
            if (logical < specs[i].width)
                return first[i] ? first[i] + logical : 0;
            logical -= specs[i].width;
        }
        return 0;
    }
    // ASIO only receives enabled ports. Each slot maps back to one logical DSP channel.
    template<class Assign> void map(Assign assign) const
    {
        int slot = 0, base[2] = {0, 0};
        for (int i = 0; i < size(); i++) {
            const int side = specs[i].input ? 0 : 1;
            if (first[i])
                for (int c = 0; c < specs[i].width; c++)
                    assign(slot++, base[side] + c, first[i] - 1 + c, specs[i].input);
            base[side] += specs[i].width;
        }
    }
};
