// Spectre des couloirs à la demande : un nœud par point de mesure, en fin de couloir (avant ses envois) ou
// juste après une étape. Le nœud lit le bus sans l'écrire : aucun effet sur le son.
// Sans couloir demandé, aucun nœud ni message. Le moteur reconstruit l'ensemble après chaque mutation.
~mxLaneSpectrumDefs = Set.new;
~mxLaneSpectrumSynths = List.new;
~mxLaneSpectrumTargets = Dictionary.new;
~mxLaneSpectrumLast = nil;

~mxLaneSpectrumDef = { |width, bands, rate, fs = 48000|
  var name = ~mxDefName.(\laneSpectrum, width);
  // dsp:begin mx_laneSpectrum_{width}
  SynthDef(name, { |bus|
    var input = In.ar(bus, width);
    var mid = Mix(input) / width;
    var tick = Impulse.kr(rate);
    var peak = Peak.kr(input, tick).asArray.reduce(\max);
    // ITU-R BS.1770 : deux biquads K par canal, puis somme des puissances (pas du mid).
    // Sans affectation des haut-parleurs au-delà de la stéréo, seule la crête est publiée.
    var power = if(width <= 2) {
      var k = (pi * 1681.974450955533 / fs).tan, t = k / 0.7071752369554196;
      var h = 10 ** (3.999843853973347 / 20), b = h ** 0.4996667741545416;
      var d = 1 + t + k.squared;
      var shelf = SOS.ar(input, (h + (b*t) + k.squared) / d, 2 * (k.squared - h) / d,
        (h - (b*t) + k.squared) / d, 2 * (1 - k.squared) / d, (t - 1 - k.squared) / d);
      var r = (pi * 38.13547087602444 / fs).tan, u = r / 0.5003270373238773;
      var e = 1 + u + r.squared;
      var weighted = SOS.ar(shelf, 1, -2, 1, 2 * (1 - r.squared) / e, (u - 1 - r.squared) / e);
      var samples = (fs * 0.4).round.asInteger;
      A2K.kr(RunningSum.ar(Mix(weighted.squared), samples) / samples).max(0)
    } { -1 };
    var values = bands.collect { |hz|
      var filtered = BPF.ar(BPF.ar(mid, hz, 0.2316), hz, 0.2316);
      A2K.kr(LPF.ar(filtered.squared, 8).max(0).sqrt)
    };
    SendReply.kr(tick, '/mx/lane-spectrum', values ++ [peak, power]);
  });
  // dsp:end mx_laneSpectrum_{width}
};

~mxLaneSpectrumEnsure = { |server, width, bands, rate|
  var name = ~mxDefName.(\laneSpectrum, width);
  if(~mxLaneSpectrumDefs.includes(name).not) {
    ~mxLaneSpectrumDef.(width, bands, rate, server.sampleRate).add;
    ~mxSync.(server);
    if(~mxSynthDefLoaded.(server, name, ~mxSynthDefTimeout).not) {
      Error("Analyse de couloir non chargée : " ++ name).throw;
    };
    ~mxLaneSpectrumDefs.add(name);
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
    \bus, { (~mxLaneBuses ? ()) [owner] },
    { nil });
  var width = if(kind.asSymbol == \output) { 2 } { state !? { state[\width] } };
  if(state.isNil) { nil } {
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

// entries : [[point, kind, ownerId, ancre], …] ; ancre nil = fin du couloir. Remplace tous les nœuds d'analyse
// en un seul bundle. Le point (« couloir » ou « couloir@étape ») devient l'identifiant relayé.
// Ne lève jamais d'erreur : une analyse manquée ne doit pas annuler une mutation audio.
// Réponse « ok|id,id » avec les couloirs non placés, ou « failed|message ».
~mxLaneSpectrumSet = { |entries, bands, rate|
  var server = ~mxServer, created = List.new, targets = Dictionary.new, messages = List.new, skipped = List.new;
  ~mxLaneSpectrumLast = if(entries.isEmpty) { nil } { [entries, bands, rate] };
  try {
    entries.do { |entry|
      var place = if(entry[3].isNil) { ~mxLaneSpectrumPlace.(entry[1], entry[2]) } {
        ~mxLaneSpectrumAfter.(entry[1], entry[2], entry[3])
      };
      if(place.isNil or: { place[1].isNil } or: { place[2].isNil }) { skipped.add(entry[0]) } {
        var node = Synth.basicNew(~mxLaneSpectrumEnsure.(server, place[3], bands, rate), server);
        messages.add(node.newMsg(place[1], [\bus, place[2].index], place[0]));
        created.add(node);
        targets[node.nodeID] = entry[0];
      };
    };
    server.listSendBundle(nil, ~mxLaneSpectrumSynths.collect(_.freeMsg).asArray ++ messages.asArray);
    ~mxSync.(server);
    ~mxLaneSpectrumSynths = created;
    ~mxLaneSpectrumTargets = targets;
    "ok|" ++ skipped.join(",")
  } { |error|
    server.listSendBundle(nil, (~mxLaneSpectrumSynths ++ created).collect(_.freeMsg).asArray);
    ~mxLaneSpectrumSynths = List.new;
    ~mxLaneSpectrumTargets = Dictionary.new;
    "failed|" ++ error.errorString
  };
};

// Après l'ouverture ou le retrait d'un insert VST3 : les points demandés sont reposés sur le graphe actuel.
// Les points non posés sont relayés au moteur (/mx/lane-spectrum-placement), qui met à jour son état et l'interface.
~mxLaneSpectrumRefresh = {
  var last = ~mxLaneSpectrumLast, reply;
  last !? {
    reply = ~mxLaneSpectrumSet.(*last);
    if(reply.beginsWith("ok|") and: { ~mxRelayPort.notNil }) {
      NetAddr("127.0.0.1", ~mxRelayPort).sendMsg(*(['/mx/lane-spectrum-placement'] ++ reply.drop(3).split($,).reject(_.isEmpty)));
    };
  };
};
