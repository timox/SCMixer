/*
 * Graphe du moteur : groupes, bus, SynthDefs de sortie et fonctions ~mx*.
 *
 * Découpage des scripts :
 *   - engine.scd       options du serveur (jetons substitués par le lanceur),
 *                      démarrage, puis ~mxInit.(s) ;
 *   - graph.scd        ce fichier : aucune valeur de configuration, le serveur
 *                      est passé à ~mxInit ; il est donc chargeable tel quel par
 *                      les tests contre leur propre serveur ;
 *   - source-defs.scd  constructeurs de SynthDefs de source par largeur.
 *
 * Toutes les fonctions qui créent des nœuds ou des SynthDefs (~mxInit,
 * ~mxAddSource) attendent la confirmation du serveur : les appeler depuis une
 * Routine.
 *
 * Création en cours : ~mxAddSource réserve l'identifiant (marqueur `pending`)
 * avant toute attente. Pendant la réservation, un second ~mxAddSource du même
 * id, ~mxRemoveSource, ~mxSourceApply, ~mxResetMoog et ~mxNodeIds lèvent
 * une erreur explicite (pas d'attente). Si la création échoue, la réservation
 * est libérée et l'erreur est relancée.
 *
 * Fonctions produites (arguments dans l'ordre) :
 *   ~mxInit.(server, inputChannels)             -> inputChannels : borne de
 *                                                 chaque numéro de canal physique (défaut :
 *                                                 server.options.numInputBusChannels)
 *   ~mxAddSource.(id, meterId, inputChannels, width, proc)   -> ~mxNodeIds.(id)  (entrée en fondu, voir plus bas)
 *   ~mxReplaceSource.(id, meterId, inputChannels, width, proc)   -> ~mxNodeIds.(id)  (fondu enchaîné)
 *   ~mxRemoveSource.(id)                        -> fondu à zéro puis /n_free différé (voir plus bas)
 *   ~mxSourceApply.(id, ops, order)             -> opérations du plan de couloir sur les nœuds fixes
 *   ~mxOutputApply.(output, ops, order)         -> opérations du plan de couloir sur les nœuds de sortie
 *   ~mxResetMoog.(id)
 *   ~mxNodeIds.(id)                             -> IDs des Synths présents, dans l'ordre de la chaîne
 *
 * RÈGLE DE NOMMAGE DES CONTRÔLES (une seule, sans table de correspondance).
 *   Le nom d'un contrôle de SynthDef est le nom du champ du contrat. Quand une SynthDef porte
 *   plusieurs groupes du contrat, le nom est préfixé : <groupe><Champ> (premier caractère du champ
 *   en majuscule). Groupes multiples : \mx_dyn_<w> (low, mid,
 *   high, crossover : lowThresholdDb, crossoverLowMidFreq...) ; la SynthDef de sortie de base porte
 *   les contrôles des étages fixes, et les inserts ont leurs contrôles dédiés (compressorThresholdDb,
 *   limiterCeilingDb...). Les autres SynthDefs de source portent un seul groupe : champ seul.
 *   Les conversions (dB -> amp, 0..1 -> Hz, semitones -> rapport, ms -> s) sont dans les SynthDefs :
 *   `/n_set <nœud> <contrôle> <valeur>` avec le nom du contrat suffit (src/contract/controls.js
 *   calcule le préfixe, tests/parameters.test.js le compare aux SynthDefs construites).
 *   `proc` et `controls` sont des Events dont les clés sont ces noms de contrôles ; booléens en 0/1.
 *   Exceptions, toutes structurelles : la clé `model` (symbole) choisit la SynthDef et n'est jamais un
 *   contrôle ; la clé `band` (\low, \mid, \high, \crossover) désigne le groupe de \bandCompressor ;
 *   `proc` regroupe les contrôles par étage : (mix: (...), input: (...), inputCompressor: (...), eq,
 *   hp, lp, pitch, bandCompressor: (low: (...), mid: (...), high: (...), crossover: (...))).
 *   Les contrôles non applicables au modèle chargé (par exemple gain hors MoogFF, floorHz hors RHPF)
 *   sont mémorisés par l'API et ignorés ici.
 *   Étages de source : \mix \input \inputCompressor \eq \hp \lp \pitch \bandCompressor ; étages de
 *   sortie : \mix \eq \infraHpf \sideHpf \clipper \limiter \compressor ; sorties \master \cue.
 *
 * ARGUMENTS FIXÉS À LA CRÉATION (structure, pas valeur). windowSize de PitchShift et dur de Limiter ne
 * peuvent pas être modulés (PitchShift.schelp, Limiter.schelp : « cannot be modulated ») : le tampon est
 * alloué à la création du UGen. Leur changement recrée le Synth (source : Synth.replace ; sortie :
 * remplacement direct de l'insert Limiter, avec interruption possible) ; ce sont les seules valeurs qui passent par sclang.
 * L'EQ de source neutre (low = mid = high = 0.5, mul = 1, add = 0, valeurs exactes) est la SynthDef
 * \mx_eqdirect_<w> sans UGen d'égalisation ; en sortir recrée le Synth.
 *
 * RETRAIT D'UNE SOURCE (suppression, changement de largeur ou de canal, remplacement d'un preset).
 *   Server-Command-Reference, /n_free : libérer un nœud non silencieux peut produire un clic. Le Synth
 *   \mix passe donc à zéro (fadeGate 0, VarLag linéaire de fadeSeconds) avant la libération :
 *   fadeSeconds = max(~mxFadeSeconds, 2 périodes matérielles) ; la libération du groupe et du bus a lieu
 *   fadeSeconds + ~mxFadeMargin plus tard (SystemClock, sans horodatage). L'identifiant de la source est
 *   libre immédiatement ; le bus reste réservé jusqu'à la libération. Le vumètre de l'ancienne chaîne est coupé
 *   (meterId -1 : le relais ignore les identifiants inconnus), pour qu'un seul vumètre réponde sous un identifiant.
 *   Entrée en fondu : le VarLag de \mx_mix_<w> part de 0 (start: 0, constante fixe, Filter.sc : `start = start ? in`) vers
 *   fadeGate 1 (défaut) : toute chaîne monte de 0 à 1 en fadeSeconds = ~mxRemoveRamp dès son premier bloc de contrôle.
 *   Déplacement (PATCH de largeur ou de canaux, ~mxReplaceSource.(id, meterId, inputChannels, width, proc)) : les SynthDefs
 *   nécessaires sont chargés, puis les vrais nœuds candidats de la nouvelle chaîne sont préparés en pause,
 *   juste après l'ancienne. Après confirmation, UN bundle fait descendre l'ancienne chaîne (fadeGate 0) et lance la nouvelle (Group.after : Guides/Order-of-execution, les deux restent dans le
 *   groupe des sources, avant les sorties) : les deux rampes démarrent dans le même bloc, sans creux ni surcharge. Loi : amplitude linéaire
 *   complémentaire (g_ancien + g_nouveau = 1 à chaque instant, VarLag linéaire de même durée) : pour un matériau
 *   corrélé (même canal d'entrée) la somme garde le gain unitaire, alors que la loi à puissance égale donnerait
 *   jusqu'à +3 dB. Un matériau décorrélé baisse au plus de 3 dB au milieu du fondu.
 *
 * Vumètres (SendPeakRMS) : '/mx/source-meter' avec le meterId de la source,
 * un couple crête/RMS par canal ; '/mx/output-meter' avec les ID 0/1 (Master
 * gauche/droite) et 2/3 (Cue gauche/droite).
 */

(thisProcess.nowExecutingPath.dirname +/+ "source-defs.scd").load;
(thisProcess.nowExecutingPath.dirname +/+ "lane-splitters.scd").load;
(thisProcess.nowExecutingPath.dirname +/+ "lane-matrix.scd").load;
(thisProcess.nowExecutingPath.dirname +/+ "viz.scd").load;
(thisProcess.nowExecutingPath.dirname +/+ "lane-spectrum.scd").load;
(thisProcess.nowExecutingPath.dirname +/+ "beat.scd").load;
(thisProcess.nowExecutingPath.dirname +/+ "circuit-audition.scd").load;

// Délai maximal du DelayN du modèle CompanderD : maximum de la plage d'attaque du contrat
// (attackMs 1..100, soit 0.1 s). Constante de SynthDef : la taille du tampon est fixée à la
// création (DelayN.schelp : maxdelaytime « used to initialize the delay buffer size »).
// C'est la définition de CompanderD (Compander.sc : DelayN.ar(in, clampTime, clampTime)) ; le délai
// effectif suit attackMs.
~mxCompanderDMaxDelay = 0.1;
// dur maximal du Limiter (s) : LIMITER_DUR_MAX_MS du contrat (schemas.js), dimensionnement de memSize.
~mxLimiterDurMaxSeconds = 0.05;
// Durée minimale du fondu de retrait de source ; les inserts de sortie ne sont pas remplacés avec fondu.
~mxFadeSeconds = 0.05;
// Marge avant libération : 8 périodes matérielles (hardwareBufferSize / sampleRate du serveur, issus de
// l'horloge TimoxVasio) avec un plancher de 0.1 s. Le `set` du fondu et le `/n_free` partent sans
// horodatage ; la marge couvre la gigue d'ordonnancement SystemClock et le traitement par blocs. À 256
// images et 48 kHz (5.3 ms) le plancher s'applique ; à 2048 images la marge vaut 0.34 s.
~mxFadeMarginPeriods = 8;
~mxFadeMarginFloorSeconds = 0.1;
~mxHardwarePeriod = { |server|
  (server.options.hardwareBufferSize ? 0) / (server.sampleRate ? server.options.sampleRate ? 48000)
};
~mxFadeMargin = { |server|
  max(~mxFadeMarginFloorSeconds, ~mxFadeMarginPeriods * ~mxHardwarePeriod.(server))
};
// Durée du fondu de retrait : au moins une période matérielle (deux ici), jamais sous ~mxFadeSeconds.
~mxRemoveRamp = { |server| max(~mxFadeSeconds, 2 * ~mxHardwarePeriod.(server)) };
~mxInitDone = false;
~mxHpModels = [\BHiPass, \RHPF, \BHiPass4, \HPF];
~mxLpModels = [\BLowPass, \RLPF, \BLowPass4, \MoogFF, \LPF];
~mxCompressorDefs = (Compander: \mx_output_compander, CompanderD: \mx_output_companderD,
  FaustRMS: \mx_output_faustRMS);
