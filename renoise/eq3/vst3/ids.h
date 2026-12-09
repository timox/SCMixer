#pragma once

#include "pluginterfaces/base/funknown.h"
#include "pluginterfaces/vst/vsttypes.h"

namespace scmixer::eq3::vst3 {

enum ParameterId : Steinberg::Vst::ParamID {
  kBypass = 0,
  kLowGain,
  kLowFrequency,
  kLowSlope,
  kMidGain,
  kMidFrequency,
  kMidQ,
  kHighGain,
  kHighFrequency,
  kHighSlope,
  kParameterCount,
};

static DECLARE_UID(ProcessorUid, 0x266552A2, 0xC6AB4CC0, 0xA9F7B8B0, 0xA447E234);
static DECLARE_UID(ControllerUid, 0x2D7020B9, 0x4A7145F0, 0x9FABC6D1, 0xBB6E28F9);

} // namespace scmixer::eq3::vst3
