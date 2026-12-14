// Qualification CPU isolée : douze signaux internes constants, aucune écriture audio matérielle.
(
var root=thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server=Server(\mxSpectrumCpu,NetAddr("127.0.0.1",57169));
var receiver, average=0, peak=0, finished=false, finish;
finish={ |ok,reason|
  if(finished.not) {
    finished=true;
    receiver !? { receiver.free };
    (if(ok){"MX-SPECTRUM-CPU-OK"}{"MX-SPECTRUM-CPU-FAIL " ++ reason}).postln;
    server.quit({ 0.exit },{ 1.exit });
    AppClock.sched(2,{ 1.exit; nil });
  };
};
server.options.device=("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels=0;
server.options.numOutputBusChannels=2;
server.options.sampleRate=48000;
server.options.blockSize=64;
Server.default=server;
~mxServer=nil;
(root +/+ "sc/graph.scd").load;
(root +/+ "sc/lane-spectrum.scd").load;
SystemClock.sched(55,{finish.(false,"délai");nil});
server.waitForBoot({
  var buses, group, samples, peaks, bands;
  try {
    ("MX-SPECTRUM-CONFIG " ++ server.sampleRate ++ " " ++ server.options.blockSize).postln;
    bands=Array.fill(31,{|i|1000*(2**((i-17)/3))});
    buses=Array.fill(12,{Bus.audio(server,2)});
    SynthDef(\mxSpectrumCpuTone,{|out|Out.ar(out,SinOsc.ar(997,0,0.1)!2)}).add;
    ~mxLaneSpectrumDef.(2,bands,15).add;
    server.sync;
    buses.do { |bus| Synth.tail(server.defaultGroup,\mxSpectrumCpuTone,[\out,bus.index]) };
    group=Group.tail(server.defaultGroup);
    receiver=OSCFunc({|msg| average=msg[6];peak=msg[7]},'/status.reply',server.addr);
    [0,1,6,12].do { |count|
      group.freeAll;
      count.do {|i|Synth.tail(group,\mx_laneSpectrum_2,[\bus,buses[i].index])};
      server.sync;
      2.wait;
      samples=List.new;peaks=List.new;
      20.do {server.sendMsg('/status');0.2.wait;samples.add(average);peaks.add(peak)};
      ("MX-SPECTRUM-CPU " ++ count ++ " " ++ samples.mean.round(0.0001)
        ++ " " ++ samples.minItem.round(0.0001) ++ " " ++ samples.maxItem.round(0.0001)
        ++ " " ++ peaks.maxItem.round(0.0001)).postln;
    };
    finish.(true,"");
  } {|error|finish.(false,error.errorString)};
});
)