// Contrôles de sortie lus à la création du UGen (voir ARGUMENTS FIXÉS À LA CRÉATION).
~mxOutputStages = [\mix, \eq, \infraHpf, \sideHpf, \clipper, \compressor, \limiter];

// Paires [clé, valeur, ...] d'un Event de contrôles, sans les clés structurelles `model` et `band`.
~mxControls = { |values|
  var pairs = List.new;
  if(values.isKindOf(Dictionary).not) { Error("Valeurs attendues sous forme d'Event").throw };
  values.keysValuesDo { |key, value|
    if([\model, \band, \inserted].includes(key).not) { pairs.add(key); pairs.add(value) };
  };
  pairs.asArray
};

// Valeurs par défaut des contrôles d'une SynthDef (lues dans son SynthDesc, jamais redéclarées).
~mxDefaults = { |defName|
  var desc = SynthDescLib.global[defName];
  var defaults = ();
  if(desc.isNil) { Error("SynthDef inconnue : " ++ defName).throw };
  desc.controls.do { |control| defaults[control.name] = control.defaultValue };
  defaults
};

// Contrôles d'une liste de paires applicables à une SynthDef. `strict` : un contrôle inconnu lève une
// erreur ; sinon il est ignoré (champ non applicable au modèle chargé).
~mxForDef = { |defName, pairs, strict, live = false|
  var desc = SynthDescLib.global[defName];
  var known, kept = List.new;
  if(desc.isNil) { Error("SynthDef inconnue : " ++ defName).throw };
  known = IdentityDictionary.new;
  desc.controls.do { |control| known[control.name] = control.rate };
  pairs.pairsDo { |key, value|
    if(known[key].notNil) {
      if(live.not or: { known[key] != \scalar }) { kept.add(key); kept.add(value) };
    } {
      if(strict) { Error("Contrôle inconnu " ++ key ++ " pour " ++ defName).throw };
    };
  };
  kept.asArray
};

// === SORTIES : base fixe, puis inserts Compresseur et Limiteur ===
// dsp:begin mxMeasuredGain
~mxMeasuredGain = { |reference, processed, enabled|
  var tick = Impulse.kr(10);
  var losses = reference.asArray.collect { |sample,i|
    var amp = sample.abs;
    var denominator = Select.ar(amp > 0,[DC.ar(1),amp]);
    (1 - (processed.asArray[i].abs / denominator).min(1)) * (amp > 0)
  };
  SendReply.kr(tick * (enabled > 0),'/mx/gain-reduction',1 - Peak.kr(losses.reduce(\max),tick),-1)
};
// dsp:end mxMeasuredGain
// dsp:begin mxOutputDef
~mxOutputDef = { |name, only|
  ~mxFinalizeTrace.(SynthDef(name, {
    var in = \in.kr(0), out = \out.kr(0);
    var sig = ~mxIn.(in, 2);
    var lg = { |group, field, default| ~mxLg.(group, field, default) };
    var mid, side, correction;

    if(only.isNil or: { only == \infraHpf }) {
    // graph:begin outputInfra
    sig = ~mxTraceStage.(\infraHpf, \outputInfra, {
      sig + ((HPF.ar(sig, lg.(\infraHpf, \hz, 25), lg.(\infraHpf, \mul, 1), lg.(\infraHpf, \add, 0)) - sig)
        * lg.(\infraHpf, \enabled, 0))
    });
    // graph:end outputInfra
    };
    if(only.isNil or: { only == \sideHpf }) {
    // graph:begin outputSide
    sig = ~mxTraceStage.(\sideHpf, \outputSide, {
      mid = (sig[0] + sig[1]) * 0.5;
      side = (sig[0] - sig[1]) * 0.5;
      side = side + ((HPF.ar(side, lg.(\sideHpf, \hz, 100), lg.(\sideHpf, \mul, 1), lg.(\sideHpf, \add, 0)) - side)
        * lg.(\sideHpf, \enabled, 0));
      [mid + side, mid - side]
    });
    // graph:end outputSide
    };
    if(only.isNil or: { only == \eq }) {
    // graph:begin outputEq
    sig = ~mxTraceStage.(\eq, \outputEq, { ~mxEqChain.(sig, \eq, 200) });
    // graph:end outputEq
    };

    // Le volume précède le compresseur final.
    if(only.isNil or: { only == \mix }) {
    // graph:begin outputVolume
    sig = ~mxTraceStage.(\mix, \outputVolume, { sig * lg.(\mix, \volume, 1) });
    // graph:end outputVolume
    };
    if(only.isNil or: { only == \clipper }) {
    // graph:begin outputClip
    sig = ~mxTraceStage.(\clipper, \outputClip, {
      correction = (Clip.ar(sig, lg.(\clipper, \lo, -1), lg.(\clipper, \hi, 1)) - sig) * lg.(\clipper, \enabled, 0);
      if(UGen.buildSynthDef.metadata[\mxOfflineResponse] != true) {
        SendPeakRMS.kr(correction, 10, 0, '/mx/output-clip', \meterId.ir(0));
        ~mxMeasuredGain.(sig,sig+correction,lg.(\clipper,\enabled,0))
      };
      sig + correction
    });
    // graph:end outputClip
    };

    if(only.isNil and: { ~mxPortable.().not }) { Out.ar(out, sig) } { ~mxReplaceOut.(out, sig) };
  }))
};
// dsp:end mxOutputDef

~mxOutputChainStages = #[infraHpf, sideHpf, eq, mix, clipper];
~mxOutputStageDefs = (infraHpf: \mx_output_infraHpf, sideHpf: \mx_output_sideHpf,
  eq: \mx_output_eq, mix: \mx_output_mix, clipper: \mx_output_clipper);
// dsp:begin mx_output_reader
~mxOutputReaderDef = SynthDef(\mx_output_reader, { |in, out|
  ReplaceOut.ar(out, In.ar(in, 2));
});
// dsp:end mx_output_reader


// Les inserts lisent et réécrivent le bus stéréo fixe, dans l'ordre explicite des nœuds du groupe.
// dsp:begin mxOutputCompressorDef
~mxOutputCompressorDef = { |name, compress|
  SynthDef(name, {
    var bus = \bus.kr(0);
    var lg = { |field, default| ~mxLg.(\compressor, field, default) };
    var sig = ~mxIn.(bus, 2);
    var compressed = compress.(sig, lg.(\thresholdDb, -20), lg.(\slopeBelow, 1),
      lg.(\slopeAbove, 0.25), lg.(\attackMs, 10), lg.(\releaseMs, 100), lg.(\mul, 1), lg.(\add, 0));
    if([\mx_output_compander,\mx_output_companderD].includes(name)) {
      ~mxCompanderGain.(sig,lg.(\thresholdDb,-20).dbamp,lg.(\slopeBelow,1),lg.(\slopeAbove,0.25),
        lg.(\attackMs,10)/1000,lg.(\releaseMs,100)/1000,~mxCtl.(\compressor,\bypass,1),-1)
    };
    if((name == \mx_output_faustRMS) and: { UGen.buildSynthDef.metadata[\mxOfflineResponse] != true }) {
      // Prélève les sorties Faust avant mul/add, même si le gain de sortie est nul.
      var core = UGen.buildSynthDef.children.detect { |u| u.class.name == \MixetteFaustRMS };
      ~mxMeasuredGain.(sig,core.channels,1 - ~mxCtl.(\compressor,\bypass,1))
    };
    ~mxReplaceOut.(bus, Select.ar(~mxCtl.(\compressor, \bypass, 1), [compressed, sig]));
  })
};
// dsp:end mxOutputCompressorDef

~mxOutputLimiterDef = {
  // dsp:begin mx_output_limiter
  SynthDef(\mx_output_limiter, {
    var bus = \bus.kr(0);
    var lg = { |field, default| ~mxLg.(\limiter, field, default) };
    var sig = ~mxIn.(bus, 2);
    // Portable : la durée est une constante de la SynthDef, prise dans les réglages du modèle (~mxPortableValues).
    var durMs = if(~mxPortable.()) { ~mxPortableValues[\limiterDurMs] ? 10 } { ~mxName.(\limiter, \durMs).ir(10) };
    var dur = (durMs / 1000).min(~mxLimiterDurMaxSeconds);
    // Limiter.dur est fixé à la création ; changer durMs recrée uniquement ce nœud.
    var limited =
      // formula:begin
      Limiter.ar(sig, lg.(\ceilingDb, -1).dbamp, dur)
      // formula:end
    ;
    if((UGen.buildSynthDef.name == \mx_output_limiter) and: { UGen.buildSynthDef.metadata[\mxOfflineResponse] != true }) {
      var delay = (dur * SampleRate.ir).ceil * 2 * SampleDur.ir;
      ~mxMeasuredGain.(DelayN.ar(sig,delay,delay),limited,lg.(\enabled,0))
    };
    ~mxReplaceOut.(bus, sig + ((limited - sig) * lg.(\enabled, 0)));
  });
  // dsp:end mx_output_limiter
};

