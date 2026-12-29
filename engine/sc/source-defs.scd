/*
 * SynthDefs de source par largeur de canaux.
 *
 * Chargé par graph.scd. Les constructeurs sont sélectionnés par nom avant le
 * chargement commun ~mxLoadDefs. ~mxBuildSourceDefs matérialise la banque
 * pour l'introspection et l'export hors serveur (aucun chargement live).
 *
 * Chaque étage lit et réécrit (ReplaceOut) le bus privé de w canaux de la
 * source ; seul \mx_mix_<w> écrit vers les bus stéréo Master et Cue.
 * Familles : in, eq, eqdirect (EQ neutre, sans UGen), hp<Modèle> (HPF, BHiPass, RHPF,
 * BHiPass4), lp<Modèle> (LPF, BLowPass, RLPF, BLowPass4, MoogFF), pitch, dyn, mix.
 *
 * Noms des contrôles (règle unique, voir l'en-tête de graph.scd) : le nom du
 * contrôle est le nom du champ du contrat ; une SynthDef qui porte plusieurs
 * groupes du contrat préfixe le champ par le groupe (<groupe><Champ>) : \dyn (low, mid, high, crossover). Les
 * conversions se font dans les SynthDefs :
 *   EQ 0..1 -> (v * 2 - 1) * rangeDb dB ; fréquence 0..1 -> linexp minHz..maxHz
 *   (RHPF au moins floorHz) ; q -> rq = 1 / q ; thresholdDb -> thresh = dbamp ;
 *   attackMs, releaseMs -> clampTime, relaxTime = ms / 1000 ;
 *   semitones -> pitchRatio = midiratio ; balance 0..1 -> pos = balance * 2 - 1.
 * Chaque étage porte son controlLag (Lag.kr de ses contrôles continus ; 0 =
 * application immédiate). windowSize de PitchShift est un argument fixé à la
 * création (PitchShift.schelp : « cannot be modulated ») : il n'est pas lissé
 * et son changement recrée le Synth (graph.scd).
 * Contrôles de câblage : bus, out, cueOut, inputChannel0…N (indices physiques en base zéro), meterId et
 * retrait de source (fadeGate, fadeSeconds de \mx_mix_<w>, voir graph.scd).
 */

// windowSize maximal de PitchShift (s) : source de vérité côté sclang ; PITCH_WINDOW_MAX_SECONDS
// (schemas.js, repris par server-options.js pour memSize) en dérive la plage du contrat, l'égalité est
// vérifiée par tests/single-source.test.js. La valeur effective du contrôle est bornée à ce maximum.
~mxPitchWindowMaxSeconds = 0.2;

~mxDefName = { |kind, width| ("mx_" ++ kind ++ "_" ++ width).asSymbol };

// Le détecteur lié ne reçoit que les canaux choisis. Le retour recopie les autres à l’identique.
// dsp:begin mxChannelRoute
~mxChannelRoute = { |dry|
  var first = \mxFirst.kr(0), count = \mxCount.kr(256);
  var mask = Array.fill(dry.asArray.size,{ |i| (first <= i) * ((first + count) > i) });
  var select = { |a,b| mask.collect { |on,i| Select.ar(on,[a.asArray[i], b.asArray[i]]) } };
  var input = select.(DC.ar(0) ! mask.size, dry);
  if(mask.size == 1) { [input[0], { |wet| select.(dry,wet)[0] }] } { [input, { |wet| select.(dry,wet) }] }
};

// dsp:end mxChannelRoute

// Nom d'un contrôle : champ seul, ou <groupe><Champ> pour une SynthDef à plusieurs groupes.
~mxName = { |group, field|
  var f = field.asString;
  if(group.isNil) { f.asSymbol } { (group.asString ++ f[0].toUpper ++ f.drop(1)).asSymbol }
};
~mxCtl = { |group, field, default| ~mxName.(group, field).kr(default) };
// Contrôle continu lissé par le controlLag de son groupe (Lag.kr ; lagTime 0 = valeur directe).
~mxLg = { |group, field, default| ~mxCtl.(group, field, default).lag(~mxCtl.(group, \controlLag, 0)) };

