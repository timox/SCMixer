// Inserts de la largeur de la source, juste avant le mix.
(
~mxVstSlots = Dictionary.new;
// Une paire de définitions par disposition réellement demandée, dans la bibliothèque SC commune.
~mxVstEnsureDefs = { |width, pw|
  var fxName = ("mx_vst3_" ++ width ++ if(pw == width) { "" } { "_" ++ pw }).asSymbol;
  var returnName = ("mx_vst3_return_" ++ width).asSymbol;
  var fxFactory = if(pw == width) {
    {
      // dsp:begin mx_vst3_{width}
      SynthDef(fxName, { |inBus, outBus, bypass=0|
        ReplaceOut.ar(outBus, VSTPlugin.ar(In.ar(inBus, width).asArray, width, bypass));
      })
      // dsp:end mx_vst3_{width}
    }
  } {
    {
      // Un seul In et ReplaceOut ; les canaux hors de la plage de l'effet passent tels quels.
      SynthDef(fxName, { |inBus, outBus, first=0, bypass=0|
        var dry = In.ar(inBus, width).asArray;
        var wet = VSTPlugin.ar(Array.fill(pw, { |k| Select.ar(first + k, dry) }), pw, bypass).asArray;
        ReplaceOut.ar(outBus, dry.collect { |c, i|
          Select.ar((i >= first) * (i < (first + pw)), [c, Select.ar((i - first).clip(0, pw - 1), wet)])
        });
      })
    }
  };
  var added = ~mxLoadDefs.([[fxName, fxFactory], [returnName, {
    // dsp:begin mx_vst3_return_{width}
    SynthDef(returnName, { |bus, wetBus, bypass=1|
      ReplaceOut.ar(bus, Select.ar(bypass, [In.ar(wetBus, width), In.ar(bus, width)]));
    })
    // dsp:end mx_vst3_return_{width}
  }]]);
  [fxName, returnName, added]
};
~mxVstNodeInfo = { |sourceId, nodeId|
  var result;
  ~mxVstSlots.keysValuesDo { |id, slot|
    if(slot[\sourceId] == sourceId and: { slot[\direct] != true }) {
      if(slot[\fx].nodeID == nodeId) { result = ["vst", id] };
      if(slot[\selector].nodeID == nodeId) { result = ["vstReturn", id] };
    };
  };
  result
};
~mxVstVerifyMix = { |source, tree|
  var mix = source[\nodes][\mix], bus = source[\bus].index;
  var ports = [[mix.nodeID, \mix, nil, -1, nil]];
  if(tree.last[0] != mix.nodeID) { Error("Le mix ne termine plus la chaîne").throw };
  ~mxSignalPorts.(ports);
  if(ports[0][3] != bus) { Error("Bus d’entrée du mix non confirmé").throw };
};
~mxVstOwner = { |id|
  var owner = ~mxSources[id] ?? { (~mxLaneBands ? ()) [id] } ?? { (~mxLaneBuses ? ()) [id] };
  if(owner.isNil and: { (id == "master") or: { id == "cue" } }) { owner = ~mxOutputs[id.asSymbol] };
  if(owner.isNil) { Error("Couloir ou bande VST3 indisponible : " ++ id).throw };
  owner
};
~mxVstRemove = { |sourceId, instanceId|
  var source = ~mxVstOwner.(sourceId), slot = ~mxVstSlots[instanceId], tree, ids, messages, known;
  var group = source[\group] ?? { ~mxOutputGroup };
  if(slot.isNil) {
    // Une ouverture peut échouer avant l'allocation du slot. Toute présence non attribuée empêche la confirmation.
    if(~mxSources[sourceId].notNil) {
    known = source[\nodes].values.collect(_.nodeID) ++ (source[\laneProgram] ? ()) [\nodes].asArray.collect(_.nodeID);
    tree = ~mxQueryStageGroup.(group,nil,false);
    if(tree.any { |row| known.includes(row[0]).not and: { ~mxVstNodeInfo.(sourceId, row[0]).isNil } }) {
      Error("Nœud inconnu dans la chaîne : retrait VST3 non confirmé").throw
    };
    ~mxVstVerifyMix.(source, tree);
    };
  } {
    if(slot[\source] !== source) { Error("Instance VST3 attribuée à une autre source").throw };
    while { slot[\removing] == true } { 0.02.wait };
    slot[\removing] = true;
    protect {
      ids = [slot[\fx].nodeID, slot[\selector].nodeID];
      tree = ~mxQueryStageGroup.(group,nil,false);
      messages = tree.select { |row| ids.includes(row[0]) }.collect { |row| ['/n_free', row[0]] };
      if(messages.notEmpty) { tree = ~mxQueryStageGroup.(group, messages,false) };
      if(tree.any { |row| ids.includes(row[0]) }) { Error("Nœud VST3 restant dans la chaîne").throw };
      if(~mxSources[sourceId].notNil) { ~mxVstVerifyMix.(source, tree) };
      if(slot[\direct] != true) {
        slot[\wet].free;
        slot[\controller] = nil;
        slot[\direct] = true;
      };
    } { slot[\removing] = false };
  };
  ~mxLaneSpectrumRefresh.();
  "direct"
};
~mxVstForget = { |sourceId, instanceId|
  var slot = ~mxVstSlots[instanceId];
  if(slot.notNil) {
    if(slot[\sourceId] != sourceId or: { slot[\direct] != true }) { Error("Retrait direct non confirmé").throw };
    ~mxVstSlots.removeAt(instanceId);
  };
  "forgotten"
};
~mxVstClear = { |sourceId|
  ~mxVstSlots.keys.copy.do { |id|
    if(~mxVstSlots[id][\sourceId] == sourceId) {
      ~mxVstRemove.(sourceId, id);
      ~mxVstForget.(sourceId, id);
    };
  };
};
~mxVstController = { |sourceId, instanceId|
  var slot = ~mxVstSlots[instanceId];
  if(slot.isNil or: { slot[\sourceId] != sourceId } or: { slot[\direct] == true }) {
    Error("Instance VST3 indisponible").throw
  };
  slot[\controller]
};
~mxVstOrder = { |sourceId, blocks|
  var source = ~mxSource.(sourceId), anchor, moves = List.new, checks = List.new, tree;
  blocks.reverseDo { |block|
    if(block.isKindOf(Symbol)) {
      var node = source[\nodes][if(block == \bandCompressor) { \dyn } { block }];
      if(node.notNil) { anchor = node.nodeID };
    } {
      var slot = ~mxVstSlots[block];
      var node = ((source[\laneProgram] ? ()) [\anchors] ? ()) [block];
      if(node.notNil) { anchor = node.nodeID };
      if(slot.notNil and: { slot[\source] === source } and: { slot[\direct] != true }) {
        var fx = slot[\fx].nodeID, selector = slot[\selector].nodeID;
        if(anchor.isNil) { Error("Destination VST3 absente").throw };
        moves.add(['/n_before',fx,anchor]); moves.add(['/n_after',selector,fx]);
        checks.add([fx,selector,anchor]); anchor = fx;
      };
    };
  };
  if(moves.notEmpty) {
    tree = ~mxQueryStageGroup.(source[\group],moves.asArray).collect(_.first);
    checks.do { |expected|
      var position = tree.indexOf(expected[0]);
      if(position.isNil or: { tree.copyRange(position,position+2) != expected }) { Error("Ordre VST3 non confirme").throw };
    };
  };
};
~mxVstEditor = { |sourceId, instanceId, visible|
  var controller = ~mxVstController.(sourceId, instanceId);
  if(controller.haveEditor) {
    controller.editor(visible); ~mxSync.(~mxServer); "ok"
  } { "unavailable" }
};
~mxVstControls = { |sourceId, instanceId, filename, index, value|
  var controller = ~mxVstController.(sourceId, instanceId), count = controller.numParameters;
  var bytes = { |text| (text ? "").asString.ascii.asArray }, rows;
  if(index.notNil and: { (index < 0) or: { index >= count } }) { "index" } {
    if(index.notNil) { controller.set(index,value); ~mxSync.(~mxServer) };
    // Le contrôleur reçoit /vst_param pour chaque valeur et son affichage natif.
    count.do { |i| controller.parameterCache[i] = nil };
    count.div(16).do { |batch|
      controller.sendMsg('/param_query', batch * 16, 16); ~mxSync.(~mxServer)
    };
    if(count.mod(16) > 0) {
      controller.sendMsg('/param_query', count - count.mod(16), count.mod(16)); ~mxSync.(~mxServer)
    };
    rows = Array.fill(count, { |i|
      var param = controller.info.parameters[i], pair = controller.parameterCache[i];
      if(pair.isNil) { Error("Valeur VST3 non confirmee").throw };
      [bytes.(param.name), bytes.(param.label), pair[0], bytes.(pair[1])]
    });
    File.use(filename, "w", { |file| file.write([controller.haveEditor, rows].asCompileString) });
    "ok"
  }
};
~mxVstProgram = { |controller, filename, write|
  var done, deadline = Main.elapsedTime + ~mxSyncTimeout;
  var callback = { |ctrl, success| done = success };
  var sidecar = filename ++ ".params", count = controller.numParameters;
  if(write) { controller.writeProgram(filename, callback) } { controller.readProgram(filename, callback) };
  while { done.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
  if(done != true) { Error("Etat VST3 non confirme par l’hote").throw };
  if(write or: { File.exists(sidecar) }) {
    File.use(sidecar, if(write) { "w" } { "r" }, { |f|
      var first = 0;
      while { first < count } {
        var length = (count - first).min(32), values;
        var until = Main.elapsedTime + ~mxSyncTimeout;
        controller.getn(first, length, { |read| values = read });
        while { values.isNil and: { Main.elapsedTime < until } } { 0.01.wait };
        if(values.size != length) { Error("Parametres VST3 non confirmes").throw };
        values.do { |current, i|
          if(write) { f.write(current.asCompileString ++ "\n") } {
            var line = f.getLine, expected;
            if(line.isNil) { Error("Programme VST3 : parametres manquants").throw };
            expected = line.asFloat;
            if((expected-current).abs > 0.000001) { controller.set(first+i,expected) };
          };
        };
        first = first + length;
      };
      if(write.not and: { f.getLine.notNil }) { Error("Programme VST3 : nombre de parametres incompatible").throw };
    });
    controller.synth.server.sync;
  };
  "ok"
};
~mxVstCheckLayout = { |info, width|
  if(info.inputs.isEmpty or: { info.outputs.isEmpty } or: { info.inputs[0].channels != width }
    or: { info.outputs[0].channels != width } or: { info.synth }) {
    Error("VST3_LAYOUT : largeur demandée " ++ width ++ ", entrées " ++ info.inputs.collect(_.channels)
      ++ ", sorties " ++ info.outputs.collect(_.channels)).throw
  };
};
~mxVstSave = { |sourceId, instanceId, filename|
  ~mxVstProgram.(~mxVstController.(sourceId, instanceId), filename, true)
};
~mxVstOpen = { |sourceId, instanceId, pluginPath, programPath, bypass=false, before, first=0, pluginWidth|
  var source = ~mxVstOwner.(sourceId), slot, group, anchor, fx, selector, wet, controller, tree, ready;
  var position, deadline, ports, width = source[\width] ? 2;
  var pw = pluginWidth ? width;
  var defs, fxDef, returnDef, defsConfirmed = false;
  // Sans disposition en cache, la largeur du couloir est provisoire. Sonder le plug-in
  // avec le retour en direct avant de vérifier le décalage enregistré.
  var checkRange = {
    if((first < 0) or: { first + pw > width }) { Error("VST3_LAYOUT : largeur demandée " ++ width ++ ", entrées [" ++ pw ++ "], sorties [" ++ pw ++ "]").throw };
  };
  if(pluginWidth.notNil) { checkRange.() };
  if(~mxVstSlots[instanceId].notNil and: { ~mxVstSlots[instanceId][\direct] != true }) { Error("Instance VST3 déjà ouverte").throw };
  group = source[\group] ?? { ~mxOutputGroup };
  anchor = (source[\anchors] ? ()) [before] ?? { ((source[\laneProgram] ? ()) [\anchors] ? ()) [before] };
  anchor = anchor ?? { (source[\nodes] ? ()) [if(before == "bandCompressor") { \dyn } { (before ? "mix").asSymbol }] };
  if(anchor.isNil and: { before == "writer" }) { anchor = source[\writer] };
  if(anchor.isNil and: { ~mxVstSlots[before].notNil and: { ~mxVstSlots[before][\source] === source } }) {
    anchor = ~mxVstSlots[before][\fx];
  };
  if(anchor.isNil) { Error("Etape VST3 de destination absente").throw };
  defs = ~mxVstEnsureDefs.(width, pw);
  fxDef = defs[0]; returnDef = defs[1];
  wet = Bus.audio(~mxServer, width);
  if(wet.index.isNil) { Error("Bus de retour VST3 indisponible").throw };
  fx = Synth.basicNew(fxDef, ~mxServer);
  selector = Synth.basicNew(returnDef, ~mxServer);
  slot = (pluginPath: pluginPath, sourceId: sourceId, source: source, fx: fx, selector: selector, wet: wet, bus: source[\bus], width: width, pluginWidth: pw);
  ~mxVstSlots[instanceId] = slot;
  try {
    tree = ~mxQueryStageGroup.(group, [
      fx.newMsg(anchor, [\inBus, source[\bus].index, \outBus, wet.index, \first, first], \addBefore),
      selector.newMsg(fx, [\bus, source[\bus].index, \wetBus, wet.index, \bypass, 1], \addAfter)
    ],false);
    position = tree.detectIndex { |row| row[0] == fx.nodeID };
    if(position.isNil or: { tree[position][2].asSymbol != fxDef }
      or: { tree[position+1][0] != selector.nodeID } or: { tree[position+1][2].asSymbol != returnDef }
      or: { tree[position+2][0] != anchor.nodeID }) { Error("Ordre des nœuds VST3 non confirmé").throw };
    ports = [[fx.nodeID, \vst, nil, -1, nil, instanceId, -1], [selector.nodeID, \vstReturn, nil, -1, nil, instanceId, -1]];
    ~mxSignalPorts.(ports);
    if(ports[0][3] != source[\bus].index or: { ports[0][4] != [wet.index] }
      or: { ports[1][3] != wet.index } or: { ports[1][4] != [source[\bus].index] }) {
      Error("Câblage du retour VST3 non confirmé").throw
    };
    defsConfirmed = true;
    controller = VSTPluginController(fx);
    slot[\controller] = controller;
    // VSTPlugin signale lui-même la mort de son processus isolé : chemin direct, puis avis au moteur.
    controller.pluginCrashed = {
      ready = false;
      fork {
        if(~mxVstSlots[instanceId] === slot and: { slot[\direct] != true }) {
          try { ~mxVstRemove.(sourceId, instanceId) } { |err| err.reportError };
          NetAddr("127.0.0.1", ~mxRelayPort).sendMsg('/mx/vst-crash', instanceId);
        };
      };
    };
    controller.open(pluginPath, editor: true, mode: \sandbox, action: { |item, ok| ready = ok });
    deadline = Main.elapsedTime + ~mxSyncTimeout;
    while { ready.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
    if(ready != true) { Error("Ouverture du VST3 non confirmée").throw };
    ~mxVstCheckLayout.(controller.info,pw);
    checkRange.();
    if(programPath.notNil) { ~mxVstProgram.(controller, programPath, false) };
    ~mxVstSetBypass.(slot, bypass);
    if(ready != true or: { slot[\direct] == true }) { Error("L’instance VST3 s’est arrêtée pendant l’insertion").throw };
  } { |err|
    protect { ~mxVstRemove.(sourceId, instanceId) } {
      if(defsConfirmed.not) { ~mxForgetDefs.(defs[2]) };
    };
    err.throw;
  };
  ~mxLaneSpectrumRefresh.();
  "active"
};
// Désactivé : le retour reprend le direct et VSTPlugin suspend le plug-in (contournement dur, entrée recopiée) :
// le plug-in n'est plus appelé, ses commandes (état, paramètres, éditeur) restent servies.
~mxVstSetBypass = { |slot, bypass|
  var value = bypass.asBoolean.asInteger;
  ~mxServer.sendBundle(nil, [\n_set, slot[\fx].nodeID, \bypass, value], [\n_set, slot[\selector].nodeID, \bypass, value]);
  ~mxSync.(~mxServer);
};
// Le synthé partiel sélectionne la même plage à l’entrée et au retour. Conserver l’instance et son programme.
~mxVstChannels = { |sourceId, instanceId, first|
  var slot = ~mxVstSlots[instanceId], node, actual, reply, cond = Condition(false);
  if(slot.isNil or: { slot[\source] !== ~mxVstOwner.(sourceId) } or: { slot[\direct] == true }) { Error("Instance VST3 inactive").throw };
  if(slot[\pluginWidth] >= slot[\width] or: { first < 0 } or: { first + slot[\pluginWidth] > slot[\width] }) {
    Error("Canaux VST3 hors du couloir").throw
  };
  node = slot[\fx].nodeID;
  reply = OSCFunc({ |msg| actual = msg[3]; cond.test = true; cond.signal },
    '/n_set', ~mxServer.addr, argTemplate:[node,\first]).oneShot;
  ~mxServer.sendBundle(nil, ['/n_set',node,\first,first], ['/s_get',node,\first]);
  SystemClock.sched(~mxSynthDefTimeout,{ cond.test = true; cond.signal; nil });
  cond.wait; reply.free;
  if(actual != first) { Error("Canaux VST3 non confirmés").throw };
};
~mxVstBypass = { |sourceId, instanceId, bypass|
  var slot = ~mxVstSlots[instanceId];
  if(slot.isNil or: { slot[\source] !== ~mxVstOwner.(sourceId) } or: { slot[\direct] == true }) { Error("Instance VST3 inactive").throw };
  ~mxVstSetBypass.(slot, bypass);
  true
};
)
