// Bus privés uniquement. Un défaut transitoire en amont d'un compresseur contourné
// ne doit ni persister à sa réactivation, ni invalider les autres contributions.
(
var server = Server(\mxIsolation, NetAddr("127.0.0.1", 57149));
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var finish = { |line| line.postln; server.quit; SystemClock.sched(1, { 0.exit; nil }) };
Server.default = server;
server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 2;
(root +/+ "sc/graph.scd").load;
server.waitForBoot({
  var aliasLevels, reduction, clipCheck, key, drive, keyMix, detector, measure, dc, gainNode, bus, master, cue, matrix, input, glitch, dyn, mix, group, levels, expect;
  try {
    ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
    ~mxServer = server;
    ~mxSynthDefTimeout = 5;
    ~mxSources = Dictionary.new;
    ~mxBuildSourceDefs.(2).do { |def| if([\mx_inputCompressor_2, \mx_inputGain_2, \mx_dyn_2, \mx_mix_2].includes(def.name)) { def.add } };
    ~mxMatrixSendDef.add;
    SynthDef(\mxKeyTest, { |bus, amount=0| ReplaceOut.ar(bus, [DC.ar(0), K2A.ar(amount)]) }).add;
    // À Fs × 5/24, l’harmonique 3 se replie à Fs × 9/24. Projection sur 24 échantillons.
    SynthDef(\mxClipSine, { |bus| ReplaceOut.ar(bus,SinOsc.ar(SampleRate.ir * (5/24))) }).add;
    SynthDef(\mxClipHarmonic, { |bus|
      var x = In.ar(bus,1);
      var power = [5,9].collect { |k|
        var quadrature = SinOsc.ar(SampleRate.ir * (k/24),[0,pi/2]);
        A2K.kr(Mix.new(RunningSum.ar(x * quadrature,24).squared).sqrt / 12)
      };
      SendReply.kr(Impulse.kr(10),'/clip-spectrum',power)
    }).add;
    SynthDef(\mxDcTest, { |bus| ReplaceOut.ar(bus, [DC.ar(-0.4), SinOsc.ar(20,0,0.2)]) }).add;
    SynthDef(\mxDcProbe, { |bus|
      var tick = Impulse.kr(10);
      SendReply.kr(tick,'/dc-test',Peak.kr(In.ar(bus,2),tick));
    }).add;
    SynthDef(\mxIsolationInput, { |bus, master, cue, matrix, bad=0|
      Out.ar(bus, (Mix(SinOsc.ar([100,1000,8000],0,0.12)) / (1 - bad)) ! 2);
      [master, cue, matrix].do { |out| Out.ar(out, DC.ar(0.05) ! 2) };
    }).add;
    SynthDef(\mxIsolationGlitch, { |bus, bad=0| ReplaceOut.ar(bus, In.ar(bus,2) / (1 - bad)) }).add;
    SynthDef(\mxIsolationProbe, { |master, cue, matrix|
      var tick = Impulse.kr(20);
      SendReply.kr(tick,'/isolation',Peak.kr(In.ar(master,2) ++ In.ar(cue,2) ++ In.ar(matrix,1),tick));
    }).add;
    server.sync;
    bus = Bus.audio(server,2); master = Bus.audio(server,2);
    cue = Bus.audio(server,2); matrix = Bus.audio(server,2);
    group = Group.tail(server.defaultGroup);
    input = Synth.head(group,\mxIsolationInput,[\bus,bus,\master,master,\cue,cue,\matrix,matrix]);
    dyn = Synth.tail(group,\mx_dyn_2,[\bus,bus,\crossoverLowMidFreq,276]);
    glitch = Synth.tail(group,\mxIsolationGlitch,[\bus,bus]);
    mix = Synth.tail(group,\mx_mix_2,[\bus,bus,\out,master,\cueOut,cue,\cue,1]);
    Synth.tail(group,\mx_lane_send,[\in,bus,\out,matrix]);
    ~mxSources["src-2"] = (group:group, width:2, nodes:(dyn:dyn,mix:mix), kinds:(dyn:\dyn,mix:\mix));
    OSCFunc({ |msg| levels = msg[3..] },'/isolation',server.addr);
    Synth.tail(group,\mxIsolationProbe,[\master,master,\cue,cue,\matrix,matrix]);
    expect = { |label, lo, hi|
      var deadline = Main.elapsedTime + 2;
      0.2.wait;
      levels = nil;
      while { levels.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
      if(levels.isNil or: { levels.every { |v| (v >= lo) and: { v <= hi } }.not }) {
        Error(label ++ " : " ++ levels).throw;
      };
    };
    expect.("signal initial",0.1,1);
    input.set(\bad,1); 0.05.wait; input.set(\bad,0);
    expect.("retour direct",0.1,1);
    [\lowBypass,\midBypass,\highBypass].do { |field|
      [0,1].do { |value|
        ~mxSourceApply.("src-2", [(op:\set,key:\dyn,controls:().put(field,value))], [\dyn,\mix]);
        expect.(field.asString ++ "=" ++ value,0.1,1);
      }
    };
    // Défaut d'un traitement en fin de chaîne : seule l'autre contribution doit rester.
    glitch.set(\bad,1); expect.("isolation des envois",0.049,0.051);
    glitch.set(\bad,0); expect.("reprise des envois",0.1,1);
    // Avant mesure : premier canal continu, second canal à 20 Hz (−0,26 dB à 5 Hz de coupure).
    OSCFunc({ |msg| dc = msg[3..] },'/dc-test',server.addr);
    Synth.tail(group,\mxDcTest,[\bus,bus]);
    gainNode = Synth.tail(group,\mx_inputGain_2,[\bus,bus]);
    Synth.tail(group,\mxDcProbe,[\bus,bus]);
    [0,1,0].do { |active|
      var deadline = Main.elapsedTime + 2;
      gainNode.set(\dcBlock,active);
      0.45.wait; dc = nil;
      while { dc.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
      if(dc.isNil or: { (dc[0] - (0.4 * (1-active))).abs > 0.0001 }
        or: { dc[1].inclusivelyBetween(0.193,0.201).not }) { Error("anti-DC " ++ active ++ " : " ++ dc).throw };
      ("MX-DC " ++ active ++ " " ++ dc).postln;
    };
    // La clé arrive seulement à droite et après le compresseur dans l'ordre des nœuds.
    group.freeAll;
    key = Bus.audio(server,1);
    Synth.tail(group,\mxDcTest,[\bus,bus]);
    detector = Synth.tail(group,\mx_inputCompressor_2,[\bus,bus,\bypass,0]);
    Synth.tail(group,\mxDcProbe,[\bus,bus]);
    drive = Synth.tail(group,\mxKeyTest,[\bus,matrix]);
    keyMix = Synth.tail(group,\mx_mix_2,[\bus,matrix,\out,master,\cueOut,cue,\keyOut,key]);
    ~mxSources["src-1"] = (nodes:(inputCompressor:detector));
    ~mxSources["src-2"] = (keyBus:key);
    measure = { |expected|
      var deadline = Main.elapsedTime + 2;
      0.6.wait; dc = nil;
      while { dc.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
      if(dc.isNil or: { (dc[0]-expected).abs > 0.005 }) { Error("commande externe " ++ dc ++ " attendu " ++ expected).throw };
      ("MX-KEY " ++ dc).postln;
    };
    ~mxSidechain.("src-1","src-2");
    measure.(0.4);
    drive.set(\amount,0.8);
    measure.(0.4 * (8 ** -0.75));
    keyMix.set(\volume,0,\mute,1);
    measure.(0.4 * (8 ** -0.75));
    server.makeBundle(nil,{ drive.moveBefore(detector); keyMix.moveAfter(drive) });
    measure.(0.4 * (8 ** -0.75));
    ~mxSidechain.("src-1",nil);
    measure.(0.4 * (4 ** -0.75));
    group.freeAll;
    ~mxBuiltWidths = Set[2];
    Synth.tail(group,\mxDcTest,[\bus,bus]);
    mix = Synth.tail(group,\mxDcProbe,[\bus,bus]);
    ~mxSources["src-1"] = (group:group,width:2,bus:bus,nodes:(mix:mix));
    OSCFunc({ |msg| if(~mxLaneGainTargets[msg[1]] == "clip-test") { reduction = msg[3] } },'/mx/gain-reduction',server.addr);
    clipCheck = { |soft, startPct=0|
      var expected = if(soft) { (0.4/0.25).tanh * 0.25 } { 0.25 };
      var right = if(soft) { (0.2/0.25).tanh * 0.25 } { 0.2 };
      var deadline = Main.elapsedTime + 2;
      if(startPct == 80) { expected = 0.2 + (0.05 * 4.tanh); right = 0.2 };
      0.25.wait; dc = nil; reduction = nil;
      while { (dc.isNil or: { reduction.isNil }) and: { Main.elapsedTime < deadline } } { 0.02.wait };
      if(dc.isNil or: { reduction.isNil } or: { (dc[0]-expected).abs > 0.001 }
        or: { (dc[1]-right).abs > 0.001 } or: { (reduction-(expected/0.4)).abs > 0.001 }) {
        Error("écrêteur " ++ dc ++ " gain " ++ reduction).throw
      };
      ("MX-CLIP " ++ dc ++ " gain " ++ reduction).postln;
    };
    ["laneClip","laneClip2x"].do { |kind|
      ~mxLaneInstall.("source","src-1",(busCount:0,blocks:[(anchors:["mix"],ops:[
        (kind:kind,id:"clip-test",bus:0,args:(thresholdDb:0.25.ampdb,soft:0))])]));
      clipCheck.(false);
      ~mxLaneSet.("source","src-1","clip-test",(soft:1));
      clipCheck.(true);
      ~mxLaneSet.("source","src-1","clip-test",(startPct:80));
      clipCheck.(true,80);
      ~mxLaneSet.("source","src-1","clip-test",(startPct:100));
      clipCheck.(false);
    };
    ~mxLaneInstall.("source","src-1",(busCount:0,blocks:[]));
    measure.(0.4);
    // Sinusoïde de test sur la composante continue gauche et le sinus 20 Hz droit.
    // Le mélange ajoute la crête sans compensation. Le remplacement coupe les deux entrées
    // exclusivement pendant l’émission, même avec le fondu facultatif.
    ~mxLaneInstall.("source","src-1",(busCount:0,blocks:[(anchors:["mix"],ops:[
      (kind:"laneTone",id:"tone-test",bus:0,args:(frequency:1000,replace:1,fade:0,emitting:0))])]));
    [0,1].do { |fade|
      var amplitude = (-30).dbamp;
      var check = { |args,left,right|
        var deadline = Main.elapsedTime + 2;
        ~mxLaneSet.("source","src-1","tone-test",args);
        0.25.wait; dc = nil;
        while { dc.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
        if(dc.isNil or: { (dc[0]-left).abs > 0.001 } or: { (dc[1]-right).abs > 0.001 }) {
          Error("Signal de test " ++ args ++ " crêtes " ++ dc).throw
        };
        ("MX-TONE " ++ args ++ " " ++ dc).postln;
      };
      check.((fade:fade),0.4,0.2);
      check.((emitting:1),amplitude,amplitude);
      check.((replace:0),0.4+amplitude,0.2+amplitude);
      check.((replace:1),amplitude,amplitude);
      check.((emitting:0),0.4,0.2);
    };
    ~mxLaneInstall.("source","src-1",(busCount:0,blocks:[]));
    // Lecteur de fichier : « Revenir au début » remplace le nœud après confirmation de sa place.
    // Si scsynth ne confirme pas le nouveau lecteur, l'ancien reste en service avec son tampon.
    {
      var path = PathName.tmp +/+ "mx-lanefile-test.wav", file = SoundFile.new, frames = server.sampleRate.asInteger;
      var program, first, second, query = ~mxLaneNodeQuery, refused = false;
      var fileCheck = { |label|
        var deadline = Main.elapsedTime + 2;
        0.25.wait; dc = nil;
        while { dc.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
        if(dc.isNil or: { (dc[0]-0.3).abs > 0.001 } or: { (dc[1]-0.3).abs > 0.001 }) {
          Error("Lecteur de fichier " ++ label ++ " crêtes " ++ dc).throw
        };
        ("MX-FILE " ++ label ++ " " ++ dc).postln;
      };
      file.headerFormat_("WAV").sampleFormat_("float").numChannels_(2).sampleRate_(server.sampleRate);
      if(file.openWrite(path).not) { Error("Fichier de test non écrit : " ++ path).throw };
      file.writeData(FloatArray.fill(frames * 2, 0.3)); file.close;
      ~mxLaneInstall.("source","src-1",(busCount:0,blocks:[(anchors:["mix"],ops:[
        (kind:"laneFile",id:"file-test",bus:0,path:path,args:(playing:1,loop:1,replace:1,level:1))])]));
      program = ~mxSource.("src-1")[\laneProgram];
      first = program[\anchors]["file-test"];
      fileCheck.("installé");
      ~mxLaneFileRestart.("source","src-1","file-test",(playing:1,loop:1,replace:1,level:1));
      second = program[\anchors]["file-test"];
      if(second === first or: { program[\buffers].size != 1 }) { Error("Lecteur de fichier non remplacé").throw };
      fileCheck.("relancé");
      // Réponse simulée : le nœud existe mais pas à la place attendue.
      ~mxLaneNodeQuery = { |bundle, nodeID| server.sendBundle(nil, *bundle); server.sync; [nodeID, 0, -1, -1] };
      try { ~mxLaneFileRestart.("source","src-1","file-test",(playing:1,loop:1,replace:1,level:1)) } { refused = true };
      ~mxLaneNodeQuery = query;
      if(refused.not or: { program[\anchors]["file-test"] !== second } or: { program[\buffers].size != 1 }) {
        Error("Refus du lecteur de fichier mal rétabli").throw
      };
      fileCheck.("refus");
      ~mxLaneInstall.("source","src-1",(busCount:0,blocks:[]));
      File.delete(path);
    }.value;
    OSCFunc({ |msg| aliasLevels = msg[3..] },'/clip-spectrum',server.addr);
    [false,true].do { |twice|
      var deadline;
      group.freeAll;
      ~mxLaneClipDef.(1,twice).add;
      server.sync;
      Synth.tail(group,\mxClipSine,[\bus,bus]);
      Synth.tail(group,if(twice) { \mx_laneClip2x_1 } { \mx_laneClip_1 },[\bus,bus,\thresholdDb,0.5.ampdb]);
      Synth.tail(group,\mxClipHarmonic,[\bus,bus]);
      0.2.wait; aliasLevels = nil; deadline = Main.elapsedTime + 2;
      while { aliasLevels.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
      ("MX-HARMONIC " ++ twice ++ " " ++ aliasLevels).postln;
      if(aliasLevels.isNil or: { aliasLevels[0] < 0.5 }
        or: { if(twice) { aliasLevels[1] > 0.07 } { aliasLevels[1] < 0.1 } }) {
        Error("repliement spectral " ++ aliasLevels).throw
      };
    };
    // THD sous le seuil. Fs/48 donne une période entière de 48 échantillons, quelle que soit
    // la carte. Analyser H2…H9 sur les échantillons réels après l’écrêteur.
    {
      var frame;
      SynthDef(\mxClipReference, { |bus|
        ReplaceOut.ar(bus,SinOsc.ar(SampleRate.ir / 48) * [0.25,0.125])
      }).add;
      SynthDef(\mxClipSamples, { |bus|
        var x = In.ar(bus,2);
        var history = Array.fill(48,{ var sample = x; x = Delay1.ar(x); sample });
        SendReply.kr(Impulse.kr(10),'/clip-frame',A2K.kr(history.flop.flat))
      }).add;
      OSCFunc({ |msg| frame = msg[3..] },'/clip-frame',server.addr);
      [1,2].do { |width|
        [false,true].do { |twice|
          var def = ~mxLaneClipDef.(width,twice), node;
          group.freeAll;
          def.add;
          server.sync;
          Synth.tail(group,\mxClipReference,[\bus,bus]);
          node = Synth.tail(group,def.name,[\bus,bus,\thresholdDb,0.5.ampdb]);
          Synth.tail(group,\mxClipSamples,[\bus,bus]);
          [0,1,2].do { |mode|
            var soft = mode.min(1);
            var deadline = Main.elapsedTime + 2;
            node.set(\soft,soft,\startPct,if(mode == 2) { 80 } { 0 });
            0.15.wait; frame = nil;
            while { frame.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
            if(frame.isNil or: { frame.size != 96 }) { Error("Trame d’analyse absente").throw };
            frame.clump(48).do { |samples,channel|
              var powers = (1..9).collect { |k|
                var phase = (0..47) * (2pi*k/48);
                (samples * phase.sin).sum.squared + (samples * phase.cos).sum.squared
              };
              var fundamental = powers[0].sqrt / 24;
              var thd = (powers[1..].sum / powers[0]).sqrt;
              var smooth = (mode == 1) and: { channel < width };
              // Référence analytique de 0,5 × tanh(entrée / 0,5), ou passage direct.
              var expected = if(smooth) { [0.23557141,0.12308668] } { [0.25,0.125] };
              var distortion = if(smooth) { [0.01961782,0.00512838] } { [0,0] };
              // En ×2, G(k) est la réponse réelle centrée des 8 taps au rang k.
              // Le rang k vaut (Hk(A) + G(k) × Hk(A × G(1))) / 2 pour la courbe H.
              if(twice and: { channel < width }) {
                expected = if(smooth) { [0.23547354,0.12303331] } { [0.24988991,0.12494496] };
                distortion = if(smooth) { [0.01958033,0.00511849] } { [0,0] };
              };
              ("MX-THD " ++ [def.name,soft,channel,fundamental,thd]).postln;
              if((fundamental-expected[channel]).abs > 0.00001 or: { (thd-distortion[channel]).abs > 0.00001 }) {
                Error("Distorsion ou gain inattendu sous le seuil").throw
              };
            };
          };
        };
      };
    }.value;
    finish.("MX-TEST-OK");
  } { |error| finish.("MX-TEST-FAIL " ++ error.errorString) };
});
)
