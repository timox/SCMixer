// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "FileTimeStretch.h"
#include "LinkSession.h"
#include <ableton/link/Phase.hpp>

// Render-owner orchestration only. The physical host supplies the first output
// sample's render timestamp in Link's clock domain (not a qualified DAC timestamp). No clock, file cursor or protocol
// implementation is recreated here. Link and its enabled lifetime are host-owned.
class LinkFilePlayer final {
    ableton::LinkAudio &link;
    FileTimeStretch &source;
    timox_link::Send *send=nullptr;
    const int width;
    float *manualTempo,*manualOrigin,*frozen,*locked,*tempo,*origin,*playing;
    std::vector<float> interleaved;
    std::vector<float*> segment;
    bool leader=false,gridPending=false,synchronized=false,actualPlaying=false,launchArmed=false,launchStarted=false;
    int transportPending=-1;
    double gridBpm=120,gridBeat=0,nudge=0,transportBeat=0,scheduledBeat=0;
    std::optional<timox_link::Time> startRequest;
    const char *launchRefusal=nullptr;
    timox_link::Time gridTime{};
    std::atomic<const char*> fault{nullptr};
    void fail(const char *reason) {fault.store(reason,std::memory_order_relaxed);}
    void silence(int count,float **output) {
        for(int c=0;c<width;++c)std::fill_n(output[c],count,0.f);
    }
    const char *fileBeat(double &beat) {
        if(!source.readyToRead() || !source.hasObservation())return "Lancement refusé : fichier non observé";
        observeGridControls();
        const auto position=source.audiblePosition();
        if(!std::isfinite(position) || !std::isfinite(*origin) || !std::isfinite(*tempo) || *tempo<=0)
            return "Lancement refusé : grille ou position Faust invalide";
        beat=(position-*origin)*(*tempo)/60.;
        return nullptr;
    }
public:
    struct Observation {double bpm,phase;bool playing,waiting;}; // phase over four beats
    LinkFilePlayer(ableton::LinkAudio &session,FileTimeStretch &reader)
        :link(session),source(reader),
         width(reader.getNumOutputs()),interleaved(timox_link::maximum*width),segment(width) {
        auto &ui=source.sourceUI();
        manualTempo=ui.getParamZone("gridBpm");tempo=ui.getParamZone("gridTempo");origin=ui.getParamZone("gridOrigin");playing=ui.getParamZone("playing");
        manualOrigin=ui.getParamZone("gridOffset");frozen=ui.getParamZone("gridFrozen");locked=ui.getParamZone("gridLocked");
        if(!manualTempo || !manualOrigin || !frozen || !locked || !tempo || !origin || !playing)throw std::runtime_error("Commandes de grille Faust absentes");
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
        if(actualPlaying || (*playing>0 && !source.finished()))return "Mettre le lecteur en pause avant de changer son mode de synchronisation";
        if(gridPending || transportPending>=0)return "Opération musicale engagée pendant le changement de mode";
        synchronized=value;
        resetPlayback();
        return nullptr;
    }
    void resetPlayback() {
        startRequest=link.captureAudioSessionState().timeForIsPlaying();
        launchArmed=false;launchStarted=false;actualPlaying=false;launchRefusal=nullptr;
    }
    void observeGridControls() {
        if(!source.hasObservation() || (*frozen>0 && *locked>0) || (*manualTempo==*tempo && *manualOrigin==*origin))return;
        const double beforeTempo=*tempo,beforeOrigin=*origin;
        source.observeControls();
        if(launchArmed && (*tempo!=beforeTempo || *origin!=beforeOrigin))
            cancelForEdit("Grille modifiée : lecture synchronisée suspendue, relancer pour se recaler");
    }
    void cancelForEdit(const char *reason) {
        if(synchronized){resetPlayback();launchRefusal=reason;}
    }
    const char *launchError() const {return launchRefusal;}
    static double quantizedLaunchBeat(const ableton::LinkAudio::SessionState &state,double fileBeat,timox_link::Time requested) {
        using ableton::link::Beats;
        return ableton::link::nextPhaseMatch(Beats{state.beatAtTime(requested,timox_link::quantum)},
            Beats{fileBeat},Beats{timox_link::quantum}).floating();
    }
    void setPublication(timox_link::Send *publication) {send=publication;}
    const char *error() const {return fault.load(std::memory_order_relaxed);}
    const char *requestTransport(bool playing) {
        if(playing) {
            if(!synchronized)return "Activer le suivi Link avant une commande de transport partagé";
            if(auto refusal=fileBeat(transportBeat))return refusal;
        }
        transportPending=playing ? 1 : 0;
        launchRefusal=nullptr;
        return nullptr;
    }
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
            if(transportPending)state.setIsPlayingAndRequestBeatAtTime(true,start,transportBeat,timox_link::quantum);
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
        if(synchronized)observeGridControls();
        applyRequests(start);
        if(error()){silence(count,output);return {};}
        auto state=link.captureAudioSessionState();
        // The first grid value is the initialized Faust command; after the first
        // render its frozen/edited observation is the single authority.
        const double bpm=state.tempo();
        auto transition=state.timeForIsPlaying();
        const bool requested=state.isPlaying();
        if(synchronized && requested && source.readyToRead() && (!startRequest || *startRequest!=transition)) {
            double beat;
            if(auto refusal=fileBeat(beat)){fail(refusal);silence(count,output);return {};}
            scheduledBeat=quantizedLaunchBeat(state,beat,transition);
            startRequest=transition;launchArmed=true;launchStarted=false;launchRefusal=nullptr;
        }
        const double trackBpm=*(source.hasObservation() ? tempo : manualTempo);
        if(!std::isfinite(trackBpm) || trackBpm<20 || trackBpm>999) {
            fail("Observation de grille Faust invalide");silence(count,output);return {};
        }
        source.setPlaybackRate(synchronized ? (bpm+nudge)/trackBpm : 1.);
        if(synchronized) {
        if(requested && launchArmed && !launchStarted) {
            transition=std::max(transition,state.timeAtBeat(scheduledBeat,timox_link::quantum));
            // The first sample on or after the SDK time may be in the next block.
            const auto oneSample=timox_link::Time((1000000+timox_link::rate-1)/timox_link::rate);
            if(start-transition>=oneSample) {
                launchArmed=false;
                launchRefusal="Lancement refusé : échéance Link antérieure au bloc de rendu ; relancer explicitement";
            }
        }
        auto render=[&](int offset,int frames,bool playing) {
            if(!frames)return;
            if(playing)launchStarted=true;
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
        render(0,int(boundary),!requested && actualPlaying);
        render(int(boundary),count-int(boundary),requested && launchArmed);
        if(!requested && start>=transition)launchArmed=false;
        } else source.compute(count,nullptr,output);
        if(auto reason=source.error()) {fail(reason);silence(count,output);return {};}
        for(int i=0;i<count;++i)for(int c=0;c<width;++c)interleaved[size_t(i)*width+c]=output[c][i];
        if(send)send->process(interleaved.data(),size_t(count),state,start);
        double phase=state.phaseAtTime(start,timox_link::quantum)/timox_link::quantum;
        actualPlaying=*playing>0 && source.readyToRead() && !source.finished();
        return {bpm,phase,actualPlaying,synchronized && requested && launchArmed && !launchStarted};
    }
    const timox_link::Send *publication() const {return send;}
};
