// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <faust/gui/Soundfile.h>
#include <atomic>
#include <memory>
#include <stdexcept>
#include "GraphValues.h"
#if SCMIXER_LINK_FILES
#include "LinkSession.h"
#endif

namespace graph {
struct FileChange {
    enum Kind { Load, Seek, GridEdit, LinkSync, LinkMode, LinkTransport, LinkGrid, LinkResetGrid, LinkPublication } kind = Load;
    int op, ready, playing, seek, serial;
    explicit FileChange(int index) : op(index) {
        if (op<0 || op>=opCount) throw std::runtime_error("Opération de fichier inconnue");
        ready=Values::find(op,"ready");playing=Values::find(op,"playing");
        seek=Values::find(op,"seek");serial=Values::find(op,"seekSerial");
        if (ready<0 || playing<0 || seek<0 || serial<0)
            throw std::runtime_error("Commandes du lecteur FAUST absentes");
    }
    const char *refusal=nullptr;
    int play=-1;
#if SCMIXER_LINK_FILES
    std::unique_ptr<timox_link::Send> publication;
#endif
    double seconds = 0;
    double gridBpm = 0;
    float gridBpmBefore=0,gridOriginBefore=0;
    bool gridChanged=false;
    int gridTempo=-1,gridOrigin=-1,gridFrozen=-1;
    std::unique_ptr<Soundfile> resource;
};

// One in-flight user operation per reader. Resource ownership stays on the control
// thread until the audio block has stopped reading the previous resource.
// This is resource reclamation, not an acknowledgement of routing publication.
struct FileResources {
    std::unique_ptr<Soundfile> empty{createSoundfileFromParts<double>({})};
    std::unique_ptr<Soundfile*[]> current{new Soundfile*[opCount ? opCount : 1]{}};
    std::unique_ptr<std::atomic<FileChange*>[]> requested{new std::atomic<FileChange*>[opCount ? opCount : 1]{}};
    std::unique_ptr<std::atomic<FileChange*>[]> finished{new std::atomic<FileChange*>[opCount ? opCount : 1]{}};
    std::unique_ptr<FileChange*[]> engaged{new FileChange*[opCount ? opCount : 1]{}};
    FileResources() {
        for (int i=0;i<opCount;++i) current[i]=empty.get();
    }
    bool begin(Values& shared) {
        bool changed=false;
        for (int op=0;op<opCount;++op) {
        auto change=requested[op].exchange(nullptr,std::memory_order_acquire);
        engaged[op]=change;
        if (!change) continue;
        changed=true;
        if(change->kind==FileChange::GridEdit) {
            change->gridChanged=false;
            if(change->gridTempo<0 || change->gridOrigin<0 || change->gridFrozen<0)
                change->refusal="Commandes de grille absentes";
            else if(shared[change->gridTempo]==float(change->gridBpm) && shared[change->gridOrigin]==float(change->seconds))continue;
            else if(shared[change->gridFrozen]!=0)change->refusal="Grille verrouillée : déverrouiller avant modification";
            else if(shared[change->gridTempo]!=change->gridBpmBefore || shared[change->gridOrigin]!=change->gridOriginBefore)
                change->refusal="Application de grille refusée : BPM ou premier beat différent des valeurs capturées à la demande";
            else {
                shared.at(change->gridTempo)=float(change->gridBpm);
                shared.at(change->gridOrigin)=float(change->seconds);
                change->gridChanged=true;
            }
        }
        if (change->kind==FileChange::Load) {
            current[op]=change->resource ? change->resource.get() : empty.get();
            shared.at(change->ready)=change->resource ? 1.f : 0.f;
            shared.at(change->playing)=0;
        }
        if (change->kind!=FileChange::Load && change->kind!=FileChange::Seek) continue;
        if (change->play>=0) shared.at(change->playing)=float(change->play);
        shared.at(change->seek)=float(change->seconds);
        auto& serial=shared.at(change->serial);
        serial=float((int(serial.load(std::memory_order_relaxed))+1)%16777216);
        }
        return changed;
    }
    void end() {
        for (int op=0;op<opCount;++op)
            if (engaged[op]) {
                finished[op].store(engaged[op],std::memory_order_release);
                engaged[op]=nullptr;
            }
    }
};
struct FileObservation {
    float position=0, active=0, ended=0; Soundfile *resource=nullptr;
    double bpm=0, phase=0; bool leader=false, published=false;
    const char *error=nullptr;
    bool synchronized=false;
    bool waiting=false;
};
} // namespace graph
