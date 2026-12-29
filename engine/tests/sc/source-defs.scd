/*
 * Test structurel du graphe du moteur (engine/sc/graph.scd).
 *
 * Serveur dédié \mxtest sur 127.0.0.1:57140, sortie MME (jamais ASIO), sans
 * entrée matérielle : sur ce poste, l'ouverture d'une entrée MME ou DirectSound
 * échoue ('Unanticipated host error'). SoundIn lit alors au-delà des canaux
 * matériels, ce qui suffit : le test vérifie la structure par /g_queryTree,
 * pas le signal.
 * Les sorties Master et Cue sont mises à volume 0 avant l'ajout des sources.
 * Verdict : "MX-TEST-OK" ou "MX-TEST-FAIL <raison>", puis 0.exit.
 *
 * ~mxFixture (traitement par défaut et étages de sortie par défaut, en noms de contrôles) est produit
 * à partir du contrat par tests/sc-integration.test.js : ce fichier n'a aucune valeur par défaut propre.
 */
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxtest, NetAddr("127.0.0.1", 57140));
var done = false;
// Le paquet Linux ne contient pas le module Windows MixetteFaustRMS.scx.
var hasFaust = thisProcess.platform.name != \linux;
var cueModel = if(hasFaust) { \FaustRMS } { \Compander };
var cueDef = if(hasFaust) { "mx_output_faustRMS" } { "mx_output_compander" };
var finish, fail, check, query, parse, sourceTree, expectChain, defaultProc, outStage, setOut, with, getControl, setStage, orderStages;

finish = { |line|
  if(done.not) {
    done = true;
    line.postln;
    server.quit;
    SystemClock.sched(1.5, { 0.exit; nil });
  };
};
fail = { |reason| finish.("MX-TEST-FAIL " ++ reason) };
check = { |condition, reason| if(condition.not) { Error(reason).throw } };

defaultProc = {
  var source = ~mxFixture[\proc].copy;
  [\hp, \lp].do { |stage| source[stage] = with.(source[stage], [\inserted, 1]) };
  source
};
with = { |event, pairs| var copy = event.copy; pairs.pairsDo { |key, value| copy[key] = value }; copy };
// Réglage d'un étage par ~mxSourceApply, comme le plan de couloir : mise en conformité du nœud de l'étage
// (création, remplacement si la SynthDef ou windowSize change, sinon réglage), retrait d'un filtre non inséré.
setStage = { |id, stage, values|
  var source = ~mxSource.(id), order = source[\order].select { |k| source[\nodes][k].notNil };
  var key = if(stage == \bandCompressor) { \dyn } { stage };
  var ops, kind, after;
  case
  { stage == \input } {
    ops = [(op: \ensure, key: \input, def: \in, controls: values.reject { |v, k| [\gain, \dcBlock].includes(k) }),
      (op: \ensure, key: \inputGain, def: \inputGain, controls: values.select { |v, k| [\gain, \dcBlock, \controlLag].includes(k) })];
  }
  { [\hp, \lp].includes(stage) and: { values[\inserted] != 1 } } {
    order = order.reject { |k| k == stage };
    ops = [(op: \keep, keys: order)];
  }
  {
    kind = switch(stage, \eq, { ~mxEqKind.(values) }, \hp, { ~mxHpKind.(values) }, \lp, { ~mxLpKind.(values) },
      { source[\kinds][key] });
    after = switch(stage, \hp, { \eq }, \lp, { if(source[\nodes][\hp].notNil) { \hp } { \eq } }, { nil });
    if(source[\nodes][key].isNil) { order = order.insert(order.indexOf(after) + 1, key) };
    ops = [(op: \ensure, key: key, def: kind, controls: values, after: after)];
  };
  ~mxSourceApply.(id, ops, order);
};
// Ordre des étages (forme du couloir) imposé par des déplacements, sans recréation de nœud.
orderStages = { |id, stages|
  var source = ~mxSource.(id), order = List.new, gain = false;
  stages.collect { |s| if(s == \bandCompressor) { \dyn } { s } }.do { |key|
    if(gain.not and: { key != \input } and: { [\smoothing, \inputCompressor].includes(key).not }) {
      order.add(\inputGain); gain = true;
    };
    order.add(key);
  };
  order = order.select { |k| source[\nodes][k].notNil }.asArray;
  ~mxSourceApply.(id, (1..(order.size - 1)).collect { |i| (op: \move, key: order[i], after: order[i - 1]) }, order);
};
outStage = { |stage, pairs| with.(~mxFixture[\outputs][stage], pairs ? []) };
// Règle un étage de sortie par les opérations du plan de couloir (~mxOutputApply), comme le moteur.
setOut = { |output, stage, values|
  var state = ~mxOutputs[output], present = { |k| state[\nodes][k].notNil }, keys, def, after;
  if([\compressor, \limiter].includes(stage).not) {
    ~mxOutputApply.(output, [(op: \set, key: stage, controls: values)],
      ~mxOutputChainStages ++ [\compressor, \limiter].select(present));
  } {
    if(values[\inserted] == 1) {
      def = if(stage == \compressor) { ~mxCompressorDefs[values[\model] ?? { state[\model] }] } { \mx_output_limiter };
      after = if(stage == \limiter and: { present.(\compressor) }) { \compressor } { \clipper };
      keys = [\compressor, \limiter].select { |k| k == stage or: { present.(k) } };
      ~mxOutputApply.(output, [(op: \ensure, key: stage, def: def, controls: values, after: after)], ~mxOutputChainStages ++ keys);
    } {
      keys = [\compressor, \limiter].select { |k| k != stage and: { present.(k) } };
      ~mxOutputApply.(output, [(op: \keep, keys: ~mxOutputChainStages ++ keys)], ~mxOutputChainStages ++ keys);
    };
  };
  true
};
// Valeur d'un contrôle lue sur le serveur (/s_get), avec délai : prouve que le nom du contrat arrive à scsynth.
getControl = { |node, name|
  var value, cond = Condition.new;
  node.get(name, { |v| value = v; cond.test = true; cond.signal });
  SystemClock.sched(3, { cond.test = true; cond.signal; nil });
  cond.wait;
  check.(value.notNil, "pas de réponse /s_get pour " ++ name);
  value
};

// Arbre /g_queryTree (flag 0) : id, nombre d'enfants (-1 pour un Synth), nom de SynthDef.
parse = { |msg, index|
  var id = msg[index];
  var count = msg[index + 1];
  var next = index + 2;
  var node;
  if(count == -1) {
    node = (id: id, def: msg[index + 2].asString);
    next = index + 3;
  } {
    node = (id: id, children: List.new);
    count.do {
      var result = parse.(msg, next);
      node[\children].add(result[0]);
      next = result[1];
    };
  };
  [node, next]
};

query = { |groupId|
  var reply = nil;
  var tries = 0;
  var responder = OSCFunc({ |msg| if(msg[2] == groupId) { reply = msg } }, '/g_queryTree.reply', server.addr);
  server.sendMsg('/g_queryTree', groupId, 0);
  while { reply.isNil and: { tries < 60 } } { 0.05.wait; tries = tries + 1 };
  responder.free;
  check.(reply.notNil, "pas de réponse /g_queryTree pour " ++ groupId);
  parse.(reply, 2)[0]
};

sourceTree = { |id| query.(~mxSources[id][\group].nodeID) };

expectChain = { |id, width, kinds|
  var tree = sourceTree.(id);
  var expected = kinds.collect { |kind| "mx_" ++ kind ++ "_" ++ width };
  var defs = tree[\children].collect { |child| child[\def] }.asArray;
  var ids = tree[\children].collect { |child| child[\id] }.asArray;
  check.(defs == expected, id ++ " : étages " ++ defs ++ " au lieu de " ++ expected);
  check.(ids == ~mxNodeIds.(id), id ++ " : ~mxNodeIds " ++ ~mxNodeIds.(id) ++ " différent de l'arbre " ++ ids);
};

SystemClock.sched(if(thisProcess.platform.name == \linux) { 90 } { 55 }, { fail.("délai dépassé dans le test sclang"); nil });

server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 8;
server.options.ugenPluginsPath = [if(thisProcess.platform.name == \linux) {
  "SCMIXER_SC_PLUGINS".getenv ? "/usr/lib/SuperCollider/plugins"
} { Platform.resourceDir +/+ "plugins" }, root +/+ "sc" +/+ "plugins"];

// Jeton normalement posé par engine.scd (SYNTHDEF_TIMEOUT_SECONDS).
~mxSynthDefTimeout = 5;
(root +/+ "sc" +/+ "graph.scd").load;

