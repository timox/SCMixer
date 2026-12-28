// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#ifdef _WIN32
// Link's ThreadFactory requires the Windows 10 1607 API. MinGW 13.1's
// processthreadsapi.h omits its declaration; bind that exact system API, with
// no replacement implementation or older-Windows fallback.
#if _WIN32_WINNT < 0x0A00 || NTDDI_VERSION < 0x0A000002
#error LinkFilePlayer requires Windows 10 1607 or later
#endif
#include <Windows.h>
extern "C" WINBASEAPI HRESULT WINAPI SetThreadDescription(HANDLE, PCWSTR);
// This official platform header loads iphlpapi/urlmon and their COM macros.
// Load it before isolating Channels.hpp, rather than undefining too early.
#include <ableton/platforms/windows/ScanIpIfAddrs.hpp>
// COM's global interface macro must not rewrite SDK identifiers.
#pragma push_macro("interface")
#undef interface
#endif
#include <link-audio/audio.h> // TimoxVasio link-audio/audio.h at the recorded revision
#ifdef _WIN32
#pragma pop_macro("interface")
#endif