// Entrées et sorties de bus d'un étage. Une SynthDef construite avec la métadonnée mxPortable lit l'entrée
// stéréo (SoundIn) et écrit le bus 0 : FaustCollision la traduit pour l'exécutable portable
// (experiments/qt-faust/portable). Le routage entre étages est alors fait par l'exécuteur du portable.
~mxPortable = { UGen.buildSynthDef.metadata[\mxPortable] == true };
// Valeurs du modèle figées dans une SynthDef portable (arguments lus une fois à la création, ex. limiterDurMs).
~mxPortableValues = ~mxPortableValues ? ();
~mxIn = { |bus, w| if(~mxPortable.()) { SoundIn.ar((0..(w - 1))) } { In.ar(bus, w) } };
~mxReplaceOut = { |bus, sig| if(~mxPortable.()) { Out.ar(0, sig) } { ReplaceOut.ar(bus, sig) } };

// Compression liée : un seul signal de contrôle (maximum des valeurs absolues) pour tous les canaux.
// dsp:begin mxLinkedControl
~mxLinkedControl = { |sig, width| if(width > 1) { sig.abs.reduce(\max) } { sig } };
// dsp:end mxLinkedControl

// dsp:begin mxLR4Bands
~mxLR4Bands = { |sig, lowMid, midHigh, controls|
  var pair = { |filter, input, freq, id|
    2.do { |i|
      var key = id ++ (i + 1);
      input = if(controls.isNil) { filter.ar(input, freq) } {
        filter.ar(input, freq, controls.((key ++ "Mul").asSymbol, 1), controls.((key ++ "Add").asSymbol, 0))
      };
    };
    input
  };
  var low = pair.(LPF, sig, lowMid, "lowLp");
  var upper = HPF.ar(HPF.ar(sig, lowMid), lowMid);
  var midInput = if(controls.isNil) { upper } { pair.(HPF, sig, lowMid, "midHp") };
  // Le passe-tout reproduit sur le grave la phase du deuxième raccord.
  [BAllPass.ar(low, midHigh, 2.sqrt), pair.(LPF, midInput, midHigh, "midLp"), pair.(HPF, upper, midHigh, "highHp")]
};
// dsp:end mxLR4Bands

// Coefficients normalisés de SOS.ar (a0, a1, a2, b1, b2) pour un point de l'égaliseur, d'après les formules
// de R. Bristow-Johnson reprises par BPeakEQ, BBandStop, BHiPass, BLowPass, BLowShelf et BHiShelf ; le
// passe-bande garde l'alignement à −3 dB du coupe-bande. shapes = [notch, bandPass, highPass, lowPass,
// lowShelf, highShelf] (exclusifs ; tous à 0 : cloche). Deux sections : la seconde répète un passe-haut ou
// un passe-bas raide (24 dB/oct, Q réparti par racine carrée comme BHiPass4), sinon elle laisse passer.
// dsp:begin mxEqPointCoefs
~mxEqPointCoefs = { |freq, bw, q, gain, shapes, steep|
  var w0 = (2 * pi) * freq.min(SampleRate.ir * 0.45) * SampleDur.ir;
  var c = w0.cos, s = w0.sin;
  var octaves = 0.34657359028 * bw * w0 / s;
  var alpha = s * 0.5 * (octaves.exp - octaves.neg.exp);
  var a = (gain * 0.5).dbamp;
  var pass = shapes[2] + shapes[3];
  var passQ = q.max(0.01) ** (1 - (0.5 * steep * pass));
  var alphaQ = s / (2 * passQ);
  // rs = 1/S borné pour garder le radicande ≥ 0,04 : au-delà de la pente maximale pour ce gain, les pôles
  // rejoindraient le cercle unité (choix SCMixer : résonance du plateau plafonnée, filtre toujours stable).
  var shelfRs = q.max(0.01).reciprocal.max(1 - (1.96 / (a + a.reciprocal)));
  var alphaS = s * 0.5 * ((a + a.reciprocal) * (shelfRs - 1) + 2).sqrt;
  var k = 2 * a.sqrt * alphaS;
  var cos2 = -2 * c, up = a + 1, down = a - 1, upC = up * c, downC = down * c;
  var lowEdge = up - downC, highEdge = up + downC, lowSlope = down - upC, highSlope = down + upC;
  var sets = [
    [1 + (alpha * a), cos2, 1 - (alpha * a), 1 + (alpha / a), cos2, 1 - (alpha / a)],
    [1, cos2, 1, 1 + alpha, cos2, 1 - alpha],
    [alpha, 0, alpha.neg, 1 + alpha, cos2, 1 - alpha],
    [(1 + c) * 0.5, (1 + c).neg, (1 + c) * 0.5, 1 + alphaQ, cos2, 1 - alphaQ],
    [(1 - c) * 0.5, 1 - c, (1 - c) * 0.5, 1 + alphaQ, cos2, 1 - alphaQ],
    [a * (lowEdge + k), 2 * a * lowSlope, a * (lowEdge - k), highEdge + k, -2 * highSlope, highEdge - k],
    [a * (highEdge + k), -2 * a * highSlope, a * (highEdge - k), lowEdge + k, 2 * lowSlope, lowEdge - k]
  ];
  var which = shapes.collect { |on, i| on * (i + 1) }.sum;
  var raw = 6.collect { |i| Select.kr(which, sets.collect { |set| set[i] }) };
  var first = [raw[0], raw[1], raw[2], raw[4].neg, raw[5].neg] / raw[3];
  var second = 5.collect { |i| Select.kr(steep * pass, [[1, 0, 0, 0, 0][i], first[i]]) };
  [first, second]
};
// dsp:end mxEqPointCoefs

