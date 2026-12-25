// SPDX-License-Identifier: GPL-3.0-or-later
// Virtual MIDI device of a portable, for the other programs of the computer: a process of its own, so that a MIDI
// service that does not answer never holds the console nor the sound. Built with MSVC (C++/WinRT), against the
// Windows.Devices.Midi2 package of Microsoft (midi_device.py). Started by MidiDevice.h with the name of the device.
//
// Output, one line each: « port <n> » the UDP port where SuperCollider sends, then « ready » or « absent <reason> ».
// Afterwards « dropped » when the service refuses what is sent to the other programs, « recovered » when it takes it
// again. Input: « target <n> » the UDP port of SuperCollider, 0 for none. The end of the input removes the device.
// Between SuperCollider and this process, on the loopback interface: /mx/device/in and /mx/device/out, with the three
// bytes of a MIDI 1.0 channel message.
#include <winsock2.h>
#include <windows.h>
#include <winsvc.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Devices.Midi2.h>
#include <winrt/Windows.Devices.Midi2.Enumeration.h>
#include <winrt/Windows.Devices.Midi2.Transports.Virtual.h>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <iostream>
#include <string>
#include <thread>
#include <utility>

using namespace winrt::Windows::Devices::Midi2;
using namespace winrt::Windows::Devices::Midi2::Enumeration;
using namespace winrt::Windows::Devices::Midi2::Transports::Virtual;

namespace {
std::atomic<unsigned short> target{0};
SOCKET udp = INVALID_SOCKET;

void say(const char *line)
{
    std::printf("%s\n", line);
    std::fflush(stdout);
}
int absent(const std::string &reason)
{
    say(("absent " + reason).c_str());
    return 1;
}
sockaddr_in local(unsigned short port)
{
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    address.sin_port = htons(port);
    return address;
}
// State of the service, read before any call to the API: a service being stopped, or that never ends its start, would
// hold these calls.
DWORD serviceState(DWORD &error)
{
    DWORD state = 0;
    error = ERROR_SUCCESS;
    const auto manager = OpenSCManagerW(nullptr, nullptr, SC_MANAGER_CONNECT);
    if (!manager) {
        error = GetLastError();
        return 0;
    }
    if (const auto service = OpenServiceW(manager, L"MidiSrv", SERVICE_QUERY_STATUS)) {
        SERVICE_STATUS_PROCESS status{};
        DWORD bytes = 0;
        if (QueryServiceStatusEx(service, SC_STATUS_PROCESS_INFO, reinterpret_cast<BYTE *>(&status), sizeof status,
                                 &bytes))
            state = status.dwCurrentState;
        else
            error = GetLastError();
        CloseServiceHandle(service);
    } else
        error = GetLastError();
    CloseServiceHandle(manager);
    return state;
}

// Identity of the device for the service, the same from one opening to the next. Each model has its own, and so does
// each portable opened at the same time: the mutex is held until the end of the process.
std::wstring identity(const wchar_t *name)
{
    std::uint64_t hash = 14695981039346656037ull;
    for (auto letter = name; *letter; ++letter)
        hash = (hash ^ *letter) * 1099511628211ull;
    wchar_t base[32];
    std::swprintf(base, 32, L"scmixer-%016llx", static_cast<unsigned long long>(hash));
    for (int rank = 1; rank <= 16; ++rank) {
        const auto id = rank == 1 ? std::wstring(base) : base + (L"-" + std::to_wstring(rank));
        const auto held = CreateMutexW(nullptr, FALSE, (L"Local\\" + id).c_str());
        if (held && GetLastError() != ERROR_ALREADY_EXISTS)
            return id;
        if (held)
            CloseHandle(held);
    }
    return {};
}

// /mx/device/in ,iii
void toSuperCollider(int status, int first, int second)
{
    const auto port = target.load();
    if (!port)
        return;
    char packet[36] = "/mx/device/in";
    std::memcpy(packet + 16, ",iii", 5);
    const std::uint32_t words[3] = {htonl(status), htonl(first), htonl(second)};
    std::memcpy(packet + 24, words, sizeof words);
    const auto to = local(port);
    sendto(udp, packet, sizeof packet, 0, reinterpret_cast<const sockaddr *>(&to), sizeof to);
}
} // namespace