server.waitForBoot({
  try {
    var neutral = [\in, \smoothing, \inputCompressor, \inputGain, \eqdirect, \hpBHiPass, \lpBLowPass, \pitch, \dyn, \mix];
    var errors, tasks, groupsBefore, groupsAfter, defaultTree, sourcesTree, outputTree, outputDefs, ids1, ids3, removedGroup, raised, delays, node, oldPitch, probe, sampler, samples, oldGroupId, peakBus, steadyA, steadyB, peak, tolerance, getBus, stallStart, realSync;
    ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;

    ~mxInit.(server, 256);
    check.(~mxModels == (Compander: true, CompanderD: true, FaustRMS: hasFaust), "modèles de compresseur " ++ ~mxModels);
    setOut.(\master, \mix, outStage.(\mix, [\mixVolume, 0]));
    setOut.(\cue, \mix, outStage.(\mix, [\mixVolume, 0]));

    // Bus : le premier bus privé alloué est celui des options (contrat : 260 avec 256 entrées et 4 sorties).
    check.(~mxMasterBus.index == server.options.firstPrivateBus, "premier bus privé " ++ ~mxMasterBus.index);
    check.(~mxCueBus.index == (~mxMasterBus.index + 2), "bus cue " ++ ~mxCueBus.index);
    // ~mxInit n'est pas ré-exécutable (groupes et bus dupliqués).
    raised = false;
    try { ~mxInit.(server, 256) } { |error| raised = error.errorString.find("déjà exécuté").notNil };
    check.(raised, "~mxInit ré-exécuté sans erreur");
    check.([\mx_output_compander, \mx_output_companderD, \mx_output_faustRMS, \mx_output_limiter].every { |name|
      SynthDescLib.global.at(name).isNil }, "inserts absents du graphe construits au démarrage");
    // Marge du fondu : plancher à la période de test (hardwareBufferSize non posé), 8 périodes au-delà.
    check.(~mxFadeMargin.(server) == ~mxFadeMarginFloorSeconds, "marge de fondu au plancher : " ++ ~mxFadeMargin.(server));
    check.((~mxFadeMargin.((options: (hardwareBufferSize: 2048), sampleRate: 48000)) - (8 * 2048 / 48000)).abs < 1e-9,
      "marge de fondu à 2048 images : " ++ ~mxFadeMargin.((options: (hardwareBufferSize: 2048), sampleRate: 48000)));
    check.(~mxFadeMargin.((options: (hardwareBufferSize: 256), sampleRate: 48000)) == ~mxFadeMarginFloorSeconds, "plancher à 256 images");
    // Fondu de retrait : au moins une période matérielle, jamais sous ~mxFadeSeconds.
    check.(~mxRemoveRamp.(server) == ~mxFadeSeconds, "fondu de retrait au plancher : " ++ ~mxRemoveRamp.(server));
    check.((~mxRemoveRamp.((options: (hardwareBufferSize: 4096), sampleRate: 48000)) - (2 * 4096 / 48000)).abs < 1e-9, "fondu de retrait à 4096 images");
    check.(~mxRemoveRamp.((options: (hardwareBufferSize: 256), sampleRate: 48000)) >= (256 / 48000), "fondu de retrait inférieur à une période");

    // Groupes : sources avant sorties.
    defaultTree = query.(server.defaultGroup.nodeID);
    check.(defaultTree[\children].collect { |c| c[\id] }.indexOf(~mxSourcesGroup.nodeID).notNil, "groupe des sources absent");
    check.(defaultTree[\children].collect { |c| c[\id] }.indexOf(~mxSourcesGroup.nodeID)
      < defaultTree[\children].collect { |c| c[\id] }.indexOf(~mxOutputGroup.nodeID), "sources après sorties");

    // Sorties : un processeur et un écrivain par sortie.
    outputTree = query.(~mxOutputGroup.nodeID);
    outputDefs = outputTree[\children].collect { |c| c[\def] }.asArray.sort;
    check.(outputDefs == ["mx_output_reader","mx_output_infraHpf","mx_output_sideHpf","mx_output_eq","mx_output_mix","mx_output_clipper","mx_output_writer","mx_output_reader","mx_output_infraHpf","mx_output_sideHpf","mx_output_eq","mx_output_mix","mx_output_clipper","mx_output_writer"].sort,
      "sorties inattendues " ++ outputDefs);
    // Plan de couloir des sorties : opérations calculées par le moteur, appliquées par ~mxOutputApply.
    ~mxFixture[\outputOps].do { |step, i|
      var state, ids, defs;
      step[\code].value;
      state = ~mxOutputs[\master];
      ids = state[\nodes].values.collect(_.nodeID).add(state[\writer].nodeID);
      defs = query.(~mxOutputGroup.nodeID)[\children].select { |c| ids.includes(c[\id]) }.collect { |c| c[\def] }.asArray;
      check.(defs == step[\defs], "Master, étape " ++ i ++ " : " ++ defs ++ " au lieu de " ++ step[\defs]);
    };

    ~mxAddSource.("src-1", 1, 1, 1, defaultProc.());
    ~mxAddSource.("src-2", 2, 2, 2, defaultProc.());
    ~mxAddSource.("src-3", 3, 4, 5, defaultProc.());
    server.sync;

    // Écrit six niveaux distincts sur des entrées virtuelles et observe les canaux tels que la chaîne les reçoit.
    {
      var tone, capture, readback, verify;
      SynthDef(\mx_test_pairs, { |bus| Out.ar(bus, DC.ar([0.1, 0.2, 0.3, 0.4, 0.5, 0.6])) }).add;
      server.sync;
      tone = Synth.head(~mxSourcesGroup, \mx_test_pairs, [\bus, server.options.numOutputBusChannels + 109]);
      capture = OSCFunc({ |msg| if(msg[2] == 23) { readback = msg.drop(3).clump(2).collect(_.first) } },
        '/mx/source-meter', server.addr);
      verify = { |channels|
        var expected = channels.collect { |ch| (ch - 109) / 10 };
        readback = nil;
        if(~mxSources["pairs"].isNil) { ~mxAddSource.("pairs", 23, channels, channels.size, defaultProc.()) }
        { ~mxReplaceSource.("pairs", 23, channels, channels.size, defaultProc.()) };
        server.sync;
        0.4.wait;
        check.(readback.notNil and: { readback.size == expected.size }
          and: { (readback - expected).abs.maxItem < 0.005 }, "canaux " ++ channels ++ " : " ++ readback);
      };
      [[110,111], [110,111,112,113,114,115], [110,111,114,115], [114,115,110,111]].do(verify);
      ~mxRemoveSource.("pairs");
      capture.free;
      tone.free;
      (~mxRemoveRamp.(server) + ~mxFadeMargin.(server) + 0.1).wait;
    }.value;

    // Source fichier : aucune entrée TimoxVasio, l'étape d'entrée lit le fichier. Pause, lecture, retour au début.
    {
      var path = ~mxOfflineDir +/+ "mx-source-file-test.wav", file = SoundFile.new, readback, capture, level, first;
      file.headerFormat_("WAV").sampleFormat_("float").numChannels_(2).sampleRate_(server.sampleRate);
      check.(file.openWrite(path), "fichier de test non écrit");
      file.writeData(FloatArray.fill(server.sampleRate.asInteger * 2, 0.25)); file.close;
      capture = OSCFunc({ |msg| if(msg[2] == 24) { readback = msg.drop(3).clump(2).collect(_.first) } },
        '/mx/source-meter', server.addr);
      level = { readback = nil; 0.4.wait; readback };
      ~mxAddSource.("file", 24, [], 2, defaultProc.(), [-1, 1], (path: path, playing: false, loop: true));
      server.sync;
      first = ~mxSources["file"][\nodes][\input];
      check.(first.defName.asString.beginsWith("mx_laneFile"), "lecteur de la source fichier : " ++ first.defName);
      check.(level.().notNil and: { readback.every { |v| v < 0.005 } }, "source fichier en pause : " ++ readback);
      // Les deux écrêteurs séparés par un gain précèdent la prise hors ligne. Le silence placé après reste sans effet.
      {
        var makeScore = (root +/+ "sc" +/+ "lane-render.scd").load, frames;
        ~mxLaneInstall.("source","file",(busCount:0,blocks:[(anchors:["inputGain"],ops:[
          (kind:"laneClip",id:"hard",bus:0,args:(thresholdDb:(-20))),
          (kind:"inputGain",bus:0,args:(gain:0.5,meterId:(-1))),
          (kind:"laneClip2x",id:"soft",bus:0,args:(thresholdDb:(-20),soft:1,startPct:0)),
          (kind:"laneRecord",id:"offline",bus:0),
          (kind:"inputGain",bus:0,args:(gain:0,meterId:(-1)))
        ])]));
        frames = makeScore.("file","offline",~mxOfflineDir +/+ "score.osc");
        check.(frames.asInteger == server.sampleRate.asInteger, "durée du rendu hors ligne");
        ("MX-TEST-RENDER " ++ frames).postln;
        ~mxLaneInstall.("source","file",(busCount:0,blocks:[]));
        // Fichier indépendant de la lecture en pause. Fréquence différente du moteur.
        path = ~mxOfflineDir +/+ "master-input.wav";
        file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(2).sampleRate_(32000);
        check.(file.openWrite(path), "entrée de rendu non écrite");
        file.writeData(FloatArray.fill(64000, { |i| 0.25 * sin(2pi * 440 * i.div(2) / 32000) })); file.close;
        [0.25,0.5].do { |gain,i|
          setOut.(\master, \mix, outStage.(\mix, [\mixVolume, gain]));
          server.sync;
          frames = makeScore.("file","render",~mxOfflineDir +/+ ("master" ++ i ++ ".osc"),"source",nil,path);
          ("MX-MASTER " ++ frames).postln;
        };
        // Canaux 7 et 8 sur les bus 8 et 9 si le fichier était lu en entrée directe.
        path = ~mxOfflineDir +/+ "wide-input.wav";
        file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(16).sampleRate_(server.sampleRate);
        check.(file.openWrite(path), "entrée multicanale non écrite");
        file.writeData(FloatArray.fill(16 * 4096,0.25)); file.close;
        [0,1].do { |mute,i|
          ~mxSources["file"][\nodes][\mix].set(\mute,mute);
          server.sync;
          frames = makeScore.("file","render",~mxOfflineDir +/+ ("wide" ++ i ++ ".osc"),"source",nil,path);
          ("MX-WIDE " ++ frames).postln;
        };
        ~mxSources["file"][\nodes][\mix].set(\mute,0);
        setOut.(\master, \mix, outStage.(\mix, [\mixVolume, 0]));
        path = ~mxOfflineDir +/+ "mx-source-file-test.wav";
        // Sans source fichier sur le Master : lecture additive en pause, niveau divisé par deux.
        ~mxLaneInstall.("output","master",(busCount:2,blocks:[(anchors:["infraHpf"],ops:[
          (kind:"laneTap",bus:0,left:1), (kind:"laneTap",bus:0,left:2),
          (kind:"laneFile",id:"reader",path:path,bus:1,args:(playing:0,loop:1,replace:0,level:0.5)),
          (kind:"inputGain",bus:1,args:(gain:0.25,meterId:(-1))),
          // Cette sinusoïde sur la branche sœur ne doit pas entrer dans le WAV.
          (kind:"laneTone",bus:2,args:(frequency:440,emitting:1)),
          (kind:"laneSum",bus:0,left:1,right:2),
          (kind:"laneRecord",id:"renderReader",bus:0),
          (kind:"inputGain",bus:0,args:(gain:0,meterId:(-1)))
        ])]));
        frames = makeScore.("master","renderReader",~mxOfflineDir +/+ "reader.osc","output","reader");
        check.(frames == (server.sampleRate.asInteger.asString ++ "|input"), "durée du lecteur de couloir");
        ~mxLaneInstall.("output","master",(busCount:0,blocks:[]));
      }.value;
      ~mxSourceFileSet.("file", (playing: 1, loop: 1));
      check.(level.().notNil and: { readback.every { |v| (v - 0.25).abs < 0.005 } }, "source fichier en lecture : " ++ readback);
      ~mxSourceFileRestart.("file", (playing: 1, loop: 1));
      check.(~mxSources["file"][\nodes][\input] !== first, "lecteur non remplacé au retour au début");
      check.(level.().notNil and: { readback.every { |v| (v - 0.25).abs < 0.005 } }, "source fichier relancée : " ++ readback);
      ~mxRemoveSource.("file");
      capture.free;
      (~mxRemoveRamp.(server) + ~mxFadeMargin.(server) + 0.3).wait;
      // Le test Node relit ce fichier en NRT avant de supprimer le dossier temporaire.
    }.value;

    {
      var lane = ~mxSignalLane.("src-2", false).interpret;
      var output = ~mxSignalLane.("cue", true).interpret;
      var unknown, refused = false;
      check.(lane[0] == ~mxSources["src-2"][\group].nodeID, "groupe de src-2 incorrect");
      check.(lane[2] == 2 and: { lane[1] == ~mxSources["src-2"][\bus].index }, "bus de src-2 incorrect");
      check.(lane[5].collect { |row| row[2] } == neutral.collect { |kind| ~mxDefName.(kind, 2).asString }, "ordre des SynthDefs du bus");
      check.(output[5].collect { |row| row[1] } == ["reader","infraHpf","sideHpf","eq","mix","clipper","writer"], "sortie Cue ambiguë dans le groupe partagé");
      check.(lane[5].last[3] == lane[1] and: { lane[5].last[4] == [~mxMasterBus.index, ~mxCueBus.index] }, "ports réels du mix");
      check.(output[5][0][3] == ~mxCueBus.index and: { output[5][0][4] == [output[1]] }, "ports du traitement Cue");
      check.(output[5].last[3] == output[1], "bus en entrée de l’écrivain Cue");
      ~mxSetOutputChannels.(\cue, 5);
      check.(~mxSignalLane.("cue", true).interpret[4] == 5, "réaffectation Cue confirmée");
      ~mxOutputs[\cue][\writer].set(\out, 6);
      server.sync;
      check.(~mxSignalLane.("cue", true).interpret[4] == 7, "paire physique relue dans scsynth");
      ~mxSetOutputChannels.(\cue, output[4]);
      ~mxSources["src-2"][\nodes][\mix].set(\cueOut, ~mxMasterBus.index);
      server.sync;
      check.(~mxSignalLane.("src-2", false).interpret[5].last[4] == [~mxMasterBus.index, ~mxMasterBus.index], "bus Cue lu au serveur");
      ~mxSources["src-2"][\nodes][\mix].set(\cueOut, ~mxCueBus.index);
      server.sync;
      unknown = Synth.before(~mxSources["src-2"][\nodes][\mix], ~mxDefName.(\eqdirect, 2), [\bus, lane[1]]);
      server.sync;
      try { ~mxSignalLane.("src-2", false) } { |error| refused = error.errorString.contains("Nœud audio non identifié") };
      unknown.free;
      server.sync;
      check.(refused, "continuité inventée à travers un étage inconnu");
    }.value;
    // Même paire non symétrique aux deux bouts d’une source huit canaux, sans entrée ni sortie matérielle.
    {
      var group, input, main, cue, meters, tone, second, mixer, first, last, spatial;
      ~mxLoadDefs.(~mxSourceFactoriesFor.(8, [\mix]));
      SynthDef(\mx_test_stereo_pair, { |bus, offset| Out.ar(bus + offset, DC.ar([0.1, 0.2])) }).add;
      SynthDef(\mx_test_read_mix, { |main, cue, bus|
        Out.kr(bus, A2K.kr(In.ar(main, 2) ++ In.ar(cue, 2)))
      }).add;
      server.sync;
      group = Group.tail(~mxBenchGroup);
      input = Bus.audio(server, 8); main = Bus.audio(server, 2); cue = Bus.audio(server, 2);
      meters = Bus.control(server, 4);
      tone = Synth.tail(group, \mx_test_stereo_pair, [\bus, input.index]);
      mixer = Synth.tail(group, \mx_mix_8, [\bus, input.index, \out, main.index, \cueOut, cue.index, \cue, 0.5]);
      Synth.tail(group, \mx_test_read_mix, [\main, main.index, \cue, cue.index, \bus, meters.index]);
      server.sync; 0.25.wait;
      first = meters.getnSynchronous(4);
      check.(first[0] > 0.05 and: { (first[1] / first[0] - 2).abs < 0.001 }
        and: { (first[2..3] - (first[0..1] * 0.5)).abs.maxItem < 0.001 }, "somme G/D et Cue : " ++ first);
      tone.set(\offset, 6); server.sync; 0.15.wait;
      last = meters.getnSynchronous(4);
      check.((first - last).abs.maxItem < 0.001, "dernière paire déplacée : " ++ last);
      second = Synth.before(mixer, \mx_test_stereo_pair, [\bus, input.index]);
      server.sync; 0.15.wait;
      check.(((first * 2) - meters.getnSynchronous(4)).abs.maxItem < 0.001, "deux paires actives doivent s’additionner");
      second.free; server.sync;
      mixer.set(\useSplay, 1); server.sync; 0.15.wait;
      spatial = meters.getnSynchronous(4);
      check.(spatial[1] > (4 * spatial[0]), "Splay ne répartit pas les canaux : " ++ spatial);
      mixer.set(\useSplay, 0); server.sync; 0.15.wait;
      check.((first - meters.getnSynchronous(4)).abs.maxItem < 0.001, "retour à la somme");
      group.free; server.sync;
      [input, main, cue, meters].do(_.free);
    }.value;
    expectChain.("src-1", 1, neutral);
    expectChain.("src-2", 2, neutral);
    expectChain.("src-3", 5, neutral);
    {
      var order = [\input, \inputCompressor, \eq, \hp, \lp, \smoothing, \pitch, \bandCompressor, \mix];
      var original = ~mxNodeIds.("src-2");
      orderStages.("src-2", order);
      expectChain.("src-2", 2, [\in, \inputCompressor, \inputGain, \eqdirect, \hpBHiPass, \lpBLowPass, \smoothing, \pitch, \dyn, \mix]);
      orderStages.("src-2", [\input, \smoothing, \inputCompressor, \eq, \hp, \lp, \pitch, \bandCompressor, \mix]);
      check.(original == ~mxNodeIds.("src-2"), "annulation sans recréation de nœud");
    }.value;
    {
      // Plan de couloir : opérations calculées par le moteur, appliquées par ~mxSourceApply.
      var names = [\mx_in_3, \mx_inputGain_3, \mx_mix_3], descs, loaded;
      // Largeur encore inutilisée : le vrai couloir vide ne charge que ses trois SynthDefs.
      ~mxAddSource.("src-7", 7, 1, 3, ~mxFixture[\opsProc]);
      expectChain.("src-7", 3, [\in, \inputGain, \mix]);
      loaded = ~mxSourceDefFactories.(3).collect(_.first).select { |name| SynthDescLib.global.at(name).notNil };
      check.(loaded.asSet == names.asSet, "définitions inutilisées chargées : " ++ loaded);
      descs = names.collect { |name| SynthDescLib.global.at(name) };
      ~mxReplaceSource.("src-7", 7, 7, 3, ~mxFixture[\opsProc]);
      expectChain.("src-7", 3, [\in, \inputGain, \mix]);
      check.(names.collect { |name| SynthDescLib.global.at(name) }.every { |desc,i| desc === descs[i] },
        "reconstruction des définitions d'une source vide");
      // Les étapes du plan sont donc réellement chargées au premier usage.
      ~mxFixture[\sourceOps].do { |step, i|
        var before = ~mxNodeIds.("src-7");
        step[\code].value;
        expectChain.("src-7", 3, step[\defs]);
        if(step[\stable]) {
          check.(before.asSet == ~mxNodeIds.("src-7").asSet, "déplacement par le plan sans recréation de nœud (étape " ++ i ++ ")");
        };
      };
      ~mxRemoveSource.("src-7");
      // Le groupe est libéré après le fondu de sortie : attendre avant les contrôles suivants.
      (~mxRemoveRamp.(server) + ~mxFadeMargin.(server) + 0.2).wait;
      server.sync;
    }.value;
    ~mxFixture[\applyCopy].value;
    check.(sourceTree.("src-1")[\children].any { |n| n[\def] == "mx_variant_test_1" }, "copie DSP absente du graphe");
    node = ~mxSources["src-1"][\nodes][\hp];
    check.(getControl.(node,\mxVar0) == 0.5, "valeur personnelle absente à l’installation");
    ~mxFixture[\adjustCopy].value;
    server.sync;
    check.(node.nodeID == ~mxSources["src-1"][\nodes][\hp].nodeID, "nœud recréé au réglage");
    check.(getControl.(node,\mxVar0) == 0.25, "réglage personnel ignoré");
    ~mxFixture[\restoreNative].value;
    expectChain.("src-1", 1, neutral);
    sourcesTree = query.(~mxSourcesGroup.nodeID);
    check.(sourcesTree[\children].collect { |c| c[\id] }.asArray
      == ["src-1", "src-2", "src-3"].collect { |id| ~mxSources[id][\group].nodeID }, "groupes de sources inattendus");

    // Changements de modèle : la position de l'étage reste la même.
    setStage.("src-1", \eq, with.(defaultProc.()[\eq], [\low, 0.7]));
    server.sync;
    expectChain.("src-1", 1, [\in, \smoothing, \inputCompressor, \inputGain, \eq, \hpBHiPass, \lpBLowPass, \pitch, \dyn, \mix]);
    // Les contrôles du contrat arrivent au serveur sous leur nom (/s_get), conversions faites dans la SynthDef.
    setStage.("src-1", \eq, with.(defaultProc.()[\eq], [\low, 0.7, \lowFreq, 150, \midRq, 0.4]));
    server.sync;
    node = ~mxSources["src-1"][\nodes];
    check.((getControl.(node[\eq], \lowFreq) - 150).abs < 1e-6, "lowFreq de l'EQ");
    check.((getControl.(node[\eq], \midRq) - 0.4).abs < 1e-6, "midRq de l'EQ");
    setStage.("src-1", \eq, with.(defaultProc.()[\eq], [\band1Enabled, 1, \band1Notch, 1, \band1Freq, 734]));
    server.sync;
    check.(getControl.(~mxSources["src-1"][\nodes][\eq], \band1Freq) == 734, "fréquence du coupe-bande");
    setStage.("src-1", \eq, defaultProc.()[\eq]);
    setStage.("src-1", \hp, with.(defaultProc.()[\hp], [\enabled, 1, \model, \BHiPass4, \freq, 0.2]));
    setStage.("src-1", \lp, with.(defaultProc.()[\lp], [\enabled, 1, \model, \MoogFF, \freq, 0.8]));
    server.sync;
    expectChain.("src-1", 1, [\in, \smoothing, \inputCompressor, \inputGain, \eqdirect, \hpBHiPass4, \lpMoogFF, \pitch, \dyn, \mix]);
    ~mxResetMoog.("src-1");
    setStage.("src-1", \hp, with.(defaultProc.()[\hp], [\enabled, 1, \model, \HPF, \freq, 0.3]));
    setStage.("src-1", \lp, with.(defaultProc.()[\lp], [\enabled, 1, \model, \LPF, \freq, 0.7]));
    server.sync;
    expectChain.("src-1", 1, [\in, \smoothing, \inputCompressor, \inputGain, \eqdirect, \hpHPF, \lpLPF, \pitch, \dyn, \mix]);
    setStage.("src-1", \hp, with.(defaultProc.()[\hp], [\enabled, 1, \model, \RHPF, \freq, 0.2, \floorHz, 55]));
    setStage.("src-1", \lp, with.(defaultProc.()[\lp], [\enabled, 0, \model, \BLowPass4]));
    server.sync;
    expectChain.("src-1", 1, [\in, \smoothing, \inputCompressor, \inputGain, \eqdirect, \hpRHPF, \lpBLowPass4, \pitch, \dyn, \mix]);
    node = ~mxSources["src-1"][\nodes];
    check.((getControl.(node[\hp], \floorHz) - 55).abs < 1e-6, "floorHz de RHPF");
    // Le contrat sclang connaît le modèle, mais le serveur l'a perdu. Le remplacement ne retire pas le RHPF.
    {
      var missingDef = \mx_hpBHiPass4_1;
      var before = ~mxNodeIds.("src-1");
      server.sendMsg('/d_free', missingDef);
      server.sync;
      raised = false;
      try {
        setStage.("src-1", \hp, with.(defaultProc.()[\hp], [\model, \BHiPass4]));
      } { |error| raised = error.errorString.find("Installation non confirmée").notNil };
      SynthDescLib.global[missingDef].def.send(server);
      server.sync;
      check.(raised, "remplacement accepté malgré le SynthDef absent du serveur");
      check.(~mxNodeIds.("src-1") == before, "identifiants modifiés après le refus du passe-haut");
      expectChain.("src-1", 1, [\in, \smoothing, \inputCompressor, \inputGain, \eqdirect, \hpRHPF, \lpBLowPass4, \pitch, \dyn, \mix]);
      check.(getControl.(node[\hp], \floorHz) == 55, "réglage perdu après le refus du passe-haut");
    }.value;
    // Un champ non applicable au modèle chargé (gain hors MoogFF) est ignoré ; un contrôle inconnu lève.
    setStage.("src-1", \lp, with.(defaultProc.()[\lp], [\model, \BLowPass4, \gain, 3]));
    raised = false;
    try { setStage.("src-1", \pitch, with.(defaultProc.()[\pitch], [\nope, 1])) } { |error| raised = error.errorString.find("Contrôle inconnu").notNil };
    check.(raised, "contrôle inconnu accepté");
    raised = false;
    try { ~mxResetMoog.("src-1") } { raised = true };
    check.(raised, "~mxResetMoog accepté hors MoogFF");

    setStage.("src-3", \mix, with.(defaultProc.()[\mix], [\volume, 0.8, \cue, 0.5, \mute, 1, \balance, 0.25, \splayLevel, 0.9, \spread, 0.6]));
    setStage.("src-3", \input, with.(defaultProc.()[\input], [\gain, 0.5]));
    setStage.("src-3", \smoothing, with.(defaultProc.()[\smoothing], [\enabled, 1, \amount, 0.75]));
    setStage.("src-3", \inputCompressor, with.(defaultProc.()[\inputCompressor],
      [\thresholdDb, -30, \slopeBelow, 1.5, \slopeAbove, 0.125,
        \attackMs, 5, \releaseMs, 200, \mul, 2, \bypass, 0]));
    setStage.("src-3", \bandCompressor, with.(defaultProc.()[\bandCompressor][\mid],
      [\band, \mid, \midThresholdDb, -30, \midSlopeAbove, 0.125, \midBypass, 0]));
    setStage.("src-3", \bandCompressor, with.(defaultProc.()[\bandCompressor][\crossover], [\band, \crossover, \crossoverLowMidFreq, 300]));
    server.sync;
    node = ~mxSources["src-3"][\nodes];
    check.((getControl.(node[\inputGain], \gain) - 0.5).abs < 1e-6, "gain après compression");
    check.((getControl.(node[\inputCompressor], \slopeBelow) - 1.5).abs < 1e-6, "slopeBelow");
    check.(getControl.(node[\smoothing], \amount) == 0.75, "intensité du lissage");
    check.((getControl.(node[\dyn], \midThresholdDb) + 30).abs < 1e-6, "midThresholdDb");
    check.((getControl.(node[\dyn], \crossoverLowMidFreq) - 300).abs < 1e-6, "crossoverLowMidFreq");
    check.((getControl.(node[\mix], \splayLevel) - 0.9).abs < 1e-6, "splayLevel");
    // windowSize de PitchShift est fixé à la création du UGen : le changer recrée le Synth à sa place.
    oldPitch = ~mxSources["src-3"][\nodes][\pitch].nodeID;
    setStage.("src-3", \pitch, with.(defaultProc.()[\pitch], [\semitones, 3, \blend, 1]));
    server.sync;
    check.(~mxSources["src-3"][\nodes][\pitch].nodeID == oldPitch, "pitch recréé sans changement de windowSize");
    setStage.("src-3", \pitch, with.(defaultProc.()[\pitch], [\semitones, 3, \blend, 1, \windowSize, 0.1]));
    server.sync;
    check.(~mxSources["src-3"][\nodes][\pitch].nodeID != oldPitch, "pitch non recréé après changement de windowSize");
    expectChain.("src-3", 5, neutral);
    check.((getControl.(~mxSources["src-3"][\nodes][\pitch], \windowSize) - 0.1).abs < 1e-6, "windowSize");

    // Compresseur de sortie : inserts indépendants du traitement de base.
    setOut.(\master, \compressor, outStage.(\compressor, [\inserted, 1, \model, \CompanderD, \compressorBypass, 0]));
    setOut.(\cue, \compressor, outStage.(\compressor, [\inserted, 1, \model, cueModel, \compressorBypass, 0]));
    1.wait;
    outputDefs = query.(~mxOutputGroup.nodeID)[\children].collect { |c| c[\def] }.asArray.sort;
    check.(outputDefs == (["mx_output_reader","mx_output_infraHpf","mx_output_sideHpf","mx_output_eq","mx_output_mix","mx_output_clipper","mx_output_writer","mx_output_reader","mx_output_infraHpf","mx_output_sideHpf","mx_output_eq","mx_output_mix","mx_output_clipper","mx_output_writer"] ++ ["mx_output_companderD",cueDef]).sort,
      "bascule de compresseur inattendue " ++ outputDefs);
    // CompanderD : maxdelaytime du DelayN fixé à la plage d'attaque maximale (0.1 s), pas à l'argument d'attaque.
    delays = SynthDescLib.global[\mx_output_companderD].def.children.select { |u| u.class == DelayN };
    check.(delays.size == 2, "DelayN du modèle CompanderD : " ++ delays.size);
    delays.do { |u| check.(u.inputs[1].isNumber and: { u.inputs[1] == ~mxCompanderDMaxDelay }, "maxdelaytime de DelayN : " ++ u.inputs[1]) };
    // Une attaque de 100 ms après la création du Synth reste valide pour CompanderD.
    setOut.(\master, \compressor, outStage.(\compressor, [\inserted, 1, \model, \CompanderD, \compressorAttackMs, 100, \compressorBypass, 0]));
    setOut.(\cue, \eq, outStage.(\eq, [\eqLow, 0.6, \eqHigh, 0.4, \eqLowFreq, 150, \eqMidRq, 0.5]));
    setOut.(\cue, \infraHpf, outStage.(\infraHpf, [\infraHpfEnabled, 1, \infraHpfHz, 30]));
    setOut.(\cue, \sideHpf, outStage.(\sideHpf, [\sideHpfEnabled, 1, \sideHpfHz, 120]));
    setOut.(\cue, \clipper, outStage.(\clipper, [\clipperEnabled, 1, \clipperLo, -0.8, \clipperHi, 0.9]));
    setOut.(\cue, \limiter, outStage.(\limiter, [\inserted, 1, \limiterEnabled, 1, \limiterCeilingDb, -2]));
    server.sync;
    node = ~mxOutputs[\cue][\nodes][\eq];
    check.((getControl.(node, \eqLowFreq) - 150).abs < 1e-6, "eqLowFreq de sortie");
    check.((getControl.(~mxOutputs[\cue][\nodes][\clipper], \clipperLo) + 0.8).abs < 1e-6, "clipperLo");
    check.((getControl.(~mxOutputs[\cue][\nodes][\limiter], \limiterCeilingDb) + 2).abs < 1e-6, "limiterCeilingDb");
    check.(getControl.(~mxOutputs[\cue][\nodes][\infraHpf], \infraHpfHz) == 30, "infraHpfHz");
    // Le contrôle initialisé du limiteur change par remplacement du seul insert.
    oldPitch = ~mxOutputs[\cue][\nodes][\limiter].nodeID;
    setOut.(\cue, \limiter, outStage.(\limiter, [\inserted, 1, \limiterEnabled, 1, \limiterCeilingDb, -2, \limiterDurMs, 30]));
    server.sync;
    check.(~mxOutputs[\cue][\nodes][\limiter].nodeID != oldPitch, "durée modifiée sans remplacement du limiteur");
    check.(getControl.(~mxOutputs[\cue][\nodes][\limiter], \limiterDurMs) == 30, "limiterDurMs du nouveau processeur");
    check.(getControl.(node, \eqLowFreq) == 150, "les réglages précédents suivent le remplacement");
    check.(~mxProcessingModelSnapshot.(["src-1"], true).interpret == [
      ["src-1", "hp", "mx_hpRHPF_1"], ["src-1", "lp", "mx_lpBLowPass4_1"],
      ["master", "compressor", "mx_output_companderD"], ["cue", "compressor", cueDef],
      ["cue", "limiter", "mx_output_limiter"]
    ], "la lecture des modèles ne reflète pas les SynthDefs chargés dans le graphe");
    // Si la confirmation échoue après le basculement, l'ancien limiteur revient et le candidat disparaît.
    {
      var original = ~mxOutputs[\cue][\nodes][\limiter];
      var before = query.(~mxOutputGroup.nodeID)[\children].collect { |child| child[\id] }.asArray;
      var realQuery = ~mxQueryStageGroup, count = 0, resumed = false;
      var responder = OSCFunc({ resumed = true }, '/n_on', server.addr, argTemplate: [original.nodeID]);
      ~mxQueryStageGroup = { |group, bundle|
        var result = realQuery.(group, bundle);
        count = count + 1;
        if(count == 2) { Error("confirmation perdue (test)").throw };
        result
      };
      raised = false;
      try {
        setOut.(\cue, \limiter, outStage.(\limiter, [\inserted, 1, \limiterDurMs, 45]));
      } { |error| raised = error.errorString.find("confirmation perdue").notNil };
      ~mxQueryStageGroup = realQuery;
      server.sync;
      responder.free;
      check.(raised and: { resumed }, "limiteur précédent non réactivé après perte de confirmation");
      check.(~mxOutputs[\cue][\nodes][\limiter] == original, "identifiant du limiteur modifié sur échec");
      check.(~mxOutputs[\cue][\limiterDurMs] == 30, "durée confirmée du limiteur modifiée sur échec");
      check.(query.(~mxOutputGroup.nodeID)[\children].collect { |child| child[\id] }.asArray == before,
        "candidat orphelin après l'échec du basculement");
    }.value;

    // Review Focus 5 : changer la largeur de src-2 laisse src-1 et src-3 intacts.
    ids1 = ~mxNodeIds.("src-1");
    ids3 = ~mxNodeIds.("src-3");
    ~mxRemoveSource.("src-2");
    ~mxAddSource.("src-2", 2, 2, 1, defaultProc.());
    server.sync;
    check.(~mxNodeIds.("src-1") == ids1, "src-1 : ID modifiés par le changement de largeur de src-2");
    check.(~mxNodeIds.("src-3") == ids3, "src-3 : ID modifiés par le changement de largeur de src-2");
    check.(sourceTree.("src-1")[\children].collect { |c| c[\id] }.asArray == ids1, "src-1 : nœuds absents du serveur");
    check.(sourceTree.("src-3")[\children].collect { |c| c[\id] }.asArray == ids3, "src-3 : nœuds absents du serveur");
    expectChain.("src-2", 1, neutral);

    // Retrait : fondu à zéro d'abord (le groupe existe encore), puis libération différée.
    removedGroup = ~mxSources["src-3"][\group].nodeID;
    node = ~mxSources["src-3"][\nodes][\mix];
    ~mxRemoveSource.("src-3");
    server.sync;
    check.(query.(~mxSourcesGroup.nodeID)[\children].collect { |c| c[\id] }.includes(removedGroup), "groupe de src-3 libéré sans fondu");
    check.(getControl.(node, \fadeGate) == 0, "fadeGate non ramené à zéro");
    check.((getControl.(node, \fadeSeconds) - ~mxRemoveRamp.(server)).abs < 1e-6, "durée du fondu de retrait");
    raised = false;
    try { ~mxNodeIds.("src-3") } { raised = true };
    check.(raised, "~mxNodeIds accepte une source retirée");
    (~mxRemoveRamp.(server) + ~mxFadeMargin.(server) + 0.4).wait;
    sourcesTree = query.(~mxSourcesGroup.nodeID);
    check.(sourcesTree[\children].collect { |c| c[\id] }.includes(removedGroup).not, "groupe de src-3 toujours présent");
    check.(sourcesTree[\children].size == 2, "nombre de groupes de sources inattendu");

    // Déplacement (PATCH de largeur 2 -> 3, même firstChannel) : fondu enchaîné en amplitude linéaire complémentaire.
    // Signal corrélé : un DC de 0.5 sur les canaux d'entrée virtuels 100..102. Une sonde,
    // placée entre les sources et les sorties, mémorise le maximum de la voie gauche du bus Master. Le maximum pendant le
    // déplacement ne doit pas dépasser le plus grand des deux régimes établis de plus de 0.5 dB (tolérance) ; sans fondu
    // d'entrée les deux chaînes se sommeraient (+6 dB).
    getBus = { |bus|
      var value, cond = Condition.new;
      bus.get({ |v| value = v; cond.test = true; cond.signal });
      SystemClock.sched(3, { cond.test = true; cond.signal; nil });
      cond.wait;
      check.(value.notNil, "pas de réponse /c_get");
      value
    };
    SynthDef(\mx_test_dc, { |bus| Out.ar(bus, DC.ar(0.5) ! 3) }).add;
    SynthDef(\mx_test_move_error, { |bus, out, baseline|
      Out.kr(out, A2K.kr(Peak.ar(In.ar(bus, 1) - baseline)))
    }).add;
    SynthDef(\mx_test_peak, { |bus, out| Out.kr(out, RunningMax.kr(A2K.kr(In.ar(bus, 1).abs), \reset.tr(0))) }).add;
    server.sync;
    peakBus = Bus.control(server, 1);
    Synth.head(~mxSourcesGroup, \mx_test_dc, [\bus, server.options.numOutputBusChannels + 99]);
    probe = Synth.head(~mxBenchGroup, \mx_test_peak, [\bus, ~mxMasterBus.index, \out, peakBus.index]);
    ~mxAddSource.("xf", 20, 100, 2, defaultProc.());
    server.sync;
    0.5.wait;
    probe.set(\reset, 1);
    0.3.wait;
    steadyA = getBus.(peakBus);
    check.(steadyA > 0.1, "régime établi largeur 2 trop faible : " ++ steadyA);
    ~mxSetLaneSends.("xf", 0.5, 0.25);
    probe.set(\reset, 1); 0.1.wait;
    check.((getBus.(peakBus) - (steadyA * 0.5)).abs < 0.001, "Envoi Master à demi-niveau");
    probe.set(\bus, ~mxCueBus.index, \reset, 1); 0.1.wait;
    check.((getBus.(peakBus) - (steadyA * 0.25)).abs < 0.001, "Envoi Cue indépendant");
    ~mxSetLaneSends.("xf", 1, -1);
    probe.set(\bus, ~mxMasterBus.index, \reset, 1); 0.1.wait;
    ~mxLaneInstall.("source","xf",(busCount:1,blocks:[(anchors:["mix"],ops:[
      (kind:"laneTap",bus:0,left:1),
      (kind:"inputGain",bus:0,args:(gain:0.25,meterId:(-1))),
      (kind:"laneSelect",id:"ab",bus:0,left:1,args:(selectedB:0))])]));
    0.05.wait; probe.set(\reset,1); 0.1.wait;
    check.((getBus.(peakBus) - (steadyA * 0.25)).abs < 0.001,"Le sélecteur restitue A traité");
    ~mxLaneChoice.("source","xf","ab",1);
    0.05.wait; probe.set(\reset,1); 0.1.wait;
    check.((getBus.(peakBus) - steadyA).abs < 0.001,"Le sélecteur restitue B pris en amont");
    // Réglage en place d'une étape du programme de couloir, sans reconstruction.
    ~mxLaneSet.("source","xf","ab",(selectedB:0));
    0.05.wait; probe.set(\reset,1); 0.1.wait;
    check.((getBus.(peakBus) - (steadyA * 0.25)).abs < 0.001,"~mxLaneSet : réglage en place d'une étape de couloir");
    // La préparation n'a pas touché au programme actif ; la libération finale, elle, suit une bascule confirmée.
    {
      var owner = ~mxSources["xf"], originalQuery = ~mxQueryStageGroup;
      var old = owner[\laneProgram], oldIds = old[\nodes].collect(_.nodeID).asArray;
      var oldTree = originalQuery.(owner[\group], []).collect(_.first), seen = List.new;
      var oldBusIds = old[\buses].collect(_.index), allocated = { server.audioBusAllocator.blocks.collect(_.start) };
      var before = allocated.();
      var plan = (busCount:1,blocks:[(anchors:["mix"],ops:[(kind:"laneTap",bus:0,left:1),
        (kind:"inputGain",id:"next",bus:0,args:(gain:0.5,meterId:(-1)))])]);
      var calls = 0, rejected = false, current, tree;
      protect {
        ~mxQueryStageGroup = { |group,bundle,flat=true|
          var answer = originalQuery.(group,bundle,flat);
          if(group === owner[\group]) {
            calls = calls + 1; seen.addAll(bundle);
            if(calls == 1) { Error("test : réponse de préparation perdue").throw };
          };
          answer
        };
        try { ~mxLaneInstall.("source","xf",plan) } { |err| rejected = err.errorString.contains("réponse de préparation perdue") };
      } { ~mxQueryStageGroup = originalQuery };
      check.(rejected and: { calls == 2 }, "refus de préparation du couloir non propagé ou nettoyage absent");
      check.(seen.any { |msg| (msg[0] == 12) and: { oldIds.includes(msg[1]) } }.not, "préparation refusée : ancien nœud touché");
      check.(owner[\laneProgram] === old and: { originalQuery.(owner[\group], []).collect(_.first) == oldTree },
        "préparation refusée : ancien programme perdu ou arbre modifié");
      check.(allocated.() == before, "préparation refusée : allocation de bus modifiée");
      calls = 0; rejected = false;
      protect {
        ~mxQueryStageGroup = { |group,bundle,flat=true|
          var answer = originalQuery.(group,bundle,flat);
          if(group === owner[\group]) {
            calls = calls + 1;
            if(calls == 3) { Error("test : réponse de libération perdue").throw };
          };
          answer
        };
        try { ~mxLaneInstall.("source","xf",plan) } { |err| rejected = err.errorString.contains("réponse de libération perdue") };
      } { ~mxQueryStageGroup = originalQuery };
      current = owner[\laneProgram]; tree = originalQuery.(owner[\group], []).collect(_.first);
      check.(rejected and: { calls == 3 }, "erreur de libération non propagée");
      check.(current !== old and: { current[\anchors]["next"].notNil }, "programme confirmé perdu après libération");
      check.(oldIds.any { |id| tree.includes(id) }.not and: { current[\nodes].every { |n| tree.includes(n.nodeID) } },
        "référence de programme différente des nœuds scsynth après libération");
      check.(oldBusIds.any { |id| allocated.().includes(id) }.not, "bus de l’ancien programme non libéré");
      0.05.wait; probe.set(\reset,1); 0.1.wait;
      check.((getBus.(peakBus) - (steadyA * 0.5)).abs < 0.001, "signal du programme confirmé perdu après libération");
    }.value;
    // Enregistreur de couloir : nœud DiskOut suspendu à l'installation, fichier ouvert au démarrage, même nœud
    // repris quand le couloir change (fichier continu), signal intact, fichier fermé si l'étape disparaît.
    {
      var stamp = Date.getDate.stamp, plan = { |ops| (busCount:0,blocks:[(anchors:["mix"],ops:ops)]) };
      var path = (Platform.defaultTempDir +/+ ("mx-lane-rec-" ++ stamp ++ ".wav")).replace("\\","/");
      var other = (Platform.defaultTempDir +/+ ("mx-lane-rec-" ++ stamp ++ "-b.wav")).replace("\\","/");
      var entry, recNode, file, frames, early, late, refused;
      ~mxLaneInstall.("source","xf",plan.([(kind:"laneRecord",id:"rec",bus:0)]));
      entry = ~mxSources["xf"][\laneProgram][\records]["rec"];
      check.(entry.notNil and: { entry[\buffer].isNil }, "enregistreur installé sans fichier");
      refused = { |f| try { f.value; false } { true } };
      check.(refused.({ ~mxLaneRecordStop.("source","xf","rec") }), "arrêt accepté sans enregistrement");
      check.(refused.({ ~mxLaneRecordStart.("source","xf","absent",path,"int24") }), "enregistreur absent accepté");
      check.(~mxLaneRecordStart.("source","xf","rec",path,"int24") == ("recording|" ++ server.sampleRate.asInteger),
        "démarrage de l'enregistreur");
      check.(refused.({ ~mxLaneRecordStart.("source","xf","rec",other,"int24") }), "second démarrage accepté");
      recNode = entry[\node];
      1.0.wait;
      ~mxLaneInstall.("source","xf",plan.([(kind:"inputGain",bus:0,args:(gain:0.25,meterId:(-1))),(kind:"laneRecord",id:"rec",bus:0)]));
      entry = ~mxSources["xf"][\laneProgram][\records]["rec"];
      check.(entry[\node] === recNode and: { entry[\buffer].notNil }, "enregistreur non repris par le nouveau programme");
      0.05.wait; probe.set(\reset,1); 0.1.wait;
      check.((getBus.(peakBus) - (steadyA * 0.25)).abs < 0.001, "l'enregistreur modifie le signal");
      1.0.wait;
      check.(~mxLaneRecordStop.("source","xf","rec") == "stopped", "arrêt de l'enregistreur");
      // L'arrêt libère le nœud DiskOut (dernières trames écrites) et laisse un nœud suspendu à sa place.
      check.(~mxLaneNodeQuery.([], recNode.nodeID).isNil, "nœud DiskOut non libéré à l'arrêt");
      check.(~mxSources["xf"][\laneProgram][\records]["rec"][\node] !== recNode, "pas de nœud de remplacement");
      file = SoundFile.openRead(path);
      check.(file.notNil, "fichier de l'enregistreur illisible : " ++ path);
      check.(file.numChannels == 2 and: { file.sampleFormat == "int24" }, "format : " ++ file.numChannels ++ " " ++ file.sampleFormat);
      frames = file.numFrames;
      check.(frames > (server.sampleRate * 1.2), "durée enregistrée : " ++ (frames / server.sampleRate));
      // Avant le changement de couloir, le signal entier ; après, le gain de 0,25 placé avant l'enregistreur.
      early = FloatArray.newClear(2); file.seek((server.sampleRate * 0.5).asInteger); file.readData(early);
      late = FloatArray.newClear(2); file.seek(frames - 1); file.readData(late);
      file.close;
      check.(early[0].abs > 0.01 and: { (late[0] - (early[0] * 0.25)).abs < 0.002 },
        "contenu enregistré : " ++ early[0] ++ " puis " ++ late[0]);
      // Étape retirée en cours d'enregistrement : le fichier est fermé avec le programme.
      check.(~mxLaneRecordStart.("source","xf","rec",other,"float").beginsWith("recording|"), "nouveau démarrage");
      1.6.wait;
      recNode = ~mxSources["xf"][\laneProgram][\records]["rec"][\node];
      // Deux blocs sur la même ancre : l'enregistreur repris reste avant le traitement qui le suit.
      ~mxLaneInstall.("source","xf",(busCount:0,blocks:[(anchors:["mix"],ops:[(kind:"laneRecord",id:"rec",bus:0)]),
        (anchors:["mix"],ops:[(kind:"inputGain",id:"g2",bus:0,args:(gain:0.5,meterId:(-1)))])]));
      {
        var tree = ~mxQueryStageGroup.(~mxSources["xf"][\group], []).collect { |item| item[0] };
        var gainNode = ~mxSources["xf"][\laneProgram][\anchors]["g2"];
        check.(~mxSources["xf"][\laneProgram][\records]["rec"][\node] === recNode, "enregistreur non repris entre deux blocs");
        check.(tree.indexOf(recNode.nodeID) < tree.indexOf(gainNode.nodeID), "enregistreur placé après le traitement suivant");
      }.value;
      // La bascule a déplacé l'enregistreur actif derrière un candidat. Une réponse perdue doit
      // rétablir sa position et son bus précédents, sans rouvrir ni remplacer son fichier.
      {
        var owner = ~mxSources["xf"], originalQuery = ~mxQueryStageGroup, old = owner[\laneProgram];
        var tree = originalQuery.(owner[\group], []).collect(_.first), record = old[\records]["rec"];
        var calls = 0, raised = false;
        protect {
          ~mxQueryStageGroup = { |group,bundle,flat=true|
            var answer = originalQuery.(group,bundle,flat);
            if(group === owner[\group]) {
              calls = calls + 1;
              if(calls == 2) { Error("test : réponse de bascule perdue").throw };
            };
            answer
          };
          try {
            ~mxLaneInstall.("source","xf",(busCount:1,blocks:[(anchors:["mix"],ops:[(kind:"laneTap",bus:0,left:1),
              (kind:"inputGain",bus:1,args:(gain:0.25,meterId:(-1))),(kind:"laneRecord",id:"rec",bus:1)])]));
          } { |err| raised = err.errorString.contains("réponse de bascule perdue") };
        } { ~mxQueryStageGroup = originalQuery };
        check.(raised and: { calls == 3 }, "refus de bascule avec enregistrement non propagé");
        check.(owner[\laneProgram] === old and: { old[\records]["rec"] === record } and: { record[\buffer].notNil },
          "enregistreur actif perdu au refus de bascule");
        check.(tree == originalQuery.(owner[\group], []).collect(_.first) and: { getControl.(recNode, \bus) == record[\bus] },
          "position ou bus précédent de l'enregistreur non rétabli");
      }.value;
      ~mxLaneInstall.("source","xf",plan.([]));
      0.6.wait;
      check.(~mxLaneNodeQuery.([], recNode.nodeID).isNil, "enregistreur retiré encore présent dans scsynth");
      file = SoundFile.openRead(other);
      check.(file.notNil and: { file.numFrames > 0 }, "fichier non fermé au retrait de l'étape");
      file.close;
      File.delete(path); File.delete(other);
    }.value;
    ~mxLaneInstall.("source","xf",(busCount:0,blocks:[]));
    node = ~mxSources["xf"][\nodes];
    ~mxSetLaneSends.("xf", 0.5, 0.25);
    0.1.wait;
    probe.set(\reset, 1); 0.1.wait;
    check.((getBus.(peakBus) - (steadyA * 0.5)).abs < 0.001, "Envoi Master avant déplacement");
    steadyA = getBus.(peakBus);
    // Échantillonneur : réinitialise la sonde puis lit le maximum à chaque tour, pendant tout le déplacement.
    samples = List.new;
    sampler = Routine({ loop { probe.set(\reset, 1); 0.002.wait; samples.add(getBus.(peakBus)) } }).play(SystemClock);
    0.05.wait;
    {
      var errorBus = Bus.control(server, 1), reader, deviation;
      reader = Synth.tail(~mxBenchGroup, \mx_test_move_error, [\bus, ~mxMasterBus.index, \out, errorBus.index, \baseline, steadyA]);
      orderStages.("xf", [\input, \eq, \inputCompressor, \hp, \lp, \smoothing, \pitch, \bandCompressor, \mix]);
      orderStages.("xf", [\input, \smoothing, \inputCompressor, \eq, \hp, \lp, \pitch, \bandCompressor, \mix]);
      0.1.wait;
      deviation = getBus.(errorBus);
      ("MX-TEST-MOVE baseline=" ++ steadyA ++ " maxError=" ++ deviation).postln;
      check.(deviation < (steadyA * 0.001), "écart du signal pendant le déplacement : " ++ deviation);
      reader.free; server.sync; errorBus.free;
    }.value;
    oldGroupId = ~mxSources["xf"][\group].nodeID;
    {
      var proc = defaultProc.();
      proc[\mix][\masterSend] = 0.5;
      proc[\mix][\cueOverride] = 0.25;
      ~mxReplaceSource.("xf", 21, 100, 3, proc);
    }.value;
    server.sync;
    // Guides/Order-of-execution : la nouvelle chaîne suit l'ancienne dans le groupe des sources.
    sourcesTree = query.(~mxSourcesGroup.nodeID);
    check.(sourcesTree[\children].collect { |c| c[\id] }.asArray.indexOf(~mxSources["xf"][\group].nodeID)
      == (sourcesTree[\children].collect { |c| c[\id] }.asArray.indexOf(oldGroupId) + 1), "nouvelle chaîne non placée après l'ancienne");
    // Un seul vumètre par identifiant : celui de l'ancienne chaîne est coupé (meterId -1).
    check.(getControl.(node[\inputGain], \meterId) == -1, "vumètre de l'ancienne chaîne non coupé");
    check.(getControl.(~mxSources["xf"][\nodes][\inputGain], \meterId) == 21, "vumètre de la nouvelle chaîne");
    check.(getControl.(~mxSources["xf"][\nodes][\mix], \masterSend) == 0.5, "Envoi Master du nouveau mix");
    check.(getControl.(~mxSources["xf"][\nodes][\mix], \cueOverride) == 0.25, "Envoi Cue du nouveau mix");
    0.6.wait;
    sampler.stop;
    peak = samples.maxItem;
    probe.set(\reset, 1);
    0.3.wait;
    steadyB = getBus.(peakBus);
    check.(steadyB > 0.1, "régime établi largeur 3 trop faible : " ++ steadyB);
    tolerance = 10 ** (0.5 / 20);
    ("MX-TEST-CROSSFADE steady " ++ steadyA ++ " -> " ++ steadyB ++ " peak " ++ peak ++ " dip " ++ samples.minItem ++ " samples " ++ samples.size).postln;
    check.(peak <= (max(steadyA, steadyB) * tolerance), "crête du déplacement " ++ peak ++ " au-dessus de " ++ (max(steadyA, steadyB) * tolerance));
    // Creux : mêmes tolérances que la crête (0.5 dB) sous le plus petit des deux régimes, rampes démarrées dans le même bloc.
    check.(samples.minItem >= (min(steadyA, steadyB) / tolerance), "creux du déplacement " ++ samples.minItem ++ " sous " ++ (min(steadyA, steadyB) / tolerance));
    ~mxRemoveSource.("xf");
    (~mxRemoveRamp.(server) + ~mxFadeMargin.(server) + 0.4).wait;

    // Réservation d'id : deux ajouts concurrents du même id, largeur 7 pas encore construite.
    groupsBefore = query.(~mxSourcesGroup.nodeID)[\children].size;
    errors = List.new;
    tasks = 2.collect { |n|
      Routine({
        try { ~mxAddSource.("src-race", 9, 1, 7, defaultProc.()) } { |error| errors.add(error.errorString) };
      }).play(SystemClock)
    };
    0.02.wait;
    // Pendant la construction, l'id est réservé : retrait et réglage échouent explicitement.
    raised = false;
    try { ~mxRemoveSource.("src-race") } { |error| raised = error.errorString.find("en cours de création").notNil };
    check.(raised, "~mxRemoveSource accepté sur une source en cours de création");
    raised = false;
    try { setStage.("src-race", \pitch, with.(defaultProc.()[\pitch], [\semitones, 1])) } { |error| raised = error.errorString.find("en cours de création").notNil };
    check.(raised, "réglage accepté sur une source en cours de création");
    while { ~mxSources["src-race"].notNil and: { ~mxSources["src-race"][\pending] == true } } { 0.05.wait };
    server.sync;
    check.(errors.size == 1, "deuxième ~mxAddSource concurrent : " ++ errors.size ++ " erreur(s) au lieu de 1");
    check.(errors[0].find("en cours de création").notNil, "erreur inattendue " ++ errors[0]);
    groupsAfter = query.(~mxSourcesGroup.nodeID)[\children].size;
    check.(groupsAfter == (groupsBefore + 1), "groupes de src-race : " ++ (groupsAfter - groupsBefore) ++ " au lieu de 1");
    expectChain.("src-race", 7, neutral);
    ~mxRemoveSource.("src-race");

    // Canaux au-delà de la borne d'entrée : refus explicite, sans réservation résiduelle.
    raised = false;
    try { ~mxAddSource.("src-wide", 10, 250, 10, defaultProc.()) } { |error| raised = error.errorString.find("au-delà").notNil };
    check.(raised, "~mxAddSource accepte des canaux au-delà des entrées");
    check.(~mxSources["src-wide"].isNil, "réservation résiduelle après refus");
    // Le même refus sur un remplacement ne compile aucune définition de la largeur inutilisable.
    {
      var old = ~mxSource.("src-1"), ids = ~mxNodeIds.("src-1");
      check.(SynthDescLib.global.at(\mx_in_10).isNil, "la largeur 10 doit être absente avant le refus");
      raised = false;
      try { ~mxReplaceSource.("src-1", 1, 250, 10, defaultProc.()) } { |error|
        raised = error.errorString.find("au-delà").notNil
      };
      check.(raised, "~mxReplaceSource accepte des canaux au-delà des entrées");
      check.(SynthDescLib.global.at(\mx_in_10).isNil, "définitions chargées pour un remplacement invalide");
      check.(~mxSource.("src-1") === old and: { ~mxNodeIds.("src-1") == ids }, "source modifiée malgré le refus");
      check.(sourceTree.("src-1")[\children].collect { |c| c[\id] }.asArray == ids, "nœuds serveur modifiés malgré le refus");
    }.value;

    // scsynth muet (aucune réponse /synced) : ~mxSync lève une erreur au bout de ~mxSyncTimeout au lieu d'attendre
    // indéfiniment. Serveur fantôme : port sans scsynth. Sur le vrai serveur, ~mxSync rend la main sans erreur.
    ~mxSyncTimeout = 1;
    ~mxSync.(server);
    raised = false;
    stallStart = Main.elapsedTime;
    try { ~mxSync.(Server(\mxghost, NetAddr("127.0.0.1", 57198))) } { |error| raised = error.errorString.find("ne répond pas").notNil };
    check.(raised, "~mxSync sans réponse ne lève pas d'erreur");
    check.((Main.elapsedTime - stallStart) < 3, "~mxSync attend au-delà du délai");
    // Création interrompue par un scsynth muet : l'identifiant est libéré, une nouvelle création réussit.
    realSync = ~mxSync;
    ~mxSync = { |s| Error("scsynth ne répond pas (test)").throw };
    raised = false;
    try { ~mxAddSource.("src-stall", 11, 1, 9, defaultProc.()) } { |error| raised = error.errorString.find("ne répond pas").notNil };
    ~mxSync = realSync;
    ~mxSyncTimeout = 30;
    check.(raised, "création sans réponse de scsynth acceptée");
    check.(~mxSources["src-stall"].isNil, "réservation résiduelle après scsynth muet");
    // Un remplacement valide réserve lui aussi l'identité avant toute attente, sans modifier l'ancienne chaîne.
    {
      var old = ~mxSource.("src-1"), pending, blocked;
      // Largeur absente : attente du chargement. Largeur existante : attente finale des nœuds.
      [[1, 9], [old[\inputChannels], old[\width]]].do { |routing|
        pending = false; blocked = false; raised = false;
        protect {
          ~mxSync = { |s|
            pending = ~mxSources["src-1"][\pending] == true;
            try { ~mxSource.("src-1") } { |error| blocked = error.errorString.find("en cours de création").notNil };
            Error("scsynth ne répond pas (test)").throw
          };
          try { ~mxReplaceSource.("src-1", 1, routing[0], routing[1], defaultProc.()) } { |error|
            raised = error.errorString.find("ne répond pas").notNil
          };
        } { ~mxSync = realSync };
        check.(raised and: { pending } and: { blocked }, "remplacement sans réservation ou refus perdu : " ++ routing);
        check.(~mxSource.("src-1") === old, "ancienne source perdue après le refus du remplacement");
      };
    }.value;
    ~mxAddSource.("src-stall", 11, 1, 9, defaultProc.());
    ~mxRemoveSource.("src-stall");

    finish.("MX-TEST-OK");
  } { |error|
    fail.(error.errorString);
  };
}, onFailure: { fail.("démarrage du serveur impossible") });
)
