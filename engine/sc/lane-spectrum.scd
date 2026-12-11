// Spectre des couloirs à la demande : un nœud par couloir analysé, placé en fin de couloir, avant ses envois.
// Sans couloir demandé, aucun nœud ni message. Le moteur reconstruit l'ensemble après chaque mutation.
~mxLaneSpectrumDefs = Set.new;
~mxLaneSpectrumSynths = List.new;
~mxLaneSpectrumTargets = Dictionary.new;

~mxLaneSpectrumDef = { |width, bands, rate|
  var name = ~mxDefName.(\laneSpectrum, width);
  // dsp:begin mx_laneSpectrum_{width}
  SynthDef(name, { |bus|
    var mid = Mix(In.ar(bus, width)) / width;
    var values = bands.collect { |hz|
      var filtered = BPF.ar(BPF.ar(mid, hz, 0.2316), hz, 0.2316);
      A2K.kr(LPF.ar(filtered.squared, 8).max(0).sqrt)
    };
    SendReply.kr(Impulse.kr(rate), '/mx/lane-spectrum', values);
  });
  // dsp:end mx_laneSpectrum_{width}
};

~mxLaneSpectrumEnsure = { |server, width, bands, rate|
  var name = ~mxDefName.(\laneSpectrum, width);
  if(~mxLaneSpectrumDefs.includes(name).not) {
    ~mxLaneSpectrumDef.(width, bands, rate).add;
    ~mxSync.(server);
    if(~mxSynthDefLoaded.(server, name, ~mxSynthDefTimeout).not) {
      Error("Analyse de couloir non chargée : " ++ name).throw;
    };
    ~mxLaneSpectrumDefs.add(name);
  };
  name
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

// entries : [[laneId, kind, ownerId], …]. Remplace tous les nœuds d'analyse en un seul bundle.
// Ne lève jamais d'erreur : une analyse manquée ne doit pas annuler une mutation audio.
// Réponse « ok|id,id » avec les couloirs non placés, ou « failed|message ».
~mxLaneSpectrumSet = { |entries, bands, rate|
  var server = ~mxServer, created = List.new, targets = Dictionary.new, messages = List.new, skipped = List.new;
  try {
    entries.do { |entry|
      var place = ~mxLaneSpectrumPlace.(entry[1], entry[2]);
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
