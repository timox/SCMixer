#include "processor.h"

#include "ids.h"
#include "base/source/fstreamer.h"
#include "pluginterfaces/vst/ivstparameterchanges.h"

#include <algorithm>
#include <array>

namespace scmixer::eq3::vst3 {
namespace {

constexpr Steinberg::int32 kStateVersion = 1;

constexpr std::array<Steinberg::Vst::ParamValue, kParameterCount> kDefaults = {
    0.0, 0.5, 0.125, (0.5 - 0.1) / 0.9,
    0.5, (1000.0 - 100.0) / 4900.0, (0.7 - 0.05) / 9.95,
    0.5, (8000.0 - 2000.0) / 18000.0, (0.5 - 0.1) / 0.9,
};

float linear(Steinberg::Vst::ParamValue value, float low, float high) {
  return low + static_cast<float>(std::clamp(value, 0.0, 1.0)) * (high - low);
}

} // namespace

Processor::Processor() : parameters_(kDefaults) {
  setControllerClass(Steinberg::FUID::fromTUID(ControllerUid));
}

Steinberg::tresult PLUGIN_API Processor::initialize(Steinberg::FUnknown* context) {
  const auto result = AudioEffect::initialize(context);
  if (result == Steinberg::kResultOk) {
    addAudioInput(STR16("Stereo input"), Steinberg::Vst::SpeakerArr::kStereo);
    addAudioOutput(STR16("Stereo output"), Steinberg::Vst::SpeakerArr::kStereo);
  }
  return result;
}

Steinberg::tresult PLUGIN_API Processor::setBusArrangements(Steinberg::Vst::SpeakerArrangement* inputs, Steinberg::int32 numIns,
                                                              Steinberg::Vst::SpeakerArrangement* outputs, Steinberg::int32 numOuts) {
  if (numIns != 1 || numOuts != 1 || inputs[0] != Steinberg::Vst::SpeakerArr::kStereo || outputs[0] != Steinberg::Vst::SpeakerArr::kStereo) {
    return Steinberg::kResultFalse;
  }
  return AudioEffect::setBusArrangements(inputs, numIns, outputs, numOuts);
}

Steinberg::tresult PLUGIN_API Processor::setupProcessing(Steinberg::Vst::ProcessSetup& setup) {
  const auto result = AudioEffect::setupProcessing(setup);
  if (result == Steinberg::kResultOk) {
    eq_.prepare(processSetup.sampleRate);
    syncDsp();
  }
  return result;
}

Steinberg::tresult PLUGIN_API Processor::setProcessing(Steinberg::TBool state) {
  if (state) eq_.reset();
  return Steinberg::kResultOk;
}

Steinberg::tresult PLUGIN_API Processor::process(Steinberg::Vst::ProcessData& data) {
  // shortcut: traitement float 32 bits seulement, ajouter le chemin double précision si un hôte cible l’exige.
  if (data.symbolicSampleSize != Steinberg::Vst::kSample32) return Steinberg::kResultFalse;

  std::array<Steinberg::Vst::IParamValueQueue*, kParameterCount> queues {};
  std::array<Steinberg::int32, kParameterCount> points {};
  std::array<Steinberg::int32, kParameterCount> next {};
  if (data.inputParameterChanges) {
    for (Steinberg::int32 i = 0; i < data.inputParameterChanges->getParameterCount(); ++i) {
      auto* queue = data.inputParameterChanges->getParameterData(i);
      if (queue && queue->getParameterId() < kParameterCount) {
        const auto id = static_cast<size_t>(queue->getParameterId());
        queues[id] = queue;
        points[id] = queue->getPointCount();
      }
    }
  }

  if (data.numSamples == 0 || data.numInputs == 0 || data.numOutputs == 0 || !data.inputs[0].channelBuffers32 || !data.outputs[0].channelBuffers32) {
    bool changed = false;
    for (Steinberg::Vst::ParamID id = 0; id < kParameterCount; ++id) {
      if (queues[id] && points[id] > 0) {
        Steinberg::int32 offset = 0;
        Steinberg::Vst::ParamValue value = 0.0;
        if (queues[id]->getPoint(points[id] - 1, offset, value) == Steinberg::kResultOk) {
          setParameter(id, value);
          changed = true;
        }
      }
    }
    if (changed) syncDsp();
    return Steinberg::kResultOk;
  }

  auto* inputLeft = data.inputs[0].channelBuffers32[0];
  auto* inputRight = data.inputs[0].channelBuffers32[1];
  auto* outputLeft = data.outputs[0].channelBuffers32[0];
  auto* outputRight = data.outputs[0].channelBuffers32[1];
  if (!inputLeft || !inputRight || !outputLeft || !outputRight) return Steinberg::kResultOk;

  for (Steinberg::int32 sample = 0; sample < data.numSamples; ++sample) {
    bool changed = false;
    for (Steinberg::Vst::ParamID id = 0; id < kParameterCount; ++id) {
      while (queues[id] && next[id] < points[id]) {
        Steinberg::int32 offset = 0;
        Steinberg::Vst::ParamValue value = 0.0;
        if (queues[id]->getPoint(next[id], offset, value) != Steinberg::kResultOk || offset > sample) break;
        ++next[id];
        if (offset == sample) {
          setParameter(id, value);
          changed = true;
        }
      }
    }
    if (changed) syncDsp();
    outputLeft[sample] = inputLeft[sample];
    outputRight[sample] = inputRight[sample];
    eq_.process(outputLeft + sample, outputRight + sample, 1);
  }
  return Steinberg::kResultOk;
}

Steinberg::tresult PLUGIN_API Processor::setState(Steinberg::IBStream* state) {
  if (!state) return Steinberg::kResultFalse;
  Steinberg::IBStreamer streamer(state, kLittleEndian);
  Steinberg::int32 version = 0;
  if (!streamer.readInt32(version) || version != kStateVersion) return Steinberg::kResultFalse;
  for (auto& parameter : parameters_) {
    float value = 0.0F;
    if (!streamer.readFloat(value)) return Steinberg::kResultFalse;
    parameter = std::clamp(static_cast<Steinberg::Vst::ParamValue>(value), 0.0, 1.0);
  }
  syncDsp();
  return Steinberg::kResultOk;
}

Steinberg::tresult PLUGIN_API Processor::getState(Steinberg::IBStream* state) {
  if (!state) return Steinberg::kResultFalse;
  Steinberg::IBStreamer streamer(state, kLittleEndian);
  if (!streamer.writeInt32(kStateVersion)) return Steinberg::kResultFalse;
  for (const auto parameter : parameters_) {
    if (!streamer.writeFloat(static_cast<float>(parameter))) return Steinberg::kResultFalse;
  }
  return Steinberg::kResultOk;
}

void Processor::setParameter(Steinberg::Vst::ParamID id, Steinberg::Vst::ParamValue value) {
  if (id < kParameterCount) parameters_[id] = std::clamp(value, 0.0, 1.0);
}

void Processor::syncDsp() {
  Parameters parameters;
  parameters.bypass = parameters_[kBypass] >= 0.5;
  parameters.lowGainDb = linear(parameters_[kLowGain], -12.0F, 12.0F);
  parameters.lowFrequencyHz = linear(parameters_[kLowFrequency], 20.0F, 500.0F);
  parameters.lowSlope = linear(parameters_[kLowSlope], 0.1F, 1.0F);
  parameters.midGainDb = linear(parameters_[kMidGain], -12.0F, 12.0F);
  parameters.midFrequencyHz = linear(parameters_[kMidFrequency], 100.0F, 5000.0F);
  parameters.midQ = linear(parameters_[kMidQ], 0.05F, 10.0F);
  parameters.highGainDb = linear(parameters_[kHighGain], -12.0F, 12.0F);
  parameters.highFrequencyHz = linear(parameters_[kHighFrequency], 2000.0F, 20000.0F);
  parameters.highSlope = linear(parameters_[kHighSlope], 0.1F, 1.0F);
  eq_.setParameters(parameters);
}

} // namespace scmixer::eq3::vst3
