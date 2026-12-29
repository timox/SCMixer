// Spectre des couloirs à la demande : un nœud par point de mesure, en fin de couloir (avant ses envois) ou
// juste après une étape. Le nœud lit le bus sans l'écrire : aucun effet sur le son.
// Sans couloir demandé, aucun nœud ni message. Le moteur reconstruit l'ensemble après chaque mutation.
~mxLaneSpectrumSynths = Dictionary.new;
~mxLaneSpectrumTargets = Dictionary.new;
~mxLaneSpectrumLast = nil;

~mxLaneSpectrumDef = { |width, bands, rate, fs = 48000, blockSize = 64|
  var name = ~mxDefName.(\laneSpectrum, width);
  // dsp:begin mx_laneSpectrum_{width}
  SynthDef(name, { |bus|
    var raw = In.ar(bus, width);
    var input = Sanitize.ar(raw);
    var tick = Impulse.kr(rate);
    // Détecter le défaut avant nettoyage, sans modifier le bus audio.
    var bad = Peak.kr(CheckBadValues.ar(raw, 0, 0), tick).asArray.reduce(\max);
    var mid = Mix(input) / width;
    var peak = Peak.kr(input, tick).asArray.reduce(\max);
    // Moyennes glissantes par blocs complets : aucun échantillon sauté à la décimation.
    var average = { |sig, seconds|
      var n = (seconds * fs / blockSize).round(1).max(1);
      var block = A2K.kr(RunningSum.ar(sig, blockSize)) / blockSize;
      RunningSum.kr(block, n) / n
    };
    var energy = average.(input.squared, 0.4).asArray.max(0);
    var rms = (Mix(energy) / width).sqrt;
    var means = average.(input, 0.4).asArray;
    var offset = means.abs.reduce(\max);
    var variance = (energy - means.squared).max(0);
    var correlation = if(width == 2) {
      var covariance = average.(input[0] * input[1], 0.4) - (means[0] * means[1]);
      var norm = (variance[0] * variance[1]).sqrt;
      Select.kr(norm > 0, [-2, (covariance / norm.max(1e-30)).clip(-1,1)])
    } { -2 };
    // Estimation inter-échantillons x4, sinc fenêtrée de Hann, 16 taps par phase.
    // Les coefficients sont calculés une seule fois lors de la construction de la SynthDef.
    var truePeak = if(width <= 2) {
      var taps = Array.new(16);
      taps.add(input);
      15.do { taps.add(Delay1.ar(taps.last)) };
      [0.25,0.5,0.75].collect { |phase|
        var weights = Array.fill(16,{ |i|
          var x = (i - 7 - phase) * pi;
          x.sin / x * (0.5 + (0.5 * (x / 8).cos))
        });
        var sample = Mix(taps * (weights / weights.sum));
        Peak.kr(sample,tick).asArray.reduce(\max)
      }.reduce(\max).max(peak)
    } { -1 };
    var short = -1;
    // ITU-R BS.1770 : deux biquads K par canal, puis somme des puissances (pas du mid).
    // Pas de LUFS au-delà de la stéréo sans affectation des haut-parleurs.
    var power = if(width <= 2) {
      var k = (pi * 1681.974450955533 / fs).tan, t = k / 0.7071752369554196;
      var h = 10 ** (3.999843853973347 / 20), b = h ** 0.4996667741545416;
      var d = 1 + t + k.squared;
      var shelf = SOS.ar(input, (h + (b*t) + k.squared) / d, 2 * (k.squared - h) / d,
        (h - (b*t) + k.squared) / d, 2 * (1 - k.squared) / d, (t - 1 - k.squared) / d);
      var r = (pi * 38.13547087602444 / fs).tan, u = r / 0.5003270373238773;
      var e = 1 + u + r.squared;
      var weighted = SOS.ar(shelf, 1, -2, 1, 2 * (1 - r.squared) / e, (u - 1 - r.squared) / e);
      var sum = Mix(weighted.squared);
      var momentary = average.(sum,0.4).max(0);
      var clock = Impulse.kr(10);
      var count = PulseCount.kr(clock);
      short = average.(sum,3).max(0);
      SendReply.kr(clock, '/mx/lane-loudness', [count, momentary, short]);
      momentary
    } { -1 };
    var values = bands.collect { |hz|
      var filtered = BPF.ar(BPF.ar(mid, hz, 0.2316), hz, 0.2316);
      A2K.kr(LPF.ar(filtered.squared, 8).max(0).sqrt)
    };
    SendReply.kr(tick, '/mx/lane-spectrum', values ++ [peak, power, bad, rms, offset, correlation, truePeak]
      ++ if(width == 2) { variance.sqrt } { if(width > 2) { energy.sqrt } { [] } });
  });
  // dsp:end mx_laneSpectrum_{width}
};

