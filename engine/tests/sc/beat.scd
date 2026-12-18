// Clic synthétique sur le seul canal 2, aucune sortie matérielle ou MIDI.
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxBeatTest, NetAddr("127.0.0.1",57147));
var check = { |ok,msg| if(ok.not) { Error(msg).throw } };
server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 2;
Server.default = server;
~mxSynthDefTimeout = 5;
(root +/+ "sc" +/+ "graph.scd").load;
server.waitForBoot({
  var bus = Bus.audio(server,2), node, marks, reply, a, b, tempo, cuePeak=0, masterPeak=0;
  var drift = (anchor:0, fixedRate:2);
  var entry = ["lane-test@entry#2:1","source","test",\laneEntry,1,1];
  ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
  ~mxRelayPort = NetAddr.langPort;
  ~mxServer = server;
  try {
    1201.do { |i| ~mxBeatDrift.(drift, i * 500.05) };
    check.((drift[\drift] - 6).abs < 0.01,"dérive sur dix minutes");
    ~mxCueBus = Bus.audio(server,2); ~mxMasterBus = Bus.audio(server,2);
    ~mxOutputGroup = Group.after(server.defaultGroup);
    SynthDef(\testCue, {
      var trig = Impulse.kr(20);
      SendReply.kr(trig, '/mx/testCue', Peak.kr(In.ar(~mxCueBus.index,2) ++ In.ar(~mxMasterBus.index,2),trig))
    }).add;
    OSCdef(\testCue,{ |m|
      cuePeak = cuePeak.max(m[3].min(m[4])); masterPeak = masterPeak.max(m[5].max(m[6]));
    },'/mx/testCue',server.addr);
    SynthDef(\mxBeatClicks, { |bus|
      Out.ar(bus, [DC.ar(0), WhiteNoise.ar * Decay2.ar(Impulse.ar(2),0.001,0.04)])
    }).add;
    ~mxSync.(server);
    Synth.tail(~mxOutputGroup, \testCue);
    node = Synth.head(server.defaultGroup,\mxBeatClicks,[\bus,bus.index]);
    ~mxSources = Dictionary.new;
    ~mxSources["test"] = (bus:bus, group:server.defaultGroup, width:2, inputChannels:[0,1], nodes:(input:node));
    reply = ~mxBeatStart.(entry,\audio,-1,false,true,-10,0,true,-24,4,0);
    check.(reply=="ok",reply);
    server.sync;
    check.(~mxSignalLane.("test",false).interpret[5].size == 1,"sonde incluse dans le trajet audio");
    6.wait;
    check.(~mxBeat[\clock].isNil,"émission avant confirmation");
    check.(cuePeak == 0,"clic avant validation");
    marks = ~mxBeat[\marks];
    check.(marks.size >= 6,"attaques manquantes");
    check.(((~mxBeat[\estimate] ? 0) - 2).abs < 0.1,"tempo non détecté");
    a = marks[marks.size-5]; b = marks.last;
    check.(~mxBeatConfirm.(a,b,4) == "ok","grille refusée");
    tempo = ~mxBeat[\clock].tempo;
    check.((tempo - 2).abs < 0.05,"mauvaise grille");
    1.wait;
    check.(cuePeak > 0 and: { masterPeak == 0 },"clic absent ou audible sur Master");
    check.(~mxBeat[\clock].tempo == tempo,"tempo modifié");
    node.run(false);
    1.6.wait;
    check.(~mxBeat[\lost] and: { ~mxBeat[\sending].not },"pause absente");
    node.run(true); 1.wait;
    check.(~mxBeat[\sending],"reprise absente");
    ~mxBeatStop.();
    check.(~mxBeat.isNil,"horloge restante");
    check.(~mxBeatStart.(entry,\audio,-1,true,false)=="ok","démarrage automatique refusé");
    6.wait;
    check.(~mxBeat[\sending],"mode automatique sans émission");
    node.run(false); 1.6.wait;
    check.(~mxBeat[\lost] and: { ~mxBeat[\sending] },"maintien absent");
    ~mxBeatStop.();
    0.2.wait; cuePeak = 0;
    check.(~mxBeatStart.(entry,\audio,-1,false,false,0,0,true,-24,4,0,0,120)=="ok","métronome refusé");
    1.wait;
    check.(cuePeak > 0 and: { masterPeak == 0 } and: { ~mxBeat[\node].isNil },"bip autonome absent");
    ~mxBeatCue.(false); 0.3.wait; cuePeak = 0; 0.7.wait;
    check.(cuePeak == 0,"bip après arrêt");
    ~mxBeatStop.();
    "MX-TEST-OK".postln;
  } { |err| err.reportError; "MX-TEST-FAIL".postln };
  server.quit({ 0.exit }, { 1.exit });
  AppClock.sched(2,{0.exit; nil});
});
)
