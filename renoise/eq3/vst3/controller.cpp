#include "controller.h"

#include "ids.h"
#include "base/source/fstreamer.h"
#include "public.sdk/source/vst/vstparameters.h"

#include <array>

namespace scmixer::eq3::vst3 {
namespace {

constexpr Steinberg::int32 kStateVersion = 1;

} // namespace

Steinberg::tresult PLUGIN_API Controller::initialize(Steinberg::FUnknown* context) {
  const auto result = EditController::initialize(context);
  if (result != Steinberg::kResultOk) return result;

  parameters.addParameter(STR16("Bypass"), nullptr, 1, 0.0, Steinberg::Vst::ParameterInfo::kCanAutomate | Steinberg::Vst::ParameterInfo::kIsBypass, kBypass);
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("Low gain"), kLowGain, STR16("dB"), -12.0, 12.0, 0.0));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("Low frequency"), kLowFrequency, STR16("Hz"), 20.0, 500.0, 80.0));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("Low slope"), kLowSlope, nullptr, 0.1, 1.0, 0.5));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("Mid gain"), kMidGain, STR16("dB"), -12.0, 12.0, 0.0));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("Mid frequency"), kMidFrequency, STR16("Hz"), 100.0, 5000.0, 1000.0));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("Mid Q"), kMidQ, nullptr, 0.05, 10.0, 0.7));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("High gain"), kHighGain, STR16("dB"), -12.0, 12.0, 0.0));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("High frequency"), kHighFrequency, STR16("Hz"), 2000.0, 20000.0, 8000.0));
  parameters.addParameter(new Steinberg::Vst::RangeParameter(STR16("High slope"), kHighSlope, nullptr, 0.1, 1.0, 0.5));
  return Steinberg::kResultOk;
}

Steinberg::tresult PLUGIN_API Controller::setComponentState(Steinberg::IBStream* state) {
  if (!state) return Steinberg::kResultFalse;
  Steinberg::IBStreamer streamer(state, kLittleEndian);
  Steinberg::int32 version = 0;
  if (!streamer.readInt32(version) || version != kStateVersion) return Steinberg::kResultFalse;
  for (Steinberg::Vst::ParamID id = 0; id < kParameterCount; ++id) {
    float value = 0.0F;
    if (!streamer.readFloat(value)) return Steinberg::kResultFalse;
    setParamNormalized(id, value);
  }
  return Steinberg::kResultOk;
}

} // namespace scmixer::eq3::vst3
