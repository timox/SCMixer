(
var s = Server(\laneMatrixLab,NetAddr("127.0.0.1","SCMIXER_MATRIX_PORT".getenv.asInteger));
var finish = { |code| s.quit; SystemClock.sched(1,{ code.exit; nil }) };
(thisProcess.nowExecutingPath.dirname.dirname.dirname +/+ "sc/graph.scd").load;
s.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
s.options.numInputBusChannels = 0; s.options.numOutputBusChannels = 2;
Server.default = s;
s.waitForBoot({
  var source, main, cue, dummy, read, receiver, values;
  var expect = { |wanted|
    var deadline = Main.elapsedTime + 3;
    values = nil;
    while { (values.isNil or: { (values-wanted).abs.maxItem > 0.0001 }) and: { Main.elapsedTime < deadline } } { 0.02.wait };
    if(values.isNil or: { (values-wanted).abs.maxItem > 0.0001 }) { Error("Expected " ++ wanted ++ ", got " ++ values).throw };
    ("MX-MATRIX-MEASURE " ++ values).postln;
  };
  var meters = Dictionary.new, meterReply, oldTree, oldOrder, oldSignature, oldNodes, failed, busTop, originalLoad, originalCheck, originalSync;
  var buses = [["up",3],["down",4]];
  var rows = [[\source,"src-1",2,\bus,"up",1,1],[\source,"src-1",0,\bus,"up",1,0.5],
    [\bus,"up",1,\bus,"down",3,1],[\bus,"down",3,\output,"master",1,1],
    [\bus,"down",3,\output,"cue",0,0.5],[\output,"master",1,\physical,"",0,0.25]];
  try {
    ("MX-TEST-SCSYNTH-PID " ++ s.pid).postln;
    ~mxServer = s; ~mxSyncTimeout = 5; ~mxSynthDefTimeout = 3;
    ~mxSources = Dictionary.new; ~mxLaneBuses = Dictionary.new; ~mxMatrixNodes = [];
    ~mxSourcesGroup = Group.head(s.defaultGroup); ~mxBenchGroup = Group.after(~mxSourcesGroup);
    ~mxOutputGroup = Group.after(~mxBenchGroup); ~mxMasterBus = Bus.audio(s,2); ~mxCueBus = Bus.audio(s,2);
    ~mxOutputWriterDef.add;
    SynthDef(\mxMatrixTestSource,{ |out| Out.ar(out,DC.ar([0.1,0.2,0.3])) }).add;
    SynthDef(\mxMatrixTestRead,{ |a,b,c|
      SendReply.kr(Impulse.kr(30),'/matrix-test',A2K.kr(In.ar(a,2) ++ In.ar(b,2) ++ In.ar(c,2) ++ In.ar(0,1)));
      ReplaceOut.ar(0,Silent.ar(2));
    }).add; s.sync;
    source = Bus.audio(s,3); dummy = Bus.audio(s,2); cue = Bus.audio(s,2);
    ~mxSources["src-1"] = (bus:source,width:3);
    Synth.tail(~mxSourcesGroup,\mxMatrixTestSource,[\out,source.index]);
    ~mxOutputs = (master:(bus:~mxMasterBus,writer:Synth.tail(~mxOutputGroup,\mx_output_writer,[\in,~mxMasterBus.index,\out,dummy.index])),
      cue:(bus:~mxCueBus,writer:Synth.tail(~mxOutputGroup,\mx_output_writer,[\in,~mxCueBus.index,\out,cue.index])));
    rows = rows.collect { |e,i| e ++ [["src/send","src/send","up/send","down/master","down/cue","phys"][i],e[5]] };
    meterReply = OSCFunc({ |msg|
      var target = (~mxLaneMeterTargets ? ()) [msg[1]];
      if(target.notNil) { meters[target] = msg[3] };
    },'/mx/lane-meter',s.addr);
    // La matrice vide ne construit ni groupes ni SynthDef de destination.
    ~mxApplyMatrix.([],[],[[\master,1],[\cue,1]]);
    if(~mxMatrixRoot.notNil or:{ SynthDescLib.global.at(\mx_lane_send).notNil }) { Error("Matrice vide matérialisée").throw };
    oldTree = ~mxQueryStageGroup.(s.defaultGroup, nil, false);
    oldSignature = ~mxMatrixSignature;
    busTop = s.audioBusAllocator.top;
    originalLoad = ~mxLoadDefs;
    failed = false;
    protect {
      ~mxLoadDefs = { |factories|
        var added = originalLoad.(factories);
        s.sendMsg('/d_free', \mx_lane_send);
        s.sync;
        added
      };
      try { ~mxApplyMatrix.(buses,rows,[[\master,0],[\cue,1]]) } { |err|
        failed = err.errorString.find("Affectation de canaux non confirmée").notNil
      };
    } { ~mxLoadDefs = originalLoad };
    if(failed.not or:{ ~mxMatrixRoot.notNil } or:{ ~mxMatrixPhysical.notNil }
      or:{ ~mxLaneBuses.notEmpty } or:{ ~mxMatrixSignature != oldSignature }
      or:{ s.audioBusAllocator.top != busTop } or:{ SynthDescLib.global.at(\mx_lane_send).notNil }
      or:{ ~mxQueryStageGroup.(s.defaultGroup, nil, false) != oldTree }) { Error("Matrice refusée mal libérée").throw };
    // Nouvelle opération demandée explicitement.
    ~mxApplyMatrix.(buses,rows,[[\master,0],[\cue,1]]);
    receiver = OSCFunc({ |msg| values = msg[3..] },'/matrix-test',s.addr);
    read = Synth.tail(s.defaultGroup,\mxMatrixTestRead,[\a,~mxMasterBus.index,\b,cue.index,\c,dummy.index]);
    expect.([0,0.35,0.175,0,0,0,0.0875]);
    0.4.wait;
    if((meters["src/send"] ? 0) < 0.3499 or: { (meters["phys"] ? 0) < 0.0874 }) { Error("Mesures post-gain absentes : " ++ meters).throw };
    ("MX-MATRIX-METERS " ++ meters).postln;
    // Refus après basculement : l'ordre des groupes précédent est nécessaire à la sommation.
    oldSignature = ~mxMatrixSignature;
    oldNodes = ~mxMatrixNodes.collect(_.nodeID);
    oldOrder = ~mxQueryStageGroup.(~mxMatrixRoot, nil, false).collect(_.first);
    originalCheck = ~mxCheckMatrix;
    failed = false;
    protect {
      var calls = 0;
      ~mxCheckMatrix = { |bindings|
        originalCheck.(bindings);
        calls = calls + 1;
        if(calls == 2) { Error("REFUS BASCULEMENT TEST").throw };
      };
      try { ~mxApplyMatrix.(buses.reverse,rows,[[\master,1],[\cue,1]]) } { |err|
        failed = err.errorString.find("REFUS BASCULEMENT TEST").notNil
      };
    } { ~mxCheckMatrix = originalCheck };
    if(failed.not or:{ ~mxMatrixSignature != oldSignature } or:{ ~mxMatrixNodes.collect(_.nodeID) != oldNodes }
      or:{ ~mxQueryStageGroup.(~mxMatrixRoot, nil, false).collect(_.first) != oldOrder }
      or:{ ~mxOutputs[\master][\destinationLevel] != 0 }) { Error("Matrice précédente non rétablie").throw };
    expect.([0,0.35,0.175,0,0,0,0.0875]);
    // Après confirmation des affectations et destruction des anciens nœuds, une perte
    // de réponse ne doit pas détruire le graphe déjà basculé ; l'appelant reçoit l'erreur.
    originalSync = ~mxSync;
    failed = false;
    rows[2][6] = 0;
    protect {
      ~mxSync = { |server| originalSync.(server); Error("PERTE SYNC TEST").throw };
      try { ~mxApplyMatrix.(buses,rows,[[\master,1],[\cue,1]]) } { |err|
        failed = err.errorString.find("PERTE SYNC TEST").notNil
      };
    } { ~mxSync = originalSync };
    if(failed.not or:{ ~mxMatrixSignature == oldSignature } or:{ ~mxMatrixNodes.collect(_.nodeID) == oldNodes }
      or:{ ~mxOutputs[\master][\destinationLevel] != 1 }) { Error("Matrice basculée non conservée").throw };
    expect.(0!7);
    rows[2][6] = 1; ~mxApplyMatrix.(buses,rows,[[\master,1],[\cue,1]]);
    expect.([0,0.35,0.175,0,0,0.35,0.0875]);
    ~mxApplyMatrix.([],[],[[\master,1],[\cue,1]]); expect.(0!7);
    if(~mxLaneBuses.notEmpty or:{ ~mxMatrixRoot.notNil } or:{ ~mxMatrixPhysical.notNil }) { Error("Bus/groupes non libérés").throw };
    receiver.free; "MX-MATRIX-PASS".postln; finish.(0);
  } { |err| err.reportError; finish.(1) };
},onFailure:{ 2.exit });
)