// Chaîne EQ trois bandes (plateau grave, cloche, plateau aigu) commune aux sources et aux sorties.
~mxEqExtraBands = (1..8).collect { |i| ("band" ++ i).asSymbol };
// dsp:begin mxEqChain
~mxEqChain = { |sig, group, lowFreq|
  var dry = sig;
  var lg = { |field, default| ~mxLg.(group, field, default) };
  var range = lg.(\rangeDb, 12);
  var lowMidFreq = lg.(\lowMidFreq, 250);
  var midHighFreq = lg.(\midHighFreq, 4000);
  var lowDb = (lg.(\low, 0.5) * 2 - 1) * range;
  var midDb = (lg.(\mid, 0.5) * 2 - 1) * range;
  var highDb = (lg.(\high, 0.5) * 2 - 1) * range;
  var lowMute = lg.(\lowMute, 0);
  var midMute = lg.(\midMute, 0);
  var highMute = lg.(\highMute, 0);
  var lowSolo = lg.(\lowSolo, 0);
  var midSolo = lg.(\midSolo, 0);
  var highSolo = lg.(\highSolo, 0);
  var anySolo = lowSolo.max(midSolo).max(highSolo);
  var isolated = lowMute.max(midMute).max(highMute).max(anySolo).lag(0.01);
  var serial = BHiShelf.ar(
    BPeakEQ.ar(
      BLowShelf.ar(sig, lg.(\lowFreq, lowFreq), lg.(\lowRs, 0.5), lowDb, lg.(\lowMul, 1), lg.(\lowAdd, 0)),
      lg.(\midFreq, 1000), lg.(\midRq, 0.7), midDb, lg.(\midMul, 1), lg.(\midAdd, 0)),
    lg.(\highFreq, 8000), lg.(\highRs, 0.5), highDb, lg.(\highMul, 1), lg.(\highAdd, 0));
  var bands = ~mxLR4Bands.(sig, lowMidFreq, midHighFreq);
  var lowBand = BLowShelf.ar(bands[0],
    lg.(\lowFreq, lowFreq), lg.(\lowRs, 0.5), lowDb, lg.(\lowMul, 1), lg.(\lowAdd, 0));
  var midBand = BPeakEQ.ar(bands[1],
    lg.(\midFreq, 1000), lg.(\midRq, 0.7), midDb, lg.(\midMul, 1), lg.(\midAdd, 0));
  var highBand = BHiShelf.ar(bands[2],
    lg.(\highFreq, 8000), lg.(\highRs, 0.5), highDb, lg.(\highMul, 1), lg.(\highAdd, 0));
  var lowGate = ((1 - anySolo) + lowSolo) * (1 - lowMute);
  var midGate = ((1 - anySolo) + midSolo) * (1 - midMute);
  var highGate = ((1 - anySolo) + highSolo) * (1 - highMute);
  // Les opérateurs binaires de sclang ont la même priorité : pondérer chaque bande avant la somme.
  var split = (lowBand * lowGate.lag(0.01)) + (midBand * midGate.lag(0.01)) + (highBand * highGate.lag(0.01));
  sig = serial + ((split - serial) * isolated);
  ~mxEqExtraBands.do { |band|
    var knob = { |field, default| lg.((band ++ field).asSymbol, default) };
    var shape = { |field| ~mxCtl.(group, (band ++ field).asSymbol, 0) };
    var coefs = ~mxEqPointCoefs.(knob.("Freq", 1000), knob.("Bandwidth", 0.5), knob.("Q", 0.71), knob.("Gain", 0),
      [shape.("Notch"), shape.("BandPass"), shape.("HighPass"), shape.("LowPass"), shape.("LowShelf"), shape.("HighShelf")],
      shape.("Steep"));
    var filtered = SOS.ar(SOS.ar(sig, *coefs[0]), *coefs[1]);
    sig = sig + ((filtered - sig) * knob.("Enabled", 0));
  };
  Select.ar(~mxCtl.(group, \bypass, 0), [sig, dry])
};
// dsp:end mxEqChain

