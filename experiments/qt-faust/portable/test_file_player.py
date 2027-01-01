"""Compile SCMixer's real Faust file reader; qualify PCM/transport without a device.
Usage: python test_file_player.py FAUST INCLUDE [CXX]
"""
from pathlib import Path
import subprocess
import json
import os
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]


def main(faust, include, cxx="g++", sndfile=None, codec_include=None, stretch_root=None, linear_root=None, link_root=None, timox_root=None):
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        from portable_defs import generate_dsps
        definitions = json.loads(subprocess.check_output(["node", "--input-type=module", "-e", '''
import {filePlayerDefinition,filePreparationDefinition} from './engine/src/contract/file-player.js';
console.log(JSON.stringify([filePlayerDefinition(2),filePreparationDefinition(),filePlayerDefinition(2,'source')].map(d=>({
  name:d.id,width:d.descriptor.outputs,faust:{id:d.id,sourceSha256:d.descriptor.sourceSha256}
}))));
'''],cwd=ROOT,text=True))
        controls=generate_dsps(definitions,work/"plan",work,"unused-sclang",faust,
                      Path(include).parent/"share/faust",work/"unused-translator")
        from graph_data import write_graph_data
        # A file node's resource lifecycle in the real executor; no fake DSP or driver.
        fixture={"format":"scmixer.graph.v1","defs":definitions,"order":["file"],"lanes":[
            dict(id="file",name="File",kind="bus",width=2,busCount=0,
                 ops=[{"kind":"laneFile","id":"reader","bus":0,"def":0,"args":{}}],
                 destinations=[dict(physical=1,width=2,levelDb=0,mute=False)])]}
        if link_root:
            for name in ("link-one","link-two"):
                fixture["order"].append(name)
                fixture["lanes"].append(dict(id=name,name=name,kind="bus",width=2,busCount=0,
                    ops=[{"kind":"laneFile","id":name,"bus":0,"def":2,"args":{}}],destinations=[]))
        write_graph_data(fixture,controls,work)
        cpp = work / "check.cpp"
        cpp.write_text(CPP, encoding="utf-8")
        exe = work / "check.exe"
        flags=[cxx,"-std=c++17","-O2","-DNOMINMAX","-I",include,"-I",str(work),"-I",str(Path(__file__).parent)]
        if sndfile:
            flags += ["-DTEST_LOADER"]
            if os.name=="nt":
                if not codec_include: raise ValueError("En-tête libsndfile explicite requis sous Windows")
                flags += ["-I",codec_include]
        if stretch_root:
            if not linear_root: raise ValueError("La dépendance Signalsmith Linear doit être explicite")
            flags += ["-DTEST_STRETCH","-I",str(Path(stretch_root)/"include"),"-I",str(Path(linear_root)/"include")]
        if link_root:
            if not timox_root or not stretch_root: raise ValueError("Link exige les sources Timox et Signalsmith explicites")
            quote=lambda p: json.dumps(str(Path(p).resolve()).replace("\\","/"))
            includes=[include,work,Path(__file__).parent,Path(stretch_root)/"include",Path(linear_root)/"include",
                      Path(timox_root)/"vendor",Path(timox_root)]
            if codec_include: includes.append(codec_include)
            cmake="\n".join([
                'cmake_minimum_required(VERSION 3.18)', 'project(FileLinkQualification CXX)',
                f'include({quote(Path(link_root)/"AbletonLinkConfig.cmake")})',
                f'add_executable(check {quote(cpp)})',
                'set_target_properties(check PROPERTIES CXX_STANDARD 17 SUFFIX ".exe")',
                'target_compile_definitions(check PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN TEST_STRETCH TEST_LINK'+(' TEST_LOADER' if sndfile else '')+')',
                'if(WIN32)', 'target_compile_definitions(check PRIVATE _WIN32_WINNT=0x0A00 NTDDI_VERSION=0x0A000002)', 'target_link_libraries(check PRIVATE ws2_32 iphlpapi avrt)', 'endif()',
                'target_include_directories(check PRIVATE '+' '.join(map(quote,includes))+')',
                'target_link_libraries(check PRIVATE Ableton::Link '+(quote(sndfile) if os.name=="nt" and sndfile else (sndfile or ''))+')',
            ])
            (work/"CMakeLists.txt").write_text(cmake,encoding="utf-8")
            subprocess.run(["cmake","-S",str(work),"-B",str(work/"native"),"-G","Ninja",f"-DCMAKE_CXX_COMPILER={cxx}","-DCMAKE_BUILD_TYPE=Release"],check=True)
            subprocess.run(["cmake","--build",str(work/"native")],check=True)
            exe=work/"native/check.exe"
        else:
            subprocess.run([*flags,str(cpp),*([sndfile] if sndfile else []),"-o",str(exe)],check=True)
        env=dict(os.environ)
        if sndfile and os.name=="nt": env["PATH"]=str(Path(sndfile).parent)+os.pathsep+env["PATH"]
        subprocess.run([str(exe)],check=True,env=env,cwd=work)


