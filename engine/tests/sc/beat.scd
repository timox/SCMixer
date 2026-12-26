// Clic synthétique sur le seul canal 2, aucune sortie matérielle ou MIDI.
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxBeatTest, NetAddr("127.0.0.1",57145));
var check = { |ok,msg| if(ok.not) { Error(msg).throw } };
// La détection dépend de l'horloge audio (BeatTrack doit converger) : attendre la condition jusqu'à une échéance
// plutôt qu'un délai fixe, que la charge d'une machine de CI peut dépasser.
var until = { |condition, limit| var waited = 0; while { condition.value.not and: { waited < limit } } { 0.1.wait; waited = waited + 0.1 } };
server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 2;
Server.default = server;
~mxSynthDefTimeout = 5;
(root +/+ "sc" +/+ "graph.scd").load;
server.waitForBoot({
  var bus = Bus.audio(server,2), node, marks, reply, a, b, tempo, cuePeak=0, masterPeak=0;
  var peaks=0, relayBpm=0, frames=0, detail=0;
  var entry = ["lane-test@entry#2:1","source","test",\laneEntry,1,1];
  ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
  ~mxRelayPort = NetAddr.langPort;
  ~mxServer = server;
  try {
    OSCdef(\beatTrace,{ |msg|
      // La charge variable commence après l'en-tête et la liste d'attaques.
      var first = 20 + msg[19];
      if(msg[1].asString == entry[0] and: { msg[18] == 1 }) { relayBpm = msg[2] };
      if(msg.size > first and: { msg[first+1] > 0 }) { peaks = peaks + 1 };
      frames = frames + 1;
      if(msg.size > 20) { detail = detail + 1 };
    },'/mx/beat');
    ~mxCueBus = Bus.audio(server,2); ~mxMasterBus = Bus.audio(server,2);
    ~mxOutputGroup = Group.after(server.defaultGroup);
    SynthDef(\testCue, {
      var trig = Impulse.kr(20);
      SendReply.kr(trig, '/mx/testCue', Peak.kr(In.ar(~mxCueBus.index,2) ++ In.ar(~mxMasterBus.index,2),trig))
    }).add;
    OSCdef(\testCue,{ |m|
      cuePeak = cuePeak.max(m[3].min(m[4])); masterPeak = masterPeak.max(m[5].max(m[6]));
    },'/mx/testCue',server.addr);
    SynthDef(\mxBeatClicks, { |bus, rhythm=0|
      var kick = Decay2.ar(Impulse.ar(2),0.001,0.04);
      var bed = SinOsc.ar(220) * 0.01;
      Out.ar(bus, [DC.ar(0), bed + ((WhiteNoise.ar + (SinOsc.ar(70) * 0.5)) * kick * rhythm)])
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
    2.wait;
    check.(~mxBeat[\estimate].isNil,"tempo inventé dans une introduction sans percussion");
    // Sans destinataire du détail : un seul état au démarrage, aucune trame périodique.
    check.(frames <= 1 and: { detail == 0 },"trames envoyées sans demande : " ++ frames);
    check.(~mxBeatWatch.(true) == "ok","détail refusé");
    node.set(\rhythm,1);
    until.({ (~mxBeat[\marks].size >= 6) and: { ((~mxBeat[\estimate] ? 0) - 2).abs < 0.1 } }, 14);
    check.(peaks > 0,"enveloppe absente des événements");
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
    relayBpm = 0;
    check.(~mxBeatStart.(entry,\audio,-1,true,false)=="ok","démarrage automatique refusé");
    // Nouveau nœud d'analyse : BeatTrack converge de nouveau avant les neuf attaques alignées.
    until.({ ~mxBeat[\sending] and: { (relayBpm - 120).abs < 6 } }, 14);
    check.(~mxBeat[\sending],"mode automatique sans émission");
    check.((relayBpm - 120).abs < 6,"tempo autonome absent ou incorrect sur /mx/beat");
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
