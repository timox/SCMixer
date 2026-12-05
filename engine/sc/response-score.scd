// Construit uniquement un fichier Score. Les messages s_new sont exécutés par scsynth -N.
{ |target, output, preview, filename, duration|
  var owner = if(output) { ~mxOutputs[target.asSymbol] } { ~mxSources[target] };
  var group = if(output) { ~mxOutputGroup } { owner[\group] };
  var answer, cond = Condition(false), resp;
  var observed = Dictionary.new, commands = List.new, defs = Set.new;
  var width = if(output) { 2 } { owner[\width] };
  var stages = if(output) { [\base] } { [\input, \eq, \hp, \lp, \pitch, \mix] };
  var live = owner[\nodes], bus = 4;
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
      observed[id] = [name.asSymbol, values]
    } { size.do { parseNode.value } }
  };
  parseNode.value;
  stages.do { |stage|
    var node = live[stage], row, name, vals, changes = preview[stage] ? ();
    var include = true;
    if(node.notNil) {
      row = observed[node.nodeID];
      if(row.isNil) { Error("Nœud de traitement non confirmé : " ++ stage).throw };
      name = row[0]; vals = row[1];
    } { vals = () };
    if(changes[\definition].notNil) { name = changes[\definition] };
    if(changes[\present] == 0) { include = false };
    if(include and: { name.notNil }) {
      var desc = SynthDescLib.global.at(name), args, pairs, def;
      if(desc.isNil or: { desc.def.isNil }) { Error("Définition compilée absente : " ++ name).throw };
      def = desc.def;
      if((stage == \pitch) or: { def.children.any { |u| u.class == SendPeakRMS } }) {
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
        vals[\inputCompressorBypass] = 1
      };
      if(stage == \base) { vals[\in] = 2; vals[\out] = 0; vals[\clipperEnabled] = 0 };
      if(stage == \mix) { vals[\out] = 0; vals[\cueOut] = bus + width; vals[\fadeSeconds] = 0 };
      if(stage == \pitch) { vals[\blend] = -1 };
      vals[\bus] = bus;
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
