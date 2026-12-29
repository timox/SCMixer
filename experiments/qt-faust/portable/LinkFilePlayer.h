// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "FileTimeStretch.h"
#include "LinkSession.h"

// Render-owner orchestration only. The physical host supplies the first output
// sample's render timestamp in Link's clock domain (not a qualified DAC timestamp). No clock, file cursor or protocol
// implementation is recreated here. Link and its enabled lifetime are host-owned.
class LinkFilePlayer final {
    ableton::LinkAudio &link;
    FileTimeStretch &source;
    timox_link::Send *send=nullptr;
    const int width;
    float *manualTempo,*tempo,*playing;
    std::vector<float> interleaved;
    std::vector<float*> segment;
    bool leader=false,gridPending=false,synchronized=false;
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
    LinkFilePlayer(ableton::LinkAudio &session,FileTimeStretch &reader)
        :link(session),source(reader),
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
        if(!value && gridPending)return "Mode Leader refuse pendant une publication de grille engagee";
        leader=value;
        return nullptr;
    }
    bool isLeader() const {return leader;}
    bool isSynchronized() const {return synchronized;}
    const char *setSynchronized(bool value) {
        if(*playing>0)return "Mettre le lecteur en pause avant de changer son mode de synchronisation";
        if(gridPending || transportPending>=0)return "Opération musicale engagée pendant le changement de mode";
        synchronized=value;
        return nullptr;
    }
    void setPublication(timox_link::Send *publication) {send=publication;}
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
    void applyRequests(timox_link::Time start) {
        if(start.count()<=0){fail("Horodatage de rendu Link absent ou invalide");return;}
        if(error())return;
        if(!gridPending && transportPending<0)return;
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
    }
    Observation process(int count,float **output,timox_link::Time start) {
        if(count<1 || count>int(timox_link::maximum)) {
            if(count>0)silence(count,output);
            fail("Bloc Link Audio hors capacite 1..4096");return {};
        }
        if(error()) {silence(count,output);return {};}
        applyRequests(start);
        if(error()){silence(count,output);return {};}
        auto state=link.captureAudioSessionState();
        // The first grid value is the initialized Faust command; after the first
        // render its frozen/edited observation is the single authority.
        const double trackBpm=*(source.hasObservation() ? tempo : manualTempo);
        if(!std::isfinite(trackBpm) || trackBpm<20 || trackBpm>999) {
            fail("Observation de grille Faust invalide");silence(count,output);return {};
        }
        const double bpm=state.tempo();
        source.setPlaybackRate(synchronized ? (bpm+nudge)/trackBpm : 1.);
        const auto transition=state.timeForIsPlaying();
        const bool requested=state.isPlaying();
        if(synchronized) {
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
        } else source.compute(count,nullptr,output);
        if(auto reason=source.error()) {fail(reason);silence(count,output);return {};}
        for(int i=0;i<count;++i)for(int c=0;c<width;++c)interleaved[size_t(i)*width+c]=output[c][i];
        if(send)send->process(interleaved.data(),size_t(count),state,start);
        double phase=state.phaseAtTime(start,timox_link::quantum)/timox_link::quantum;
        return {bpm,phase,synchronized ? (start>=transition ? requested : !requested) : (*playing>0 && !source.finished())};
    }
    const timox_link::Send *publication() const {return send;}
};
