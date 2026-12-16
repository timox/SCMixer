// Rendu hors ligne du Master (engine/README.md#rendu-hors-ligne-du-master).
// Construit uniquement un fichier Score : copie de tout le graphe joué (sources, couloirs, bus, chaîne Master),
// exécutée ensuite par scsynth -N. Les numéros de bus et de tampons restent ceux du serveur en direct :
// le serveur hors ligne reçoit autant de bus et de tampons, avec 2 sorties seulement (le Master) et des entrées
// muettes jusqu'au premier bus privé. Les lecteurs de fichier relisent leur fichier depuis le début.
// Réponse : "ok|<secondes>|<numAudioBusChannels>|<firstPrivateBus>|<numBuffers>|<numWireBufs>|<memSize>|<maxNodes>|<blockSize>|<sampleRate>"
{ |filename, duration, tail|
  var server = ~mxServer, options = server.options;
  var master = ~mxOutputs[\master], cue = ~mxOutputs[\cue];
  var excluded = Set.new, files = Dictionary.new, rows = List.new, vst = List.new;
  var commands = List.new, loads = List.new, defs = Set.new, cued = Set.new;
  var content = 0, looping = false, seconds, query, gather, programIds, addFile;
  programIds = { |owner|
    var program = owner !? { owner[\laneProgram] };
    if(program.notNil) { program[\nodes].do { |node| excluded.add(node.nodeID) } };
  };
  addFile = { |entry| if(entry.notNil and: { entry[\buffer].notNil }) { files[entry[\buffer].bufnum] = entry[\path] } };
  // Le casque (Cue) n'est pas rendu : seuls le Master et ce qui l'alimente le sont.
  if(cue.notNil) {
    cue[\nodes].do { |node| excluded.add(node.nodeID) };
    [cue[\reader], cue[\writer]].do { |node| node !? { excluded.add(node.nodeID) } };
    programIds.(cue);
  };
  // Tampon de lecture -> chemin, pour chaque source fichier et chaque lecteur de couloir.
  ~mxSources.do { |source| addFile.(source[\file]); source[\laneProgram] !? { |p| p[\files].do(addFile) } };
  ~mxOutputs.do { |output| output[\laneProgram] !? { |p| p[\files].do(addFile) } };
  (~mxLaneBuses ? ()).do { |bus| bus[\laneProgram] !? { |p| p[\files].do(addFile) } };
  // /g_queryTree avec contrôles : rend [[id, nom, [clé, valeur, ...]], ...] dans l'ordre d'exécution.
  // Sans contrôles (flag 0), rend les enfants directs [[id, estUnGroupe], ...].
  query = { |id, flag|
    var answer, cond = Condition(false), resp, cursor = 2, out = List.new, walk;
    resp = OSCFunc({ |msg|
      if(msg[2] == id) { answer = msg; cond.test = true; cond.signal }
    }, '/g_queryTree.reply', server.addr);
    protect {
      server.sendMsg('/g_queryTree', id, flag);
      SystemClock.sched(5, { cond.test = true; cond.signal; nil });
      cond.wait;
    } { resp.free };
    if(answer.isNil) { Error("Aucune réponse du groupe audio " ++ id).throw };
    walk = { |depth|
      var node = answer[cursor], size = answer[cursor+1];
      cursor = cursor + 2;
      if(size < 0) {
        var name = answer[cursor], pairs = List.new;
        cursor = cursor + 1;
        if(flag == 1) {
          answer[cursor].do { |i| pairs.add(answer[cursor+1+(i*2)]); pairs.add(answer[cursor+2+(i*2)]) };
          cursor = cursor + 1 + (answer[cursor] * 2);
        };
        if(flag == 1) { out.add([node, name.asSymbol, pairs]) } { if(depth == 1) { out.add([node, false]) } }
      } {
        if(flag == 0 and: { depth == 1 }) { out.add([node, true]) };
        size.do { walk.(depth + 1) }
      }
    };
    walk.(0);
    out
  };
  // Un groupe par source ou par bus : une requête chacun, pour rester sous la taille d'un paquet OSC.
  gather = { |group|
    if(group.notNil) {
      var top = query.(group.nodeID, 0);
      if(top.any { |child| child[1].not }) { rows.addAll(query.(group.nodeID, 1)) } {
        top.do { |child| rows.addAll(query.(child[0], 1)) }
      }
    }
  };
  gather.(~mxSourcesGroup);
  gather.(~mxMatrixRoot);
  rows.addAll(query.(~mxOutputGroup.nodeID, 1));
  rows.do { |row|
    var id = row[0], name = row[1], pairs = row[2], desc, def, writes, buf;
    var value = { |key| var i = pairs.indexOf(key); i !? { pairs[i+1] } };
    if(excluded.includes(id).not) {
      desc = SynthDescLib.global.at(name);
      if(desc.isNil or: { desc.def.isNil }) { Error("Définition compilée absente : " ++ name).throw };
      def = desc.def;
      writes = def.children.any { |u| u.isKindOf(AbstractOut) and: { u.isKindOf(LocalOut).not } };
      case
      { def.children.any { |u| u.class.name == \VSTPlugin } } { vst.add(name) }
      // Vumètres, analyseurs et enregistreurs : aucune écriture sur un bus, rien à rendre.
      { writes.not } { }
      {
        if(def.children.any { |u| [SendPeakRMS, SendReply].includes(u.class) }) {
          // scsynth -N sous Windows ne dispose pas du destinataire OSC des vumètres : définition reconstruite
          // sans télémétrie (même traitement du signal, transposition comprise).
          if(def.func.isNil) { Error("Définition non reconstructible : " ++ name).throw };
          def = SynthDef(name, def.func, metadata: (mxOfflineResponse: true, mxOfflineRender: true));
          if(def.children.any { |u| u.class == SendPeakRMS }) { Error("Télémétrie non isolable pour " ++ name).throw };
        };
        pairs.pairsDo { |key, v|
          if(v.isNumber.not) { Error("Contrôle mappé non reproductible : " ++ name ++ "." ++ key).throw }
        };
        if(name.asString.beginsWith("mx_laneFile")) {
          var path, file, i;
          buf = value.(\buf);
          path = buf !? { files[buf.asInteger] };
          if(path.isNil) { Error("Fichier du lecteur introuvable (" ++ name ++ ")").throw };
          file = SoundFile.openRead(path);
          if(file.isNil) { Error("Fichier audio illisible : " ++ path).throw };
          if(value.(\loop) == 1) { looping = true } { content = content.max(file.duration) };
          if(cued.includes(buf.asInteger).not) {
            loads.add([\b_alloc, buf.asInteger, 65536, file.numChannels]);
            loads.add([\b_read, buf.asInteger, path, 0, 65536, 0, 1]);
            cued.add(buf.asInteger);
          };
          file.close;
          // Rendu depuis le début, que le lecteur soit en lecture ou à l'arrêt dans le direct.
          i = pairs.indexOf(\playing);
          if(i.notNil) { pairs[i+1] = 1 } { pairs.add(\playing); pairs.add(1) };
        };
        if(defs.includes(name).not) {
          // Les définitions multicanales dépassent la capacité d'un message OSC de sclang.
          var defFile = filename ++ "." ++ defs.size ++ ".scsyndef";
          File.use(defFile, "wb", { |f| f.write(def.asBytes) });
          loads.add([\d_load, defFile]); defs.add(name)
        };
        commands.add([\s_new, name, 1000 + commands.size, 1, 1] ++ pairs.asArray)
      }
    }
  };
  if(vst.notEmpty) {
    Error("Le rendu hors ligne ne peut pas exécuter les plug-ins VST3 (" ++ vst.size
      ++ " dans le graphe). Retirez-les ou contournez-les avant de rendre.").throw
  };
  if(cued.isEmpty) { Error("Aucune source fichier à rendre : le rendu hors ligne ne lit que les fichiers.").throw };
  seconds = if(duration.notNil) { duration } {
    if(looping) { Error("Une source fichier boucle : indiquez la durée du rendu.").throw };
    content
  } + tail;
  // Les commandes asynchrones (d_load, b_alloc, b_read) s'exécutent dans l'ordre avant les s_new en hors ligne.
  Score.write([[0, [\g_new, 1, 0, 0]], [0] ++ loads.asArray, [0] ++ commands.asArray, [seconds, [0]]],
    filename, (tempo: 1));
  ["ok", seconds, options.numAudioBusChannels, options.firstPrivateBus, options.numBuffers, options.numWireBufs,
    options.memSize, options.maxNodes, options.blockSize ? 64, server.sampleRate.asInteger].join("|")
}