// Ajustement quadratique de Savitzky–Golay sur cinq échantillons, centré avec deux échantillons de retard.
// dsp:begin mxSmoothWave
~mxSmoothWave = { |sig|
  var d2 = Delay2.ar(sig);
  var smooth = SOS.ar(sig, -3/35, 12/35, 17/35, 0, 0) + SOS.ar(d2, 0, 12/35, -3/35, 0, 0);
  var amount = ~mxLg.(nil, \amount, 0.5);
  var enabled = ~mxLg.(nil, \enabled, 0);
  var processed = d2 + ((smooth - d2) * amount);
  sig + ((processed - sig) * enabled)
};
// dsp:end mxSmoothWave

// Compresseur (Compander) d'un groupe CompBand : retourne [signal après contournement, bypass].
// dsp:begin mxCompanderGain
~mxCompanderGain = { |control, threshold, below, above, attack, release, bypass, index|
  if(UGen.buildSynthDef.metadata[\mxOfflineResponse] != true) {
    // Un signal unité avec le même détecteur donne le gain du Compander avant mul et add.
    var gain = Compander.ar(DC.ar(1),control,threshold,below,above,attack,release);
    SendReply.kr(Impulse.kr(10) * (1-bypass), '/mx/gain-reduction', A2K.kr(gain.asArray.reduce(\min)), index);
  };
};
// dsp:end mxCompanderGain
// dsp:begin mxBandCompress
~mxBandCompress = { |input, control, group|
  var lg = { |field, default| ~mxLg.(group, field, default) };
  var compressed = Compander.ar(input, control, lg.(\thresholdDb, -20).dbamp, lg.(\slopeBelow, 1),
    lg.(\slopeAbove, 0.25), lg.(\attackMs, 10) / 1000, lg.(\releaseMs, 100) / 1000,
    lg.(\mul, 1), lg.(\add, 0));
  var bypass = ~mxCtl.(group, \bypass, 1);
  ~mxCompanderGain.(control,lg.(\thresholdDb,-20).dbamp,lg.(\slopeBelow,1),lg.(\slopeAbove,0.25),
    lg.(\attackMs,10)/1000,lg.(\releaseMs,100)/1000,bypass,[\low,\mid,\high].indexOf(group) ? -1);
  [Select.ar(bypass, [compressed, input]), bypass]
};
// dsp:end mxBandCompress

// Étage passe-haut ou passe-bas : fréquence 0..1 -> linexp(minHz, maxHz), mélange sec/filtré par enabled.
// `filter.(dry, cutoff, lg)` construit le UGen du modèle ; lg.(champ, défaut) donne un contrôle lissé.
// dsp:begin mxPassDef
~mxPassDef = { |name, w, freqDefault, filter|
  SynthDef(name, {
    var bus = \bus.kr(0);
    var lg = { |field, default| ~mxLg.(nil, field, default) };
    var route = ~mxChannelRoute.(~mxIn.(bus, w)), dry = route[0];
    var cutoff = lg.(\freq, freqDefault).linexp(0, 1, lg.(\minHz, 20), lg.(\maxHz, 20000));
    var filtered = filter.(dry, cutoff, lg);
    // L'interpolation linéaire garde l'unité sur un matériau corrélé pendant la bascule.
    ~mxReplaceOut.(bus, route[1].(dry + ((filtered - dry) * lg.(\enabled, 0))))
  })
};
// dsp:end mxPassDef

// Index by UGen identity before optimization. Only surviving objects retain an attribution.
~mxTraceStage = { |stage, region, build|
  var def = UGen.buildSynthDef, first = def.children.size;
  var origins = def.metadata[\mxStageOrigins];
  var result;
  if(origins.isNil) { origins = IdentityDictionary.new; def.metadata[\mxStageOrigins] = origins };
  result = build.value;
  (def.children.size - first).do { |offset| origins[def.children[first + offset]] = [stage, region] };
  result
};

