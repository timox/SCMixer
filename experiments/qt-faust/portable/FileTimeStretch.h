// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "FileUI.h"
#include <faust/dsp/dsp.h>
#include <signalsmith-stretch/signalsmith-stretch.h>
#include <atomic>
#include <cmath>
#include <limits>
#include <vector>

// A Faust file-only source followed by the selected Signalsmith processor.
// No dry input and no C++ file cursor. Parameters are applied by the render
// owner; resources retain the existing FileResources/quiescence contract.
class FileTimeStretch final : public decorator_dsp {
    graph::ResourceUI controls;
    signalsmith::stretch::SignalsmithStretch<float> stretch;
    int channels, frameLimit, capacity=0, rate=0;
    double maximumRatio, requestedRatio=1, appliedRatio=1, fraction=0;
    bool split, wasPlaying=false, primed=false, observed=false;
    float previousSerial=0;
    float *ready, *playing, *serial, *position, *ended, *padding, *cycle;
    std::vector<float> input;
    std::vector<float*> inputs;
    std::atomic<const char*> failure{nullptr};

    float *zone(const char *name) {
        auto value=controls.getParamZone(name);
        if (!value) throw std::runtime_error(std::string("Commande/observation du lecteur absente : ")+name);
        return value;
    }
    void stop(float **output,int count,const char *reason) {
        failure.store(reason,std::memory_order_relaxed);
        for (int c=0;c<channels;++c) std::fill_n(output[c],count,0.f);
    }
public:
    FileTimeStretch(dsp *reader,int maximumOutputFrames,double maximumPlaybackRatio,bool splitComputation)
        : decorator_dsp(reader),channels(reader ? reader->getNumOutputs() : 0),frameLimit(maximumOutputFrames),
          maximumRatio(maximumPlaybackRatio),split(splitComputation) {
        if (!reader || reader->getNumInputs()!=0 || channels<1 || frameLimit<1 ||
            !std::isfinite(maximumRatio) || maximumRatio<1)
            throw std::runtime_error("Configuration du lecteur Signalsmith incompatible");
        reader->buildUserInterface(&controls);
        if (!controls.resource) throw std::runtime_error("Ressource Soundfile du lecteur absente");
        ready=zone("ready");playing=zone("playing");serial=zone("seekSerial");
        position=zone("position");ended=zone("ended");padding=zone("paddingFrames");cycle=zone("cycle");
    }
    FileTimeStretch *clone() override {return new FileTimeStretch(fDSP->clone(),frameLimit,maximumRatio,split);}
    void init(int sampleRate) override {
        if (sampleRate!=48000) throw std::runtime_error("Le client Link Audio exige la référence 48000 Hz");
        rate=sampleRate;
        fDSP->init(rate);
        stretch.presetDefault(channels,float(rate),split);
        const double needed=std::ceil(std::max(double(frameLimit)*maximumRatio,
            stretch.inputLatency()+maximumRatio*stretch.outputLatency()))+1;
        if (needed>std::numeric_limits<int>::max() ||
            needed>double(std::numeric_limits<size_t>::max()/sizeof(float)/channels))
            throw std::runtime_error("Capacité Signalsmith non représentable");
        capacity=int(needed);
        input.resize(size_t(channels)*capacity);inputs.resize(channels);
        for (int c=0;c<channels;++c) inputs[c]=input.data()+size_t(c)*capacity;
        wasPlaying=primed=observed=false;fraction=0;appliedRatio=1;previousSerial=*serial;
        failure.store(nullptr,std::memory_order_relaxed);
    }
    void instanceClear() override {
        fDSP->instanceClear();stretch.reset();
        wasPlaying=primed=observed=false;fraction=0;
        failure.store(nullptr,std::memory_order_relaxed);
    }
    graph::ResourceUI &sourceUI() {return controls;}
    void bindResource(Soundfile *resource) {
        if (*controls.resource!=resource) {instanceClear();*controls.resource=resource;}
    }
    // Render-thread control: an invalid ratio aborts this operation, never keeps
    // the previous rate as an implicit substitute.
    void setPlaybackRate(double value) {requestedRatio=value;}
    int inputLatency() const {return stretch.inputLatency();}
    int outputLatency() const {return stretch.outputLatency();}
    double latencySeconds() const {
        return (inputLatency()+appliedRatio*outputLatency())/rate;
    }
    bool readyToRead() const {return *ready>0;}
    bool hasObservation() const {return observed;}
    // Evaluate a control event in the same Faust instance without consuming a file
    // frame or touching stretch history. The caller retains its audible boundary.
    void observeControls() {
        const float was=*playing;*playing=0;
        fDSP->compute(1,nullptr,inputs.data());*playing=was;observed=true;
    }
    const char *error() const {return failure.load(std::memory_order_relaxed);}
    bool finished() const {
        return !error() && observed && *ended>0 && *padding+1>=inputLatency()+appliedRatio*outputLatency();
    }
    double audiblePosition() const {
        const auto resource=*controls.resource;
        if (error() || !observed) return std::numeric_limits<double>::quiet_NaN();
        if (!resource || rate<=0) return 0;
        const double duration=double(resource->fLength[0])/resource->fSR[0];
        if (!primed) return *position;
        double at=double(*position)+1./rate-latencySeconds();
        if (*ended>0) at=duration+(*padding+1)/rate-latencySeconds();
        else if (*cycle>0) {
            // Look-ahead can span many turns of a short looping clip.
            at=std::fmod(at,duration);
            if(at<0)at+=duration;
        }
        return std::clamp(at,0.,duration);
    }
    // Number of current output frames before the finite file's end. This is a
    // latency projection, not a second file position or a playback counter.
    int validFrames(int outputFrames) const {
        if (error() || !observed || *ready<=0 || *playing<=0) return 0;
        if (*ended<=0) return outputFrames;
        const double past=(*padding+1-inputLatency()-requestedRatio*outputLatency())/requestedRatio;
        return std::clamp(outputFrames-int(std::max(0.,std::floor(past))),0,outputFrames);
    }
    void compute(int count,FAUSTFLOAT **,FAUSTFLOAT **output) override {
        if (count==0) return;
        if (count<0) {
            previousSerial=*serial;wasPlaying=*ready>0 && *playing>0;
            failure.store("Nombre de trames négatif");return;
        }
        const bool active=*ready>0 && *playing>0;
        const bool seek=*serial!=previousSerial;
        const bool start=active && !wasPlaying;
        previousSerial=*serial;wasPlaying=active;
        if (seek || start) failure.store(nullptr);
        if (seek) {primed=false;observed=false;fraction=0;}
        if (count>frameLimit || rate<=0) return stop(output,count,"Capacité/fréquence du lecteur modifiée");
        if (!std::isfinite(requestedRatio) || requestedRatio<=0 || requestedRatio>maximumRatio)
            return stop(output,count,"Ratio Signalsmith hors du contrat déclaré");
        auto resource=*controls.resource;
        if (!resource || !resource->fIsDouble)
            return stop(output,count,"Soundfile double attendu, ressource absente/incompatible");
        if (auto reason=error()) return stop(output,count,reason);
        if (!active) {
            // Apply the control block in Faust even while paused: grid edits
            // and its freeze latch remain authoritative. With playing=0 this
            // sample advances neither the file cursor nor Signalsmith history.
            fDSP->compute(1,nullptr,inputs.data());observed=true;
            for (int c=0;c<channels;++c) std::fill_n(output[c],count,0.f);
            return;
        }
        if (!primed) {
            // Official outputSeek consumes inputLatency + ratio*outputLatency
            // ahead of playback, so its next output starts at the requested seek.
            const int lookAhead=stretch.outputSeekLength(float(requestedRatio));
            if (lookAhead>capacity) return stop(output,count,"Prélecture Signalsmith hors capacité");
            fDSP->compute(lookAhead,nullptr,inputs.data());
            if (lookAhead>0) observed=true;
            stretch.outputSeek(inputs.data(),lookAhead);
            primed=true;
        }
        const double exact=count*requestedRatio+fraction;
        const int frames=int(std::floor(exact));fraction=exact-frames;
        if (frames>capacity) return stop(output,count,"Bloc d’entrée Signalsmith hors capacité");
        fDSP->compute(frames,nullptr,inputs.data());
        if (frames>0) observed=true;
        stretch.process(inputs.data(),frames,output,count);
        appliedRatio=requestedRatio;
    }
};
