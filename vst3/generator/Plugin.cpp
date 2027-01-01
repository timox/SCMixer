// SPDX-License-Identifier: GPL-3.0-or-later
#include "public.sdk/source/vst/vstaudioeffect.h"
#include "public.sdk/source/vst/vsteditcontroller.h"
#include "public.sdk/source/main/pluginfactory_constexpr.h"
#include "pluginterfaces/vst/ivstparameterchanges.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"
#include "pluginterfaces/base/ustring.h"
#include "base/source/fstreamer.h"
#ifdef _WIN32
#include <windows.h>
#include <bit>
#include <filesystem>
#include <vector>
#include "Messages.h"
#include <Probe.h>
#include "MeterLink.h"
#include "public.sdk/source/vst/utility/dataexchange.h"
#include <map>
extern "C" IMAGE_DOS_HEADER __ImageBase;
#endif
#include <array>
#include "Graph.h"
#include "Model.h"

using namespace Steinberg;
using namespace Steinberg::Vst;
namespace {
constexpr int channels = graph::outputCount;
constexpr int auxChannels = graph::inputCount - channels;
constexpr bool aux = auxChannels > 0;
constexpr auto auxLayout = auxChannels == 2 ? SpeakerArr::kStereo : SpeakerArr::kMono;
constexpr auto layout = channels == 1 ? SpeakerArr::kMono : SpeakerArr::kStereo;
static_assert(graph::hostLane >= 0 && graph::portCount == 0 && (channels == 1 || channels == 2));
static_assert(auxChannels >= 0 && auxChannels <= 2);
constexpr int count = graph::controlCount;
constexpr int parameterCount = count + int(extras.size());
constexpr int stateVersion = extras.empty() ? 1 : 2;
using State = std::array<double, parameterCount + 1>;
int32 hostFlags(int i)
{
    return hostAutomatable[i] ? ParameterInfo::kCanAutomate : ParameterInfo::kIsHidden;
}
ParamID tag(int i)
{
    return i == parameterCount ? 0 : tags[i];
}
double initial(int i)
{
    if (i == parameterCount)
        return 0;
    if (i >= count) {
        const auto &extra = extras[i - count];
        return graph::values[extra.value].initial / (extra.level ? 4. : 1.);
    }
    const auto &c = graph::controls[i];
    return std::clamp((double(graph::values[c.value].initial) - c.min) / (c.max - c.min), 0., 1.);
}

bool readState(IBStream *stream, State &s)
{
    if (!stream)
        return false;
    IBStreamer io(stream, kLittleEndian);
    int32 version, n;
    if (!io.readInt32(version) || (version != 1 && version != stateVersion) || !io.readInt32(n)
        || n != (version == 1 ? count : parameterCount) + 1)
        return false;
    // A v1 preset never contains insert switches, even after a v2 preset was loaded.
    for (int i = count; i < parameterCount; ++i)
        s[i] = initial(i);
    std::array<bool, parameterCount + 1> seen{};
    for (int k = 0; k < n; ++k) {
        uint32 id;
        double v;
        if (!io.readInt32u(id) || !io.readDouble(v) || !(v >= 0 && v <= 1))
            return false;
        int i = 0;
        while (i <= parameterCount && tag(i) != id)
            ++i;
        if (i > parameterCount || seen[i])
            return false;
        if (i >= count && i < parameterCount && (version == 1 || (!extras[i - count].level && v != 0 && v != 1)))
            return false;
        seen[i] = true;
        s[i] = v;
    }
    return true;
}

class Controller final : public EditController
#ifdef _WIN32
    , public IDataExchangeReceiver
#endif
{
public:
#ifdef _WIN32
    OBJ_METHODS(Controller, EditController)
    DEFINE_INTERFACES
        DEF_INTERFACE(IDataExchangeReceiver)
    END_DEFINE_INTERFACES(EditController)
    REFCOUNT_METHODS(EditController)

    DataExchangeReceiverHandler receiver{this};
    std::map<HWND, studio::MeterLink *> displays;
    std::vector<HWND> panels;
    void PLUGIN_API queueOpened(DataExchangeUserContextID, uint32, TBool &background) override
    {
        background = false;
    }
    void PLUGIN_API queueClosed(DataExchangeUserContextID id) override
    {
        if (id == studio::context)
            for (auto panel : panels)
                PostMessageW(panel, studio::resetLevels, 0, 0);
    }
    void PLUGIN_API onDataExchangeBlocksReceived(DataExchangeUserContextID id, uint32 n,
                                                 DataExchangeBlock *blocks, TBool background) override
    {
        if (background || id != studio::context || !blocks || !n)
            return;
        // Preserve short peaks even when the host batches several observations.
        // IMessage buffers need not have the alignment of a double.
        studio::Frames latest{}, earlier{};
        for (uint32 b = 0; b < n; ++b) {
            if (!blocks[b].data || blocks[b].size != sizeof(latest))
                return;
            if (b)
                earlier = latest;
            std::memcpy(&latest, blocks[b].data, sizeof(latest));
            if (b)
                for (size_t i = 0; i < latest.size(); ++i) {
                    latest[i].peak = std::max(latest[i].peak, earlier[i].peak);
                    latest[i].truePeak = std::max(latest[i].truePeak, earlier[i].truePeak);
                    latest[i].invalid = std::max(latest[i].invalid, earlier[i].invalid);
                }
        }
        for (auto [panel, link] : displays)
            link->publish(panel, &latest);
    }
    tresult PLUGIN_API notify(IMessage *message) override
    {
        if (!message || !message->getMessageID())
            return kInvalidArgument;
        return receiver.onMessage(message) ? kResultOk : EditController::notify(message);
    }
    IPlugView *PLUGIN_API createView(FIDString name) override;
    void send(HWND panel, int i)
    {
        const auto plain = float(normalizedParamToPlain(tags[i], getParamNormalized(tags[i])));
        PostMessageW(panel, studio::update, i, std::bit_cast<uint32_t>(plain));
    }
    tresult PLUGIN_API setParamNormalized(ParamID id, ParamValue value) override
    {
        if (!std::isfinite(value))
            return kInvalidArgument;
        const auto result = EditController::setParamNormalized(id, value);
        if (result == kResultOk && id != 0)
            for (int i = 0; i < parameterCount; ++i)
                if (tags[i] == id) {
                    for (auto panel : panels)
                        send(panel, i);
                    break;
                }
        return result;
    }
#endif
    static FUnknown *create(void *) { return static_cast<IEditController *>(new Controller); }
    tresult PLUGIN_API initialize(FUnknown *host) override
    {
        auto r = EditController::initialize(host);
        if (r != kResultOk)
            return r;
        for (int i = 0; i < count; ++i) {
            const auto &c = graph::controls[i];
            String128 title{}, unit{};
            UString(title, 128).fromAscii((std::to_string(c.op + 1) + " " + graph::values[c.value].control).c_str());
            UString(unit, 128).fromAscii(c.unit ? c.unit : "");
            parameters.addParameter(new RangeParameter(title, tags[i], unit, c.min, c.max,
                                                       c.min + initial(i) * (c.max - c.min), c.boolean ? 1 : 0, hostFlags(i)));
        }
        auto *bypass
            = new StringListParameter(STR16("Bypass"), 0, nullptr,
                                      ParameterInfo::kCanAutomate | ParameterInfo::kIsBypass | ParameterInfo::kIsList);
        bypass->appendString(STR16("Off"));
        bypass->appendString(STR16("On"));
        parameters.addParameter(bypass);
        // Keep the original host enumeration, including the sole kIsBypass.
        for (int i = count; i < parameterCount; ++i) {
            const auto &extra = extras[i - count];
            if (extra.level) {
                // Same linear gain interval as band.level in SCMixer portable-values.js.
                String128 title{};
                UString(title, 128).fromAscii(("Branch " + std::to_string(extra.number) + " gain").c_str());
                parameters.addParameter(new RangeParameter(title, tags[i], nullptr, 0., 4., initial(i) * 4., 0, hostFlags(i)));
                continue;
            }
            ParameterInfo info{};
            info.id = tags[i];
            info.defaultNormalizedValue = initial(i);
            info.stepCount = -1; // appendString increments it for each choice
            info.flags = hostFlags(i) | ParameterInfo::kIsList;
            const auto title = std::to_string(extras[i - count].number) + " Stage bypass";
            UString(info.title, 128).fromAscii(title.c_str());
            auto *stage = new StringListParameter(info);
            stage->appendString(STR16("Active"));
            stage->appendString(STR16("Bypassed"));
            parameters.addParameter(stage);
        }
        return kResultOk;
    }
    tresult PLUGIN_API setComponentState(IBStream *stream) override
    {
        State s;
        if (!readState(stream, s))
            return kResultFalse;
        for (int i = 0; i <= parameterCount; ++i)
            setParamNormalized(tag(i), s[i]);
        return kResultOk;
    }
};

#ifdef _WIN32
#include "StudioView.h"
#include "MeterSource.h"
#endif

class Processor final : public AudioEffect
{
#ifdef _WIN32
    std::unique_ptr<MeterSource> meters;
    DataExchangeHandler exchange{this, [](DataExchangeHandler::Config &config, const ProcessSetup &) {
        config.blockSize = sizeof(studio::Frames);
        config.numBlocks = 8;
        config.userContextID = studio::context;
        return true;
    }};
    std::atomic<bool> watching{false}, restartMeters{false};
#endif
    graph::Values values;
    std::unique_ptr<graph::Executor> executor;
    std::array<std::atomic<double>, parameterCount + 1> state{};
    struct Automation
    {
        IParamValueQueue *queue;
        int parameter;
        int32 point;
    };
    std::array<Automation, parameterCount + 1> automation{};
    void apply(int i, double v)
    {
        if (!std::isfinite(v))
            return;
        v = std::clamp(v, 0., 1.);
        if (i < count) {
            const auto &c = graph::controls[i];
            if (c.boolean)
                v = v >= 0.5;
            values.at(c.value).store(float(c.min + v * (c.max - c.min)), std::memory_order_relaxed);
        } else if (i < parameterCount) {
            const auto &extra = extras[i - count];
            if (!extra.level)
                v = v >= .5;
            values.at(extra.value).store(float(extra.level ? v * 4. : v), std::memory_order_relaxed);
        }
        state[i].store(v, std::memory_order_relaxed);
    }

public:
#ifdef _WIN32
    tresult PLUGIN_API connect(IConnectionPoint *other) override
    {
        auto result = AudioEffect::connect(other);
        if (result == kResultOk)
            exchange.onConnect(other, getHostContext());
        return result;
    }
    tresult PLUGIN_API disconnect(IConnectionPoint *other) override
    {
        watching.store(false);
        exchange.onDisconnect(other);
        return AudioEffect::disconnect(other);
    }
    tresult PLUGIN_API notify(IMessage *message) override
    {
        if (!message || !message->getMessageID())
            return kInvalidArgument;
        if (!strcmp(message->getMessageID(), "studio.meters.on")) {
            restartMeters.store(true);
            watching.store(true);
        } else if (!strcmp(message->getMessageID(), "studio.meters.off"))
            watching.store(false);
        else
            return AudioEffect::notify(message);
        return kResultOk;
    }
#endif
    Processor()
    {
        setControllerClass(FUID::fromTUID(ControllerUid));
        processContextRequirements.needTempo().needProjectTimeMusic();
        for (int i = 0; i <= parameterCount; ++i)
            apply(i, initial(i));
    }
    static FUnknown *create(void *) { return static_cast<IAudioProcessor *>(new Processor); }
    tresult PLUGIN_API initialize(FUnknown *host) override
    {
        auto r = AudioEffect::initialize(host);
        if (r != kResultOk)
            return r;
        addAudioInput(STR16("Input"), layout);
        if (aux)
            addAudioInput(STR16("Sidechain"), auxLayout, kAux, 0);
        addAudioOutput(STR16("Output"), layout);
        return kResultOk;
    }
    tresult PLUGIN_API setBusArrangements(SpeakerArrangement *in, int32 ni, SpeakerArrangement *out, int32 no) override
    {
        if (!in || !out || ni != 1 + aux || no != 1 || in[0] != layout || out[0] != layout
            || (aux && in[1] != auxLayout))
            return kResultFalse;
        return AudioEffect::setBusArrangements(in, ni, out, no);
    }
    tresult PLUGIN_API setupProcessing(ProcessSetup &setup) override
    {
        if (setup.symbolicSampleSize != kSample32 || !(setup.sampleRate >= 1 && setup.sampleRate <= INT32_MAX)
            || std::floor(setup.sampleRate) != setup.sampleRate || setup.maxSamplesPerBlock < 1)
            return kResultFalse;
        return AudioEffect::setupProcessing(setup);
    }
    tresult PLUGIN_API setActive(TBool on) override
    {
        try {
#ifdef _WIN32
            if (on && getPeer()) {
                meters = std::make_unique<MeterSource>(int(processSetup.sampleRate));
                exchange.onActivate(processSetup);
            } else {
                exchange.onDeactivate();
                meters.reset();
            }
#endif
            if (on)
                executor = std::make_unique<graph::Executor>(values, int(processSetup.sampleRate));
            else
                executor.reset();
        } catch (...) {
            return kResultFalse;
        }
        return AudioEffect::setActive(on);
    }
    tresult PLUGIN_API setState(IBStream *stream) override
    {
        State s;
        if (!readState(stream, s))
            return kResultFalse;
        for (int i = 0; i <= parameterCount; ++i)
            apply(i, s[i]);
        return kResultOk;
    }
    tresult PLUGIN_API getState(IBStream *stream) override
    {
        if (!stream)
            return kResultFalse;
        IBStreamer io(stream, kLittleEndian);
        if (!io.writeInt32(stateVersion) || !io.writeInt32(parameterCount + 1))
            return kResultFalse;
        for (int i = 0; i <= parameterCount; ++i)
            if (!io.writeInt32u(tag(i)) || !io.writeDouble(state[i].load()))
                return kResultFalse;
        return kResultOk;
    }
    uint32 PLUGIN_API getTailSamples() override { return kInfiniteTail; }
    tresult PLUGIN_API process(ProcessData &d) override
    {
        if (d.numSamples < 0 || d.numSamples > processSetup.maxSamplesPerBlock || d.symbolicSampleSize != kSample32)
            return kResultFalse;
        const bool flush = !d.numSamples || !d.numInputs || !d.numOutputs;
        if (!flush
            && (!executor || !d.inputs || !d.outputs || d.inputs[0].numChannels != channels
                || d.outputs[0].numChannels != channels || !d.inputs[0].channelBuffers32
                || !d.outputs[0].channelBuffers32))
            return kResultFalse;
        // Split at host automation offsets as well as the graph's internal block boundary.
        auto changes = d.inputParameterChanges;
        int active = 0;
        for (int q = 0; changes && q < changes->getParameterCount(); ++q) {
            auto *queue = changes->getParameterData(q);
            if (!queue)
                continue;
            const auto id = queue->getParameterId();
            int i = 0;
            while (i <= parameterCount && tag(i) != id)
                ++i;
            if (i <= parameterCount && active <= parameterCount)
                automation[active++] = {queue, i, 0};
        }
        for (int start = 0;;) {
            int length = std::min(graph::Frames, d.numSamples - start);
            for (int q = 0; q < active; ++q) {
                auto &[queue, i, p] = automation[q];
                for (; p < queue->getPointCount(); ++p) {
                    int32 pos;
                    double v;
                    if (queue->getPoint(p, pos, v) != kResultOk)
                        continue;
                    if (!flush && pos > start) {
                        length = std::min(length, pos - start);
                        break;
                    }
                    if (flush || pos == start)
                        apply(i, v);
                }
            }
            if (flush)
                return kResultOk;
            float *in[graph::inputCount]{};
            float *out[channels]{};
            for (int c = 0; c < channels; ++c) {
                if (!d.inputs[0].channelBuffers32[c] || !d.outputs[0].channelBuffers32[c])
                    return kResultFalse;
                in[c] = d.inputs[0].channelBuffers32[c] + start;
                out[c] = d.outputs[0].channelBuffers32[c] + start;
            }
            if constexpr (aux) {
                if (d.numInputs > 1 && audioInputs.at(1)->isActive()) {
                    const auto &bus = d.inputs[1];
                    if (bus.numChannels != auxChannels)
                        return kResultFalse;
                    for (int c = 0; c < auxChannels; ++c)
                        if (bus.channelBuffers32 && bus.channelBuffers32[c] && !(bus.silenceFlags & (1ULL << c)))
                            in[channels + c] = bus.channelBuffers32[c] + start;
                }
            }
            float transport[3] = {0, 0, 0};
            const auto *ctx = d.processContext;
            if (ctx && (ctx->state & ProcessContext::kTempoValid) && ctx->tempo > 0 && std::isfinite(ctx->tempo))
                transport[0] = float(ctx->tempo);
            if (ctx && (ctx->state & ProcessContext::kProjectTimeMusicValid) && std::isfinite(ctx->projectTimeMusic)) {
                double phase = (ctx->projectTimeMusic + start * transport[0] / (60. * processSetup.sampleRate)) / 4;
                transport[1] = float(phase - std::floor(phase));
                transport[2] = 1;
            }
            const bool bypassed = state[parameterCount].load() >= .5;
            if (bypassed) {
                for (int c = 0; c < channels; ++c)
                    if (in[c] != out[c])
                        std::copy_n(in[c], length, out[c]);
            } else if (!executor->process(in, out, channels, length, transport))
                return kResultFalse;
#ifdef _WIN32
            if (meters && watching.load(std::memory_order_acquire)) {
                if (restartMeters.load(std::memory_order_acquire) && restartMeters.exchange(false))
                    meters->reset();
                meters->capture(out, length, [&](int point, int side) {
                    if (point < studio::meterPoints)
                        return bypassed ? nullptr : executor->point(point, side);
                    const int strip = studio::stripAt(point - studio::meterPoints);
                    if (bypassed)
                        return strip == graph::hostLane ? static_cast<const float *>(in[side]) : nullptr;
                    return executor->probe(strip, side);
                }, [&](const studio::Frames &data) {
                    auto block = exchange.getCurrentOrNewBlock();
                    if (block.blockID == InvalidDataExchangeBlockID)
                        return; // Backpressure must never interrupt the audio.
                    if (!block.data || block.size != sizeof(data)) {
                        exchange.discardCurrentBlock();
                        return;
                    }
                    std::memcpy(block.data, &data, sizeof(data));
                    exchange.sendCurrentBlock();
                });
            }
#endif
            d.outputs[0].silenceFlags = 0;
            start += length;
            if (start == d.numSamples)
                return kResultOk;
        }
    }
};
} // namespace
#ifndef STUDIO_TEST
BEGIN_FACTORY_DEF("SCMixer", "https://github.com/timox/SCMixer", "", 2)
DEF_CLASS(ProcessorUid, PClassInfo::kManyInstances, kVstAudioEffectClass, MODEL_NAME, kDistributable, "Fx", "1.0.0",
          kVstVersionString, Processor::create, nullptr)
DEF_CLASS(ControllerUid, PClassInfo::kManyInstances, kVstComponentControllerClass, MODEL_NAME " Controller", 0, "",
          "1.0.0", kVstVersionString, Controller::create, nullptr)
END_FACTORY
#endif