// After the compiler has optimized and sorted the graph, discard all references to UGen objects.
~mxFinalizeTrace = { |def|
  var origins = def.metadata.removeAt(\mxStageOrigins);
  def.metadata[\mxStageMap] = def.children.collect { |ugen| origins[ugen] };
  def
};

~mxSourceDefFactories = { |w|
  var named = { |kind, make|
    var defName = ~mxDefName.(kind, w);
    [defName, { make.(defName) }]
  };
  var linked = ~mxLinkedControl;
  var pass = ~mxPassDef;
  [
    named.(\in, { |defName|
      // dsp:begin mx_in_{width}
      ~mxFinalizeTrace.(SynthDef(defName, { |bus|
        // graph:begin inputRead
        var sig = ~mxTraceStage.(\input, \inputRead, {
          var channels = Array.fill(w, { |i| ("inputChannel" ++ i).asSymbol.ir(i) });
          Sanitize.ar(SoundIn.ar(channels, ~mxLg.(nil, \mul, 1), ~mxLg.(nil, \add, 0)))
        });
        // graph:end inputRead
        ~mxReplaceOut.(bus, sig);
      }))
      // dsp:end mx_in_{width}
    }),
    named.(\smoothing, { |defName|
      // dsp:begin mx_smoothing_{width}
      ~mxFinalizeTrace.(SynthDef(defName, { |bus|
        var route = ~mxChannelRoute.(~mxIn.(bus, w)), sig = route[0];
        // graph:begin smoothInput
        sig = ~mxTraceStage.(\smoothing, \smoothInput, { ~mxSmoothWave.(sig) });
        // graph:end smoothInput
        ~mxReplaceOut.(bus, route[1].(sig));
      }))
      // dsp:end mx_smoothing_{width}
    }),
    named.(\inputCompressor, { |defName|
      // dsp:begin mx_inputCompressor_{width}
      ~mxFinalizeTrace.(SynthDef(defName, { |bus, keyBus=0|
        var route = ~mxChannelRoute.(~mxIn.(bus, w)), sig = route[0];
        // Si la source de commande suit cette piste, son dernier bloc reste disponible.
        // Le contrat stéréo du nouveau circuit est fixé à la fabrication, indépendant du bus principal.
        var stereoKey = ~mxPortable.() and: { ~mxPortableValues[\sidechainWidth] == 2 };
        var key = if(~mxPortable.()) {
          if(stereoKey) { linked.(SoundIn.ar([w, w + 1]), 2) } { SoundIn.ar(w) }
        } { InFeedback.ar(keyBus, 1) };
        var control = if(stereoKey) { key } { Select.ar(keyBus > 0, [linked.(sig, w), key]) };
        // graph:begin compressInput
        sig = ~mxTraceStage.(\inputCompressor, \compressInput, { ~mxBandCompress.(sig, control, nil)[0] });
        // graph:end compressInput
        ~mxReplaceOut.(bus, route[1].(sig));
      }))
      // dsp:end mx_inputCompressor_{width}
    }),
    named.(\inputGain, { |defName|
      // dsp:begin mx_inputGain_{width}
      ~mxFinalizeTrace.(SynthDef(defName, { |bus, meterId=0|
        var sig = ~mxIn.(bus, w);
        // graph:begin inputGain
        sig = ~mxTraceStage.(\input, \inputGain, {
          var dry = sig * ~mxLg.(nil, \gain, 1);
          var filtered = LeakDC.ar(Sanitize.ar(dry), (-2 * pi * 5 * SampleDur.ir).exp);
          Select.ar(\dcBlock.kr(0), [dry, filtered])
        });
        // graph:end inputGain
        if(UGen.buildSynthDef.metadata[\mxOfflineResponse] != true) {
          SendPeakRMS.kr(sig, 10, 0.25, '/mx/source-meter', meterId)
        };
        ~mxReplaceOut.(bus, sig);
      }))
      // dsp:end mx_inputGain_{width}
    }),

    named.(\eq, { |defName|
      // dsp:begin mx_eq_{width}
      SynthDef(defName, { |bus|
        var route = ~mxChannelRoute.(~mxIn.(bus, w));
        ~mxReplaceOut.(bus, route[1].(~mxEqChain.(route[0], nil, 80)));
      })
      // dsp:end mx_eq_{width}
    }),

    // EQ neutre : graphe distinct, sans UGen d'égalisation.
    named.(\eqdirect, { |defName|
      SynthDef(defName, { |bus|
        ~mxReplaceOut.(bus, ~mxIn.(bus, w));
      })
    }),

    named.(\hpHPF, { |defName|
      // dsp:begin mx_hpHPF_{width}
      pass.(defName, w, 0, { |dry, cutoff, lg|
        // formula:begin
        HPF.ar(dry, cutoff, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_hpHPF_{width}
    }),
    named.(\hpBHiPass, { |defName|
      // dsp:begin mx_hpBHiPass_{width}
      pass.(defName, w, 0, { |dry, cutoff, lg|
        // formula:begin
        BHiPass.ar(dry, cutoff, lg.(\q, 1).reciprocal, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_hpBHiPass_{width}
    }),
    named.(\hpRHPF, { |defName|
      // dsp:begin mx_hpRHPF_{width}
      pass.(defName, w, 0, { |dry, cutoff, lg|
        // formula:begin
        RHPF.ar(dry, cutoff.max(lg.(\floorHz, 40)), lg.(\q, 1).reciprocal, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_hpRHPF_{width}
    }),
    named.(\hpBHiPass4, { |defName|
      // dsp:begin mx_hpBHiPass4_{width}
      pass.(defName, w, 0, { |dry, cutoff, lg|
        // formula:begin
        BHiPass4.ar(dry, cutoff, lg.(\q, 1).reciprocal, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_hpBHiPass4_{width}
    }),
    named.(\lpLPF, { |defName|
      // dsp:begin mx_lpLPF_{width}
      pass.(defName, w, 1, { |dry, cutoff, lg|
        // formula:begin
        LPF.ar(dry, cutoff, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_lpLPF_{width}
    }),
    named.(\lpBLowPass, { |defName|
      // dsp:begin mx_lpBLowPass_{width}
      pass.(defName, w, 1, { |dry, cutoff, lg|
        // formula:begin
        BLowPass.ar(dry, cutoff, lg.(\q, 1).reciprocal, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_lpBLowPass_{width}
    }),
    named.(\lpRLPF, { |defName|
      // dsp:begin mx_lpRLPF_{width}
      pass.(defName, w, 1, { |dry, cutoff, lg|
        // formula:begin
        RLPF.ar(dry, cutoff, lg.(\q, 1).reciprocal, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_lpRLPF_{width}
    }),
    named.(\lpBLowPass4, { |defName|
      // dsp:begin mx_lpBLowPass4_{width}
      pass.(defName, w, 1, { |dry, cutoff, lg|
        // formula:begin
        BLowPass4.ar(dry, cutoff, lg.(\q, 1).reciprocal, lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_lpBLowPass4_{width}
    }),
    // MoogFF : reset est un déclencheur (POST .../lp/reset-state), pas un champ du contrat.
    named.(\lpMoogFF, { |defName|
      // dsp:begin mx_lpMoogFF_{width}
      pass.(defName, w, 1, { |dry, cutoff, lg|
        // formula:begin
        MoogFF.ar(dry, cutoff, lg.(\gain, 2), \reset.tr(0), lg.(\mul, 1), lg.(\add, 0))
        // formula:end
      })
      // dsp:end mx_lpMoogFF_{width}
    }),

    named.(\pitch, { |defName|
      // dsp:begin mx_pitch_{width}
      SynthDef(defName, { |bus|
        var route = ~mxChannelRoute.(~mxIn.(bus, w)), sig = route[0];
        var lg = { |field, default| ~mxLg.(nil, field, default) };
        // windowSize : argument fixé à la création du UGen, donc ni lissé ni modulé ; borné au maximum du contrat.
        // Portable : windowSize est une constante de la SynthDef, prise dans les réglages du modèle.
        var window = if(~mxPortable.()) {
          (~mxPortableValues[\windowSize] ? ~mxPitchWindowMaxSeconds).min(~mxPitchWindowMaxSeconds)
        } { \windowSize.ir(~mxPitchWindowMaxSeconds).min(~mxPitchWindowMaxSeconds) };
        // La réponse hors ligne contourne PitchShift ; le portable le garde (télémétrie seule retirée).
        var shifted = if((UGen.buildSynthDef.metadata[\mxOfflineResponse] == true) and: { ~mxPortable.().not }
          and: { UGen.buildSynthDef.metadata[\mxPlayed] != true }) { sig } {
          // Portable : pitchDispersion et timeDispersion figés à 0. FaustCollision n'accepte que ces constantes :
          // les dispersions de PitchShift sont aléatoires.
          PitchShift.ar(sig, window, lg.(\semitones, 0).midiratio, if(~mxPortable.()) { 0 } { lg.(\pitchDispersion, 0) },
            if(~mxPortable.()) { 0 } { lg.(\timeDispersion, 0.01) }, lg.(\mul, 1), lg.(\add, 0))
        };
        // PitchShift colore le signal même au rapport 1 : blend = -1 donne le chemin direct.
        ~mxReplaceOut.(bus, route[1].(XFade2.ar(sig, shifted, lg.(\blend, -1), lg.(\level, 1))));
      })
      // dsp:end mx_pitch_{width}
    }),

    // Compresseur trois bandes ; chaque bande est liée sur l'ensemble des canaux. Répartition LR4 :
    // chaque cascade est formée de deux filtres identiques (mul et add propres à chaque UGen).
    named.(\dyn, { |defName|
      // dsp:begin mx_dyn_{width}
      ~mxFinalizeTrace.(SynthDef(defName, { |bus|
        // Les filtres et détecteurs tournent aussi en contournement. Un seul NaN peut
        // sinon rester dans leur état et ressortir à la première bande réactivée.
        var route = ~mxChannelRoute.(Sanitize.ar(~mxIn.(bus, w))), sig = route[0];
        var cl = { |field, default| ~mxLg.(\crossover, field, default) };
        // graph:begin crossoverBands
        var bands = ~mxTraceStage.('bandCompressor.crossover', \crossoverBands, {
          var lowMid = cl.(\lowMidFreq, 250);
          var midHigh = cl.(\midHighFreq, 4000);
          ~mxLR4Bands.(sig, lowMid, midHigh, cl)
        });
        // graph:end crossoverBands
        var results = [\low, \mid, \high].collect { |group, index|
          // graph:begin compressBand
          ~mxTraceStage.(("bandCompressor." ++ group).asSymbol, \compressBand, {
            ~mxBandCompress.(bands[index], linked.(bands[index], w), group)
          })
          // graph:end compressBand
        };
        var processed = results.collect { |r| r[0] };
        var allBypassed = results.collect { |r| r[1] }.inject(1, { |a, b| a * b });
        // Toutes bandes contournées : passage direct, sans coloration du filtre de répartition.
        ~mxReplaceOut.(bus, route[1].(Select.ar(allBypassed, [processed.sum, sig])));
      }))
      // dsp:end mx_dyn_{width}
    }),

    // Entrée et retrait : le VarLag part de 0 (start fixe : état initial d'un fondu d'entrée) vers fadeGate 1 ; fadeGate 0 au
    // retrait ; rampe linéaire de fadeSeconds, avant /n_free (graph.scd).
    named.(\mix, { |defName|
      // dsp:begin mx_mix_{width}
      SynthDef(defName, { |bus, out, cueOut, fadeGate=1, fadeSeconds=0.05, masterSend=1, cueOverride=(-1), keyOut=0|
        var input = ~mxIn.(bus, w);
        var lg = { |field, default| ~mxLg.(nil, field, default) };
        var volume = lg.(\volume, 1);
        var cue = lg.(\cue, 0);
        var mute = lg.(\mute, 0);
        var position = lg.(\balance, 0.5) * 2 - 1;
        var panLevel = lg.(\panLevel, 1);
        var balanceLevel = lg.(\balanceLevel, 1);
        var useSplay = lg.(\useSplay, 0);
        var spread = lg.(\spread, 1);
        var splayLevel = lg.(\splayLevel, 1);
        var center = lg.(\center, 0);
        var levelComp = lg.(\levelComp, 0.5);
        // Portable : volume, muet et envois Master/Cue sont appliqués par l'exécuteur ; l'étage garde le placement.
        var level = if(~mxPortable.()) { 1 } { volume * (1 - mute) * if(UGen.buildSynthDef.metadata[\mxFileToMaster] == true) { 1 } { VarLag.kr(fadeGate, fadeSeconds, warp: \linear, start: 0) } };
        var stereo = if(w == 1) { Pan2.ar(input * level, position, panLevel) } {
          // Les côtés sont issus des paires déclarées, même après déplacement d’une entrée mono.
          var sides = Array.fill(w, { |i| ("pairSide" ++ i).asSymbol.ir(if(i.even) { -1 } { 1 }) });
          var sum = [Mix.new(input * sides.collect { |side| side <= 0 }), Mix.new(input * sides.collect { |side| side >= 0 })];
          var spatial = if(\LevelComp.asClass.isNil) {
            // SC 3.13 : Splay ne prend qu’un booléen. Même facteur que LevelComp en 3.14.
            Splay.ar(input, spread, splayLevel * (w.reciprocal ** levelComp.clip(0, 1)), center, false)
          } {
            Splay.ar(input, spread, splayLevel, center, levelComp)
          };
          var pair = sum + ((spatial - sum) * useSplay);
          Balance2.ar(pair[0] * level, pair[1] * level, position, balanceLevel)
        };
        var masterSig = Sanitize.ar(stereo * masterSend);
        var cueSig = Sanitize.ar(stereo * Select.kr(cueOverride >= 0, [cue, cueOverride]));
        if(UGen.buildSynthDef.metadata[\mxOfflineResponse] != true) {
          (masterSig ++ cueSig).do { |channel,i| SendPeakRMS.kr(channel,10,0.25,'/mx/lane-meter',i) };
        };
        // Détection liée avant volume, panoramique, mute, solo et envois.
        if(~mxPortable.()) { Out.ar(0, stereo) } {
          Out.ar(keyOut, Sanitize.ar(linked.(input, w)) * (keyOut > 0));
          Out.ar(out, masterSig);
          Out.ar(cueOut, cueSig);
        };
      })
      // dsp:end mx_mix_{width}
    })
  ]
};

~mxBuildSourceDefs = { |w| ~mxSourceDefFactories.(w).collect { |entry| entry[1].value } };

~mxFactoriesFor = { |available, requested, scope|
  var names = requested.asSet;
  var factories = available.select { |entry| names.includes(entry[0]) };
  var missing = names.reject { |name| factories.any { |entry| entry[0] == name } };
  if(missing.notEmpty) { Error("SynthDefs " ++ scope ++ " inconnues : " ++ missing.asArray.join(", ")).throw };
  factories
};

~mxSourceFactoriesFor = { |w, kinds|
  ~mxFactoriesFor.(~mxSourceDefFactories.(w), kinds.collect { |kind| ~mxDefName.(kind, w) }, "de source")
};

// Vérifie côté serveur qu'un SynthDef est chargé : /s_new, /n_query et /n_free dans un seul bundle sans
// horodatage (le Synth n'exécute aucun bloc). /d_recv et /d_load échouent sans réponse /fail
// (scsynth n'écrit que « exception in GraphDef_Recv » sur sa sortie) et /sync ne signale pas cet échec :
// seule l'existence du nœud créé prouve que le SynthDef est chargé (Server-Command-Reference :
// /d_recv, /s_new, /n_query ; /s_new d'un SynthDef absent répond /fail). À appeler depuis une Routine.
// `timeout` (secondes) est obligatoire : ~mxSynthDefTimeout, jeton __MX_SYNTHDEF_TIMEOUT__ d'engine.scd
// (SYNTHDEF_TIMEOUT_SECONDS dans server-options.js). Sans réponse du serveur dans ce délai, une erreur
// explicite est levée (ce n'est pas « SynthDef absent »).
~mxSynthDefLoaded = { |server, name, timeout|
  var found = false, answered = false, cond = Condition.new, nodeId, info, fail;
  if(timeout.isNumber.not) { Error("~mxSynthDefLoaded : délai d'attente non défini (~mxSynthDefTimeout)").throw };
  nodeId = server.nextNodeID;
  info = OSCFunc({ |msg| if(msg[1] == nodeId) { found = true; answered = true; cond.test = true; cond.signal } }, '/n_info', server.addr);
  fail = OSCFunc({ |msg| if(msg[1] == '/n_query') { answered = true; cond.test = true; cond.signal } }, '/fail', server.addr);
  server.sendBundle(nil, ['/s_new', name, nodeId, 1, server.defaultGroup.nodeID], ['/n_query', nodeId], ['/n_free', nodeId]);
  SystemClock.sched(timeout, { cond.test = true; cond.signal; nil });
  cond.wait;
  info.free;
  fail.free;
  if(answered.not) {
    Error("Délai de " ++ timeout ++ " s dépassé : aucune réponse de scsynth à la vérification du SynthDef " ++ name).throw;
  };
  server.sync;
  found
};
