/*
 * Disponibilité des modèles vérifiée côté serveur.
 *
 * Serveur dédié \mxmodels sur 127.0.0.1:57142, sortie MME (jamais ASIO), sans entrée matérielle.
 * Contrairement au test de graphe, ugenPluginsPath ne contient PAS sc/plugins : la classe sclang
 * MixetteFaustRMS existe (includePaths du lanceur de test) mais scsynth ne peut pas charger le
 * plug-in .scx. ~mxInit doit alors signaler FaustRMS indisponible (sonde côté serveur), alors qu'un
 * test de simple présence de la classe répondrait vrai.
 * Vérifie aussi qu'un échec de /d_recv côté serveur empêche de publier la vraie source candidate.
 * Verdict : "MX-TEST-OK" ou "MX-TEST-FAIL <raison>", puis 0.exit.
 */
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxmodels, NetAddr("127.0.0.1", 57142));
var done = false;
var finish, fail, check;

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

SystemClock.sched(50, { fail.("délai dépassé dans le test sclang"); nil });

server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 8;

// Jeton normalement posé par engine.scd (SYNTHDEF_TIMEOUT_SECONDS).
~mxSynthDefTimeout = 5;
(root +/+ "sc" +/+ "graph.scd").load;

server.waitForBoot({
  try {
    var raised;
    ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
    check.(\MixetteFaustRMS.asClass.notNil, "la classe MixetteFaustRMS devrait exister (includePaths)");
    // Écrivain impossible à charger : les vrais nœuds de sortie ne doivent pas être publiés.
    {
      var originalWriter = ~mxOutputWriterDef, first = server.audioBusAllocator.top;
      protect {
        ~mxOutputWriterDef = SynthDef(originalWriter.name, { |in, out|
          Out.ar(out, \MixetteFaustRMS.asClass.ar(DC.ar(0), DC.ar(0), -20, 1, 0.25, 10, 100))
        });
        raised = false;
        try { ~mxInit.(server, 3) } { |error|
          raised = error.errorString.find("Chaînes de sortie non confirmées").notNil
        };
      } { ~mxOutputWriterDef = originalWriter };
      check.(raised, "initialisation acceptée malgré l'écrivain absent");
      check.(~mxInitDone.not and: { ~mxOutputs.isNil }, "sorties publiées malgré le refus du serveur");
      check.(~mxQueryStageGroup.(server.defaultGroup, nil, false).isEmpty, "groupes de démarrage orphelins");
      check.(server.audioBusAllocator.top == first, "bus de démarrage non libérés");
      check.(~mxOutputFactoriesFor.(false, [\mx_output_reader] ++ ~mxOutputChainStages.collect { |stage| ~mxOutputStageDefs[stage] })
        .every { |entry| SynthDescLib.global.at(entry[0]).isNil } and: { SynthDescLib.global.at(originalWriter.name.asSymbol).isNil },
        "définitions de sortie non confirmées conservées");
    }.value;
    // Nouvelle opération demandée explicitement par le test, avec le vrai écrivain.
    ~mxInit.(server, 3); // entrées logiques, sans matériel pour ce test de création
    check.(~mxModels[\FaustRMS] == false, "FaustRMS déclaré disponible alors que scsynth n'a pas chargé le plug-in : " ++ ~mxModels);
    check.(~mxModels[\Compander] == true and: { ~mxModels[\CompanderD] == true }, "modèles standard " ++ ~mxModels);
    check.(~mxCompressorDefs[\FaustRMS].notNil, "table des défs");
    // L'insertion d'un modèle indisponible est refusée par l'interpréteur du plan de couloir.
    raised = false;
    try {
      ~mxOutputApply.(\master, [(op: \ensure, key: \compressor, def: ~mxCompressorDefs[\FaustRMS],
        controls: (inserted: 1, compressorThresholdDb: -20, compressorBypass: 0), after: \clipper)], ~mxOutputChainStages ++ [\compressor])
    } { |error| raised = error.errorString.find("indisponible").notNil };
    check.(~mxOutputs[\master][\nodes][\compressor].isNil, "compresseur indisponible présent dans le graphe");
    check.(raised, "insertion de FaustRMS indisponible acceptée");

    // Un /d_recv avec UGen absent échoue : le vrai groupe candidat ne contient pas la chaîne attendue.
    {
      var originalFactories = ~mxSourceDefFactories;
      var proc = (input: (), mix: (), eq: (inserted: 0), hp: (inserted: 0, model: \BHiPass),
        lp: (inserted: 0, model: \BLowPass), bandCompressor: (inserted: 0), smoothing: (inserted: 0),
        inputCompressor: (inserted: 0), pitch: (inserted: 0, windowSize: 0.2));
      var groups = ~mxQueryStageGroup.(~mxSourcesGroup, nil, false), name = ~mxDefName.(\in, 3);
      protect {
        ~mxSourceDefFactories = { |width|
          originalFactories.(width).collect { |entry|
            if(entry[0] == name) {
              [name, { SynthDef(name, { |bus| Out.ar(bus, \MixetteFaustRMS.asClass.ar(DC.ar(0), DC.ar(0), -20, 1, 0.25, 10, 100)) }) }]
            } { entry }
          }
        };
        raised = false;
        try { ~mxAddSource.("missing-ugen", 1, 1, 3, proc) } { |error|
          raised = error.errorString.find("Chaîne de source non confirmée").notNil
        };
      } { ~mxSourceDefFactories = originalFactories };
      check.(raised, "échec du vrai nœud non signalé");
      check.(~mxSources["missing-ugen"].isNil, "source publiée malgré le refus du serveur");
      check.(~mxSourceDefFactories.(3).every { |entry| SynthDescLib.global.at(entry[0]).isNil },
        "définition non confirmée conservée dans la bibliothèque");
      check.(~mxQueryStageGroup.(~mxSourcesGroup, nil, false) == groups, "groupe candidat orphelin");
    }.value;

    // Délai de vérification : obligatoire, et une absence de réponse du serveur est une erreur explicite
    // (serveur fantôme jamais démarré : aucun /n_info ni /fail ne revient).
    raised = false;
    try { ~mxSynthDefLoaded.(server, \mx_any, nil) } { |error| raised = error.errorString.find("non défini").notNil };
    check.(raised, "~mxSynthDefLoaded accepte un délai nil");
    raised = false;
    try { ~mxSynthDefLoaded.(Server(\mxghost, NetAddr("127.0.0.1", 57144)), \mx_any, 0.3) } { |error|
      raised = error.errorString.find("Délai de 0.3 s dépassé").notNil };
    check.(raised, "absence de réponse du serveur non signalée par une erreur de délai");

    finish.("MX-TEST-OK");
  } { |error|
    fail.(error.errorString);
  };
}, onFailure: { fail.("démarrage du serveur impossible") });
)
