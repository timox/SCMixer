// Inserts VST3 stéréo dans le groupe de la source, juste avant le mix.
(
~mxVstSlots = Dictionary.new;
~mxVstDefsReady = false;
~mxVstEnsureDefs = {
  if(~mxVstDefsReady.not) {
    // dsp:begin mx_vst3_2
    SynthDef(\mx_vst3_2, { |inBus, outBus|
      ReplaceOut.ar(outBus, VSTPlugin.ar(In.ar(inBus, 2), 2));
    }).add;
    // dsp:end mx_vst3_2
    // dsp:begin mx_vst3_return_2
    SynthDef(\mx_vst3_return_2, { |bus, wetBus, bypass=1|
      ReplaceOut.ar(bus, Select.ar(bypass, [In.ar(wetBus, 2), In.ar(bus, 2)]));
    }).add;
    // dsp:end mx_vst3_return_2
    ~mxSync.(~mxServer);
    ~mxVstDefsReady = true;
  };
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
~mxVstRemove = { |sourceId, instanceId|
  var source = ~mxSource.(sourceId), slot = ~mxVstSlots[instanceId], tree, ids, messages, known;
  if(slot.isNil) {
    // Une ouverture peut échouer avant l'allocation du slot. Toute présence non attribuée empêche la confirmation.
    known = source[\nodes].values.collect(_.nodeID);
    tree = ~mxQueryStageGroup.(source[\group]);
    if(tree.any { |row| known.includes(row[0]).not and: { ~mxVstNodeInfo.(sourceId, row[0]).isNil } }) {
      Error("Nœud inconnu dans la chaîne : retrait VST3 non confirmé").throw
    };
    ~mxVstVerifyMix.(source, tree);
  } {
    if(slot[\source] !== source) { Error("Instance VST3 attribuée à une autre source").throw };
    while { slot[\removing] == true } { 0.02.wait };
    slot[\removing] = true;
    protect {
      ids = [slot[\fx].nodeID, slot[\selector].nodeID];
      tree = ~mxQueryStageGroup.(source[\group]);
      messages = tree.select { |row| ids.includes(row[0]) }.collect { |row| ['/n_free', row[0]] };
      if(messages.notEmpty) { tree = ~mxQueryStageGroup.(source[\group], messages) };
      if(tree.any { |row| ids.includes(row[0]) }) { Error("Nœud VST3 restant dans la chaîne").throw };
      ~mxVstVerifyMix.(source, tree);
      if(slot[\direct] != true) {
        slot[\wet].free;
        slot[\controller] = nil;
        slot[\direct] = true;
      };
    } { slot[\removing] = false };
  };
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
~mxVstOpen = { |sourceId, instanceId, pluginPath|
  var source = ~mxSource.(sourceId), slot, group, mix, fx, selector, wet, controller, tree, ready;
  var position, deadline, ports;
  if(source[\width] != 2) { Error("L’insert VST3 attend une source stéréo").throw };
  if(~mxVstSlots[instanceId].notNil and: { ~mxVstSlots[instanceId][\direct] != true }) { Error("Instance VST3 déjà ouverte").throw };
  ~mxVstEnsureDefs.();
  group = source[\group]; mix = source[\nodes][\mix];
  wet = Bus.audio(~mxServer, 2);
  if(wet.index.isNil) { Error("Bus de retour VST3 indisponible").throw };
  fx = Synth.basicNew(\mx_vst3_2, ~mxServer);
  selector = Synth.basicNew(\mx_vst3_return_2, ~mxServer);
  slot = (sourceId: sourceId, source: source, fx: fx, selector: selector, wet: wet);
  ~mxVstSlots[instanceId] = slot;
  try {
    tree = ~mxQueryStageGroup.(group, [
      fx.newMsg(mix, [\inBus, source[\bus].index, \outBus, wet.index], \addBefore),
      selector.newMsg(fx, [\bus, source[\bus].index, \wetBus, wet.index, \bypass, 1], \addAfter)
    ]);
    position = tree.detectIndex { |row| row[0] == fx.nodeID };
    if(position.isNil or: { tree[position][2].asSymbol != \mx_vst3_2 }
      or: { tree[position+1][0] != selector.nodeID } or: { tree[position+1][2].asSymbol != \mx_vst3_return_2 }
      or: { tree[position+2][0] != mix.nodeID }) { Error("Ordre des nœuds VST3 non confirmé").throw };
    ports = [[fx.nodeID, \vst, nil, -1, nil, instanceId, -1], [selector.nodeID, \vstReturn, nil, -1, nil, instanceId, -1]];
    ~mxSignalPorts.(ports);
    if(ports[0][3] != source[\bus].index or: { ports[0][4] != [wet.index] }
      or: { ports[1][3] != wet.index } or: { ports[1][4] != [source[\bus].index] }) {
      Error("Câblage du retour VST3 non confirmé").throw
    };
    controller = VSTPluginController(fx);
    slot[\controller] = controller;
    controller.pluginCrashed = {
      ready = false;
      fork {
        if(~mxVstSlots[instanceId] === slot and: { slot[\direct] != true }) {
          try { ~mxVstRemove.(sourceId, instanceId) } { |err| err.reportError };
        };
      };
    };
    controller.open(pluginPath, editor: true, mode: \sandbox, action: { |item, ok| ready = ok });
    deadline = Main.elapsedTime + ~mxSyncTimeout;
    while { ready.isNil and: { Main.elapsedTime < deadline } } { 0.02.wait };
    if(ready != true) { Error("Ouverture du VST3 non confirmée").throw };
    if(controller.info.inputs.isEmpty or: { controller.info.outputs.isEmpty } or: { controller.info.inputs[0].channels != 2 }
      or: { controller.info.outputs[0].channels != 2 } or: { controller.info.synth }) {
      Error("Un effet VST3 avec entrée et sortie principales stéréo est requis").throw
    };
    selector.set(\bypass, 0); ~mxSync.(~mxServer);
    if(ready != true or: { slot[\direct] == true }) { Error("L’instance VST3 s’est arrêtée pendant l’insertion").throw };
  } { |err|
    ~mxVstRemove.(sourceId, instanceId);
    err.throw;
  };
  "active"
};
~mxVstBypass = { |sourceId, instanceId, bypass|
  var slot = ~mxVstSlots[instanceId];
  if(slot.isNil or: { slot[\source] !== ~mxSource.(sourceId) } or: { slot[\direct] == true }) { Error("Instance VST3 inactive").throw };
  slot[\selector].set(\bypass, bypass.asInteger); ~mxSync.(~mxServer);
  true
};
)