~mxLaneSpectrumEnsure = { |server, width, bands, rate|
  var name = ~mxDefName.(\laneSpectrum, width);
  var added = ~mxLoadDefs.([[name, { ~mxLaneSpectrumDef.(width, bands, rate, server.sampleRate, server.options.blockSize) }]]);
  if(added.notEmpty) {
    try {
      if(~mxSynthDefLoaded.(server, name, ~mxSynthDefTimeout).not) {
        Error("Analyse de couloir non chargée : " ++ name).throw;
      };
    } { |error| ~mxForgetDefs.(added); error.throw };
  };
  name
};

// Point de mesure après une étape (`anchor`) : symbole = nœud fixe de la source ou de la sortie ; chaîne =
// étape d'un programme de couloir (dernier nœud de cette étape, sur son propre bus, bandes comprises), ou
// insert VST3 ouvert (après son retour, sur le bus qu'il réécrit).
// Rend [action, cible, bus, largeur], ou nil si l'étape n'a pas de nœud (contournée, absente).
~mxLaneSpectrumAfter = { |kind, owner, anchor|
  var state = switch(kind.asSymbol,
    \source, { (~mxSources ? ()) [owner] },
    \output, { (~mxOutputs ? ()) [owner.asSymbol] },
    \band, { (~mxLaneBands ? ()) [owner] },
    \bus, { (~mxLaneBuses ? ()) [owner] },
    { nil });
  var width = if(kind.asSymbol == \output) { 2 } { state !? { state[\width] } };
  if(state.isNil) { nil } {
    if(anchor == \laneEntry) {
      switch(kind.asSymbol,
        \band, { [\addAfter, state[\entry], state[\bus], width] },
        \bus, { [\addToHead, state[\group], state[\bus], width] },
        \output, { [\addAfter, state[\reader], state[\bus], width] },
        \source, { [\addAfter, (state[\nodes] ? ()) [\input], state[\bus], width] })
    } {
      if(anchor.isKindOf(Symbol)) {
        var node = (state[\nodes] ? ()) [anchor];
        node !? { [\addAfter, node, state[\bus], width] }
      } {
        var program = state[\laneProgram], found;
        program !? {
          program[\nodes].do { |node|
            var info = program[\info][node.nodeID];
            if(info.notNil and: { info[\step] == anchor }) { found = [node, info[\bus]] };
          };
        };
        found = found !? { [\addAfter, found[0], Bus(\audio, found[1], width, ~mxServer), width] };
        found ?? {
          var slot = (~mxVstSlots ? ()) [anchor];
          if(slot.notNil and: { slot[\direct] != true } and: { slot[\bus].notNil }) {
            [\addAfter, slot[\selector], slot[\bus], slot[\width]]
          }
        }
      }
    }
  }
};

// Fin d'un couloir : [action, cible, bus, largeur], ou nil si le couloir n'a pas encore de graphe.
~mxLaneSpectrumPlace = { |kind, owner|
  switch(kind.asSymbol,
    \source, {
      var source = (~mxSources ? ()) [owner];
      source !? { [\addAfter, source[\group], source[\bus], source[\width]] }
    },
    \bus, {
      var item = (~mxLaneBuses ? ()) [owner];
      item !? { [\addToHead, item[\writer], item[\bus], item[\width]] }
    },
    \band, {
      var record = (~mxLaneBands ? ()) [owner];
      record !? { record[\writer] !? { [\addAfter, record[\writer], record[\bus], record[\width]] } }
    },
    \output, {
      var output = (~mxOutputs ? ()) [owner.asSymbol];
      output !? { [\addBefore, output[\writer], output[\bus], 2] }
    },
    { nil });
};