// SynthDefs de sortie : la base fixe et un insert par variante de compresseur.
~mxOutputDefFactories = { |faust|
  var factories = [
    [\mx_output_reader, { ~mxOutputReaderDef }],
    [\mx_output_limiter, ~mxOutputLimiterDef],
    [\mx_output_compander, {
      // dsp:begin mx_output_compander
      ~mxOutputCompressorDef.(\mx_output_compander, { |sig, threshold, below, above, attack, release, mul, add|
        // formula:begin
        Compander.ar(sig, sig, threshold.dbamp, below, above, attack / 1000, release / 1000, mul, add)
        // formula:end
      })
      // dsp:end mx_output_compander
    }],
    // Équivalent de CompanderD.ar (Compander.sc : DelayN.ar(in, clampTime, clampTime) en entrée de traitement,
    // signal direct en contrôle) mais avec un maxdelaytime fixe (~mxCompanderDMaxDelay) : une attaque
    // modifiée après la création du Synth reste valide.
    [\mx_output_companderD, {
      // dsp:begin mx_output_companderD
      ~mxOutputCompressorDef.(\mx_output_companderD, { |sig, threshold, below, above, attack, release, mul, add|
        // formula:begin
        Compander.ar(DelayN.ar(sig, ~mxCompanderDMaxDelay, (attack / 1000).min(~mxCompanderDMaxDelay)), sig,
          threshold.dbamp, below, above, attack / 1000, release / 1000).madd(mul, add)
        // formula:end
      })
      // dsp:end mx_output_companderD
    }]
  ];
  if(faust) {
    factories = factories ++ [[\mx_output_faustRMS, {
      // dsp:begin mx_output_faustRMS
      ~mxOutputCompressorDef.(\mx_output_faustRMS, { |sig, threshold, below, above, attack, release, mul, add|
        // formula:begin
        \MixetteFaustRMS.asClass.ar(sig[0], sig[1], threshold, below, above, attack, release) * mul + add
        // formula:end
      })
      // dsp:end mx_output_faustRMS
    }]];
  };
  factories ++ ~mxOutputChainStages.collect { |stage|
    [~mxOutputStageDefs[stage], { ~mxOutputDef.(~mxOutputStageDefs[stage], stage) }]
  }
};

~mxBuildOutputDefs = { |faust| ~mxOutputDefFactories.(faust).collect { |entry| entry[1].value } };

~mxOutputFactoriesFor = { |faust, names|
  ~mxFactoriesFor.(~mxOutputDefFactories.(faust), names, "de sortie")
};

// Écrivain matériel unique ; la chaîne de traitement est calculée sur son bus fixe avant lui.
// dsp:begin mx_output_writer
~mxOutputWriterDef = SynthDef(\mx_output_writer, { |in, out, meterId=0, level=1|
  var sig = In.ar(in, 2);
  if(UGen.buildSynthDef.metadata[\mxOfflineResponse] != true) {
    SendPeakRMS.kr(sig[0], 10, 0.25, '/mx/output-meter', meterId);
    SendPeakRMS.kr(sig[1], 10, 0.25, '/mx/output-meter', meterId + 1);
    (sig * level).do { |channel,i| SendPeakRMS.kr(channel,10,0.25,'/mx/lane-meter',i) };
  };
  Out.ar(out, sig * level);
});
// dsp:end mx_output_writer

// === BANCS DE MESURE (bus privés uniquement, sauf \mx_lab_monitor) ===
~mxBenchDefFactories = {
  [
    // Signal de mesure du compresseur multibande ; jamais relié à Master ou Cue.
    [\mx_bench_dynamics_source, { SynthDef(\mx_bench_dynamics_source, { |out|
      var mono = Mix(SinOsc.ar([100, 1000, 8000], 0, 0.25));
      Out.ar(out, [mono, mono]);
    }) }],
    [\mx_bench_dynamics_meter, { SynthDef(\mx_bench_dynamics_meter, { |in, caseId=0|
      var stereo = In.ar(in, 2);
      var monoRms = ((stereo[0].squared + stereo[1].squared) * 0.5).sqrt;
      SendPeakRMS.kr(monoRms, 1, 0.25, '/mx/dynamics-bench', caseId);
    }) }],
    [\mx_eqlab_noise, { SynthDef(\mx_eqlab_noise, { |out, amp=0.2|
      Out.ar(out, PinkNoise.ar(amp ! 2));
    }) }],
    // Reproduit l'ancien empilement de multiplicateurs scalaires source + sortie.
    [\mx_eqlab_legacy, { SynthDef(\mx_eqlab_legacy, { |in, out, low=0.5, mid=0.5, high=0.5|
      var sig = In.ar(in, 2);
      var gain = low.lag(0.05).linlin(0, 1, 0.5, 2.0)
        * mid.lag(0.05).linlin(0, 1, 0.5, 2.0)
        * high.lag(0.05).linlin(0, 1, 0.5, 2.0);
      ReplaceOut.ar(out, sig * gain * gain);
    }) }],
    // Plateau grave, cloche médium, plateau aigu, répétés pour source + sortie.
    [\mx_eqlab_threeband, { SynthDef(\mx_eqlab_threeband, { |in, out, low=0.5, mid=0.5, high=0.5|
      var sig = In.ar(in, 2);
      var lowDb = (low.lag(0.05) * 2 - 1) * 12;
      var midDb = (mid.lag(0.05) * 2 - 1) * 12;
      var highDb = (high.lag(0.05) * 2 - 1) * 12;
      2.do {
        sig = BLowShelf.ar(sig, 80, 0.5, lowDb);
        sig = BPeakEQ.ar(sig, 1000, 0.7, midDb);
        sig = BHiShelf.ar(sig, 8000, 0.5, highDb);
      };
      ReplaceOut.ar(out, sig);
    }) }],
    // Seul écrivain matériel direct, réservé au banc EQ démarré explicitement.
    [\mx_lab_monitor, { SynthDef(\mx_lab_monitor, { |in, out|
      ReplaceOut.ar(out, In.ar(in, 2));
    }) }]
  ]
};

~mxBenchFactoriesFor = { |names|
  ~mxFactoriesFor.(~mxBenchDefFactories.(), names, "de banc")
};

// Sonde côté serveur d'un UGen : ajoute un SynthDef puis vérifie son chargement par ~mxSynthDefLoaded
// (source-defs.scd). /d_recv échoue côté scsynth si un UGen (plug-in) n'est pas chargé, sans /fail :
// Server-Architecture (les plug-ins sont chargés par scsynth), Server-Command-Reference (/d_recv, /s_new).
// À appeler depuis une Routine.
~mxProbeSynthDef = { |server, name, graphFunc|
  var found;
  SynthDef(name, graphFunc).add;
  server.sync;
  found = ~mxSynthDefLoaded.(server, name, ~mxSynthDefTimeout);
  server.sendMsg('/d_free', name);
  server.sync;
  found
};

~mxInit = { |server, inputChannels|
  var models, faustLoaded, factories, added = [], allocatedBuses = List.new, expected = List.new;
  var sourcesGroup, benchGroup, outputGroup, masterBus, cueBus, outputs, preparation, actual, dispatched = false;
  if(~mxInitDone == true) { Error("~mxInit déjà exécuté : groupes et bus déjà créés").throw };
  // Contrat de bus : sorties matérielles 0..7 (paires choisies pour Master/Cue), entrées 8..263, premier bus
  // privé 260 (ServerOptions : les entrées suivent les sorties ; numAudioBusChannels les inclut).
  if(server.serverRunning.not) { Error("~mxInit : serveur non démarré").throw };
  if([2,4,6,8].includes(server.options.numOutputBusChannels).not) { Error("~mxInit : nombre de sorties invalide").throw };
  if((server.options.numOutputBusChannels == 2) != ~mxOnly.notNil) { Error("Choix Master ou Cue incompatible").throw };
  if(server.options.firstPrivateBus != (server.options.numInputBusChannels + server.options.numOutputBusChannels)) {
    Error("~mxInit : premier bus privé incohérent : " ++ server.options.firstPrivateBus).throw;
  };
  // Allocateur reconstruit au boot et encore vierge : aucun Bus.audio n'a été alloué avant.
  if(server.audioBusAllocator.top != server.options.firstPrivateBus) {
    Error("~mxInit : allocateur de bus audio non vierge (top=" ++ server.audioBusAllocator.top ++ ")").throw;
  };
  ~mxServer = server;
  // Disponibilité des modèles de compresseur de sortie. Compander et DelayN sont des UGens du
  // jeu standard de scsynth : Compander et CompanderD (construit ici avec un DelayN à délai maximal fixe)
  // sont toujours disponibles. FaustRMS exige la classe sclang ET le chargement effectif du plug-in
  // .scx par scsynth, vérifié par une sonde côté serveur.
  faustLoaded = \MixetteFaustRMS.asClass.notNil and: {
    ~mxProbeSynthDef.(server, \mx_probe_faustRMS, {
      \MixetteFaustRMS.asClass.ar(DC.ar(0), DC.ar(0), -20, 1, 0.25, 10, 100)
    })
  };
  models = (Compander: true, CompanderD: true, FaustRMS: faustLoaded);
  // Seules les définitions de sortie présentes au démarrage sont matérialisées.
  // Les inserts, les bancs et la matrice chargent leurs définitions à la demande.
  factories = ~mxOutputFactoriesFor.(faustLoaded, [\mx_output_reader] ++ ~mxOutputChainStages.collect { |stage| ~mxOutputStageDefs[stage] });
  factories = factories ++ [[~mxOutputWriterDef.name, { ~mxOutputWriterDef }]];
  try {
    added = ~mxLoadDefs.(factories);
    // Ordre d'exécution : sources, bancs, sorties. Préparer les vrais nœuds, sans sonde fictive.
    preparation = server.makeBundle(false, {
      sourcesGroup = Group.head(server.defaultGroup);
      benchGroup = Group.after(sourcesGroup);
      outputGroup = Group.after(benchGroup);
      masterBus = Bus.audio(server, 2); allocatedBuses.add(masterBus);
      cueBus = Bus.audio(server, 2); allocatedBuses.add(cueBus);
      if(masterBus.index != server.options.firstPrivateBus) {
        Error("~mxInit : le premier bus privé devrait être " ++ server.options.firstPrivateBus
          ++ ", obtenu " ++ masterBus.index).throw;
      };
      outputs = IdentityDictionary.new;
      [\master, \cue].do { |name, index|
        var bus = Bus.audio(server, 2);
        var state = (name:name, bus:bus, model:\Compander, limiterDurMs:10, nodes:IdentityDictionary.new);
        allocatedBuses.add(bus);
        state[\reader] = Synth.tail(outputGroup, \mx_output_reader, [
          \in, if(name == \master) { masterBus.index } { cueBus.index }, \out, bus.index]);
        expected.add([state[\reader].nodeID, -1, state[\reader].defName.asSymbol]);
        ~mxOutputChainStages.do { |stage|
          var node = Synth.tail(outputGroup, ~mxOutputStageDefs[stage], [\in,bus.index,\out,bus.index,\meterId,index]);
          state[\nodes][stage] = node;
          expected.add([node.nodeID, -1, node.defName.asSymbol]);
        };
        state[\writer] = Synth.tail(outputGroup, \mx_output_writer, [
          \in,bus.index,\out,if(~mxOnly.notNil) { 0 } { index*2 },\meterId,index*2]);
        expected.add([state[\writer].nodeID, -1, state[\writer].defName.asSymbol]);
        if(~mxOnly.notNil and: { name != ~mxOnly }) { state[\writer].run(false) };
        outputs[name] = state;
      };
    });
    dispatched = true;
    actual = ~mxQueryStageGroup.(outputGroup, preparation).collect { |row| [row[0], row[1], row[2].asSymbol] };
    if(actual != expected.asArray) {
      Error("Chaînes de sortie non confirmées : attendu " ++ expected ++ "; observé " ++ actual).throw;
    };
  } { |error|
    if(dispatched) { server.sendBundle(nil, outputGroup.freeMsg, benchGroup.freeMsg, sourcesGroup.freeMsg) };
    allocatedBuses.do { |bus| bus.free };
    ~mxForgetDefs.(added);
    error.throw;
  };
  // Publier uniquement après confirmation des deux chaînes.
  ~mxInputChannels = inputChannels ?? { server.options.numInputBusChannels };
  ~mxSources = Dictionary.new;
  ~mxModels = models;
  ~mxLaneBuses = Dictionary.new;
  ~mxMatrixNodes = []; ~mxMatrixScratch = [];
  ~mxMatrixRoot = nil; ~mxMatrixPhysical = nil; ~mxMatrixSignature = nil;
  ~mxSourcesGroup = sourcesGroup; ~mxBenchGroup = benchGroup; ~mxOutputGroup = outputGroup;
  ~mxMasterBus = masterBus; ~mxCueBus = cueBus; ~mxOutputs = outputs;
  ~mxInitDone = true;
  true
};

