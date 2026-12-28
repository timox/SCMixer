// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "FileTimeStretch.h"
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

// Render-owner orchestration only. The physical host supplies the first output
// sample's timestamp in Link's clock domain. No clock, file cursor or protocol
// implementation is recreated here. Link and its enabled lifetime are host-owned.
class LinkFilePlayer final {
    ableton::LinkAudio &link;
    FileTimeStretch &source;
    timox_link::Send send;
    const int width;
    float *manualTempo,*tempo,*playing;
    std::vector<float> interleaved;
    std::vector<float*> segment;
    bool leader=false,gridPending=false;
    int transportPending=-1;
    double gridBpm=120,gridBeat=0,nudge=0;
    timox_link::Time gridTime{};
    std::atomic<const char*> fault{nullptr};
    void fail(const char *reason) {fault.store(reason,std::memory_order_relaxed);}
    void silence(int count,float **output) {
        for(int c=0;c<width;++c)std::fill_n(output[c],count,0.f);
    }
public:
    struct Observation {double bpm,phase;bool playing;}; // phase over four beats
    LinkFilePlayer(ableton::LinkAudio &session,FileTimeStretch &reader,const std::string &name)
        :link(session),source(reader),send(session,name,unsigned(reader.getNumOutputs())),
         width(reader.getNumOutputs()),interleaved(timox_link::maximum*width),segment(width) {
        auto &ui=source.sourceUI();
        manualTempo=ui.getParamZone("gridBpm");tempo=ui.getParamZone("gridTempo");playing=ui.getParamZone("playing");
        if(!manualTempo || !tempo || !playing)throw std::runtime_error("Commandes de grille Faust absentes");
        if(width<1 || width>2)throw std::runtime_error("Le client Link Audio exige un fichier mono ou stereo");
    }
    // These are render-owner commands, delivered through the host's existing
    // control handoff. Switching to Leader alone never changes the session.
    // A non-null command result is its explicit refusal, reported by that
    // handoff. It neither mutates valid audio state nor poisons the renderer.
    // error() is reserved for terminal render/capacity/source faults.
    const char *setLeader(bool value) {
        const bool cancelled=!value && gridPending;
        if(cancelled)gridPending=false;
        leader=value;
        return cancelled ? "Mode Leader change pendant la publication de grille" : nullptr;
    }
    bool isLeader() const {return leader;}
    const char *error() const {return fault.load(std::memory_order_relaxed);}
    void requestTransport(bool playing) {transportPending=playing ? 1 : 0;}
    const char *setNudge(double bpm) {
        if(!std::isfinite(bpm) || std::abs(bpm)>2)return "Nudge hors du contrat +/-2 BPM";
        nudge=bpm;
        return nullptr;
    }
    // An explicit corrected-grid event, never an update repeated every block.
    // The beat and timestamp describe the same observed/corrected Faust grid.
    const char *requestGrid(double bpm,double beat,timox_link::Time at) {
        if(!leader)return "Publication de grille demandee en mode Follower";
        if(!std::isfinite(bpm) || bpm<20 || bpm>999 || !std::isfinite(beat))return "Grille Leader invalide";
        gridBpm=bpm;gridBeat=beat;gridTime=at;gridPending=true;
        return nullptr;
    }
    Observation process(int count,float **output,timox_link::Time start) {
        if(count<1 || count>int(timox_link::maximum)) {
            if(count>0)silence(count,output);
            fail("Bloc Link Audio hors capacite 1..4096");return {};
        }
        if(error()) {silence(count,output);return {};}
        auto state=link.captureAudioSessionState();
        bool changed=false;
        if(gridPending) {
            state.setTempo(gridBpm,gridTime);
            state.requestBeatAtTime(gridBeat,gridTime,timox_link::quantum);
            gridPending=false;changed=true;
        }
        if(transportPending>=0) {
            if(transportPending)state.setIsPlayingAndRequestBeatAtTime(true,start,0,timox_link::quantum);
            else state.setIsPlaying(false,start);
            transportPending=-1;changed=true;
        }
        if(changed)link.commitAudioSessionState(state);
        // The first grid value is the initialized Faust command; after the first
        // render its frozen/edited observation is the single authority.
        const double trackBpm=*(source.hasObservation() ? tempo : manualTempo);
        if(!std::isfinite(trackBpm) || trackBpm<20 || trackBpm>999) {
            fail("Observation de grille Faust invalide");silence(count,output);return {};
        }
        const double bpm=state.tempo();
        source.setPlaybackRate((bpm+nudge)/trackBpm);
        const auto transition=state.timeForIsPlaying();
        const bool requested=state.isPlaying();
        auto render=[&](int offset,int frames,bool playing) {
            if(!frames)return;
            *this->playing=playing ? 1.f : 0.f;
            for(int c=0;c<width;++c)segment[c]=output[c]+offset;
            source.compute(frames,nullptr,segment.data());
        };
        // isPlaying can announce a future launch. Split at its actual sample;
        // a future Stop likewise retains the preceding state until its time.
        const auto delta=transition-start;
        const auto span=timox_link::Time((int64_t(count)*1000000+timox_link::rate-1)/timox_link::rate);
        const int boundary=delta.count()<=0 ? 0 : delta>=span ? count :
            int((delta.count()*timox_link::rate+999999)/1000000);
        render(0,int(boundary),!requested);
        render(int(boundary),count-int(boundary),requested);
        if(auto reason=source.error()) {fail(reason);silence(count,output);return {};}
        for(int i=0;i<count;++i)for(int c=0;c<width;++c)interleaved[size_t(i)*width+c]=output[c][i];
        send.process(interleaved.data(),size_t(count),state,start);
        double phase=state.phaseAtTime(start,timox_link::quantum)/timox_link::quantum;
        return {bpm,phase,start>=transition ? requested : !requested};
    }
    const timox_link::Send &publication() const {return send;}
};
