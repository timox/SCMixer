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
  var bus = Bus.audio(server,2), node, marks, reply, a, b, tempo;
  var entry = ["lane-test@entry#2:1","source","test",\laneEntry,1,1];
  ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
  ~mxRelayPort = NetAddr.langPort;
  ~mxServer = server;
  try {
    SynthDef(\mxBeatClicks, { |bus|
      Out.ar(bus, [DC.ar(0), WhiteNoise.ar * Decay2.ar(Impulse.ar(2),0.001,0.04)])
    }).add;
    ~mxSync.(server);
    node = Synth.head(server.defaultGroup,\mxBeatClicks,[\bus,bus.index]);
    ~mxSources = Dictionary.new;
    ~mxSources["test"] = (bus:bus, group:server.defaultGroup, width:2, inputChannels:[0,1], nodes:(input:node));
    reply = ~mxBeatStart.(entry,\audio,-1,false,true);
    check.(reply=="ok",reply);
    server.sync;
    check.(~mxSignalLane.("test",false).interpret[5].size == 1,"sonde incluse dans le trajet audio");
    6.wait;
    check.(~mxBeat[\clock].isNil,"émission avant confirmation");
    marks = ~mxBeat[\marks];
    check.(marks.size >= 6,"attaques manquantes");
    check.(((~mxBeat[\estimate] ? 0) - 2).abs < 0.1,"tempo non détecté");
    a = marks[marks.size-5]; b = marks.last;
    check.(~mxBeatConfirm.(a,b,4) == "ok","grille refusée");
    tempo = ~mxBeat[\clock].tempo;
    check.((tempo - 2).abs < 0.05,"mauvaise grille");
    0.5.wait;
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
    "MX-TEST-OK".postln;
  } { |err| err.reportError; "MX-TEST-FAIL".postln };
  server.quit({ 0.exit }, { 1.exit });
  AppClock.sched(2,{0.exit; nil});
});
)