// server.sync avec délai. scsynth exécute ses commandes au rythme des appels audio : s'il n'en reçoit plus (client
// TimoxVasio arrêté), /synced ne vient jamais et server.sync attendrait indéfiniment. ~mxSync lève alors une erreur
// au bout de ~mxSyncTimeout secondes.
~mxSyncTimeout = 30;
~mxSync = { |server|
  var id = UniqueID.next, seconds = ~mxSyncTimeout, cond = Condition(false), answered = false, responder;
  responder = OSCFunc({ answered = true; cond.test = true; cond.signal }, '/synced', server.addr, argTemplate: [id]);
  server.sendMsg('/sync', id);
  SystemClock.sched(seconds, { cond.test = true; cond.signal; nil });
  cond.wait;
  responder.free;
  if(answered.not) { Error("scsynth ne répond pas (aucune réponse /sync en " ++ seconds ++ " s)").throw };
};

// Une seule bibliothèque de SynthDefs vivantes, indexée par son nom immuable (révision et largeur).
// Les entrées ajoutées à cette transaction sont retirées si les vrais nœuds ne sont pas confirmés.
~mxForgetDefs = { |names|
  names.do { |name|
    SynthDescLib.global.removeAt(name);
    ~mxServer.sendMsg('/d_free', name);
  }
};
~mxLoadDefs = { |factories|
  var added = List.new;
  try {
    factories.do { |entry|
      var name = entry[0].asSymbol;
      if(SynthDescLib.global.at(name).isNil) {
        var def = entry[1].value;
        if(def.name.asSymbol != name) { Error("SynthDef inattendue : " ++ name).throw };
        added.add(name);
        def.add;
      };
    };
    if(added.notEmpty) { ~mxSync.(~mxServer) };
  } { |error|
    ~mxForgetDefs.(added);
    error.throw;
  };
  added.asArray
};

// Les chaînes de traitement sont des groupes plats. Le numéro de groupe corrèle la réponse.
~mxQueryStageGroup = { |group, preparationBundle, flat=true|
  var server = ~mxServer, condition = Condition(false), tree, responder;
  var cursor = 4, readNode;
  responder = OSCFunc({ |message|
    tree = message;
    condition.test = true;
    condition.signal;
  }, '/g_queryTree.reply', server.addr, argTemplate: [0, group.nodeID]).oneShot;
  server.sendBundle(nil, *((preparationBundle ?? { [] }) ++ [['/g_queryTree', group.nodeID, 0]]));
  SystemClock.sched(~mxSynthDefTimeout, {
    condition.test = true;
    condition.signal;
    nil
  });
  condition.wait;
  responder.free;
  if(tree.isNil) { Error("Aucune réponse scsynth pour le groupe " ++ group.nodeID).throw };
  readNode = {
    var id = tree[cursor], size = tree[cursor+1], name;
    cursor = cursor + 2;
    if(size < 0) { name = tree[cursor]; cursor = cursor + 1 } {
      if(flat) { Error("Groupe de traitement non plat : " ++ group.nodeID).throw };
      size.do { readNode.value }
    };
    [id,size,name]
  };
  Array.fill(tree[3],readNode)
};

~mxProcessingModelSnapshot = { |sourceIds, includeOutputs|
  var rows = List.new, append, outputTree;
  append = { |id, nodes, tree, stages|
    stages.do { |stage|
      var node = nodes[stage], entry;
      if(node.notNil) {
        entry = tree.detect { |row| row[0] == node.nodeID };
        if(entry.notNil) { rows.add([id.asString, stage.asString, entry[2].asString]) };
      };
    };
  };
  sourceIds.do { |id|
    var source = ~mxSource.(id);
    append.(id, source[\nodes], ~mxQueryStageGroup.(source[\group]), [\hp, \lp]);
  };
  if(includeOutputs) {
    outputTree = ~mxQueryStageGroup.(~mxOutputGroup);
    [\master, \cue].do { |id|
      append.(id, ~mxOutputs[id][\nodes], outputTree, [\compressor, \limiter]);
    };
  };
  rows.asArray.asCompileString
};

// Une réponse /n_set par synthé. Seuls les contrôles de câblage sont demandés.
~mxSignalPorts = { |rows, writerChannel|
  var server = ~mxServer, condition = Condition(false), responders = List.new, pending = rows.size;
  var messages = rows.collect { |row|
    var stage = row[1].asSymbol;
    var outputStage = ~mxOutputStageDefs.includesKey(stage) and: { row[2].asString.beginsWith("mx_output_") };
    var names = if(outputStage) { [\in,\out] } { switch(stage,
      \mix, { [\bus, \out, \cueOut] },
      \reader, { [\in, \out] },
      \writer, { [\in, \out] },
      \laneSplit, { [\bus, \low, \high] },
      \laneSum, { [\left, \right, \bus] },
      \laneTap, { [\bus,\left] },
      \laneSelect, { [\bus,\left] },
      \vst, { [\inBus, \outBus] },
      \vstReturn, { [\wetBus, \bus] },
      { [\bus] }) };
    responders.add(OSCFunc({ |reply|
      var pairs = reply.drop(2).clump(2);
      if(row[4].isNil and: { pairs.collect { |pair| pair[0].asSymbol } == names }) {
        var values = pairs.collect { |pair| if(pair[1].isNumber) { pair[1].asInteger } { -1 } };
        row[3] = if(stage == \input) { -1 } { values[0] };
        row[4] = if(outputStage) { [values[1]] } { switch(stage,
          \mix, { [values[1], values[2]] },
          \laneSplit, { [values[1], values[2]] },
          \laneTap, { [values[1]] },
          \laneSelect, { row[6] = values[1]; [values[0]] },
          \laneSum, { row[6] = values[1]; [values[2]] },
          \reader, { [values[1]] },
          \writer, { writerChannel.value(values[1] + 1); [] },
          \vst, { [values[1]] },
          \vstReturn, { row[6] = values[1]; [values[1]] },
          { [values[0]] }) };
        pending = pending - 1;
        if(pending == 0) { condition.test = true; condition.signal };
      };
    }, '/n_set', server.addr, argTemplate: [row[0]]));
    ['/s_get', row[0]] ++ names
  };
  if(pending > 0) {
    protect {
      server.sendBundle(nil, *messages);
      SystemClock.sched(~mxSynthDefTimeout, { condition.test = true; condition.signal; nil });
      condition.wait;
    } { responders.do(_.free) };
    if(pending > 0) { Error("Bus de traitement non confirmés par scsynth").throw };
  };
};

