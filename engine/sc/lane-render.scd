// Snapshot the running groups in server order. A Master export uses the external
// file, source Mix and Master writer. Legacy tap exports stop at their recorder.
{ |ownerId, stepId, filename, scope="source", readerId, renderPath|
  var owner = switch(scope.asSymbol,
    \source, { ~mxSources[ownerId] }, \bus, { ~mxLaneBuses[ownerId] }, \output, { ~mxOutputs[ownerId.asSymbol] });
  var full = renderPath.notNil, master = ~mxOutputs[\master];
  var program = owner[\laneProgram] ? (), record = if(full.not) { program[\records][stepId] };
  var group = owner[\group] ?? { ~mxOutputGroup }, width = owner[\width] ? 2;
  var nodes = owner[\nodes] ? (), stages = owner[\order] ?? { nodes.keys };
  var reader = if(readerId.notNil) { program[\files][readerId] } { owner[\file] };
  var path = renderPath ?? { reader !? { reader[\path] } }, file = path !? { SoundFile.openRead(path) }, frames, channels;
  var direct, finish, query, nativeRate, nativeFrames, block = ~mxServer.options.blockSize;
  var answer, cursor = 2, parseNode, chain = List.new;
  var commands = List.new, defs = Set.new, found = false, started = false, add, insert, pending;
  if(file.isNil) { Error("Fichier audio illisible").throw };
  channels = file.numChannels;
  nativeRate = file.sampleRate; nativeFrames = file.numFrames;
  frames = (file.numFrames * (~mxServer.sampleRate / file.sampleRate)).round.asInteger;
  direct = (channels == width) and: { file.sampleRate == ~mxServer.sampleRate };
  file.close;
  if(full) {
    // scsynth -N maps a direct file onto buses 2..(channels+1). A wider
    // file would alias the live snapshot's first private bus (Master sum).
    // Stream that file at unity rate from a disk buffer instead.
    direct = (2 + channels) <= ~mxServer.options.firstPrivateBus;
    if(channels > 256 or: { channels <= 0 }) { Error("Nombre de canaux du fichier incompatible").throw };
    // Decode at the original rate before the explicit interpolation pass.
    if(nativeRate != ~mxServer.sampleRate) {
      var decode = SynthDef(\mxDecodeFile, { Out.ar(0, In.ar(channels, channels)) });
      if(direct.not) { path = filename.dirname +/+ "converted.wav" };
      File.use(filename ++ ".decode.scsyndef", "wb", { |f| f.write(decode.asBytes) });
      Score.write([[0,[\d_load,filename ++ ".decode.scsyndef"]],
        [0,[\s_new,\mxDecodeFile,1000,0,0]],
        [(nativeFrames.roundUp(block) + (block / 2)) / nativeRate,[0]]],filename ++ ".decode",(tempo:1))
    }
  };
  if(frames <= 0) { Error("Fichier audio vide").throw };
  query = { |target|
    var cond = Condition(false), resp;
    answer = nil; cursor = 2;
    resp = OSCFunc({ |msg|
      if(msg[2] == target.nodeID) { answer = msg; cond.test = true; cond.signal }
    }, '/g_queryTree.reply', ~mxServer.addr);
    protect {
      ~mxServer.sendMsg('/g_queryTree', target.nodeID, 1);
      SystemClock.sched(5, {cond.test = true; cond.signal; nil});
      cond.wait
    } { resp.free };
    if(answer.isNil) { Error("Aucune réponse du groupe audio").throw };
  };
  query.(group);
  add = { |def, vals|
    var name = def.name, pairs = List.new, node;
    if(defs.includes(name).not) {
      var defFile = filename ++ "." ++ defs.size ++ ".scsyndef";
      if(def.children.any { |u| [SendPeakRMS, SendReply].includes(u.class) }) {
        def = SynthDef(name, def.func, metadata: (mxOfflineResponse: true, mxFileToMaster: full));
        if(def.children.any { |u| [SendPeakRMS, SendReply].includes(u.class) }) {
          Error("Télémétrie non isolable : " ++ name).throw
        }
      };
      File.use(defFile, "wb", { |f| f.write(def.asBytes) });
      commands.add([\d_load, defFile]); defs.add(name)
    };
    vals.keysValuesDo { |key, value|
      if(value.isNumber.not) { Error("Contrôle externe : " ++ key).throw };
      pairs.add(key); pairs.add(value)
    };
    node = 1000 + commands.size;
    commands.add([\s_new, name, node, 1, 1] ++ pairs.asArray);
    node
  };
  // Reuse the controller's UGen index, but address only the new NRT synth.
  insert = { |id, name, vals|
    var slot = ~mxVstSlots.detect { |item| item[\fx].notNil and: { item[\fx].nodeID == id } };
    var ctrl, node, preset, send;
    if(slot.isNil) { Error("Insert VST3 introuvable : " ++ name).throw };
    pending = (id:slot[\selector].nodeID, bypass:vals[\bypass]);
    if(vals[\bypass] == 0) {
      ctrl = slot[\controller];
      if(ctrl.isNil or: { ctrl.isOpen.not }) { Error("VST3 non chargé : " ++ slot[\pluginPath]).throw };
      node = add.(SynthDescLib.global.at(name).def, vals);
      preset = filename ++ "." ++ node ++ ".vstpreset";
      ~mxVstProgram.(ctrl, preset, true);
      send = { |msg| msg[1] = node; commands.add(msg) };
      send.(ctrl.openMsg(slot[\pluginPath], false, false, \auto));
      send.(ctrl.readProgramMsg(preset, false));
      // Some effects omit host-controlled parameters from their saved state.
      File.use(preset ++ ".params", "r", { |f|
        var args = List.new;
        ctrl.numParameters.do { |i|
          var line = f.getLine;
          if(line.isNil) { Error("Paramètres VST3 incomplets").throw };
          if(ctrl.info.parameters[i].automatable == true) {
            args.add(i); args.add(line.asFloat);
            if(args.size == 64) { send.(ctrl.setMsg(*args.asArray)); args.clear }
          }
        };
        if(args.notEmpty) { send.(ctrl.setMsg(*args.asArray)) }
      })
    }
  };
  commands.add([\g_new, 1, 0, 0]);
  if(direct.not) {
    commands.add([\b_alloc, 0, 65536, channels]);
    commands.add([\b_read, 0, path, 0, 65536, 0, 1])
  };
  parseNode = {
    var id = answer[cursor], size = answer[cursor+1];
    cursor = cursor + 2;
    if(size < 0) {
      var name = answer[cursor].asSymbol, count = answer[cursor+1], vals = ();
      var info = program[\info] !? { |table| table[id] }, kind = info !? { info[\kind] };
      var stage = stages.detect { |key| nodes[key].notNil and: { nodes[key].nodeID == id } };
      cursor = cursor + 2;
      count.do { vals[answer[cursor].asSymbol] = answer[cursor+1]; cursor = cursor + 2 };
      chain.add((id:id, name:name, vals:vals, kind:kind, stage:stage))
    } { size.do { parseNode.value } }
  };
  parseNode.value;
  if(full) {
    var sourceChain = chain, first, last;
    // The output group also contains Cue. Only take nodes between the Master endpoints.
    program = master[\laneProgram] ? (); nodes = master[\nodes]; stages = nodes.keys;
    chain = List.new;
    query.(~mxOutputGroup);
    parseNode.value;
    first = chain.detectIndex { |item| item[\id] == master[\reader].nodeID };
    last = chain.detectIndex { |item| item[\id] == master[\writer].nodeID };
    if(first.isNil or: { last.isNil } or: { first >= last }) { Error("Master introuvable").throw };
    chain = sourceChain ++ chain.copyRange(first,last);
  };
  if(readerId.notNil) {
    var first = chain.detectIndex { |item| item[\id] == reader[\node].nodeID };
    var last = chain.detectIndex { |item| item[\id] == record[\node].nodeID };
    var reachable = Set[reader[\bus]], needed = Set[record[\bus]];
    if(first.isNil or: { last.isNil } or: { first >= last }) {
      Error("Trajet du lecteur à l’enregistreur introuvable").throw
    };
    // Trace both ways. A sibling may feed the sum without receiving the
    // file, or receive the file without feeding the selected recorder.
    chain = chain.copyRange(first, last);
    chain = chain.select { |item|
      var vals = item[\vals], kind = item[\kind];
      // Treat the paired VST3 effect and selector as in-place on the dry bus.
      var bus = vals[\bus] ?? { vals[\inBus] ?? { vals[\in] } };
      var inputs = switch(kind,
        \laneSum, { [vals[\left],vals[\right]] },
        \laneSelect, { [bus,vals[\left]] },
        { [bus] });
      var outputs = switch(kind,
        \laneSplit, { [vals[\low],vals[\high]] },
        \laneTap, { [vals[\left]] },
        { [bus] });
      var keep = inputs.any { |b| reachable.includes(b) };
      item[\inputs] = inputs; item[\outputs] = outputs;
      if(keep) { reachable.addAll(outputs) };
      keep
    };
    chain = chain.reverse.select { |item|
      var keep = item[\outputs].any { |b| needed.includes(b) };
      if(keep) { needed.removeAll(item[\outputs]); needed.addAll(item[\inputs]) };
      keep
    }.reverse;
  };
  chain.do { |item|
    var id = item[\id], name = item[\name], vals = item[\vals], kind = item[\kind], stage = item[\stage];
    if(found.not) {
      case
      { readerId.notNil and: { id == reader[\node].nodeID } } {
        add.(~mxLaneFileDef.(width,channels,direct),
          (bus:reader[\bus],buf:0,playing:1,loop:0,replace:1,level:vals[\level]));
        started = true
      }
      { pending.notNil } {
        if(id != pending[\id] or: { vals[\bypass] != pending[\bypass] }) {
          Error("Retour VST3 incohérent").throw
        };
        if(vals[\bypass] == 0) { add.(SynthDescLib.global.at(name).def, vals) };
        pending = nil
      }
      { name.asString.beginsWith("mx_vst3_") } { insert.(id, name, vals) }
      { full and: { id == master[\reader].nodeID } } {
        add.(~mxOutputReaderDef, vals)
      }
      { full and: { id == master[\writer].nodeID } } {
        vals[\out] = 0;
        add.(~mxOutputWriterDef, vals); found = true
      }
      { full.not and: { id == record[\node].nodeID } } {
        var tap = ~mxLaneDefs.(width).detect { |d| d.name == ~mxDefName.(\laneTap,width) };
        add.(tap, (bus:record[\bus], left:0)); found = true
      }
      { stage == \input } {
        add.(~mxLaneFileDef.(width,channels,direct,if(full) { 2 } { width }), (bus:owner[\bus].index,buf:0,playing:1,loop:0,replace:1,level:1));
        started = true
      }
      { full and: { stage == \mix and: { name.asString.beginsWith("mx_mix_") } } } {
        // Fixed, unity send from this source only. Retain its own fader, mute and pan.
        vals[\out] = ~mxMasterBus.index; vals[\masterSend] = 1;
        vals[\cueOverride] = 0; vals[\cueOut] = ~mxCueBus.index;
        add.(SynthDescLib.global.at(name).def, vals)
      }
      { [\laneMeter,\laneRecord].includes(kind) } {}
      { name.asString.beginsWith("mx_laneSpectrum_") or: { name.asString.beginsWith("mx_viz_") } } {}
      { kind == \laneFile } {} // Un autre lecteur ne peut appartenir qu’à une branche indépendante.
      { stage.notNil or: { kind.notNil } } {
        var desc = SynthDescLib.global.at(name);
        if((full.not and: { stage == \mix and: { scope.asSymbol == \source } }) or: { (vals[\keyBus] ? 0) > 0 }) { Error("Mix ou commande externe avant le rendu").throw };
        if(desc.isNil or: { desc.def.isNil }) { Error("Définition absente : " ++ name).throw };
        add.(desc.def, vals)
      }
      { true } { Error("Nœud non pris en charge avant le rendu : " ++ name).throw }
    }
  };
  if(started.not or: { found.not }) { Error("Trajet du fichier à l’enregistreur introuvable").throw };
  // Commands run before the corresponding block. Release the group and any
  // open disk buffer in the first block after the last source sample.
  finish = [(frames.roundUp(block) + (block / 2)) / ~mxServer.sampleRate, [\n_free, 1]];
  if(direct.not) { finish = finish.add([\b_free, 0]) };
  Score.write(commands.collect { |cmd| [0, cmd] }.asArray ++ [finish], filename, (tempo:1));
  if(full) {
    [frames,if(direct) { "master" } { "masterDisk" },channels,nativeRate,nativeFrames].join("|")
  } { frames.asString ++ if(direct) { "|input" } { "" } }
}