int wmain(int argc, wchar_t **argv)
{
    if (argc != 2)
        return 2;
    WSADATA data;
    if (WSAStartup(MAKEWORD(2, 2), &data))
        return absent("network");
    udp = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    auto mine = local(0);
    int size = sizeof mine;
    if (udp == INVALID_SOCKET || bind(udp, reinterpret_cast<sockaddr *>(&mine), sizeof mine)
        || getsockname(udp, reinterpret_cast<sockaddr *>(&mine), &size))
        return absent("network");
    say(("port " + std::to_string(ntohs(mine.sin_port))).c_str());

    DWORD error = 0;
    auto state = serviceState(error);
    for (int i = 0; state == SERVICE_START_PENDING && i < 40; ++i) {
        Sleep(250);
        state = serviceState(error);
    }
    if (error == ERROR_SERVICE_DOES_NOT_EXIST)
        return absent("service");
    // Stopped is fine: Windows starts the service on demand.
    if (state != SERVICE_RUNNING && state != SERVICE_STOPPED)
        return absent("state");

    winrt::init_apartment(winrt::apartment_type::multi_threaded);
    try {
        if (!MidiApi::EnsureServiceAvailable())
            return absent("service");
        if (!MidiVirtualDeviceManager::IsTransportAvailable())
            return absent("transport");
        const winrt::hstring name{argv[1]};
        const auto id = identity(argv[1]);
        if (id.empty())
            return absent("device");
        const auto session = MidiSession::Create(name);
        if (!session)
            return absent("session");
        MidiDeclaredEndpointInfo info{};
        info.Name(name);
        info.ProductInstanceId(id);
        info.SpecificationVersionMajor(1);
        info.SpecificationVersionMinor(1);
        info.SupportsMidi10Protocol(true);
        info.SupportsMidi20Protocol(false);
        info.HasStaticFunctionBlocks(true);
        info.DeclaredFunctionBlockCount(1);
        MidiVirtualDeviceCreationConfig config(name, L"Console SCMixer", L"SCMixer", info);
        // The programs that only know the MIDI ports of Windows see it too.
        config.CreateOnlyUmpEndpoints(false);
        MidiFunctionBlock block{};
        block.Number(0);
        block.Name(name);
        block.IsActive(true);
        block.Direction(MidiFunctionBlockDirection::Bidirectional);
        block.FirstGroup(MidiGroup(static_cast<std::uint8_t>(0)));
        block.GroupCount(1);
        config.FunctionBlocks().Append(block);
        const auto device = MidiVirtualDeviceManager::CreateVirtualDevice(config);
        if (!device)
            return absent("device");
        const auto connection
            = session.CreateEndpointConnection(device.DeviceEndpointDeviceId(), MidiEndpointConnectionSettings(false));
        if (!connection)
            return absent("device");
        const auto token = connection.MessageReceived([](const auto &, const MidiMessageReceivedEventArgs &args) {
            try {
                std::uint32_t words[4]{};
                // MIDI 1.0 channel messages; the clock and the rest do not concern the console.
                if (args.FillWords(words[0], words[1], words[2], words[3]) == 1 && words[0] >> 28 == 2)
                    toSuperCollider(words[0] >> 16 & 0xff, words[0] >> 8 & 0x7f, words[0] & 0x7f);
            } catch (...) {
                // A malformed message never ends the thread of the service.
            }
        });
        const auto added
            = connection.AddMessageProcessingPlugin(device) == MidiMessageProcessingPluginAddResult::Succeeded;
        const bool opened = added && connection.Open();
        if (opened) {
            say("ready");
            std::thread([connection] {
                winrt::init_apartment(winrt::apartment_type::multi_threaded);
                char packet[256];
                bool refused = false;
                ULONGLONG since = 0;
                for (;;) {
                    sockaddr_in from{};
                    int length = sizeof from;
                    const int bytes
                        = recvfrom(udp, packet, sizeof packet, 0, reinterpret_cast<sockaddr *>(&from), &length);
                    if (bytes == SOCKET_ERROR) {
                        // A closed port on the other side is reported here, and ends nothing.
                        if (WSAGetLastError() == WSAECONNRESET)
                            continue;
                        return;
                    }
                    // « /mx/device/out\0\0,iii\0\0\0\0 » and three words, from SuperCollider alone.
                    if (bytes != 36 || !target || ntohs(from.sin_port) != target
                        || std::memcmp(packet, "/mx/device/out", 15) || std::memcmp(packet + 16, ",iii", 5))
                        continue;
                    std::uint32_t values[3];
                    std::memcpy(values, packet + 24, sizeof values);
                    bool sent = false, closed = false;
                    try {
                        const auto result = connection.SendSingleMessageWords(
                            MidiClock::TimestampConstantSendImmediately(),
                            0x20000000u | (ntohl(values[0]) & 0xff) << 16 | (ntohl(values[1]) & 0x7f) << 8
                                | (ntohl(values[2]) & 0x7f));
                        sent = MidiEndpointConnection::SendMessageSucceeded(result);
                        closed
                            = (static_cast<std::uint32_t>(result)
                               & static_cast<std::uint32_t>(MidiSendMessageResults::EndpointConnectionClosedOrInvalid))
                            != 0;
                    } catch (...) {
                        // Told below, like any refusal.
                    }
                    // The device is gone: the console shows it at the end of this process.
                    if (closed) {
                        say("closed");
                        ExitProcess(1);
                    }
                    // One word at the first refusal, one when a quiet second has followed.
                    if (!sent) {
                        since = GetTickCount64();
                        if (!std::exchange(refused, true))
                            say("dropped");
                    } else if (refused && GetTickCount64() - since > 1000) {
                        refused = false;
                        say("recovered");
                    }
                }
            }).detach();
            std::string line;
            while (std::getline(std::cin, line))
                if (line.rfind("target ", 0) == 0)
                    target = static_cast<unsigned short>(std::strtoul(line.c_str() + 7, nullptr, 10));
        }
        // In this order, the service lets go of the device at once.
        target = 0;
        connection.MessageReceived(token);
        if (added)
            connection.RemoveMessageProcessingPlugin(device.PluginId());
        session.DisconnectEndpointConnection(connection.ConnectionId());
        session.Close();
        if (!opened)
            return absent("device");
    } catch (const winrt::hresult_error &failure) {
        char code[32];
        std::snprintf(code, sizeof code, "error 0x%08X", static_cast<unsigned>(failure.code().value));
        return absent(code);
    }
    // The detached thread waits in recvfrom: leaving the process ends it.
    std::fflush(stdout);
    ExitProcess(0);
}