// Ordre physique et contrôles de câblage relus dans scsynth.
~mxSignalLane = { |id, output|
  var beatProbe = (~mxBeat ? ()) [\node];
  var state, group, nodes, bus, rows, sum, channel, other, otherOutputNodes = [];
  if(output) {
    state = ~mxOutputs[id.asSymbol];
    group = ~mxOutputGroup;
    nodes = state[\nodes].copy.put(\reader,state[\reader]).put(\writer, state[\writer]);
    other = ~mxOutputs[if(id.asSymbol == \master) { \cue } { \master }];
    otherOutputNodes = other[\nodes].values.asArray.add(other[\reader]).add(other[\writer]).collect(_.nodeID);
    if(other[\laneProgram].notNil) { otherOutputNodes = otherOutputNodes ++ other[\laneProgram][\nodes].collect(_.nodeID).asArray };
    sum = if(id.asSymbol == \master) { ~mxMasterBus.index } { ~mxCueBus.index };
  } {
    state = ~mxSource.(id);
    group = state[\group];
    nodes = state[\nodes];
    sum = -1;
    channel = state[\inputChannels].first;
  };
  bus = state[\bus];
  rows = List.new;
  ~mxQueryStageGroup.(group).do { |entry|
    var stage = nodes.keys.detect { |key| nodes[key].nodeID == entry[0] };
    var laneNode = if(state[\laneProgram].notNil) { state[\laneProgram][\info][entry[0]] };
    var vst;
    if(output.not and: { stage.isNil and: { ~mxVstNodeInfo.notNil } }) {
      vst = ~mxVstNodeInfo.(id, entry[0])
    };
    case { vst.notNil } {
      rows.add([entry[0], vst[0], entry[2].asString, -1, nil, vst[1], -1])
    } { laneNode.notNil } {
      rows.add([entry[0],laneNode[\kind].asString,entry[2].asString,-1,nil,nil,-1]);
    } { (~mxLaneSpectrumTargets ? ()) [entry[0]].notNil or: {
      beatProbe.notNil and: { beatProbe.nodeID == entry[0] }
    } } {
      // Les sondes de spectre et de tempo lisent le bus sans l'écrire.
    } { stage.notNil } {
      if([\input, \smoothing, \inputCompressor, \inputGain, \eq, \hp, \lp, \pitch, \dyn, \mix, \reader, \infraHpf, \sideHpf, \clipper, \compressor, \limiter, \writer].includes(stage).not) {
        Error("Ports audio non décrits pour l’étage " ++ stage).throw
      };
      rows.add([entry[0], stage.asString, entry[2].asString, -1, nil])
    } { true } {
      if(otherOutputNodes.includes(entry[0]).not) { Error("Nœud audio non identifié : " ++ entry[0]).throw };
    };
  };
  ~mxSignalPorts.(rows, { |firstChannel| channel = firstChannel });
  if(output and: { channel.isNil }) { Error("Écrivain de sortie absent dans scsynth").throw };
  [group.nodeID, bus.index, bus.numChannels, sum, channel, rows.asArray].asCompileString
};

// === SOURCES ===

// Couloir vide : un étage facultatif de source est absent de scsynth quand `inserted` vaut 0. Un étage sans
// ce champ (appel ancien) est présent. Le passe-haut et le passe-bas gardent leur règle : présents si 1.
~mxSourceOptional = [\smoothing, \inputCompressor, \eq, \hp, \lp, \pitch, \dyn];
~mxStagePresent = { |proc, stage|
  var values = proc[if(stage == \dyn) { \bandCompressor } { stage }] ? ();
  if([\hp, \lp].includes(stage)) { values[\inserted] == 1 } { values[\inserted] != 0 }
};
~mxSource = { |id|
  var source = ~mxSources[id];
  if(source.isNil) { Error("Source inconnue : " ++ id).throw };
  if(source[\pending] == true) { Error("Source en cours de création : " ++ id).throw };
  source
};

~mxNodeIds = { |id|
  var source = ~mxSource.(id);
  source[\order].collect { |key| source[\nodes][key] }.select(_.notNil).collect(_.nodeID)
};

// Valeurs d'un étage de `proc` ; un étage absent est une erreur.
~mxStageValues = { |proc, stage|
  var values = proc[stage];
  if(values.isNil) { Error("Champ manquant : " ++ stage).throw };
  values
};

// EQ neutre : valeurs exactes (aucun seuil), voir l'en-tête.
~mxEqKind = { |values|
  var neutral = [\low, \mid, \high].every { |key| values[key] == 0.5 }
    and: { [\lowMul, \midMul, \highMul].every { |key| values[key] == 1 }
      and: { [\lowAdd, \midAdd, \highAdd].every { |key| values[key] == 0 }
        and: { [\lowMute, \midMute, \highMute, \lowSolo, \midSolo, \highSolo].every { |key| values[key] != 1 }
          and: { ~mxEqExtraBands.every { |band| values[(band ++ "Enabled").asSymbol] != 1 } } } } };
  if(neutral) { \eqdirect } { \eq }
};

~mxHpKind = { |values|
  var model = values[\model];
  if(~mxHpModels.includes(model).not) { Error("Modèle de passe-haut inconnu : " ++ model).throw };
  ("hp" ++ model).asSymbol
};

~mxLpKind = { |values|
  var model = values[\model];
  if(~mxLpModels.includes(model).not) { Error("Modèle de passe-bas inconnu : " ++ model).throw };
  ("lp" ++ model).asSymbol
};

~mxBandGroups = [\low, \mid, \high, \crossover];

// Nom de la SynthDef du nœud `key` de la source.
~mxNodeDef = { |source, key| ~mxDefName.(source[\kinds][key], source[\width]) };

// Création d'une source. Les vrais nœuds sont confirmés en pause. `old` (source à remplacer, ou nil) : le fondu
// de sortie de l'ancienne chaîne et le démarrage de la nouvelle partent dans le MÊME bundle.
~mxCreateSource = { |id, meterId, inputChannels, width, proc, old, sides, file|
  var server = ~mxServer;
  var source, group, bus, keyBus, nodes, kinds, args, bands, channels, cue, order, active, preparation, actual, expected;
  var added = [], dispatched = false, confirmed = false, switchSent = false;
  var ramp = ~mxRemoveRamp.(server);
  if(old.isNil and: { ~mxSources[id].notNil }) {
    if(~mxSources[id][\pending] == true) { Error("Source en cours de création : " ++ id).throw };
    Error("Source déjà présente : " ++ id).throw;
  };
  if(width.isInteger.not or: { width < 1 } or: { width > 256 }) { Error("Largeur invalide : " ++ width).throw };
  // Les anciens appels sclang acceptent encore le premier canal d'un bloc contigu.
  channels = if(inputChannels.isInteger) { inputChannels + (0..(width-1)) } { inputChannels };
  // Source fichier : aucune entrée TimoxVasio, la lecture du fichier remplace SoundIn.
  if(file.notNil) { channels = [] } {
  if(channels.isArray.not or: { channels.size != width }
    or: { channels.any { |n| n.isInteger.not or: { n < 1 or: { n > ~mxInputChannels } } } }
    or: { channels.asSet.size != width }) {
    Error("Entrées invalides, répétées ou au-delà des " ++ ~mxInputChannels ++ " entrées : " ++ channels).throw;
  };
  };
  sides = sides ?? { Array.fill(width, { |i| if(i.even and: { i == (width-1) }) { 0 } { if(i.even) { -1 } { 1 } } }) };
  if(sides.size != width or: { sides.any { |side| [-1, 0, 1].includes(side).not } }) {
    Error("Affectation gauche/droite invalide").throw;
  };
  // Réservation avant toute attente (server.sync) : aucune autre commande ne peut prendre cet id.
  ~mxSources[id] = (id: id, pending: true);
  try {
    // Valide toutes les valeurs avant de créer le moindre nœud.
    kinds = (input: \in, smoothing: \smoothing, inputCompressor: \inputCompressor, inputGain: \inputGain, eq: ~mxEqKind.(~mxStageValues.(proc, \eq)), hp: ~mxHpKind.(~mxStageValues.(proc, \hp)),
      lp: ~mxLpKind.(~mxStageValues.(proc, \lp)), pitch: \pitch, dyn: \dyn, mix: \mix);
    bands = ~mxStageValues.(proc, \bandCompressor);
    order = [\input, \smoothing, \inputCompressor, \inputGain, \eq, \hp, \lp, \pitch, \dyn, \mix];
    active = order.select { |key| ~mxSourceOptional.includes(key).not or: { ~mxStagePresent.(proc, key) } };
    added = ~mxLoadDefs.(~mxSourceFactoriesFor.(width,
      active.reject { |key| file.notNil and: { key == \input } }.collect { |key| kinds[key] }));
    if(old.notNil and: { old[\viz].notNil }) { ~mxVizEnsure.(server, width) };
    if(file.notNil) {
      cue = ~mxLaneFileCue.(file[\path], width);
      added = added ++ cue[\added];
      kinds[\input] = ("laneFile" ++ cue[\channels]).asSymbol;
    };
    args = (
      input: if(file.notNil) {
        [\buf, cue[\buffer].bufnum, \playing, file[\playing].binaryValue, \loop, file[\loop].binaryValue, \replace, 1, \level, 1]
      } { ~mxForDef.(~mxDefName.(\in, width), ~mxControls.(proc[\input].reject { |v, k| [\gain, \dcBlock].includes(k) }), true) },
      inputGain: ~mxForDef.(~mxDefName.(\inputGain, width), ~mxControls.(proc[\input].select { |v, k| [\gain, \dcBlock, \controlLag].includes(k) }), true),
      smoothing: if(active.includes(\smoothing)) { ~mxForDef.(~mxDefName.(\smoothing, width), ~mxControls.(proc[\smoothing] ? ()), true) } { [] },
      inputCompressor: if(active.includes(\inputCompressor)) { ~mxForDef.(~mxDefName.(\inputCompressor, width), ~mxControls.(~mxStageValues.(proc, \inputCompressor)), true) } { [] },
      eq: if(active.includes(\eq) and: { kinds[\eq] == \eq }) { ~mxForDef.(~mxDefName.(\eq, width), ~mxControls.(proc[\eq]), true) } { [] },
      hp: if(active.includes(\hp)) { ~mxForDef.(~mxDefName.(kinds[\hp], width), ~mxControls.(proc[\hp]), false) } { [] },
      lp: if(active.includes(\lp)) { ~mxForDef.(~mxDefName.(kinds[\lp], width), ~mxControls.(proc[\lp]), false) } { [] },
      pitch: if(active.includes(\pitch)) { ~mxForDef.(~mxDefName.(\pitch, width), ~mxControls.(~mxStageValues.(proc, \pitch)), true) } { [] },
      dyn: if(active.includes(\dyn)) { ~mxForDef.(~mxDefName.(\dyn, width), ~mxBandGroups.collect { |g|
        ~mxControls.(~mxStageValues.(bands, g)) }.flatten, true) } { [] },
      mix: ~mxForDef.(~mxDefName.(\mix, width), ~mxControls.(~mxStageValues.(proc, \mix)), true)
    );

    bus = Bus.audio(server, width);
    keyBus = Bus.audio(server, 1);
    nodes = IdentityDictionary.new;
    // Les vrais nœuds sont préparés et suspendus dans le bundle de la requête de groupe.
    // Server.makeBundle(false) ne transmet pas les messages ; ~mxQueryStageGroup est l'unique envoi.
    preparation = server.makeBundle(false, {
      // Guides/Order-of-execution : la nouvelle chaîne reste dans le groupe des sources (avant les sorties), juste après l'ancienne.
      group = if(old.notNil) { Group.after(old[\group]) } { Group.tail(~mxSourcesGroup) };
      nodes[\input] = Synth.tail(group, ~mxDefName.(kinds[\input], width), [\bus, bus.index] ++ channels.collect { |n, i| [("inputChannel" ++ i).asSymbol, n-1] }.flat ++ args[\input]);
      // Seuls les étages présents sont créés : une source neuve n'a que la lecture, le gain d'entrée et le mix.
      [\smoothing, \inputCompressor, \inputGain].do { |stage|
        if(active.includes(stage)) {
          nodes[stage] = Synth.tail(group, ~mxDefName.(stage, width), [\bus, bus.index] ++ args[stage]
            ++ if(stage == \inputGain) { [\meterId, meterId] } { [] });
        };
      };
      if(active.includes(\eq)) { nodes[\eq] = Synth.tail(group, ~mxDefName.(kinds[\eq], width), [\bus, bus.index] ++ args[\eq]) };
      if(active.includes(\hp)) { nodes[\hp] = Synth.tail(group, ~mxDefName.(kinds[\hp], width), [\bus, bus.index] ++ args[\hp]) };
      if(active.includes(\lp)) { nodes[\lp] = Synth.tail(group, ~mxDefName.(kinds[\lp], width), [\bus, bus.index] ++ args[\lp]) };
      if(active.includes(\pitch)) { nodes[\pitch] = Synth.tail(group, ~mxDefName.(\pitch, width), [\bus, bus.index] ++ args[\pitch]) };
      if(active.includes(\dyn)) { nodes[\dyn] = Synth.tail(group, ~mxDefName.(\dyn, width), [\bus, bus.index] ++ args[\dyn]) };
      nodes[\mix] = Synth.tail(group, ~mxDefName.(\mix, width), [\bus, bus.index, \keyOut, keyBus.index,
        \out, ~mxMasterBus.index, \cueOut, ~mxCueBus.index] ++ args[\mix]
        ++ if(width > 1) { sides.collect { |side,i| [("pairSide" ++ i).asSymbol, side] }.flat } { [] }
        ++ [\fadeSeconds, ramp]);
      group.run(false);
    });
    expected = active.collect { |key| [nodes[key].nodeID, -1, nodes[key].defName.asSymbol] };
    dispatched = true;
    actual = ~mxQueryStageGroup.(group, preparation).collect { |row| [row[0], row[1], row[2].asSymbol] };
    if(actual != expected) { Error("Chaîne de source non confirmée : " ++ id ++ "; attendu " ++ expected ++ "; observé " ++ actual).throw };
    confirmed = true;
    // Le candidat n'a exécuté aucun bloc. Les deux VarLag démarrent ensemble, comme précédemment.
    switchSent = true;
    server.makeBundle(nil, {
      if(old.notNil) {
        old[\nodes][\mix].set(\fadeSeconds, ramp, \fadeGate, 0);
        old[\nodes][\inputGain].set(\meterId, -1);
      };
      group.run(true);
    });

    source = (id: id, meterId: meterId, inputChannels: channels, width: width,
      group: group, bus: bus, keyBus: keyBus, nodes: nodes, kinds: kinds,
      file: file !? { (path: file[\path], buffer: cue[\buffer]) },
      order: order,
      pitchWindow: proc[\pitch][\windowSize]);
    ~mxSync.(server);
    if(old.notNil) {
      if(old[\viz].notNil) { ~mxVizAttach.(source, old.removeAt(\viz)) };
      ~mxScheduleFree.(old);
    };
    ~mxSources[id] = source;
  } { |error|
    // Échec après réservation : libère l'id et ce qui a déjà été alloué.
    if(dispatched) { group.free };
    if(confirmed.not) { ~mxForgetDefs.(added) };
    if(bus.notNil) { bus.free };
    if(keyBus.notNil) { keyBus.free };
    if(cue.notNil) { ~mxLaneFileRelease.([cue[\buffer]]) };
    if(old.notNil) {
      if(switchSent) {
        old[\nodes][\mix].set(\fadeGate, 1);
        old[\nodes][\inputGain].set(\meterId, old[\meterId]);
      };
      ~mxSources[id] = old;
    } { ~mxSources.removeAt(id) };
    error.throw;
  };
  ~mxNodeIds.(id)
};