// entries : [[point, kind, ownerId, ancre, décalage facultatif, largeur facultative], …] ; ancre nil = fin du couloir. Replace les nœuds d'analyse
// en un seul bundle. Le point (« couloir » ou « couloir@étape ») devient l'identifiant relayé.
// Ne lève jamais d'erreur : une analyse manquée ne doit pas annuler une mutation audio.
// Réponse « ok|id,id » avec les couloirs non placés, ou « failed|message ».
~mxLaneSpectrumSet = { |entries, bands, rate|
  var server = ~mxServer, kept = Dictionary.new, targets = Dictionary.new, messages = List.new, skipped = List.new;
  var submitted = false;
  ~mxLaneSpectrumLast = if(entries.isEmpty) { nil } { [entries, bands, rate] };
  try {
    entries.do { |entry|
      var place = if(entry[3].isNil) { ~mxLaneSpectrumPlace.(entry[1], entry[2]) } {
        ~mxLaneSpectrumAfter.(entry[1], entry[2], entry[3])
      };
      var offset = entry[4] ? 0, count = entry[5] ? (place !? { place[3] });
      if(place.isNil or: { place[1].isNil } or: { place[2].isNil } or: { offset < 0 } or: { offset + count > place[3] }) { skipped.add(entry[0]) } {
        // Conserver les fenêtres de 400 ms et 3 s pendant les réglages. Un déplacement
        // explicite suit l’ancre même si un autre nœud vient de s’intercaler.
        var key = [place[0], place[1].nodeID, place[2].index + offset, count];
        var previous = ~mxLaneSpectrumSynths[entry[0]], node;
        if(previous.notNil and: { previous[0] == key }) {
          node = previous[1];
          messages.add(switch(place[0],
            \addAfter, { node.moveAfterMsg(place[1]) },
            \addBefore, { node.moveBeforeMsg(place[1]) },
            \addToHead, { node.moveToHeadMsg(place[1]) }));
        } {
          node = Synth.basicNew(~mxLaneSpectrumEnsure.(server, count, bands, rate), server);
          messages.add(node.newMsg(place[1], [\bus, place[2].index + offset], place[0]));
        };
        kept[entry[0]] = [key, node];
        targets[node.nodeID] = entry[0];
      };
    };
    ~mxLaneSpectrumSynths.values.do { |item|
      if(targets[item[1].nodeID].isNil) { messages.addFirst(item[1].freeMsg) };
    };
    if(messages.notEmpty) {
      submitted = true;
      server.listSendBundle(nil, messages.asArray);
    };
    ~mxSync.(server);
    ~mxLaneSpectrumSynths = kept;
    ~mxLaneSpectrumTargets = targets;
    "ok|" ++ skipped.join(",")
  } { |error|
    var engaged = ~mxLaneSpectrumSynths.values.asArray;
    // Un basicNew préparé sans envoi du bundle n'a pas créé de nœud sur le serveur.
    if(submitted) { engaged = engaged ++ kept.values.asArray };
    // Le moteur retire les demandes refusées ; une mutation du graphe ne doit pas les rejouer.
    ~mxLaneSpectrumLast = nil;
    if(engaged.notEmpty) { server.listSendBundle(nil, engaged.collect { |item| item[1] }.asSet.asArray.collect(_.freeMsg)) };
    ~mxLaneSpectrumSynths = Dictionary.new;
    ~mxLaneSpectrumTargets = Dictionary.new;
    "failed|" ++ error.errorString
  };
};

// Après l'ouverture ou le retrait d'un insert VST3 : les points demandés sont reposés sur le graphe actuel.
// Le résultat existant (ok|points non posés ou failed|cause) est relayé au moteur.
~mxLaneSpectrumRefresh = {
  var last = ~mxLaneSpectrumLast, reply;
  if(~mxBeat.notNil and: { ~mxBeat[\entry].notNil }) { ~mxBeatRefresh.(~mxBeat[\entry]) };
  last !? {
    reply = ~mxLaneSpectrumSet.(*last);
    if(~mxRelayPort.notNil) {
      NetAddr("127.0.0.1", ~mxRelayPort).sendMsg('/mx/lane-spectrum-placement', reply);
    };
  };
};
