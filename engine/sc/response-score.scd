// Construit uniquement un fichier Score. Les messages s_new sont exécutés par scsynth -N.
{ |target, output, preview, filename, duration|
  var owner = if(output) { ~mxOutputs[target.asSymbol] } { ~mxSources[target] };
  var group = if(output) { ~mxOutputGroup } { owner[\group] };
  var answer, cond = Condition(false), resp;
  var observed = Dictionary.new, commands = List.new, defs = Set.new;
  var width = if(output) { 2 } { owner[\width] };
  var stages = if(output) { [\reader] ++ ~mxOutputChainStages } { owner[\order].reject { |stage| [\inputCompressor, \dyn].includes(stage) } };
  var live = if(output) { owner[\nodes].copy.put(\reader,owner[\reader]) } { owner[\nodes] }, bus = 4;
  var program = owner[\laneProgram], extra = Dictionary.new, busMap = Dictionary.new;
  var orderedIds = List.new, inserts = List.new;
  var parseNode, cursor = 2;
  resp = OSCFunc({ |msg|
    if(msg[2] == group.nodeID) { answer = msg; cond.test = true; cond.signal }
  }, '/g_queryTree.reply', ~mxServer.addr);
  protect {
    ~mxServer.sendMsg('/g_queryTree', group.nodeID, 1);
    SystemClock.sched(5, {cond.test = true; cond.signal; nil});
    cond.wait;
  } { resp.free };
  if(answer.isNil) { Error("Aucune réponse du groupe audio").throw };
  parseNode = {
    var id = answer[cursor], size = answer[cursor+1];
    cursor = cursor + 2;
    if(size < 0) {
      var name = answer[cursor], count = answer[cursor+1], values = ();
      cursor = cursor + 2;
      count.do {
        values[answer[cursor].asSymbol] = answer[cursor+1];
        cursor = cursor + 2
      };
      observed[id] = [name.asSymbol, values];
      orderedIds.add(id)
    } { size.do { parseNode.value } }
  };
  parseNode.value;
  if(program.notNil) {
    busMap[owner[\bus].index] = if(output) { 0 } { bus };
    if(output) { busMap[if(target == "master") { ~mxMasterBus.index } { ~mxCueBus.index }] = 2 };
    program[\buses].do { |b,i| busMap[b.index] = bus + width + 2 + (i*width) };
    orderedIds.do { |id|
      var info = program[\info][id], stage;
      if(info.notNil) {
        var key = ("lane" ++ id).asSymbol;
        // Seule la copie hors ligne reçoit l'impulsion de mesure. Le son réel reste inchangé.
        if([\laneMeter, \laneTone, \laneFile].includes(info[\kind]).not) { extra[key] = id; inserts.add(key) }
      } {
        stage = stages.detect { |s| live[s].notNil and: { live[s].nodeID == id } };
        if(stage.notNil and: { inserts.notEmpty }) {
          var i = stages.indexOf(stage);
          stages = stages.keep(i) ++ inserts.asArray ++ stages.drop(i);
          inserts.clear
        }
      };
    };
    stages = stages ++ inserts.asArray
  };
  stages.do { |stage|
    var node = live[stage], row, name, vals, changes = preview[stage] ? (), laneId = extra[stage], kind;
    var include = true;
    if(node.notNil or: { laneId.notNil }) {
      row = observed[laneId ?? { node.nodeID }];
      if(row.isNil) { Error("Nœud de traitement non confirmé : " ++ stage).throw };
      name = row[0]; vals = row[1];
    } { vals = () };
    if(changes[\definition].notNil) { name = changes[\definition] };
    if(changes[\present] == 0) { include = false };
    if(include and: { name.notNil }) {
      var args, pairs, def;
      if(output.not and: { changes[\definition].notNil } and: { row.isNil or: { row[0] != name } }) {
        // Un modèle natif demandé par l'aperçu peut ne jamais avoir été utilisé en live.
        // Construire uniquement la définition du Score, sans l'enregistrer ni la charger sur le serveur.
        var factory = ~mxSourceDefFactories.(width).detect { |entry| entry[0] == name };
        if(factory.isNil) { Error("Définition d'aperçu inconnue : " ++ name).throw };
        def = factory[1].value
      } {
        var desc = SynthDescLib.global.at(name);
        if(desc.isNil or: { desc.def.isNil }) { Error("Définition compilée absente : " ++ name).throw };
        def = desc.def
      };
      kind = if(laneId.isNil) { stage } { program[\info][laneId][\kind] };
      if([\pitch,\dyn,\inputCompressor].includes(kind) or: { def.children.any { |u| u.class == SendPeakRMS } }) {
        // scsynth -N sous Windows ne dispose pas du destinataire OSC de SendPeakRMS.
        // La fonction du Synth chargé reconstruit sa branche sèche si la transposition est exclue.
        def = SynthDef(name, def.func, metadata: (mxOfflineResponse: true));
        if(def.children.any { |u| u.class == SendPeakRMS }) {
          Error("Télémétrie non isolable pour " ++ name).throw
        };
      };
      vals.putAll(changes);
      if(stage == \input) {
        width.do { |i| vals[("inputChannel" ++ i).asSymbol] = 0 };
      };
      if(output and: { laneId.isNil }) {
        vals[\in] = if(stage == \reader) { 2 } { 0 };
        vals[\out] = 0;
        if(stage == \clipper) { vals[\clipperEnabled] = 0 };
      };
      if(stage == \mix) { vals[\out] = 0; vals[\cueOut] = bus + width; vals[\fadeSeconds] = 0 };
      if(kind == \pitch) { vals[\blend] = -1 };
      if(laneId.notNil) {
        if(kind == \inputCompressor) { vals[\bypass] = 1 };
        if(kind == \dyn) { [\lowBypass,\midBypass,\highBypass].do { |k| vals[k] = 1 } };
        [\bus,\low,\high,\left,\right].do { |key|
          if(vals[key].notNil and: { (key == \bus) or: { [\laneSum,\laneSplit,\laneTap,\laneSelect].includes(kind) } }) {
            vals[key] = busMap[vals[key].asInteger] ?? { Error("Bus de bande non confirmé").throw }
          }
        }
      } { vals[\bus] = bus };
      args = def.allControlNames.select { |c| vals[c.name].notNil };
      pairs = args.collect { |c|
        var value = vals[c.name];
        if(value.isNumber.not) { Error("Contrôle mappé non reproductible : " ++ c.name).throw };
        [c.name, value]
      }.flat;
      if(defs.includes(name).not) {
        // Les définitions multicanales dépassent la capacité d'un message OSC de sclang.
        // Le fichier temporaire privé appartient au même calcul que le Score.
        var defFile = filename ++ "." ++ stage.asString ++ ".scsyndef";
        File.use(defFile, "wb", { |file| file.write(def.asBytes) });
        commands.add([\d_load, defFile]); defs.add(name)
      };
      commands.add([\s_new, name, 1000 + stages.indexOf(stage), 1, 1] ++ pairs)
    }
  };
  Score.write([[0, [\g_new, 1, 0, 0]]] ++ [[0] ++ commands.asArray] ++ [[duration, [0]]],
    filename, (tempo: 1));
  "ok"
}
