// Snapshot the running source group in server order. Keep private bus numbers, but
// replace the recorder with the existing lane tap writing to NRT output bus zero.
{ |sourceId, stepId, filename|
  var source = ~mxSources[sourceId], program = source[\laneProgram];
  var record = program[\records][stepId], group = source[\group], width = source[\width];
  var path = source[\file][\path], file = SoundFile.openRead(path), frames, channels;
  var direct, finish, block = ~mxServer.options.blockSize;
  var answer, cond = Condition(false), resp, cursor = 2, parseNode;
  var commands = List.new, defs = Set.new, found = false, started = false, add, insert, pending;
  if(file.isNil) { Error("Fichier audio illisible").throw };
  channels = file.numChannels;
  frames = (file.numFrames * (~mxServer.sampleRate / file.sampleRate)).round.asInteger;
  direct = (channels == width) and: { file.sampleRate == ~mxServer.sampleRate };
  file.close;
  if(frames <= 0) { Error("Fichier audio vide").throw };
  resp = OSCFunc({ |msg|
    if(msg[2] == group.nodeID) { answer = msg; cond.test = true; cond.signal }
  }, '/g_queryTree.reply', ~mxServer.addr);
  protect {
    ~mxServer.sendMsg('/g_queryTree', group.nodeID, 1);
    SystemClock.sched(5, {cond.test = true; cond.signal; nil});
    cond.wait
  } { resp.free };
  if(answer.isNil) { Error("Aucune réponse du groupe audio").throw };
  add = { |def, vals|
    var name = def.name, pairs = List.new, node;
    if(defs.includes(name).not) {
      var defFile = filename ++ "." ++ defs.size ++ ".scsyndef";
      if(def.children.any { |u| [SendPeakRMS, SendReply].includes(u.class) }) {
        def = SynthDef(name, def.func, metadata: (mxOfflineResponse: true));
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
      var info = program[\info][id], kind = info !? { info[\kind] };
      var stage = source[\order].detect { |key| source[\nodes][key].notNil and: { source[\nodes][key].nodeID == id } };
      cursor = cursor + 2;
      count.do { vals[answer[cursor].asSymbol] = answer[cursor+1]; cursor = cursor + 2 };
      if(found.not) {
        case
        { pending.notNil } {
          if(id != pending[\id] or: { vals[\bypass] != pending[\bypass] }) {
            Error("Retour VST3 incohérent").throw
          };
          if(vals[\bypass] == 0) { add.(SynthDescLib.global.at(name).def, vals) };
          pending = nil
        }
        { name.asString.beginsWith("mx_vst3_") } { insert.(id, name, vals) }
        { id == record[\node].nodeID } {
          var tap = ~mxLaneDefs.(width).detect { |d| d.name == ~mxDefName.(\laneTap,width) };
          add.(tap, (bus:record[\bus], left:0)); found = true
        }
        { stage == \input } {
          add.(~mxLaneFileDef.(width,channels,direct), (bus:source[\bus].index,buf:0,playing:1,loop:0,replace:1,level:1));
          started = true
        }
        { [\laneMeter,\laneRecord].includes(kind) } {}
        { name == ~mxDefName.(\laneSpectrum,width) or: { name.asString.beginsWith("mx_viz_") } } {}
        { kind == \laneFile } { Error("Lecteur supplémentaire avant le rendu").throw }
        { stage.notNil or: { kind.notNil } } {
          var desc = SynthDescLib.global.at(name);
          if(stage == \mix or: { (vals[\keyBus] ? 0) > 0 }) { Error("Mix ou commande externe avant le rendu").throw };
          if(desc.isNil or: { desc.def.isNil }) { Error("Définition absente : " ++ name).throw };
          add.(desc.def, vals)
        }
        { true } { Error("Nœud non pris en charge avant le rendu : " ++ name).throw }
      }
    } { size.do { parseNode.value } }
  };
  parseNode.value;
  if(started.not or: { found.not }) { Error("Trajet du fichier à l’enregistreur introuvable").throw };
  // Commands run before the corresponding block. Release the group and any
  // open disk buffer in the first block after the last source sample.
  finish = [(frames.roundUp(block) + (block / 2)) / ~mxServer.sampleRate, [\n_free, 1]];
  if(direct.not) { finish = finish.add([\b_free, 0]) };
  Score.write(commands.collect { |cmd| [0, cmd] }.asArray ++ [finish], filename, (tempo:1));
  frames.asString ++ if(direct) { "|input" } { "" }
}
