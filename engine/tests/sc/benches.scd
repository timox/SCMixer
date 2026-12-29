/*
 * Bancs de mesure sur un vrai scsynth.
 *
 * Serveur dédié \mxbench sur 127.0.0.1:57146, sortie MME (jamais ASIO, jamais TimoxVasio), sans
 * entrée matérielle. Vérifie ~mxCompressorBenchRun (cinq cas, compression mesurable, nœuds et bus
 * libérés) et le cycle du banc EQ (démarrage, refus, réglage, changement de méthode, arrêt).
 * Verdict : "MX-TEST-OK" ou "MX-TEST-FAIL <raison>", puis 0.exit.
 */
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxbench, NetAddr("127.0.0.1", 57146));
var done = false;
var finish, fail, check, probeBus;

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
// Premier bus privé libre : identique avant et après un banc si tous ses bus ont été rendus à l'allocateur.
probeBus = { var bus = Bus.audio(server, 2), index = bus.index; bus.free; index };

SystemClock.sched(50, { fail.("délai dépassé dans le test sclang"); nil });

server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 8;

~mxSynthDefTimeout = 5;
(root +/+ "sc" +/+ "graph.scd").load;

server.waitForBoot({
  try {
    var result, cells, rms, busTop, synthsBefore, state, probe, readLevels, sequence = 0;
    var input, output, base, sender, receiver, peaks, readClip;
    var w, alpha, halfSpan, middle, testFreqs, failLoad, outputTree;
    ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
    ~mxInit.(server, 0);
    server.sync;
    busTop = probeBus.value;
    1.wait;
    server.status;
    0.5.wait;
    synthsBefore = server.numSynths;

    check.(~mxBenchDefFactories.().every { |entry| SynthDescLib.global.at(entry[0]).isNil },
      "définitions de banc chargées au démarrage");

    // Banc compresseur : cinq cas, ordre de l'API (aucune, grave, médium, aigu, toutes).
    result = ~mxCompressorBenchRun.(1.5, [[1, 1, 1], [0, 1, 1], [1, 0, 1], [1, 1, 0], [0, 0, 0]]);
    cells = result.split($|);
    check.(cells[0] == "complete", "banc compresseur incomplet : " ++ result);
    check.(cells.size == 6, "nombre de cas : " ++ result);
    rms = cells.drop(1).collect { |c| c.split($,)[1].asFloat };
    check.(rms.every { |v| v > 0 }, "mesure nulle : " ++ result);
    check.(rms[4] < (rms[0] * 0.9), "toutes bandes compressées non plus faibles que sans compression : " ++ result);
    check.(rms[1] < rms[0] and: { rms[2] < rms[0] } and: { rms[3] < rms[0] }, "une bande compressée ne réduit pas le niveau : " ++ result);
    server.sync;
    1.wait;
    server.status;
    0.5.wait;
    check.(server.numSynths == synthsBefore, "Synths du banc compresseur non libérés : " ++ server.numSynths ++ " au lieu de " ++ synthsBefore);
    check.(probeBus.value == busTop, "bus du banc compresseur non libérés");

    // Banc EQ. Retirer une définition réelle côté serveur après son chargement : /sync n'est pas
    // une preuve de création des nœuds. Le moniteur ne doit pas prendre Master si le processeur manque.
    failLoad = { |name, operation, reason|
      var originalLoad = ~mxLoadDefs, raised = false;
      protect {
        ~mxLoadDefs = { |factories|
          var added = originalLoad.(factories);
          server.sendMsg('/d_free', name);
          server.sync;
          added
        };
        try { operation.value } { |error| raised = error.errorString.find(reason).notNil };
      } { ~mxLoadDefs = originalLoad };
      check.(raised, "refus du serveur non signalé : " ++ name);
      check.(SynthDescLib.global.at(name).isNil, "définition non confirmée conservée : " ++ name);
    };
    outputTree = ~mxQueryStageGroup.(~mxOutputGroup);
    [\mx_eqlab_threeband, \mx_lab_monitor].do { |missing, i|
      failLoad.(missing, { ~mxEqBenchStart.(\threeBand, 0.5, 0.25, 0.75) },
        ["Chaîne du banc EQ non confirmée", "Moniteur du banc EQ non confirmé"][i]);
      check.(~mxQueryStageGroup.(~mxBenchGroup).isEmpty, "nœuds de banc EQ orphelins : " ++ missing);
      check.(~mxQueryStageGroup.(~mxOutputGroup) == outputTree, "sorties modifiées malgré le refus : " ++ missing);
      check.(probeBus.value == busTop, "bus du banc EQ non libérés après refus : " ++ missing);
      check.(~mxBenchFactoriesFor.([\mx_eqlab_noise, \mx_eqlab_threeband, \mx_lab_monitor]).every { |entry| SynthDescLib.global.at(entry[0]).isNil },
        "définitions du banc refusé conservées : " ++ missing);
      check.(~mxEqBenchState.value == "stopped", "banc EQ publié malgré le refus");
    };
    check.(~mxEqBenchState.value == "stopped", "état initial");
    check.(~mxEqBenchSet.(\threeBand, 0.5, 0.5, 0.5) == "refused|BENCH_NOT_RUNNING", "réglage sans banc accepté");
    state = ~mxEqBenchStart.(\threeBand, 0.5, 0.25, 0.75);
    check.(state == "running|threeBand|0.5|0.25|0.75", "démarrage : " ++ state);
    check.(~mxEqBenchStart.(\threeBand, 0.5, 0.5, 0.5) == "refused|BENCH_RUNNING", "second démarrage accepté");
    check.(SynthDescLib.global.at(\mx_eqlab_legacy).isNil, "méthode EQ inutilisée chargée");
    failLoad.(\mx_eqlab_legacy, { ~mxEqBenchSet.(\legacyStack, 0.2, 0.5, 0.9) }, "Installation non confirmée");
    check.(~mxEqBenchState.value == state, "état EQ modifié malgré le refus");
    check.(~mxQueryStageGroup.(~mxBenchGroup).collect(_.first) == [~mxEqBench[\noise].nodeID, ~mxEqBench[\processor].nodeID],
      "ancien processeur EQ perdu après refus");
    state = ~mxEqBenchSet.(\legacyStack, 0.2, 0.5, 0.9);
    check.(state == "running|legacyStack|0.2|0.5|0.9", "changement de méthode : " ++ state);
    check.(~mxEqBench[\processor].defName == \mx_eqlab_legacy, "SynthDef non remplacée : " ++ ~mxEqBench[\processor].defName);
    state = ~mxEqBenchSet.(\legacyStack, 0.3, 0.5, 0.9);
    check.(state == "running|legacyStack|0.3|0.5|0.9", "réglage : " ++ state);
    state = ~mxEqBenchSet.(\threeBand, 0.5, 0.25, 0.75);
    check.(state == "running|threeBand|0.5|0.25|0.75", "retour à la première méthode : " ++ state);
    check.(~mxEqBenchStop.value == "stopped", "arrêt");
    check.(~mxEqBenchStop.value == "stopped", "arrêt répété");
    server.sync;
    1.wait;
    server.status;
    0.5.wait;
    check.(server.numSynths == synthsBefore, "Synths du banc EQ non libérés : " ++ server.numSynths);
    check.(probeBus.value == busTop, "bus du banc EQ non libérés");

    // Cinq sinusoïdes sur bus privés : grave, centre, aigu et les deux bords à demi-puissance.
    w = 2*pi*1000/server.sampleRate;
    alpha = w.sin * (0.5 * 2.log * w / w.sin).sinh;
    halfSpan = alpha.atan;
    middle = (w.cos / (1 + alpha.squared).sqrt).acos;
    testFreqs = [100, 1000, 10000] ++ ([middle - halfSpan, middle + halfSpan] * server.sampleRate / (2*pi));
    SynthDef(\mxTestEqPass, { |sequence = 0|
      var tone = SinOsc.ar(testFreqs, 0, 0.1);
      var filtered = ~mxEqChain.(tone, nil, 80);
      var ratio = LPF.ar(filtered.squared, 8) / LPF.ar(tone.squared, 8).max(0.000001);
      var ready = TDelay.kr(Changed.kr(sequence), 0.6);
      SendReply.kr(ready, '/mxTestEqLevel', [sequence] ++ A2K.kr(ratio.max(0).sqrt));
    }).send(server);
    server.sync;
    probe = Synth(\mxTestEqPass, target: server);
    server.sync;
    readLevels = { |settings|
      var reply, receiver, condition = Condition.new;
      sequence = sequence + 1;
      receiver = OSCFunc({ |msg|
        if((msg[1] == probe.nodeID) and: { msg[3] == sequence }) {
          reply = msg.drop(4);
          condition.unhang;
        };
      }, '/mxTestEqLevel', server.addr);
      probe.set(*(settings ++ [\sequence, sequence]));
      condition.hang;
      receiver.free;
      reply
    };
    rms = readLevels.([]);
    check.(rms.every { |v| v.ampdb.abs < 0.15 }, "référence EQ non neutre " ++ rms);
    // Les trois solos forcent le trajet réparti, y compris avec deux raccords proches.
    rms = readLevels.([\lowSolo, 1, \midSolo, 1, \highSolo, 1, \lowMidFreq, 800, \midHighFreq, 1200]);
    ("MX-LR4 " ++ testFreqs ++ " Hz (dB) " ++ rms.ampdb).postln;
    check.(rms.every { |v| v.ampdb.abs < 0.1 }, "somme LR4 non neutre " ++ rms.ampdb);
    rms = readLevels.([\lowSolo, 0, \midSolo, 0, \highSolo, 0, \band1Enabled, 1, \band1BandPass, 1, \band1Freq, 1000, \band1Bandwidth, 1]);
    ("MX-BPF " ++ testFreqs ++ " Hz (dB) " ++ rms.ampdb).postln;
    check.(rms[0] < 0.1 and: { rms[1].ampdb.abs < 0.15 } and: { rms[2] < 0.1 }, "réponse BPF incorrecte " ++ rms);
    check.(rms.drop(3).every { |v| (v.ampdb + 3.0103).abs < 0.15 }, "largeur BPF incorrecte " ++ rms);
    // Limites de largeur près de Nyquist et retour au direct.
    [0.05, 2].do { |bw|
      rms = readLevels.([\band1Freq, 20000, \band1Bandwidth, bw]);
      check.(rms.every { |v| (v >= 0) and: { v < 1.05 } }, "BPF hors limites " ++ rms);
    };
    rms = readLevels.([\band1Enabled, 0]);
    check.(rms.every { |v| v.ampdb.abs < 0.15 }, "direct BPF non rétabli " ++ rms);
    probe.free;
    server.sync;

    // Étage réel sur deux bus privés, une impulsion d’un seul échantillon par canal.
    input = Bus.audio(server, 2);
    output = Bus.audio(server, 2);
    SynthDef(\mxTestClipPulse, { |bus, left, right|
      Out.ar(bus, Impulse.ar(0) * [left, right]);

    }).send(server);
    server.sync;
    base = Synth.tail(server, \mx_output_clipper, [\in, input.index, \out, output.index, \meterId, 17,
      \clipperLo, -0.5, \clipperHi, 0.75]);
    server.sync;
    receiver = OSCFunc({ |msg|
      if(msg[1] == base.nodeID and: { msg[2] == 17 }) {
        peaks = peaks.max([msg[3], msg[5]]);
      };
    }, '/mx/output-clip', server.addr);
    readClip = { |enabled, left, right|
      base.set(\clipperEnabled, enabled);
      server.sync;
      0.2.wait;
      peaks = [0, 0];
      sender = Synth.before(base, \mxTestClipPulse, [\bus, input.index, \left, left, \right, right]);
      0.3.wait;
      sender.free;
      peaks
    };
    peaks = [0, 0];
    check.(readClip.(0, -1, 1).maxItem == 0, "voyant en contournement");
    check.(readClip.(1, -0.4, 0.7).maxItem == 0, "voyant sous les seuils");
    check.((readClip.(1, -1, 0) - [0.5, 0]).abs.maxItem < 0.0001, "impulsion négative gauche");
    check.((readClip.(1, 0, 1) - [0, 0.25]).abs.maxItem < 0.0001, "impulsion positive droite");
    receiver.free; base.free; input.free; output.free;
    finish.("MX-TEST-OK");
  } { |error|
    fail.(error.errorString);
  };
}, onFailure: { fail.("démarrage du serveur impossible") });
)
