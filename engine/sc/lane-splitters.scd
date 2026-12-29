// Construites à la demande : un raccord et une somme binaires se composent pour 2 à 6 bandes.
~mxLaneFactories = { |width|
  [
    [\laneSplit, {
    // dsp:begin mx_laneSplit_{width}
    SynthDef(~mxDefName.(\laneSplit,width), { |bus,low,high,hz|
      var input = ~mxIn.(bus,width);
      var lowSig = LPF.ar(LPF.ar(input,hz),hz), highSig = HPF.ar(HPF.ar(input,hz),hz);
      // Portable : une seule sortie, la bande basse puis la bande haute (l'exécuteur les répartit sur ses bus).
      if(~mxPortable.()) { Out.ar(0, lowSig.asArray ++ highSig.asArray) } {
        ReplaceOut.ar(low, lowSig);
        ReplaceOut.ar(high, highSig);
      };
    })
    // dsp:end mx_laneSplit_{width}
    }],
    [\lanePhase, {
    // dsp:begin mx_lanePhase_{width}
    SynthDef(~mxDefName.(\lanePhase,width), { |bus,hz|
      ~mxReplaceOut.(bus,BAllPass.ar(~mxIn.(bus,width),hz,2.sqrt))
    })
    // dsp:end mx_lanePhase_{width}
    }],
    [\laneSum, {
    // dsp:begin mx_laneSum_{width}
    SynthDef(~mxDefName.(\laneSum,width), { |bus,left,right,leftGain=1,rightGain=1|
      ReplaceOut.ar(bus,(In.ar(left,width)*leftGain) + (In.ar(right,width)*rightGain))
    })
    // dsp:end mx_laneSum_{width}
    }],
    [\laneTap, {
    // dsp:begin mx_laneTap_{width}
    SynthDef(~mxDefName.(\laneTap,width), { |bus,left|
      var input = In.ar(bus,width).asArray;
      // 0 : copie intégrale, -1 : somme par côté, 1..n : une paire dans les deux premières voies.
      var output = if(width.even and: { width > 2 }) {
        var pairIndex = \pairIndex.kr(0), pairGain = \pairGain.kr(1);
        Array.fill(width, { |i|
          if(i < 2) {
            var side = input.clump(2).collect { |pair| pair[i] };
            Select.ar(pairIndex + 1, [Mix.new(side), input[i]] ++ side) * pairGain
          } { input[i] * (pairIndex.abs < 0.5) }
        })
      } { input };
      ReplaceOut.ar(left,output)
    })
    // dsp:end mx_laneTap_{width}
    }],
    [\laneSelect, {
    // dsp:begin mx_laneSelect_{width}
    SynthDef(~mxDefName.(\laneSelect,width), { |bus,left,selectedB=0|
      var a = In.ar(bus,width), b = In.ar(left,width);
      ReplaceOut.ar(bus,a + ((b-a) * VarLag.kr(selectedB,0.02,warp:\linear)))
    })
    // dsp:end mx_laneSelect_{width}
    }],
    [\laneTone, {
    // dsp:begin mx_laneTone_{width}
    SynthDef(~mxDefName.(\laneTone,width), { |bus,frequency=1000,replace=0,fade=0,emitting=0|
      var input = ~mxIn.(bus,width);
      var gates = [emitting,emitting*replace];
      var smooth = VarLag.kr(gates,0.01,warp:\linear);
      var gains = gates + ((smooth-gates) * fade);
      var tone = SinOsc.ar(frequency,0,(-30).dbamp);
      ~mxReplaceOut.(bus,(input * (1-gains[1])) + (tone * gains[0]))
    })
    // dsp:end mx_laneTone_{width}
    }],
    [\laneRecord, {
    // dsp:begin mx_laneRecord_{width}
    // Enregistreur de fichier : écrit le signal du bus dans le fichier WAV ouvert sur `buf`, sans rien écrire
    // sur le bus. Le nœud reste suspendu tant qu'aucun enregistrement n'est démarré.
    SynthDef(~mxDefName.(\laneRecord,width), { |bus,buf|
      DiskOut.ar(buf,In.ar(bus,width))
    })
    // dsp:end mx_laneRecord_{width}
    }],
    [\laneMeter, {
    // dsp:begin mx_laneMeter_{width}
    SynthDef(~mxDefName.(\laneMeter,width), { |bus|
      SendPeakRMS.kr(In.ar(bus,width),10,0.25,'/mx/lane-meter',-1)
    })
    // dsp:end mx_laneMeter_{width}
    }]
  ]
};
// Même catalogue pour l'introspection et l'export hors serveur.
~mxLaneDefs = { |width| ~mxLaneFactories.(width).collect { |entry| entry[1].value } };
// dsp:begin mxLaneClip
// Deux phases de la même non-linéarité, sans modifier la fréquence du serveur.
~mxLaneClipDef = { |width, twice|
  var kind = if(twice) { \laneClip2x } { \laneClip };
  SynthDef(~mxDefName.(kind,width), { |bus, thresholdDb=0, soft=0, startPct=0|
    var route = ~mxChannelRoute.(Sanitize.ar(~mxIn.(bus,width))), input = route[0], limit = thresholdDb.dbamp;
    var start = limit * (startPct / 100), span = limit - start;
    // À 100 %, le terme en tanh est nul. Éviter la division par zéro dans les deux branches.
    var divisor = span + (span <= 0);
    var smooth = { |x|
      var linear = x.clip(start.neg, start);
      linear + (((x - linear) / divisor).tanh * span)
    };
    var shape = { |x| Select.ar(soft, [Clip.ar(x,limit.neg,limit), smooth.(x)]) };
    var delayed = { |x| Array.fill(8, { var y = x; x = Delay1.ar(x); y }) };
    // Demi-bande FIR : 8 coefficients de la phase décalée de 3,5 échantillons.
    var weights = Array.fill(8,{ |i|
      var t = i - 3.5;
      (pi*t).sin / (pi*t) * (1 + (pi*t/4).cos)
    }).normalizeSum;
    var interpolate = { |samples| Mix.new(samples * weights) };
    var even = input, odd, processed;
    if(twice) {
      var taps = delayed.(input);
      even = taps[4]; odd = interpolate.(taps);
      // Alignement à 7 échantillons. Le dernier Clip borne aussi les rebonds du FIR.
      processed = Clip.ar((delayed.(shape.(even))[3] + interpolate.(delayed.(shape.(odd)))) * 0.5,limit.neg,limit);
    } {
      processed = shape.(even);
    };
    if(UGen.buildSynthDef.metadata[\mxOfflineResponse] != true) {
      var tick = Impulse.kr(10);
      var peak = Peak.kr((even.asArray ++ (odd ? []).asArray).collect(_.abs).reduce(\max),tick);
      var gain = Select.kr(soft, [peak.min(limit), smooth.(peak)]) / Select.kr(peak > 0,[1,peak]);
      SendReply.kr(tick,'/mx/gain-reduction',Select.kr(peak > 0,[1,gain]),-1);
    };
    ~mxReplaceOut.(bus,route[1].(processed));
  })
};
// dsp:end mxLaneClip
// dsp:begin mxLaneFile
// Lecteur de fichier : lecture en continu depuis le disque, à la vitesse corrigée par BufRateScale (rééchantillonnage
// cubique de VDiskIn quand la fréquence du fichier diffère de celle du serveur). Un fichier mono alimente tous les
// canaux ; un fichier plus large que le couloir est replié canal par canal et atténué en proportion.
~mxLaneFileDef = { |width, channels, nrtInput=false, inputOffset|
  SynthDef(~mxDefName.(("laneFile" ++ channels).asSymbol, width), { |bus, buf, playing=0, loop=1, replace=0, level=1|
    var input = In.ar(bus, width);
    var run = VarLag.kr(playing, 0.01, warp:\linear);
    // scsynth -N places matching file channels immediately after the output buses.
    var file = if(nrtInput) { In.ar(inputOffset ? width, channels).asArray } {
      VDiskIn.ar(channels, buf, BufRateScale.kr(buf) * (run > 0), loop).asArray
    };
    var fold = (width / channels).min(1);
    var sig = Array.fill(width, { |i|
      var sources = (0..(channels-1)).select { |j| (j % width) == i };
      if(sources.isEmpty) { file[i % channels] } { sources.collect { |j| file[j] }.sum * fold }
    });
    ReplaceOut.ar(bus, (input * (1 - (replace * run))) + (Sanitize.ar(sig) * level * run));
  })
};
// dsp:end mxLaneFile
// Ouvre le fichier et prépare son tampon de lecture. Renvoie (buffer, name, channels, added) ; échoue si le fichier est illisible.
~mxLaneFileCue = { |path, width|
  var server = ~mxServer, file = SoundFile.openRead(path), channels, name, added, buffer;
  if(file.isNil) { Error("Fichier audio illisible (WAV, AIFF ou FLAC attendu) : " ++ path).throw };
  channels = file.numChannels; file.close;
  if(channels < 1) { Error("Fichier audio sans canal : " ++ path).throw };
  name = ~mxDefName.(("laneFile" ++ channels).asSymbol, width);
  added = ~mxLoadDefs.([[name, { ~mxLaneFileDef.(width, channels) }]]);
  // L'appelant confirme le vrai lecteur, pas un Synth de vérification supplémentaire.
  try {
    buffer = Buffer.cueSoundFile(server, path, 0, channels, 65536);
    ~mxSync.(server);
  } { |error|
    if(buffer.notNil) { ~mxLaneFileRelease.([buffer]) };
    ~mxForgetDefs.(added);
    error.throw;
  };
  (buffer: buffer, name: name, channels: channels, added: added)
};
// Tampons de lecture : fermés et libérés après la libération des nœuds qui les lisent.
~mxLaneFileRelease = { |buffers|
  if(buffers.notEmpty) { SystemClock.sched(0.2, { buffers.do { |b| b.close; b.free }; nil }) };
};
// Envoie un bundle suivi de /n_query sur `nodeID` et rend la réponse /n_info [id, parent, prev, next, ...]
// ou nil si scsynth répond /fail (nœud absent). Sans aucune réponse dans ~mxSynthDefTimeout, lève une erreur.
~mxLaneNodeQuery = { |bundle, nodeID|
  var server = ~mxServer, cond = Condition(false), answered = false, reply, info, fail;
  info = OSCFunc({ |msg| if(msg[1] == nodeID) { reply = msg[1..]; answered = true; cond.test = true; cond.signal } }, '/n_info', server.addr);
  fail = OSCFunc({ |msg| if(msg[1] == '/n_query') { answered = true; cond.test = true; cond.signal } }, '/fail', server.addr);
  server.sendBundle(nil, *(bundle ++ [['/n_query', nodeID]]));
  SystemClock.sched(~mxSynthDefTimeout, { cond.test = true; cond.signal; nil });
  cond.wait; info.free; fail.free;
  if(answered.not) { Error("Aucune réponse scsynth pour le nœud " ++ nodeID).throw };
  reply
};
// « Revenir au début » : un nouveau lecteur, relu depuis le début, est créé en pause juste avant l'ancien `old`.
// Sa présence et sa place sont vérifiées avant la bascule. En cas de refus, l'ancien lecteur reste en service.
// Rend (node, buffer, name) ; l'appelant libère l'ancien nœud et son tampon.
~mxFileNodeRestart = { |old, path, width, bus, args, label|
  var cue = ~mxLaneFileCue.(path, width), node = Synth.basicNew(cue[\name], ~mxServer), reply;
  var switchSent = false, nodeMayExist = true, confirmed = false;
  try {
    reply = ~mxLaneNodeQuery.([
      node.newMsg(old, [\bus, bus, \buf, cue[\buffer].bufnum] ++ ~mxForDef.(cue[\name], args.asKeyValuePairs, false), \addBefore),
      node.runMsg(false)
    ], node.nodeID);
    nodeMayExist = reply.notNil;
    if(reply.isNil or: { reply[3] != old.nodeID }) { Error("Lecteur de fichier non confirmé par scsynth : " ++ label).throw };
    confirmed = true;
    switchSent = true;
    reply = ~mxLaneNodeQuery.([node.runMsg(true), old.runMsg(false)], node.nodeID);
    if(reply.isNil or: { reply[3] != old.nodeID }) { Error("Basculement du lecteur de fichier non confirmé : " ++ label).throw };
  } { |error|
    var recovery = if(switchSent) { [old.runMsg(true)] } { [] };
    if(nodeMayExist) { recovery = recovery.add(node.freeMsg) };
    if(recovery.notEmpty) { ~mxServer.sendBundle(nil, *recovery) };
    if(confirmed.not) { ~mxForgetDefs.(cue[\added]) };
    ~mxLaneFileRelease.([cue[\buffer]]);
    error.throw;
  };
  (node: node, buffer: cue[\buffer], name: cue[\name])
};
~mxLaneFileRestart = { |scope,id,step,args|
  var owner = switch(scope.asSymbol,\source,{ ~mxSource.(id) },\output,{ ~mxOutputs[id.asSymbol] },\bus,{ ~mxLaneBuses[id] });
  var program = owner !? { owner[\laneProgram] }, entry = program !? { program[\files][step] }, old, fresh;
  if(entry.isNil) { Error("Lecteur de fichier absent : " ++ step).throw };
  old = entry[\node];
  fresh = ~mxFileNodeRestart.(old, entry[\path], owner[\width] ? 2, entry[\bus], args, step);
  old.free;
  ~mxLaneFileRelease.([entry[\buffer]]);
  program[\buffers].remove(entry[\buffer]); program[\buffers].add(fresh[\buffer]);
  program[\nodes].remove(old); program[\nodes].add(fresh[\node]);
  program[\info][fresh[\node].nodeID] = program[\info].removeAt(old.nodeID);
  program[\anchors][step] = fresh[\node];
  entry[\node] = fresh[\node]; entry[\buffer] = fresh[\buffer];
};
// Source fichier : l'étape d'entrée est un lecteur de fichier (remplacement complet, niveau 1) au lieu de SoundIn.
~mxSourceFileSet = { |id, args|
  var source = ~mxSource.(id);
  if(source[\file].isNil) { Error("La source " ++ id ++ " ne lit pas de fichier").throw };
  source[\nodes][\input].set(*~mxForDef.(source[\nodes][\input].defName.asSymbol, args.asKeyValuePairs, false, true));
  true
};
~mxSourceFileRestart = { |id, args|
  var source = ~mxSource.(id), old, fresh;
  if(source[\file].isNil) { Error("La source " ++ id ++ " ne lit pas de fichier").throw };
  old = source[\nodes][\input];
  fresh = ~mxFileNodeRestart.(old, source[\file][\path], source[\width], source[\bus].index,
    args.copy.put(\replace, 1).put(\level, 1), id);
  old.free;
  ~mxLaneFileRelease.([source[\file][\buffer]]);
  source[\nodes][\input] = fresh[\node];
  source[\file][\buffer] = fresh[\buffer];
  true
};
// Enregistreur de fichier d'une étape (programme de couloir installé).
~mxLaneRecordEntry = { |scope,id,step|
  var owner = switch(scope.asSymbol,\source,{ ~mxSource.(id) },\output,{ ~mxOutputs[id.asSymbol] },\bus,{ ~mxLaneBuses[id] });
  var entry = owner !? { owner[\laneProgram] } !? { |program| program[\records] } !? { |records| records[step] };
  if(entry.isNil) { Error("Enregistreur de fichier absent : " ++ step).throw };
  entry
};
// Démarrer : fichier WAV ouvert par scsynth (en-tête écrit), puis nœud relancé sur ce tampon. La valeur de `buf`
// est relue dans scsynth avant de répondre « recording|<fréquence> ». En cas d'échec, le fichier est refermé.
~mxLaneRecordStart = { |scope,id,step,path,sampleFormat|
  var entry = ~mxLaneRecordEntry.(scope,id,step), server = ~mxServer, buffer, actual, cond = Condition(false), reply;
  if(entry[\buffer].notNil) { Error("Enregistrement déjà en cours : " ++ step).throw };
  buffer = Buffer.alloc(server, 65536, entry[\width]);
  server.sync;
  buffer.write(path, "wav", sampleFormat, 0, 0, true);
  server.sync;
  if(File.exists(path).not) { buffer.free; Error("Ouverture du fichier impossible : " ++ path).throw };
  reply = OSCFunc({ |msg| actual = msg[3]; cond.test = true; cond.signal },
    '/n_set', server.addr, argTemplate:[entry[\node].nodeID, \buf]).oneShot;
  server.sendBundle(nil, ['/n_set', entry[\node].nodeID, \buf, buffer.bufnum], entry[\node].runMsg(true),
    ['/s_get', entry[\node].nodeID, \buf]);
  SystemClock.sched(~mxSynthDefTimeout, { cond.test = true; cond.signal; nil });
  cond.wait; reply.free;
  if(actual != buffer.bufnum) {
    entry[\node].run(false); server.sync;
    ~mxLaneFileRelease.([buffer]);
    Error("Enregistreur de fichier non confirmé par scsynth : " ++ step).throw
  };
  entry[\buffer] = buffer; entry[\path] = path;
  "recording|" ++ server.sampleRate.asInteger
};
// Arrêter : le nœud DiskOut est libéré (sa destruction écrit les dernières trames du tampon), puis le fichier
// est fermé (en-tête définitif). Un nœud suspendu neuf prend sa place pour le prochain enregistrement.
~mxLaneRecordStop = { |scope,id,step|
  var owner = switch(scope.asSymbol,\source,{ ~mxSource.(id) },\output,{ ~mxOutputs[id.asSymbol] },\bus,{ ~mxLaneBuses[id] });
  var entry = ~mxLaneRecordEntry.(scope,id,step), program = owner[\laneProgram], server = ~mxServer;
  var buffer = entry[\buffer], old = entry[\node], node, reply;
  if(buffer.isNil) { Error("Aucun enregistrement en cours : " ++ step).throw };
  node = Synth.basicNew(old.defName, server);
  reply = ~mxLaneNodeQuery.([node.newMsg(old, [\bus, entry[\bus]], \addBefore), node.runMsg(false), old.freeMsg], node.nodeID);
  if(reply.isNil) { Error("Enregistreur de remplacement non confirmé : " ++ step).throw };
  program[\nodes].remove(old); program[\nodes].add(node);
  program[\info][node.nodeID] = program[\info].removeAt(old.nodeID);
  if(program[\anchors][step] === old) { program[\anchors][step] = node };
  entry[\node] = node;
  server.sync;
  buffer.close; server.sync;
  buffer.free; server.sync;
  entry[\buffer] = nil;
  "stopped"
};
~mxLaneRecordOwners = {
  var owners = List.new;
  ~mxSources !? { |sources| sources.do { |s| owners.add(s) } };
  ~mxOutputs !? { |outputs| outputs.do { |o| owners.add(o) } };
  ~mxLaneBuses !? { |buses| buses.do { |b| owners.add(b) } };
  owners
};
// Enregistreurs dont le fichier est ouvert : "active" suivi des étapes, séparées par "|".
~mxLaneRecordActive = {
  var steps = List.new;
  ~mxLaneRecordOwners.value.do { |owner|
    (owner[\laneProgram] !? { |p| p[\records] } ? ()).keysValuesDo { |step,record|
      if(record[\buffer].notNil) { steps.add(step) }
    }
  };
  (["active"] ++ steps.asArray).join("|")
};
// Arrêt du moteur : ferme tous les fichiers en cours tant que scsynth tourne encore.
~mxLaneRecordCloseAll = {
  var server = ~mxServer, count = 0;
  ~mxLaneRecordOwners.value.do { |owner|
    (owner[\laneProgram] !? { |p| p[\records] } ? ()).do { |record|
      if(record[\buffer].notNil) {
        // Libérer le nœud d'abord : DiskOut écrit ses dernières trames à sa destruction.
        record[\node].free; server.sync;
        record[\buffer].close; server.sync; record[\buffer].free; server.sync;
        record[\buffer] = nil; count = count + 1;
      }
    }
  };
  "closed|" ++ count
};
~mxLaneBands = Dictionary.new;
~mxLaneChoice = { |scope,id,step,value|
  var owner = switch(scope.asSymbol,\source,{ ~mxSource.(id) },\output,{ ~mxOutputs[id.asSymbol] },\bus,{ ~mxLaneBuses[id] });
  var node = owner[\laneProgram][\anchors][step], actual, cond = Condition(false);
  var reply = OSCFunc({ |msg| actual = msg[3]; cond.test = true; cond.signal },
    '/n_set',~mxServer.addr,argTemplate:[node.nodeID,\selectedB]).oneShot;
  ~mxServer.sendBundle(nil,['/n_set',node.nodeID,\selectedB,value],['/s_get',node.nodeID,\selectedB]);
  SystemClock.sched(~mxSynthDefTimeout,{ cond.test = true; cond.signal; nil });
  cond.wait; reply.free;
  if(actual != value) { Error("Choix A/B non confirmé").throw };
};
// Réglage en place d'une étape du programme de couloir (structure inchangée) : contrôles du premier nœud de l'étape.
~mxLaneSet = { |scope,id,step,args|
  var owner = switch(scope.asSymbol,\source,{ ~mxSource.(id) },\output,{ ~mxOutputs[id.asSymbol] },\bus,{ ~mxLaneBuses[id] });
  var node = owner[\laneProgram] !? { |program| program[\anchors][step] };
  var pairs;
  if(node.isNil) { Error("Étape de couloir absente : " ++ step).throw };
  pairs = ~mxForDef.(node.defName.asSymbol, args.asKeyValuePairs, false, true);
  if(pairs.notEmpty) { node.set(*pairs) };
};
~mxLaneMeterTargets = Dictionary.new;
~mxLaneGainTargets = Dictionary.new;
~mxLaneForget = { |program|
  if(program.notNil) {
    program[\bands].keysValuesDo { |id,record|
      if(~mxLaneBands[id] === record) { ~mxLaneBands.removeAt(id) }
    };
    program[\buses].do(_.free);
    ~mxLaneFileRelease.(program[\buffers] ? []);
    // Enregistrements en cours : le nœud est libéré avec le programme, puis le fichier est fermé.
    ~mxLaneFileRelease.((program[\records] ? ()).values.collect { |record| record[\buffer] }.reject(_.isNil));
    program[\nodes].do { |n| ~mxLaneMeterTargets.removeAt(n.nodeID); ~mxLaneGainTargets.removeAt(n.nodeID) };
  }
};