~mxAddSource = { |id, meterId, inputChannels, width, proc, sides, file|
  ~mxCreateSource.(id, meterId, inputChannels, width, proc, nil, sides, file)
};

// Déplacement ou remplacement : la création commune valide le routage et réserve l'identifiant
// avant de construire les SynthDefs. Un seul bundle fait descendre l'ancienne chaîne et monter la nouvelle confirmée.
~mxReplaceSource = { |id, meterId, inputChannels, width, proc, sides, file|
  ~mxCreateSource.(id, meterId, inputChannels, width, proc, ~mxSource.(id), sides, file)
};

// Libération différée du groupe et du bus d'une source dont le fondu de sortie est lancé.
~mxScheduleFree = { |source|
  SystemClock.sched(~mxRemoveRamp.(~mxServer) + ~mxFadeMargin.(~mxServer), {
    source[\group].free;
    ~mxLaneForget.(source[\laneProgram]);
    source[\bus].free;
    source[\keyBus].free;
    if(source[\file].notNil) { ~mxLaneFileRelease.([source[\file][\buffer]]) };
    nil
  });
};

~mxSidechain = { |id, key|
  var node = ~mxSource.(id)[\nodes][\inputCompressor];
  if(node.notNil) {
    node.set(\keyBus, if(key.isNil) { 0 } { ~mxSource.(key)[\keyBus].index });
  };
  true
};

// Retrait : fondu à zéro (étage \mix), puis libération différée du groupe et du bus (voir l'en-tête).
~mxRemoveSource = { |id|
  var source = ~mxSource.(id);
  ~mxVizClear.(source);
  source[\nodes][\mix].set(\fadeSeconds, ~mxRemoveRamp.(~mxServer), \fadeGate, 0);
  // Un seul vumètre par identifiant.
  source[\nodes][\inputGain].set(\meterId, -1);
  ~mxSources.removeAt(id);
  ~mxScheduleFree.(source);
  true
};

// Prépare un Synth muet à sa position réelle avant de toucher à l'étage en service.
~mxInstallStage = { |old, predecessor, defName, args|
  var target = old ?? { predecessor };
  var action = if(old.isNil) { \addAfter } { \addBefore };
  var server = target.server, group = target.group;
  var candidate = Synth.basicNew(defName, server);
  var stageMatches, nodes, switchSent = false, candidateMayExist = true;
  stageMatches = { |tree|
    var index = tree.detectIndex { |item| item[0] == candidate.nodeID };
    var neighbor = if(old.isNil) { -1 } { 1 };
    index.notNil and: { tree[index][1] == -1 and: { tree[index][2].asSymbol == defName.asSymbol } }
      and: { tree.at(index + neighbor).tryPerform(\at, 0) == target.nodeID }
  };
  try {
    nodes = ~mxQueryStageGroup.(group, [candidate.newMsg(target, args, action), candidate.runMsg(false)]);
    candidateMayExist = nodes.any { |item| item[0] == candidate.nodeID };
    if(stageMatches.(nodes).not) {
      Error("Installation non confirmée par scsynth : " ++ defName).throw;
    };
    // Le serveur applique les deux commandes dans le même bloc. Le nouvel étage a son propre état DSP.
    // On garde l'ancien en pause jusqu'à confirmation du bundle pour pouvoir le réactiver en cas d'échec.
    switchSent = true;
    nodes = ~mxQueryStageGroup.(group, [candidate.runMsg] ++ if(old.notNil) { [old.runMsg(false)] } { [] });
    if(stageMatches.(nodes).not) {
      Error("Basculement non confirmé par scsynth : " ++ defName).throw;
    };
    if(old.notNil) { old.free };
  } { |error|
    var recovery = if(switchSent and: { old.notNil }) { [old.runMsg] } { [] };
    // En l'absence de réponse, le candidat a pu être créé. Le retirer par son ID ne touche pas à l'ancien.
    if(candidateMayExist) { recovery = recovery.add(candidate.freeMsg) };
    if(recovery.notEmpty) { server.sendBundle(nil, *recovery) };
    error.throw;
  };
  candidate
};

// Une variante fixe utilise la même bibliothèque que les étapes insérées.
~mxApplyVariant = { |state, stage, baseName, desiredName, controls, factory, variables|
  var old = state[\nodes][stage], args, added = [];
  var extra = if(variables.isNil) { [] } { variables.asKeyValuePairs };
  if(old.isNil) { Error("Aucun noeud insere pour " ++ stage).throw };
  if(old.defName.asSymbol != desiredName) {
    args = [\bus, state[\bus].index] ++ ~mxForDef.(baseName, ~mxControls.(controls), false);
    try {
      if(factory.notNil) { added = ~mxLoadDefs.([[desiredName, factory]]) };
      state[\nodes][stage] = ~mxInstallStage.(old, nil, desiredName, args ++ extra);
    } { |error|
      ~mxForgetDefs.(added);
      error.throw;
    };
  } {
    if(extra.notEmpty) { old.set(*extra) };
  };
};

