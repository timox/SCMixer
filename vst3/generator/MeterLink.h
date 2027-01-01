// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "MeterConfig.h"
#include <array>
#include <cstring>
#include <string>

namespace studio {
constexpr UINT levels = WM_APP + 74, resetLevels = WM_APP + 75;
constexpr unsigned context = 0x53434d31;
using Frames = std::array<StereoProbe::Frame, stripCount + meterPoints>;
static_assert(std::is_trivially_copyable_v<Frames>);

// One bounded mailbox per child. Only the VST controller and Qt touch it.
// The producer never waits for a blocked or hidden editor.
struct Mailbox {
    LONG pending;
    LONG consumed;
    double peak;
    Frames frames;
};
class MeterLink
{
    HANDLE mapping = nullptr;
    Mailbox *box = nullptr;
public:
    MeterLink() = default;
    MeterLink(const MeterLink &) = delete;
    MeterLink &operator=(const MeterLink &) = delete;
    ~MeterLink() { close(); }
    void close()
    {
        if (box)
            UnmapViewOfFile(box);
        if (mapping)
            CloseHandle(mapping);
        box = nullptr;
        mapping = nullptr;
    }
    bool open(HWND bridge, bool create)
    {
        DWORD pid = 0;
        GetWindowThreadProcessId(bridge, &pid);
        auto name = L"Local\\SCMixerMeter-" + std::to_wstring(pid) + L"-" +
                    std::to_wstring(reinterpret_cast<uintptr_t>(bridge));
        if (create) {
            mapping = CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0, sizeof(Mailbox), name.c_str());
            if (!mapping || GetLastError() == ERROR_ALREADY_EXISTS)
                return false;
        } else
            mapping = OpenFileMappingW(FILE_MAP_WRITE, FALSE, name.c_str());
        if (mapping)
            box = static_cast<Mailbox *>(MapViewOfFile(mapping, FILE_MAP_WRITE, 0, 0, sizeof(Mailbox)));
        return box != nullptr;
    }
    void publish(HWND panel, const void *data)
    {
        if (!box || InterlockedCompareExchange(&box->pending, 1, 0) != 0)
            return;
        std::memcpy(&box->frames, data, sizeof(Frames));
        InterlockedExchange(&box->pending, 2);
        if (!PostMessageW(panel, levels, 0, 0))
            InterlockedExchange(&box->pending, 0);
    }
    template<class Feed> void consume(Feed feed)
    {
        if (!box || InterlockedCompareExchange(&box->pending, 3, 2) != 2)
            return;
        Frames copy;
        std::memcpy(&copy, &box->frames, sizeof copy);
        if (feed(copy)) {
            box->peak = copy[0].peak;
            InterlockedIncrement(&box->consumed);
        }
        InterlockedExchange(&box->pending, 0);
    }
    double lastPeak() const { return box->peak; }
    LONG received() const { return InterlockedCompareExchange(&box->consumed, 0, 0); }
};
}