~mxLaneInstall = { |scope,id,plan,variants|
  var server = ~mxServer, owner = switch(scope.asSymbol,
    \source,{ ~mxSource.(id) }, \output,{ ~mxOutputs[id.asSymbol] }, \bus,{ ~mxLaneBuses[id] });
  var width = owner[\width] ? 2, group = owner[\group] ?? { ~mxOutputGroup };
  var old = owner[\laneProgram], program = (buses:List.new,nodes:List.new,bands:Dictionary.new,info:Dictionary.new,buffers:List.new,files:Dictionary.new);
  var entries = Dictionary.new, anchors = Dictionary.new, builds = List.new, oldNodes = if(old.isNil) { [] } { old[\nodes] };
  var query = { |messages| ~mxQueryStageGroup.(group,messages,scope != "bus") };
  var tree, prepare = List.new, switched = false, added = [], confirmed = false, preparedSent = false, switchSent = false;
  var restoreMoves = List.new;
  // Enregistreurs en cours dans l'ancien programme : le même nœud DiskOut est déplacé dans le nouveau, pour
  // que le fichier continue sans coupure. Il ne fait pas partie des nœuds suspendus ou libérés à la bascule.
  // Seuls les enregistreurs encore présents dans le nouveau plan sont repris ; les autres sont suspendus et
  // libérés avec l'ancien programme, puis leur fichier est fermé.
  // Un enregistreur repris n'est déplacé (place et bus) que dans le paquet de bascule : jusque-là il continue
  // d'écrire le signal de l'ancien programme.
  var carried = Dictionary.new, idle = List.new, planned = Set.new, moves = List.new, pendingAt = Dictionary.new;
  // Enregistreurs suspendus de l'ancien programme : ils restent suspendus si l'installation échoue.
  var oldIdle = if(old.notNil and: { old[\records].notNil }) {
    old[\records].values.select { |record| record[\buffer].isNil }.collect { |record| record[\node] }
  } { [] };
  plan[\blocks].do { |block| block[\ops].do { |op| if(op[\kind].asSymbol == \laneRecord) { planned.add(op[\id]) } } };
  if(old.notNil and: { old[\records].notNil }) {
    old[\records].keysValuesDo { |step,record|
      if(record[\buffer].notNil and: { record[\width] == width } and: { planned.includes(step) }) { carried[step] = record }
    }
  };
  oldNodes = oldNodes.reject { |n| carried.values.any { |record| record[\node] === n } };
  program[\records] = Dictionary.new;
  try {
    if(plan[\blocks].notEmpty) {
      var kinds = plan[\blocks].collect { |block|
        block[\ops].select { |op| op[\definition].isNil }.collect { |op| op[\kind].asSymbol }
      }.flat.asSet;
      var factories = ~mxLaneFactories.(width).select { |entry| kinds.includes(entry[0]) }
        .collect { |entry| [~mxDefName.(entry[0],width), entry[1]] };
      if(kinds.includes(\laneClip)) {
        factories = factories.add([~mxDefName.(\laneClip,width), { ~mxLaneClipDef.(width,false) }])
      };
      if(kinds.includes(\laneClip2x)) {
        factories = factories.add([~mxDefName.(\laneClip2x,width), { ~mxLaneClipDef.(width,true) }])
      };
      // Les traitements natifs partagent les mêmes constructeurs que les étages fixes.
      factories = factories ++ ~mxSourceFactoriesFor.(width, kinds.asArray.reject { |kind| kind.asString.beginsWith("lane") });
      // Les vrais nœuds candidats seront vérifiés ensemble ci-dessous : aucune instanciation de test.
      added = ~mxLoadDefs.(factories ++ (variants ? []));
    };
    // Lecteurs de fichier : tampon ouvert et SynthDef à la largeur du fichier, avant la création des nœuds.
    plan[\blocks].do { |block| block[\ops].do { |op|
      if(op[\kind].asSymbol == \laneFile) {
        var cue = ~mxLaneFileCue.(op[\path], width);
        added = added ++ cue[\added];
        program[\buffers].add(cue[\buffer]);
        program[\files][op[\id]] = (path: op[\path], buffer: cue[\buffer], name: cue[\name]);
      }
    } };
    plan[\busCount].do {
      var allocated = Bus.audio(server,width);
      if(allocated.isNil or: { allocated.index.isNil }) { Error("Plus de bus audio privés pour les bandes").throw };
      program[\buses].add(allocated)
    };
    plan[\blocks].do { |block|
      var target = block[\anchors].collect { |stage| (owner[\nodes] ? ()) [stage.asSymbol] }.detect(_.notNil) ?? { owner[\writer] };
      var root = owner[\bus];
      var busAt = { |index| if(index == 0) { root } { program[\buses][index-1] } };
      var pending;
      if(target.isNil) { Error("Ancre audio de couloir absente").throw };
      // Les blocs d'une même ancre se suivent : le successeur d'un enregistreur peut être dans le bloc suivant.
      if(pendingAt[target.nodeID].isNil) { pendingAt[target.nodeID] = List.new };
      pending = pendingAt[target.nodeID];
      block[\ops].do { |op|
        var kind = op[\kind].asSymbol, file = if(kind == \laneFile) { program[\files][op[\id]] }, name = if(file.notNil) { file[\name] } { if(op[\definition].notNil) {
          op[\definition].replace("{width}",width.asString).asSymbol
        } { ~mxDefName.(kind,width) } };
        var keep = if(kind == \laneRecord) { carried[op[\id]] };
        var node = keep !? { keep[\node] } ?? { Synth.basicNew(name,server) }, bus = busAt.(op[\bus]), io = [\bus,bus.index];
        if(file.notNil) { io = io ++ [\buf, file[\buffer].bufnum]; file[\node] = node; file[\bus] = bus.index };
        // Place d'un enregistreur repris : juste avant le nœud qui le suit pour la même ancre, sinon avant l'ancre.
        pending.do { |move| move[\successor] = node }; pending.clear;
        if(keep.notNil) {
          var move = (node: node, target: target, bus: bus.index, oldBus: keep[\bus]);
          moves.add(move); pending.add(move);
        };
        [\low,\high,\left,\right].do { |key| if(op[key].notNil) { io = io ++ [key,busAt.(op[key]).index] } };
        if(op[\hz].notNil) {
          if((op[\hz] <= 0) or: { op[\hz] >= (server.sampleRate / 2) }) { Error("Coupure hors du domaine de Nyquist").throw };
          io = io ++ [\hz,op[\hz]]
        };
        if(op[\args].notNil) { io = io ++ ~mxForDef.(name,op[\args].asKeyValuePairs,false) };
        if(op[\id].notNil and: { anchors[op[\id]].isNil }) { anchors[op[\id]] = node };
        if(kind == \laneRecord) {
          program[\records][op[\id]] = (node: node, bus: bus.index, width: width, path: keep !? { keep[\path] }, carried: keep !? { keep[\buffer] });
          if(keep.isNil) { idle.add(node) };
        };
        if(keep.isNil) { program[\nodes].add(node) };
        program[\info][node.nodeID] = (kind:kind,bus:bus.index,meter:op[\meter],step:op[\sumId] ? op[\id]);
        if(op[\meter].notNil) { anchors[op[\meter]] = node };
        // Dernier producteur avant les traitements, y compris si le premier est un VST3.
        if(kind == \laneSplit) { entries[op[\low]] = node; entries[op[\high]] = node };
        // Répartiteur parallèle : la copie du signal produit l'entrée de chaque branche.
        if(kind == \laneTap) { entries[op[\left]] = node };
        if(kind == \lanePhase) { entries[op[\bus]] = node };
        if(op[\bands].notNil) {
          op[\bands].do { |pair| program[\bands][pair[0]] = (group:group,bus:busAt.(pair[1]),width:width,writer:anchors[pair[0]],entry:entries[pair[1]],anchors:anchors) }
        };
        if(keep.isNil) {
          prepare.add(node.newMsg(target,io,\addBefore)); prepare.add(node.runMsg(false));
          builds.add([node,name,target])
        }
      }
    };
    // Les candidats sont suspendus jusqu'à confirmation de leur identité et de leur place.
    if(prepare.notEmpty) {
      preparedSent = true;
      tree = query.(prepare.asArray);
    };
    builds.do { |row|
      var i = tree.detectIndex { |item| item[0] == row[0].nodeID };
      var j = tree.detectIndex { |item| item[0] == row[2].nodeID };
      if(i.isNil or: { j.isNil } or: { i >= j } or: { tree[i][2].asSymbol != row[1] }) {
        Error("Nœud de couloir non confirmé : " ++ row[1]).throw
      }
    };
    confirmed = true;
    if(moves.notEmpty) {
      // La réponse de préparation contient déjà l'ordre effectif. Sans nouveau nœud, le lire
      // uniquement parce que le déplacement des enregistreurs peut devoir être annulé.
      var order = (if(preparedSent) { tree } { query.([]) }).collect(_.first);
      var candidates = program[\nodes].collect(_.nodeID).asSet;
      order = order.reject { |id| candidates.includes(id) };
      if(moves.any { |move|
        var index = order.indexOf(move[\node].nodeID);
        index.isNil or: { index == (order.size - 1) }
      }) { Error("Position précédente d'un enregistreur non confirmée").throw };
      // Le successeur précédent peut lui-même être repris : remettre d'abord le dernier.
      order.reverseDo { |id|
        var move = moves.detect { |item| item[\node].nodeID == id };
        if(move.notNil) {
          restoreMoves.add(['/n_before', id, order[order.indexOf(id)+1]]);
          restoreMoves.add(['/n_set', id, \bus, move[\oldBus]]);
        };
      };
    };
    // Déplacements dans l'ordre inverse : le successeur d'un enregistreur repris est déjà à sa place.
    switchSent = true;
    tree = query.(oldNodes.collect(_.runMsg(false)).asArray
      ++ moves.reverse.collect { |move| [['/n_before', move[\node].nodeID, (move[\successor] ?? { move[\target] }).nodeID],
        ['/n_set', move[\node].nodeID, \bus, move[\bus]]] }.flatten(1).asArray
      ++ program[\nodes].reject { |n| idle.includes(n) }.collect(_.runMsg(true)).asArray);
    switched = true;
    // Les enregistreurs repris passent au nouveau programme avec leur fichier ouvert.
    program[\records].keysValuesDo { |step,record|
      if(record[\carried].notNil) {
        record[\buffer] = record.removeAt(\carried);
        program[\nodes].add(record[\node]);
        old[\nodes].remove(record[\node]);
        old[\records].removeAt(step);
      }
    };
    // Le nouveau programme est confirmé. Publier sa référence réelle avant d'envoyer
    // la libération de l'ancien : une réponse perdue ne peut pas ressusciter ses nœuds.
    owner[\laneProgram] = program;
    program[\anchors] = anchors;
    program[\bands].keysValuesDo { |key,value| ~mxLaneBands[key] = value };
    program[\info].keysValuesDo { |node,info|
      if(info[\meter].notNil) { ~mxLaneMeterTargets[node] = info[\meter] };
      if([\dyn,\inputCompressor,\laneClip,\laneClip2x].includes(info[\kind])) { ~mxLaneGainTargets[node] = info[\step] };
    };
    // Les anciens nœuds sont suspendus et leur libération est envoyée avant celle des
    // ressources associées. Même si la réponse finale manque, les ressources ne restent
    // pas orphelines et le programme confirmé ne change pas.
    protect {
      if(oldNodes.notEmpty) { query.(oldNodes.collect(_.freeMsg).asArray) };
    } { ~mxLaneForget.(old) };
  } { |error|
    if(confirmed.not) { ~mxForgetDefs.(added) };
    if(switched.not) {
      var recovery = if(switchSent) { restoreMoves.asArray ++
        oldNodes.reject { |n| oldIdle.includes(n) }.collect(_.runMsg(true)).asArray } { [] };
      if(preparedSent) { recovery = recovery ++ program[\nodes].collect(_.freeMsg).asArray };
      // Aucun changement de l'ancien programme avant l'envoi de la bascule.
      protect {
        if(recovery.notEmpty) { query.(recovery) };
      } { ~mxLaneForget.(program) };
    };
    error.throw;
  };
  true
};