~mxResetMoog = { |id|
  var source = ~mxSource.(id);
  if(source[\kinds][\lp] != \lpMoogFF) { Error("Le passe-bas de " ++ id ++ " n'est pas MoogFF").throw };
  if(source[\nodes][\lp].isNil) { Error("Le passe-bas MoogFF de " ++ id ++ " est retiré du graphe").throw };
  source[\nodes][\lp].set(\reset, 1);
  true
};

// === SOURCES : opérations du plan de couloir (lot 2b du modèle couloir) ===
// Le plan de couloir (src/sc/lane-plan.js) décide des nœuds fixes de la source, de leur SynthDef et de leur
// ordre ; ces fonctions appliquent les opérations calculées par planDiff, ou une mise en conformité absolue
// (\ensure, \keep) après une construction ou pour un rétablissement. Clés : celles de source[\nodes].
// \input (lecture des entrées) et \mix ne sont recréés qu'avec la source (~mxCreateSource).

// Arguments de réglage d'un nœud fixe pour la SynthDef `kind`. EQ direct : aucun contrôle.
~mxSourceStageArgs = { |source, key, kind, controls, live = false|
  if(kind == \eqdirect) { [] } {
    ~mxForDef.(~mxDefName.(kind, source[\width]), ~mxControls.(controls), [\hp, \lp].includes(key).not, live)
  }
};

// Installe (création après `predecessor`, ou remplacement en place) le nœud `key` avec la SynthDef `kind`.
~mxSourceInstall = { |source, key, kind, controls, predecessor|
  var extra = if(key == \inputGain) { [\meterId, source[\meterId]] } { [] }, added = [];
  if([\input, \mix].includes(key)) { Error("Le nœud " ++ key ++ " n'est recréé qu'avec la source").throw };
  try {
    added = ~mxLoadDefs.(~mxSourceFactoriesFor.(source[\width], [kind]));
    source[\nodes][key] = ~mxInstallStage.(source[\nodes][key], predecessor, ~mxDefName.(kind, source[\width]),
      [\bus, source[\bus].index] ++ ~mxSourceStageArgs.(source, key, kind, controls) ++ extra);
  } { |error|
    ~mxForgetDefs.(added);
    error.throw;
  };
  source[\kinds][key] = kind;
  // PitchShift alloue son tampon à la création : windowSize n'est lu qu'à l'installation.
  if(key == \pitch) { source[\pitchWindow] = controls[\windowSize] };
};

~mxSourceApply = { |id, ops, order|
  var source = ~mxSource.(id), nodes = source[\nodes];
  var nodeOf = { |key|
    var node = nodes[key];
    if(node.isNil) { Error("Nœud absent de " ++ id ++ " : " ++ key).throw };
    node
  };
  var anchorOf = { |key| if(key.isNil) { nil } { nodeOf.(key) } };
  var set = { |key, controls|
    var args = ~mxSourceStageArgs.(source, key, source[\kinds][key], controls, key == \pitch);
    if(args.notEmpty) { nodeOf.(key).set(*args) };
  };
  var actual, expected;
  ops.do { |op|
    var key = op[\key];
    // Source fichier : la prise est le lecteur de fichier, réglé par ~mxSourceFileSet, pas par le plan d'entrée.
    if(key == \input and: { source[\file].notNil }) { nodeOf.(key) } {
    switch(op[\op],
      \set, { set.(key, op[\controls]) },
      \replace, { nodeOf.(key); ~mxSourceInstall.(source, key, op[\def], op[\controls], nil) },
      \create, {
        if(nodes[key].notNil) { Error("Nœud déjà présent dans " ++ id ++ " : " ++ key).throw };
        ~mxSourceInstall.(source, key, op[\def], op[\controls], anchorOf.(op[\after]));
      },
      \free, { nodeOf.(key).free; nodes.removeAt(key) },
      \move, {
        var anchor = anchorOf.(op[\after]), node = nodeOf.(key);
        if(anchor.isNil) { ~mxServer.sendMsg('/g_head', source[\group].nodeID, node.nodeID) } {
          ~mxServer.sendMsg('/n_after', node.nodeID, anchor.nodeID)
        };
      },
      \ensure, {
        case
        { nodes[key].isNil } { ~mxSourceInstall.(source, key, op[\def], op[\controls], anchorOf.(op[\after])) }
        { source[\kinds][key] != op[\def]
          or: { key == \pitch and: { op[\controls][\windowSize] != source[\pitchWindow] } } } {
          ~mxSourceInstall.(source, key, op[\def], op[\controls], nil)
        }
        { set.(key, op[\controls]) };
      },
      \keep, {
        nodes.keys.copy.do { |k|
          if(~mxSourceOptional.includes(k) and: { op[\keys].includes(k).not }) {
            nodes[k].free; nodes.removeAt(k);
          }
        };
      },
      { Error("Opération de source inconnue : " ++ op[\op]).throw }
    );
    };
  };
  // Les nœuds fixes doivent se suivre dans l'ordre du plan (d'autres nœuds de couloir peuvent s'intercaler).
  // En mise en conformité (\ensure), un ordre différent est rétabli en enchaînant les nœuds.
  expected = order.collect { |key| nodeOf.(key).nodeID };
  actual = ~mxQueryStageGroup.(source[\group], []).collect(_.first).select { |node| expected.includes(node) };
  if(actual != expected and: { ops.any { |op| op[\op] == \ensure } }) {
    actual = ~mxQueryStageGroup.(source[\group], (1..(expected.size-1)).collect { |i|
      ['/n_after', expected[i], expected[i-1]] }).collect(_.first).select { |node| expected.includes(node) };
  };
  if(actual != expected) { Error("Ordre des traitements non confirmé dans scsynth pour " ++ id).throw };
  source[\order] = order;
  true
};

// === SORTIES : étages ===

~mxSetLaneSends = { |id, master, cue|
  var source = ~mxSource.(id), node = source[\nodes][\mix], cond = Condition(false), actual;
  var reply = OSCFunc({ |msg|
    actual = [msg[3],msg[5]]; cond.test = true; cond.signal;
  }, '/n_set', ~mxServer.addr, argTemplate:[node.nodeID,\masterSend,nil,\cueOverride]).oneShot;
  ~mxServer.sendBundle(nil, ['/n_set',node.nodeID,\masterSend,master,\cueOverride,cue],
    ['/s_get',node.nodeID,\masterSend,\cueOverride]);
  SystemClock.sched(~mxSynthDefTimeout, { cond.test = true; cond.signal; nil });
  cond.wait; reply.free;
  if(actual.isNil or: { actual[0] != master } or: { actual[1] != cue }) {
    Error("Envois de source non confirmés dans scsynth").throw
  };
};

~mxSetOutputChannels = { |output, firstChannel|
  var state = ~mxOutputs[output], confirmed;
  if(state.isNil) { Error("Sortie inconnue : " ++ output).throw };
  if([1, 3, 5, 7].includes(firstChannel).not) { Error("Paire de sortie invalide : " ++ firstChannel).throw };
  if(~mxOnly.notNil) { firstChannel = 1 };
  if(firstChannel >= state[\bus].server.options.numOutputBusChannels) { Error("Sortie indisponible").throw };
  state[\writer].set(\out, firstChannel - 1);
  ~mxSignalPorts.([[state[\writer].nodeID, "writer", nil, -1, nil]], { |actual| confirmed = actual });
  if(confirmed != firstChannel) { Error("Paire de sortie non confirmée dans scsynth").throw };
  state[\firstChannel] = firstChannel;
  firstChannel
};

// === SORTIES : opérations du plan de couloir (lot 2c du modèle couloir) ===
// Nœuds fixes d'une sortie : \base (mx_output_base, cinq étages), \compressor et \limiter s'ils sont insérés.
// Les opérations viennent de src/sc/lane-plan.js (planDiff), ou d'une mise en conformité (\ensure, \keep).

// Installe le nœud `key` (création après `predecessor`, ou remplacement en place) avec la SynthDef `defName`.
~mxOutputInstall = { |state, key, defName, controls, predecessor|
  var model, added = [];
  if(key == \compressor) {
    model = ~mxCompressorDefs.findKeyForValue(defName);
    if(model.isNil) { Error("SynthDef de compresseur inconnue : " ++ defName).throw };
    if(~mxModels[model] != true) { Error("Modèle de compresseur indisponible : " ++ model).throw };
  };
  try {
    added = ~mxLoadDefs.(~mxOutputFactoriesFor.(~mxModels[\FaustRMS], [defName]));
    state[\nodes][key] = ~mxInstallStage.(state[\nodes][key], predecessor, defName,
      ~mxForDef.(defName, [\bus,state[\bus].index,\in,state[\bus].index,\out,state[\bus].index,
        \meterId,if(state[\name] == \master) { 0 } { 1 }], false)
        ++ ~mxForDef.(defName, ~mxControls.(controls), true));
  } { |error|
    ~mxForgetDefs.(added);
    error.throw;
  };
  if(key == \compressor) { state[\model] = model };
  if(key == \limiter) { state[\limiterDurMs] = controls[\limiterDurMs] };
};

