#include "controller.h"
#include "ids.h"
#include "processor.h"

#include "public.sdk/source/main/pluginfactory_constexpr.h"

#define stringPluginName "SCMixer EQ3"
#define stringCompanyName "SCMixer"
#define stringCompanyWeb "https://github.com/timox/SCMixer"
#define stringCompanyEmail ""
#define stringPluginVersion "0.1.0"

BEGIN_FACTORY_DEF(stringCompanyName, stringCompanyWeb, stringCompanyEmail, 2)

DEF_CLASS(scmixer::eq3::vst3::ProcessorUid, Steinberg::PClassInfo::kManyInstances,
          kVstAudioEffectClass, stringPluginName, Steinberg::Vst::kDistributable,
          "Fx|EQ", stringPluginVersion, kVstVersionString,
          scmixer::eq3::vst3::Processor::createInstance, nullptr)

DEF_CLASS(scmixer::eq3::vst3::ControllerUid, Steinberg::PClassInfo::kManyInstances,
          kVstComponentControllerClass, "SCMixer EQ3 Controller", 0, "",
          stringPluginVersion, kVstVersionString,
          scmixer::eq3::vst3::Controller::createInstance, nullptr)

END_FACTORY
