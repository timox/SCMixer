// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
namespace studio {
// Messages carry a control index and the bits of a DSP float, never pointers.
constexpr UINT ready = WM_APP + 71, edit = WM_APP + 72, update = WM_APP + 73;
}