~mxOutputApply = { |output, ops, order|
  var state = ~mxOutputs[output], nodes, nodeOf, anchorOf, baseDef, set, expected, actual;
  if(state.isNil) { Error("Sortie inconnue : " ++ output).throw };
  nodes = state[\nodes];
  nodeOf = { |key|
    var node = nodes[key];
    if(node.isNil) { Error("Nœud absent de la sortie " ++ output ++ " : " ++ key).throw };
    node
  };
  anchorOf = { |key| if(key.isNil) { state[\reader] } { nodeOf.(key) } };
  // SynthDef de base du nœud (une variante installée garde les contrôles de sa base).
  baseDef = { |key| switch(key,
    \compressor, { ~mxCompressorDefs[state[\model]] },
    \limiter, { \mx_output_limiter }, { ~mxOutputStageDefs[key] }) };
  set = { |key, controls|
    var args = ~mxForDef.(baseDef.(key), ~mxControls.(controls), true, true);
    if(args.notEmpty) { nodeOf.(key).set(*args) };
  };
  ops.do { |op|
    var key = op[\key];
    switch(op[\op],
      \set, { set.(key, op[\controls]) },
      \replace, { nodeOf.(key); ~mxOutputInstall.(state, key, op[\def], op[\controls], nil) },
      \create, {
        if(nodes[key].notNil) { Error("Nœud déjà présent dans la sortie " ++ output ++ " : " ++ key).throw };
        ~mxOutputInstall.(state, key, op[\def], op[\controls], anchorOf.(op[\after]));
      },
      \free, { nodeOf.(key).free; nodes.removeAt(key) },
      \move, { ~mxServer.sendMsg('/n_after', nodeOf.(key).nodeID, anchorOf.(op[\after]).nodeID) },
      \ensure, {
        case
        { nodes[key].isNil } { ~mxOutputInstall.(state, key, op[\def], op[\controls], anchorOf.(op[\after])) }
        { baseDef.(key) != op[\def]
            or: { key == \limiter and: { op[\controls][\limiterDurMs] != state[\limiterDurMs] } } } {
          ~mxOutputInstall.(state, key, op[\def], op[\controls], nil)
        }
        { set.(key, op[\controls]) };
      },
      \keep, {
        nodes.keys.copy.do { |k|
          if(nodes[k].notNil and: { op[\keys].includes(k).not }) { nodes[k].free; nodes.removeAt(k) }
        };
      },
      { Error("Opération de sortie inconnue : " ++ op[\op]).throw }
    );
  };
  // Les nœuds de la sortie doivent se suivre dans l'ordre du plan, avant son écrivain.
  expected = [state[\reader].nodeID] ++ order.collect { |key| nodeOf.(key).nodeID } ++ [state[\writer].nodeID];
  actual = ~mxQueryStageGroup.(~mxOutputGroup, []).collect(_.first).select { |node| expected.includes(node) };
  if(actual != expected) { Error("Ordre des nœuds de sortie non confirmé dans scsynth : " ++ output).throw };
  true
};

// === BANCS DE MESURE : fonctions (SynthDefs : ~mxBenchDefFactories) ===
// Appelées par la file de commandes Node (Routine : .wait et server.sync autorisés). Chaque fonction
// renvoie une chaîne décodée par src/api/routes/benches.js. Les bus des bancs sont alloués par
// l'allocateur à la demande (marge de numAudioBusChannels : src/runtime/server-options.js) et libérés
// à la fin du banc.

// Banc compresseur : signal interne (100 Hz, 1 kHz, 8 kHz) traité par \mx_dyn_2 sur un bus privé par
// cas, mesuré par \mx_bench_dynamics_meter. `cases` : drapeaux de contournement [low, mid, high]
// (0 = bande compressée), dans l'ordre des cas de l'API. Réglages des bandes : défauts de la SynthDef.
// Rien n'atteint Master ni Cue. Retour : « complete|peak,rms|… » ou « partial|… » (cellule vide = cas
// sans mesure reçue), amplitudes linéaires.
~mxCompressorBenchRun = { |seconds, cases|
  var server = ~mxServer, busses = List.new, synths = List.new;
  var results = Array.newClear(cases.size), resp, cleanup, added = [], confirmed = false;
  cleanup = {
    resp !? { resp.free };
    synths.do { |synth| synth.free };
    busses.do { |bus| bus.free };
  };
  try {
    added = ~mxLoadDefs.(~mxBenchFactoriesFor.([\mx_bench_dynamics_source, \mx_bench_dynamics_meter])
      ++ ~mxSourceFactoriesFor.(2, [\dyn]));
    resp = OSCFunc({ |msg|
      var id = msg[2].asInteger;
      if(id >= 0 and: { id < cases.size }) { results[id] = [msg[3], msg[4]] };
    }, '/mx/dynamics-bench', server.addr);
    cases.do { |bypass, i|
      var bus = Bus.audio(server, 2);
      busses.add(bus);
      synths.add(Synth.tail(~mxBenchGroup, \mx_bench_dynamics_source, [\out, bus.index]));
      synths.add(Synth.tail(~mxBenchGroup, ~mxDefName.(\dyn, 2), [\bus, bus.index,
        \lowBypass, bypass[0], \midBypass, bypass[1], \highBypass, bypass[2]]));
      synths.add(Synth.tail(~mxBenchGroup, \mx_bench_dynamics_meter, [\in, bus.index, \caseId, i]));
    };
    if(added.notEmpty) {
      var actual = ~mxQueryStageGroup.(~mxBenchGroup), expected = synths.collect { |node| [node.nodeID, -1, node.defName.asSymbol] };
      actual = actual.select { |row| expected.any { |entry| entry[0] == row[0] } }.collect { |row| [row[0], row[1], row[2].asSymbol] };
      if(actual != expected.asArray) { Error("Chaîne du banc de compression non confirmée").throw };
    };
    confirmed = true;
    seconds.wait;
    cleanup.value;
  } { |error|
    cleanup.value;
    if(confirmed.not) { ~mxForgetDefs.(added) };
    error.throw;
  };
  ([if(results.every(_.notNil)) { "complete" } { "partial" }]
    ++ results.collect { |r| if(r.isNil) { "" } { r[0].asString ++ "," ++ r[1].asString } }).join("|")
};

// Banc EQ : bruit rose traité par \mx_eqlab_legacy ou \mx_eqlab_threeband, puis \mx_lab_monitor qui
// remplace Master (sorties matérielles 0/1) en fin de ~mxOutputGroup, après les écrivains de sortie.
// Retour : « stopped », « running|méthode|low|mid|high » ou « refused|BENCH_RUNNING|BENCH_NOT_RUNNING ».
~mxEqBench = nil;
~mxEqBenchDefs = (legacyStack: \mx_eqlab_legacy, threeBand: \mx_eqlab_threeband);
~mxEqBenchState = {
  var b = ~mxEqBench;
  if(b.isNil) { "stopped" } { ["running", b[\method], b[\low], b[\mid], b[\high]].collect(_.asString).join("|") }
};
~mxEqBenchStart = { |method, low, mid, high|
  var server = ~mxServer, inBus, outBus, noise, processor, monitor, defName = ~mxEqBenchDefs[method];
  var added = [], preparation, actual, expected, candidates = [], monitorMayExist = false;
  if(~mxEqBench.notNil) { "refused|BENCH_RUNNING" } {
    try {
      added = ~mxLoadDefs.(~mxBenchFactoriesFor.([\mx_eqlab_noise, defName, \mx_lab_monitor]));
      inBus = Bus.audio(server, 2);
      outBus = Bus.audio(server, 2);
      preparation = server.makeBundle(false, {
        noise = Synth.tail(~mxBenchGroup, \mx_eqlab_noise, [\out, inBus.index]);
        processor = Synth.tail(~mxBenchGroup, defName,
          [\in, inBus.index, \out, outBus.index, \low, low, \mid, mid, \high, high]);
        noise.run(false);
        processor.run(false);
      });
      expected = [noise, processor].collect { |node| [node.nodeID, -1, node.defName.asSymbol] };
      candidates = [noise, processor];
      actual = ~mxQueryStageGroup.(~mxBenchGroup, preparation)
        .select { |row| expected.any { |entry| entry[0] == row[0] } }
        .collect { |row| [row[0], row[1], row[2].asSymbol] };
      candidates = candidates.select { |node| actual.any { |row| row[0] == node.nodeID } };
      if(actual != expected) { Error("Chaîne du banc EQ non confirmée ; attendu " ++ expected ++ "; observé " ++ actual).throw };
      // Le moniteur ne doit pas remplacer Master avant la confirmation du vrai processeur.
      preparation = server.makeBundle(false, {
        monitor = Synth.tail(~mxOutputGroup, \mx_lab_monitor, [\in, outBus.index, \out, 0]);
        monitor.run(false);
      });
      monitorMayExist = true;
      actual = ~mxQueryStageGroup.(~mxOutputGroup, preparation).collect { |row| [row[0], row[1], row[2].asSymbol] };
      monitorMayExist = actual.any { |row| row[0] == monitor.nodeID };
      if(actual.isEmpty or: { actual.last != [monitor.nodeID, -1, \mx_lab_monitor] }) {
        Error("Moniteur du banc EQ non confirmé ; attendu en fin de groupe " ++ monitor.nodeID ++ "; observé " ++ actual).throw;
      };
      server.makeBundle(nil, { [noise, processor, monitor].do { |node| node.run(true) } });
      ~mxSync.(server);
      ~mxEqBench = (method: method, low: low, mid: mid, high: high,
        noise: noise, processor: processor, monitor: monitor, busses: [inBus, outBus]);
    } { |error|
      if(monitorMayExist) { monitor.free };
      candidates.reverseDo { |node| node.free };
      if(outBus.notNil) { outBus.free };
      if(inBus.notNil) { inBus.free };
      ~mxForgetDefs.(added);
      error.throw;
    };
    ~mxEqBenchState.value
  }
};
~mxEqBenchSet = { |method, low, mid, high|
  var b = ~mxEqBench, added = [];
  if(b.isNil) { "refused|BENCH_NOT_RUNNING" } {
    if(b[\method] != method) {
      try {
        added = ~mxLoadDefs.(~mxBenchFactoriesFor.([~mxEqBenchDefs[method]]));
        b[\processor] = ~mxInstallStage.(b[\processor], nil, ~mxEqBenchDefs[method],
          [\in, b[\busses][0].index, \out, b[\busses][1].index, \low, low, \mid, mid, \high, high]);
      } { |error|
        ~mxForgetDefs.(added);
        error.throw;
      };
    } {
      b[\processor].set(\low, low, \mid, mid, \high, high);
    };
    b[\method] = method; b[\low] = low; b[\mid] = mid; b[\high] = high;
    ~mxEqBenchState.value
  }
};
~mxEqBenchStop = {
  var b = ~mxEqBench;
  if(b.notNil) {
    [b[\monitor], b[\processor], b[\noise]].do { |synth| synth.free };
    b[\busses].do { |bus| bus.free };
    ~mxEqBench = nil;
  };
  "stopped"
};