CPP = r'''#include <faust/gui/Soundfile.h>
#include <faust/dsp/dsp.h>
#include <faust/gui/MapUI.h>
#include <faust/gui/meta.h>
#include <memory>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <new>
#include "Graph.h"
// This harness has one render thread. A C++ allocation from the actual source
// or selected stretcher during compute is a CI failure, including first use/seek.
// Link runs its own background threads. Only allocations on the thread
// executing compute are violations, and no global flag can race those threads.
static thread_local bool rendering=false;
void* operator new(std::size_t n) {
    if(rendering) {std::fputs("FAIL allocation in file render\n",stderr);std::abort();}
    if(auto p=std::malloc(n ? n : 1))return p;
    throw std::bad_alloc();
}
void* operator new[](std::size_t n) {return ::operator new(n);}
void operator delete(void* p) noexcept {std::free(p);}
void operator delete[](void* p) noexcept {std::free(p);}
void operator delete(void* p,std::size_t) noexcept {std::free(p);}
void operator delete[](void* p,std::size_t) noexcept {std::free(p);}
using Reader=d0;
#ifdef TEST_STRETCH
#include "FileTimeStretch.h"
#endif
#ifdef TEST_LINK
#include "LinkFilePlayer.h"
#include <thread>
#endif
#ifdef TEST_LOADER
#include "FileLoader.h"
#endif
struct PlayerUI : MapUI {
    Soundfile** file = nullptr;
    void addSoundfile(const char*, const char*, Soundfile** zone) override { file=zone; }
};
void check(bool pass, const char* text) {
    if (!pass) { std::fprintf(stderr,"FAIL %s\n",text); std::exit(1); }
}
struct Test {
    Reader reader;
    PlayerUI ui;
    std::unique_ptr<Soundfile> sound;
    float a[64]{}, b[64]{}, x[64]{}, y[64]{};
    float* in[2]{a,b}; float* out[2]{x,y};
    Test(int length, int rate=48000) {
        std::vector<double> left(length),right(length);
        for (int i=0;i<length;++i) { left[i]=double(i%1024)/2048;right[i]=-left[i]; }
        sound.reset(createSoundfileFromParts<double>({{{left.data(),right.data()},length,rate}}));
        reader.init(48000);reader.buildUserInterface(&ui);*ui.file=sound.get();
    }
    void set(const char* key,float value) { auto z=ui.getParamZone(key);check(z,key);*z=value; }
    float get(const char* key) { return *ui.getParamZone(key); }
    void run(int n=64) { reader.compute(n,in,out); }
    void seek(float seconds) { set("seek",seconds);set("seekSerial",get("seekSerial")+1); }
};
int main() {
    Test t(4096);
    check(t.reader.getNumInputs()==2 && t.reader.getNumOutputs()==2,"source/insert width");
    for (int n=0;n<64;++n) {t.a[n]=.25f;t.b[n]=-.125f;}
    t.run();check(t.x[63]==.25f && t.y[63]==-.125f,"no file passes insert input");
    t.set("ready",1);t.set("playing",1);
    for(int k=0;k<9;++k)t.run();
    check(std::abs(t.x[0]-512.f/2048)<1e-6 && t.y[0]==-t.x[0],"PCM and replace after 10ms fade");
    t.set("playing",0);for(int k=0;k<9;++k)t.run();
    check(t.x[63]==.25f && t.y[63]==-.125f,"pause passes insert after fade");
    float at=t.get("position");t.run();check(t.get("position")==at,"pause freezes Faust cursor");
    t.seek(100.f/48000);t.run();check(std::abs(t.get("position")-100.f/48000)<1e-7,"paused seek");
    t.set("playing",1);t.set("replace",0);t.set("level",.5f);
    for(int k=0;k<9;++k)t.run();
    check(std::abs(t.x[0]-(.25f+.5f*613.f/2048))<1e-5,"insert adds level-scaled file");
    t.set("loop",1);t.seek(4090.f/48000);t.run();
    check(std::abs(t.x[6]-.25f)<1e-5 && std::abs(t.x[7]-(.25f+.5f/2048))<1e-5,"loop wraps without missing frame");
    t.set("loop",0);t.seek(4090.f/48000);t.run();
    check(t.get("ended")==1 && t.get("active")==0,"natural end stops Faust output");
    check(t.x[63]==.25f,"end must not repeat the last PCM sample");
    t.set("loop",1);t.run();
    check(t.get("ended")==1 && t.get("active")==0,"loop toggle does not restart a finished track");
    t.seek(0);t.run();check(t.get("ended")==0,"explicit seek clears the Faust end latch");
    Test loopOff(1024);loopOff.set("ready",1);loopOff.set("playing",1);loopOff.set("loop",1);
    for(int k=0;k<20;++k)loopOff.run();
    loopOff.set("loop",0);loopOff.run();
    check(loopOff.get("ended")==0,"disabling loop finishes its current iteration");
    check(loopOff.x[0]==256.f/2048,"loop-off keeps reading current PCM, not the last frame");
    for(int k=0;k<13;++k)loopOff.run();
    check(loopOff.get("ended")==1,"disabled loop stops at the next file boundary");
    // Same processor split into unequal callbacks: transitions/cursor cannot depend on callback size.
    Test full(8192),split(8192);
    for(auto p:{&full,&split}) {p->set("ready",1);p->set("playing",1);}
    for(int k=0;k<20;++k) {
        full.run();float expected[64];std::copy_n(full.x,64,expected);
        split.run(17);for(int n=0;n<17;++n)check(split.x[n]==expected[n],"17-frame split");
        split.run(47);for(int n=0;n<47;++n)check(split.x[n]==expected[n+17],"47-frame split");
    }
    Test rate(8192,44100);rate.set("ready",1);rate.set("playing",1);
    for(int k=0;k<10;++k)rate.run();
    check(std::abs(rate.x[0]-(576.*44100/48000)/2048)<1e-6,"file sample-rate cubic interpolation");
    // Actual soundfile beyond float's exact-integer range; seek reaches different adjacent PCM frames.
    Test longFile((1<<24)+2048);longFile.set("ready",1);longFile.set("playing",1);
    for(int k=0;k<8;++k)longFile.run();
    longFile.seek(float(((1<<24)+128)/48000.));longFile.run();
    for(int n=1;n<64;++n) check(std::abs((longFile.x[n]-longFile.x[n-1])-1.f/2048)<1e-6,"long-file adjacent frames");
    graph::Values values;graph::FileResources resources;
#ifdef TEST_LINK
    ableton::LinkAudio graphSession(120,"Integrated file graph");
    graph::Executor executor(values,48000,&resources,&graphSession);
    int64_t graphTime=0;
    auto graphBlock=[&](float **out){graphTime=graphSession.clock().micros().count();executor.process(nullptr,out,2,64,nullptr,graphTime);};
#else
    graph::Executor executor(values,48000,&resources);
    auto graphBlock=[&](float **out){executor.process(nullptr,out,2,64);};
#endif
    std::vector<double> first(1024,.5),second(1024,-.25);
    graph::FileChange initial(0);
    initial.resource.reset(createSoundfileFromParts<double>({{{first.data(),first.data()},1024,48000}}));
    resources.requested[0]=&initial;resources.begin(values);
    float a[64]{},b[64]{},*out[]={a,b};
    graphBlock(out);resources.end();
    check(resources.finished[0].exchange(nullptr)==&initial,"file applied after a real executor block");
    values.at(graph::Values::find(0,"playing"))=1;
    for(int k=0;k<9;++k)graphBlock(out);
    check(a[63]==.5f,"loaded file rendered through graph");
    graph::FileChange replacement(0);
    replacement.resource.reset(createSoundfileFromParts<double>({{{second.data(),second.data()},1024,48000}}));
    resources.requested[0]=&replacement;resources.begin(values);
    graphBlock(out);resources.end();
    check(a[63]==0 && b[63]==0,"paused replacement cannot inherit previous playback envelope");
    check(resources.finished[0].exchange(nullptr)==&replacement,"old resource may retire only after the block");
    initial.resource.reset(); // control-side reclamation after the callback no longer borrows it
#ifdef TEST_LINK
    graph::FileChange fileOne(1),fileTwo(2);
    for(auto *change:{&fileOne,&fileTwo})change->resource.reset(createSoundfileFromParts<double>({{{first.data(),first.data()},1024,48000}}));
    resources.requested[1]=&fileOne;resources.requested[2]=&fileTwo;resources.begin(values);graphBlock(out);resources.end();
    graph::FileChange edited(1);edited.kind=graph::FileChange::GridEdit;edited.gridBpm=128.125;edited.seconds=.25;
    edited.gridTempo=graph::Values::find(1,"gridBpm");edited.gridOrigin=graph::Values::find(1,"gridOffset");edited.gridFrozen=graph::Values::find(1,"gridFrozen");
    edited.gridBpmBefore=values[edited.gridTempo];edited.gridOriginBefore=values[edited.gridOrigin];
    resources.requested[1]=&edited;resources.begin(values);graphBlock(out);resources.end();
    check(!edited.refusal && values[edited.gridTempo]==128.125 && values[edited.gridOrigin]==.25,"graphical grid applies the canonical Faust controls together");
    graph::FileChange stale(1);stale.kind=graph::FileChange::GridEdit;stale.gridBpm=140;stale.seconds=.5;
    stale.gridTempo=edited.gridTempo;stale.gridOrigin=edited.gridOrigin;stale.gridFrozen=edited.gridFrozen;
    stale.gridBpmBefore=128.125f;stale.gridOriginBefore=.25f;
    values.at(edited.gridTempo)=130;
    resources.requested[1]=&stale;resources.begin(values);graphBlock(out);resources.end();
    check(stale.refusal && values[edited.gridTempo]==130 && values[edited.gridOrigin]==.25,"grid changed before the audio block refuses the stale command without overwriting controls");
    values.at(edited.gridTempo)=128.125f;
    values.at(edited.gridFrozen)=1;edited.gridBpm=160;
    resources.requested[1]=&edited;resources.begin(values);graphBlock(out);resources.end();
    check(edited.refusal && values[edited.gridTempo]==128.125,"locked grid refuses an edit without changing its tempo");
    values.at(edited.gridFrozen)=0;
    graph::FileChange leadOne(1);leadOne.kind=graph::FileChange::LinkMode;leadOne.play=1;
    resources.requested[1]=&leadOne;resources.begin(values);graphBlock(out);resources.end();
    values.at(graph::Values::find(1,"gridBpm"))=90;values.at(graph::Values::find(1,"gridOffset"))=.125f;
    values.at(graph::Values::find(1,"gridFrozen"))=1;
    graph::FileChange gridOne(1);gridOne.kind=graph::FileChange::LinkGrid;
    graph::FileChange leadTwo(2);leadTwo.kind=graph::FileChange::LinkMode;leadTwo.play=1;
    resources.requested[1]=&gridOne;resources.requested[2]=&leadTwo;resources.begin(values);graphBlock(out);resources.end();
    const auto integratedState=graphSession.captureAudioSessionState();
    check(!gridOne.refusal && integratedState.tempo()==90 && std::abs(integratedState.phaseAtTime(timox_link::Time(graphTime),4)-3.8125)<1e-5,"same-block correction/freeze/publication uses the retained Faust tempo and origin");
    check(leadTwo.refusal && executor.fileObservation(1).leader && !executor.fileObservation(2).leader,"pending grid refuses a conflicting Leader transfer without cancelling the grid");
    check(!executor.fileObservation(1).published && !executor.fileObservation(2).published,"integrated readers do not implicitly publish");
    values.at(graph::Values::find(1,"gridFrozen"))=0;
    graph::FileChange syncOne(1);syncOne.kind=graph::FileChange::LinkSync;syncOne.play=1;
    resources.requested[1]=&syncOne;resources.begin(values);graphBlock(out);resources.end();
    graph::FileChange playOne(1);playOne.kind=graph::FileChange::LinkTransport;playOne.play=1;
    resources.requested[1]=&playOne;resources.begin(values);graphBlock(out);resources.end();
    check(!playOne.refusal && executor.fileObservation(1).active,"integrated synchronized playback started");
    graph::FileChange unchanged(1);unchanged.kind=graph::FileChange::GridEdit;
    unchanged.gridTempo=edited.gridTempo;unchanged.gridOrigin=edited.gridOrigin;unchanged.gridFrozen=edited.gridFrozen;
    unchanged.gridBpm=values[unchanged.gridTempo];unchanged.seconds=values[unchanged.gridOrigin];
    resources.requested[1]=&unchanged;resources.begin(values);graphBlock(out);resources.end();
    check(!unchanged.refusal && !unchanged.gridChanged && executor.fileObservation(1).active,"unchanged canonical grid preserves synchronized playback");
    graph::FileChange stopOne(1);stopOne.kind=graph::FileChange::LinkTransport;stopOne.play=0;
    resources.requested[1]=&stopOne;resources.begin(values);graphBlock(out);resources.end();
    auto futureStart=graphSession.captureAudioSessionState();
    futureStart.setIsPlaying(true,graphSession.clock().micros()+timox_link::Time(1000000));
    graphSession.commitAudioSessionState(futureStart);graphBlock(out);
    check(executor.fileObservation(1).waiting,"integrated reader is armed for a future quantized launch");
    values.at(edited.gridOrigin)=values[edited.gridOrigin]+.25f;graphBlock(out);
    check(!executor.fileObservation(1).waiting && !executor.fileObservation(1).active && executor.fileObservation(1).error,"console grid edit invalidates the armed launch through the canonical Faust observation");
#endif
    d2 source;PlayerUI sourceUI;source.init(48000);source.buildUserInterface(&sourceUI);
    *sourceUI.file=t.sound.get();
    *sourceUI.getParamZone("ready")=1;*sourceUI.getParamZone("playing")=1;
    float *sourceOutputs[]={t.x,t.y};source.compute(64,nullptr,sourceOutputs);
    check(source.getNumInputs()==0 && t.x[63]==63.f/2048,"file-only source before mix/envelope");
    check(!sourceUI.getParamZone("replace") && !sourceUI.getParamZone("level"),"dry/mix controls stay outside the source");
    *sourceUI.getParamZone("gridBpm")=90;
    *sourceUI.getParamZone("gridOffset")=.125;
    source.compute(64,nullptr,sourceOutputs);
    check(*sourceUI.getParamZone("gridTempo")==90,"manual Faust grid tempo");
    const double seconds=127./48000;
    const double phase=(seconds-.125)*90/240;
    check(std::abs(*sourceUI.getParamZone("gridPhase")-(phase-std::floor(phase)))<1e-6,"grid phase is normalized over four beats");
    *sourceUI.getParamZone("gridFrozen")=1;
    source.compute(64,nullptr,sourceOutputs);
    *sourceUI.getParamZone("gridBpm")=180;
    *sourceUI.getParamZone("gridOffset")=.5;
    source.compute(64,nullptr,sourceOutputs);
    check(*sourceUI.getParamZone("gridTempo")==90 && *sourceUI.getParamZone("gridOrigin")==.125f && *sourceUI.getParamZone("gridLocked")==1,"frozen grid exposes the actual retained tempo and origin");
    *sourceUI.getParamZone("gridFrozen")=0;
    source.compute(64,nullptr,sourceOutputs);
    check(*sourceUI.getParamZone("gridTempo")==180,"explicit unlock accepts new grid values");
    source.init(48000);*sourceUI.file=t.sound.get();
    *sourceUI.getParamZone("ready")=1;*sourceUI.getParamZone("playing")=1;*sourceUI.getParamZone("loop")=1;
    // 4096 frames at 120 BPM is not an integer bar: the grid must repeat
    // with the PCM position rather than continuing through an unwrapped turn.
    for(int block=0;block<64;++block)source.compute(64,nullptr,sourceOutputs);
    source.compute(1,nullptr,sourceOutputs);
    check(t.x[0]==0 && std::abs(*sourceUI.getParamZone("gridPhase"))<1e-6,"file-relative grid phase repeats with the same looped PCM sample");


#ifdef TEST_STRETCH
    constexpr int sampleRate=48000;
    std::vector<double> wave(2*sampleRate);
    for(int n=0;n<int(wave.size());++n)wave[n]=.2*std::sin(2*3.141592653589793*440*n/sampleRate);
    std::unique_ptr<Soundfile> music(createSoundfileFromParts<double>({{{wave.data(),wave.data()},int(wave.size()),sampleRate}}));
    FileTimeStretch stretched(makeDef(2),256,52.5,true);
    stretched.init(sampleRate);stretched.bindResource(music.get());
    auto &zones=stretched.sourceUI();
    *zones.getParamZone("ready")=1;*zones.getParamZone("playing")=1;
    stretched.setPlaybackRate(2);
    float left[256],right[256],*result[]={left,right};
    auto render=[&] {
        rendering=true;
        stretched.compute(256,nullptr,result);
        rendering=false;
    };
    int crossings=0;float previous=0;double tailEnergy=0;
    for(int block=0;block<240;++block) {
        render();check(!stretched.error(),"Signalsmith render");
        for(int n=0;n<256;++n) {
            const int frame=block*256+n;
            if(frame>=sampleRate/4 && frame<3*sampleRate/4 && previous<=0 && left[n]>0)++crossings;
            if(frame>sampleRate*11/10)tailEnergy+=left[n]*left[n];
            previous=left[n];
        }
        if(block==70) {
            const double held=stretched.audiblePosition();
            *zones.getParamZone("playing")=0;
            stretched.setPlaybackRate(1);render();
            check(stretched.audiblePosition()==held,"pause and tempo edits do not move the audible position");
            stretched.setPlaybackRate(2);*zones.getParamZone("playing")=1;
        }
        if(block==150)check(!stretched.finished(),"2s file is still audible before 1s at ratio2");
    }
    check(crossings>=215 && crossings<=225,"time stretch preserves 440Hz pitch");
    check(tailEnergy<1e-3 && stretched.finished(),"finite-file latency drained after exact time stretch");
    *zones.getParamZone("seek")=0;*zones.getParamZone("seekSerial")+=1;
    stretched.setPlaybackRate(52.5);render();
    check(!stretched.error(),"ratio input greater than4096 remains within preallocated capacity");
    stretched.setPlaybackRate(0);render();
    check(stretched.error() && left[255]==0,"invalid ratio aborts instead of using an old rate");
    stretched.setPlaybackRate(1);render();
    check(stretched.error(),"no automatic retry after ratio failure");
    *zones.getParamZone("seekSerial")+=1;render();
    check(!stretched.error(),"new explicit seek can start a new operation");
    std::unique_ptr<Soundfile> clip(createSoundfileFromParts<double>({{{wave.data(),wave.data()},128,sampleRate}}));
    FileTimeStretch looped(makeDef(2),256,1,true);
    looped.init(sampleRate);looped.bindResource(clip.get());
    auto &loopUI=looped.sourceUI();
    *loopUI.getParamZone("ready")=1;*loopUI.getParamZone("playing")=1;*loopUI.getParamZone("loop")=1;
    rendering=true;looped.compute(64,nullptr,result);rendering=false;
    check(!looped.error() && std::abs(looped.audiblePosition()-64./sampleRate)<1e-6,"short loop position wraps all latency turns, not just one");
    FileTimeStretch paused(makeDef(2),256,1,true);
    paused.init(sampleRate);paused.bindResource(music.get());
    auto &pausedUI=paused.sourceUI();*pausedUI.getParamZone("ready")=1;
    auto renderPaused=[&] {rendering=true;paused.compute(256,nullptr,result);rendering=false;};
    renderPaused();const double heldPosition=paused.audiblePosition();
    *pausedUI.getParamZone("gridBpm")=90;*pausedUI.getParamZone("gridOffset")=.125;
    renderPaused();
    check(*pausedUI.getParamZone("gridTempo")==90 && std::abs(*pausedUI.getParamZone("gridPhase")-.953125)<1e-6,"paused Faust applies tempo and grid placement");
    *pausedUI.getParamZone("gridFrozen")=1;renderPaused();
    *pausedUI.getParamZone("gridBpm")=180;*pausedUI.getParamZone("gridOffset")=.5;renderPaused();
    check(*pausedUI.getParamZone("gridTempo")==90 && std::abs(*pausedUI.getParamZone("gridPhase")-.953125)<1e-6,"paused grid freezes the last corrected tempo and placement");
    check(paused.audiblePosition()==heldPosition && left[255]==0,"paused grid edits leave cursor and audio stopped");
    std::puts("Signalsmith file-only stretch, pitch, finite duration, latency and bounded ratio PASS");
#ifdef TEST_LINK
    using namespace ableton::link;
    const auto timeline=Timeline{Tempo{120.},Beats{0.},timox_link::Time{0}};
    ableton::LinkAudio::SessionState quantized{{timeline,{},{},{}},true,false};
    quantized.setIsPlaying(true,timox_link::Time{100000});
    const auto aligned=LinkFilePlayer::quantizedLaunchBeat(quantized,-.25,timox_link::Time{100000});
    check(quantized.timeAtBeat(aligned,4)==timox_link::Time{1875000},"SDK phase quantization aligns a file head before its first beat");
    ableton::LinkAudio session(120,"SCMixer qualification"); // remains disabled: no shared session joined
    FileTimeStretch endedSource(makeDef(2),256,52.5,true);
    endedSource.init(sampleRate);endedSource.bindResource(music.get());
    *endedSource.sourceUI().getParamZone("ready")=1;*endedSource.sourceUI().getParamZone("playing")=1;
    LinkFilePlayer endedClient(session,endedSource);
    const auto independentStart=session.clock().micros();
    for(int block=0;block<500;++block)endedClient.process(256,result,independentStart+timox_link::Time(int64_t(block)*256*1000000/48000));
    check(endedSource.finished() && *endedSource.sourceUI().getParamZone("playing")>0 && !endedClient.setSynchronized(true),"independent EOF permits enabling synchronization without replaying and pausing");
    FileTimeStretch linkSource(makeDef(2),256,52.5,true);
    linkSource.init(sampleRate);linkSource.bindResource(music.get());
    *linkSource.sourceUI().getParamZone("ready")=1;
    LinkFilePlayer client(session,linkSource);
    check(!client.isSynchronized(),"file playback defaults to independent mode");
    *linkSource.sourceUI().getParamZone("playing")=1;
    const auto independent=client.process(256,result,session.clock().micros());
    check(independent.playing && !session.captureAudioSessionState().isPlaying(),"local file plays while Link transport is stopped");
    check(client.setSynchronized(true),"switching synchronization requires an explicitly paused reader");
    *linkSource.sourceUI().getParamZone("playing")=0;
    client.process(256,result,session.clock().micros());
    *linkSource.sourceUI().getParamZone("gridOffset")=-1;
    check(!client.setSynchronized(true),"paused reader explicitly enables musical synchronization");
    check(!client.publication(),"a reader does not implicitly publish an audio channel");
    timox_link::Send publication(session,"File",2);client.setPublication(&publication);
    check(!client.isLeader() && session.captureAudioSessionState().tempo()==120,"joining defaults to Follower without tempo publication");
    client.setLeader(true);
    const auto now=session.clock().micros();
    client.requestGrid(90,0,now);client.requestTransport(true);
    auto observation=client.process(256,result,now);
    check(!client.error() && std::abs(observation.bpm-90)<1e-6 && observation.playing,"explicit Leader grid and transport use the official SDK");
    // The sample timeline below is simulated, but the SDK timestamps each
    // transport mutation with its real clock. Controller.hpp only accepts a
    // strictly newer timestamp. A 1-us sleep can be rounded down by MinGW.
    // Separate test commands by one actual 256-frame period (not a retry or
    // a change of the launch tolerance); prove the clock advanced before
    // issuing a new command.
    auto nextTransportTick=[&] {
        const auto previous=session.clock().micros();
        std::this_thread::sleep_for(timox_link::Time((256*1000000+sampleRate-1)/sampleRate));
        check(session.clock().micros()>previous,"SDK clock advances between simulated transport commands");
    };
    nextTransportTick();
    const auto stoppedAt=now+timox_link::Time(5334);
    client.requestTransport(false);client.process(256,result,stoppedAt);
    nextTransportTick();
    auto scheduled=session.captureAudioSessionState();
    scheduled.setIsPlaying(true,stoppedAt+timox_link::Time(5000));
    auto &grid=linkSource.sourceUI();
    const double headBeat=(linkSource.audiblePosition()-*grid.getParamZone("gridOrigin"))*(*grid.getParamZone("gridTempo"))/60.;
    const auto launchAt=scheduled.timeAtBeat(LinkFilePlayer::quantizedLaunchBeat(scheduled,headBeat,scheduled.timeForIsPlaying()),4);
    session.commitAudioSessionState(scheduled);
    observation=client.process(256,result,stoppedAt);
    check(observation.waiting && !observation.playing,"quantized count-in is distinct from active playback");
    check(!client.error(),"future SDK transport accepted");
    for(int i=0;i<240;++i)check(left[i]==0 && right[i]==0,"future transport must not sound before its announced start sample");
    client.setLeader(false);
    const auto refusal=client.requestGrid(140,0,now);
    check(refusal && !client.error(),"Follower grid refusal is explicit and is not a render fault");
    check(client.setNudge(std::numeric_limits<double>::quiet_NaN()) && !client.error(),"invalid nudge is a control refusal");
    // Render every callback through the launch, then measure one full playing block.
    // Jumping straight to a predicted timestamp can skip the launch sample.
    int block=1;
    auto callbackAt=[&](int index){return stoppedAt+timox_link::Time(int64_t(index)*256*1000000/48000);};
    while(callbackAt(block)<=launchAt+timox_link::Time(5334) && !observation.playing) {
        observation=client.process(256,result,callbackAt(block++));
        check(!client.launchError(),"continuous callbacks meet the announced launch deadline");
    }
    check(observation.playing,"announced launch reached before checking continued playback");
    const auto continuedAt=callbackAt(block);
    const double beforeRefusalRender=linkSource.audiblePosition();
    observation=client.process(256,result,continuedAt);
    double ongoingEnergy=0;for(int i=0;i<256;++i)ongoingEnergy+=left[i]*left[i];
    check(!client.error() && observation.playing && ongoingEnergy>1e-8 && linkSource.audiblePosition()>beforeRefusalRender,
          "refused control leaves active file rendering and publication running");
    const auto rebasedAt=continuedAt+timox_link::Time(5334);
    auto rebased=session.captureAudioSessionState();rebased.requestBeatAtTime(0,rebasedAt,4);session.commitAudioSessionState(rebased);
    const double beforeRebase=linkSource.audiblePosition();
    observation=client.process(256,result,rebasedAt);
    check(observation.playing && !observation.waiting && linkSource.audiblePosition()>beforeRebase,"timeline rebase after launch does not create another count-in");
    nextTransportTick();
    const auto firstPauseAt=rebasedAt+timox_link::Time(5334);
    client.requestTransport(false);client.process(256,result,firstPauseAt);
    nextTransportTick();
    auto armed=session.captureAudioSessionState();
    armed.setIsPlaying(true,firstPauseAt+timox_link::Time(100000));
    const double armedBeat=(linkSource.audiblePosition()-*grid.getParamZone("gridOrigin"))*(*grid.getParamZone("gridTempo"))/60.;
    const auto armedDeadline=std::max(armed.timeForIsPlaying(),armed.timeAtBeat(LinkFilePlayer::quantizedLaunchBeat(armed,armedBeat,armed.timeForIsPlaying()),4));
    session.commitAudioSessionState(armed);
    const auto armedAt=armedDeadline-timox_link::Time(1330);
    const double armedHead=linkSource.audiblePosition();
    observation=client.process(64,result,armedAt);
    check(observation.waiting && !observation.playing && linkSource.audiblePosition()==armedHead,"start between the final sample and the next block remains armed");
    const auto nextBlockAt=armedAt+timox_link::Time(1333);
    observation=client.process(64,result,nextBlockAt);
    check(!client.launchError() && observation.playing && !observation.waiting && linkSource.audiblePosition()>armedHead,"armed start plays at the first representable sample of the contiguous block");
    nextTransportTick();
    const auto pauseAt=nextBlockAt+timox_link::Time(1334);
    client.requestTransport(false);client.process(256,result,pauseAt);
    nextTransportTick();
    auto missed=session.captureAudioSessionState();
    missed.setIsPlaying(true,pauseAt+timox_link::Time(5000));
    const double missedBeat=(linkSource.audiblePosition()-*grid.getParamZone("gridOrigin"))*(*grid.getParamZone("gridTempo"))/60.;
    const auto missedDeadline=missed.timeAtBeat(LinkFilePlayer::quantizedLaunchBeat(missed,missedBeat,missed.timeForIsPlaying()),4);
    session.commitAudioSessionState(missed);
    const auto committed=session.captureAudioSessionState();
    check(committed.isPlaying() && committed.timeForIsPlaying()==missed.timeForIsPlaying(),"SDK accepted the missed launch request");
    const auto lateAt=std::max(committed.timeForIsPlaying(),missedDeadline)+timox_link::Time(25000);
    const double heldHead=linkSource.audiblePosition();
    observation=client.process(256,result,lateAt);
    check(client.launchError() && !client.error() && !observation.playing && !observation.waiting && linkSource.audiblePosition()==heldHead,"expired quantized start is refused instead of launching the unchanged head off-grid");
    client.process(256,result,lateAt+timox_link::Time(5334));
    check(client.launchError() && linkSource.audiblePosition()==heldHead,"expired start is not automatically replayed");
    nextTransportTick();
    client.requestTransport(true);
    observation=client.process(256,result,lateAt+timox_link::Time(10668));
    check(!client.launchError() && observation.playing,"a new explicit transport request may start after a refused deadline");
    for(int block=0;block<650;++block)observation=client.process(256,result,lateAt+timox_link::Time(16002+int64_t(block)*256*1000000/48000));
    check(linkSource.finished() && !observation.playing && !client.launchError(),"natural end after an accepted launch is not a missed launch deadline");
    const auto faultAt=lateAt+timox_link::Time(16002+int64_t(650)*256*1000000/48000);
    std::vector<float> incompatible(128,.1f);
    std::unique_ptr<Soundfile> wrongType(createSoundfileFromParts<float>({{{incompatible.data(),incompatible.data()},128,sampleRate}}));
    linkSource.bindResource(wrongType.get());
    client.process(256,result,faultAt);
    check(client.error() && left[255]==0,"incompatible source remains a terminal render fault");
    linkSource.bindResource(music.get());
    client.process(256,result,faultAt+timox_link::Time(5334));
    check(client.error() && left[255]==0,"valid source alone must not retry an aborted render operation");
    std::puts("Link SDK: independent default, explicit sync, quantized grid launch, future transport and shared Send PASS");
#endif

#endif
#ifdef TEST_LOADER
    std::unique_ptr<dsp> preparation(makeFilePreparation());
    check(bool(preparation),"canonical preparation factory");
    for (int format:{SF_FORMAT_WAV,SF_FORMAT_AIFF,SF_FORMAT_FLAC}) {
        SF_INFO info{};info.channels=4;info.samplerate=44100;info.format=format|SF_FORMAT_PCM_24;
        auto file=sf_open("fixture.audio",SFM_WRITE,&info);check(file,"write codec fixture");
        float input[4*32];for(int i=0;i<32;++i)for(int c=0;c<4;++c)input[4*i+c]=.125f*(c+1);
        check(sf_writef_float(file,input,32)==32,"write fixture frames");check(sf_close(file)==0,"close fixture");
        auto folded=loadFileResource("fixture.audio",2,*preparation);
        auto planes=static_cast<double**>(folded->fBuffers);
        check(folded->fChannels==2 && folded->fSR[0]==44100 && folded->fIsDouble,"official double Soundfile shape");
        check(planes[0][31]==.25 && planes[1][31]==.375,"multichannel sum/gain is actual compiled Faust");
    }
    SF_INFO mono{};mono.channels=1;mono.samplerate=48000;mono.format=SF_FORMAT_WAV|SF_FORMAT_PCM_16;
    auto file=sf_open("mono.wav",SFM_WRITE,&mono);float constant[32];std::fill_n(constant,32,.125f);
    check(sf_writef_float(file,constant,32)==32 && sf_close(file)==0,"write mono");
    auto duplicate=loadFileResource("mono.wav",2,*preparation);
    auto planes=static_cast<double**>(duplicate->fBuffers);
    check(planes[0][31]==.125 && planes[1][31]==.125,"mono duplication");
    bool refused=false;
    try {loadFileResource("missing.wav",2,*preparation);} catch(const std::exception&) {refused=true;}
    check(refused,"unreadable file must fail, never default silence");
    auto corrupt=std::fopen("corrupt.wav","wb");std::fputs("not an audio file",corrupt);std::fclose(corrupt);
    refused=false;try {loadFileResource("corrupt.wav",2,*preparation);} catch(const std::exception&) {refused=true;}
    check(refused,"corrupt file must fail");
    std::puts("libsndfile WAV/AIFF/FLAC, mono/fold and explicit load errors PASS");
#endif
    std::puts("Faust reader: PCM, source/insert, pause, seek, loop/end, callback segmentation, rate, long file PASS");
}
'''

if __name__ == "__main__":
    main(*sys.argv[1:])
