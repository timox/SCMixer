#include "public.sdk/source/main/pluginfactory.h"
#include "public.sdk/source/vst/vstaudioeffect.h"
#include "public.sdk/source/vst/vsteditcontroller.h"

using namespace Steinberg;
using namespace Steinberg::Vst;

static const FUID processorId(0x24451b87, 0x966648e6, 0xb3003742, 0x1af68d0a);
static const FUID controllerId(0x76be23b6, 0x49b14544, 0x908edc06, 0x8bac0ead);

class Eight final : public AudioEffect {
public:
    Eight() { setControllerClass(controllerId); }
    tresult PLUGIN_API initialize(FUnknown* context) override {
        const auto result = AudioEffect::initialize(context);
        if (result != kResultOk) return result;
        addAudioInput(STR16("In"), SpeakerArr::k71Music);
        addAudioOutput(STR16("Out"), SpeakerArr::k71Music);
        return kResultOk;
    }
    tresult PLUGIN_API process(ProcessData& data) override {
        if (data.numSamples == 0) return kResultOk;
        if (data.symbolicSampleSize != kSample32 || data.numInputs != 1 || data.numOutputs != 1 ||
            data.inputs[0].numChannels != 8 || data.outputs[0].numChannels != 8) return kResultFalse;
        for (int channel = 0; channel < 8; ++channel) {
            for (int i = 0; i < data.numSamples; ++i) {
                data.outputs[0].channelBuffers32[channel][i] = data.inputs[0].channelBuffers32[channel][i] * 0.5f;
            }
        }
        data.outputs[0].silenceFlags = data.inputs[0].silenceFlags;
        return kResultOk;
    }
};

static FUnknown* makeProcessor(void*) { return static_cast<IAudioProcessor*>(new Eight); }
static FUnknown* makeController(void*) { return static_cast<IEditController*>(new EditController); }

BEGIN_FACTORY_DEF("SCMixer", "", "")
DEF_CLASS2(INLINE_UID_FROM_FUID(processorId), PClassInfo::kManyInstances, kVstAudioEffectClass,
           "SCMixer Eight", kDistributable, "Fx", "1.0", kVstVersionString, makeProcessor)
DEF_CLASS2(INLINE_UID_FROM_FUID(controllerId), PClassInfo::kManyInstances, kVstComponentControllerClass,
           "SCMixer Eight Controller", 0, "", "1.0", kVstVersionString, makeController)
END_FACTORY
