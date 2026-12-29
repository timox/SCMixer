// An edge carries exactly one explicitly selected channel. Other edges can sum into it.
~mxMatrixSendDef = {
  // dsp:begin mx_lane_send
  SynthDef(\mx_lane_send, { |in, out, level=1, meterChannel=(-1)|
    var sig = Sanitize.ar(In.ar(in,1) * level);
    if(UGen.buildSynthDef.metadata[\mxOfflineResponse] != true) {
      SendPeakRMS.kr(sig,10,0.25,'/mx/lane-meter',meterChannel);
    };
    Out.ar(out,sig);
  })
  // dsp:end mx_lane_send
};

~mxLinkNativeMeters = { |bindings|
  var targets = Dictionary.new;
  bindings.do { |row|
    var node = if(row[0].isKindOf(Symbol)) { ~mxOutputs[row[0]][\writer] } { ~mxSource.(row[0])[\nodes][\mix] };
    targets[node.nodeID] = row[1];
  };
  ~mxNativeMeterTargets = targets;
};

// Confirm every channel pair and gain in one server round trip.
~mxCheckMatrix = { |bindings|
  var cond = Condition(false), pending = bindings.size, replies = List.new, mismatch = false;
  if(pending > 0) {
    var queries = bindings.collect { |binding|
      var node = binding[0], args = binding[1];
      replies.add(OSCFunc({ |msg|
        args.clump(2).do { |pair,i|
          if((msg[2 + (2*i)].asSymbol != pair[0]) or: { msg[3 + (2*i)] != pair[1] }) { mismatch = true };
        };
        pending = pending - 1;
        if(pending == 0) { cond.test = true; cond.signal };
      }, '/n_set', ~mxServer.addr, argTemplate:[node.nodeID,args[0]]).oneShot);
      ['/s_get',node.nodeID] ++ args.clump(2).collect(_.first)
    };
    ~mxServer.sendBundle(nil,*queries);
    SystemClock.sched(~mxSynthDefTimeout,{ cond.test = true; cond.signal; nil });
    cond.wait; replies.do(_.free);
    if((pending > 0) or: { mismatch }) { Error("Affectation de canaux non confirmée dans scsynth").throw };
  };
};

~mxRebuildMatrix = { |buses, edges, writers, signature|
  var server = ~mxServer, staged = List.new, created = List.new, checks = List.new;
  var keys = Dictionary.new, scratch = List.new, targets = Dictionary.new, summed = List.new;
  var added = [], rootCreated = false, switchSent = false, confirmed = false, oldOrder = [];
  var oldNodes = ~mxMatrixNodes, oldScratch = ~mxMatrixScratch ? [];
  var add = { |group,args,target|
    var node = Synth.tail(group,\mx_lane_send,args);
    node.run(false); staged.add(node); checks.add([node,args]);
    if(target.notNil) { targets[node.nodeID] = target };
  };
  var used = buses.collect(_.first).as(Set);
  var oldLevels = writers.collect { |row| ~mxOutputs[row[0]][\destinationLevel] ? 1 };
  try {
    if(edges.notEmpty) { added = ~mxLoadDefs.([[\mx_lane_send, ~mxMatrixSendDef]]) };
    // Les déplacements de groupes affectent l'ordre réel : garder l'ordre du serveur uniquement
    // pour rétablir les groupes déjà présents si le basculement échoue.
    if(~mxMatrixRoot.notNil and: { buses.any { |row| ~mxLaneBuses[row[0]].notNil } }) {
      var existing = ~mxLaneBuses.values.collect { |item| item[\group].nodeID }.asSet;
      oldOrder = ~mxQueryStageGroup.(~mxMatrixRoot, nil, false).collect(_.first);
      if(oldOrder.asSet != (existing.add(~mxMatrixSource.nodeID))) {
        Error("Groupes de matrice non confirmés : attendu " ++ existing ++ "; observé " ++ oldOrder).throw;
      };
      oldOrder = oldOrder.reject { |id| id == ~mxMatrixSource.nodeID };
    };
    if(~mxMatrixRoot.isNil and: { buses.notEmpty or: { edges.notEmpty } }) {
      rootCreated = true;
      ~mxMatrixRoot = Group.before(~mxBenchGroup);
      ~mxMatrixSource = Group.head(~mxMatrixRoot);
      ~mxMatrixPhysical = Group.after(~mxOutputGroup);
    };
    buses.do { |row|
      var id = row[0], width = row[1], item = ~mxLaneBuses[id], bus, group;
      if(item.isNil) {
        bus = Bus.audio(server,width);
        if(bus.isNil or: { bus.index.isNil }) { Error("Bus audio privés insuffisants").throw };
        group = Group.tail(~mxMatrixRoot);
        item = (width:width,bus:bus,group:group,writer:Group.tail(group));
        ~mxLaneBuses[id] = item;
        created.add(id);
      };
      if(item[\width] != width) { Error("Largeur du bus modifiée pendant le routage").throw };
    };
    edges = edges.collect { |e| e ++ [nil,nil,nil] };
    edges.do { |e|
      if(e[7].notNil) {
        var key = e[7] ++ "/" ++ e[8], list = keys[key] ?? { List.new };
        list.add(e); keys[key] = list;
      };
    };
    keys.values.do { |list|
      if(list.size > 1) {
        var bus = Bus.audio(server,1);
        if(bus.isNil or: { bus.index.isNil }) { Error("Bus audio de sommation insuffisants").throw };
        scratch.add(bus); list.do { |e| e.put(9,bus.index) };
      };
    };
    server.makeBundle(nil,{
      edges.do { |e|
        var source, group, out, node, args;
        switch(e[0],
          \source,{ source = ~mxSource.(e[1])[\bus]; group = ~mxMatrixSource },
          \bus,{ source = ~mxLaneBuses[e[1]][\bus]; group = ~mxLaneBuses[e[1]][\writer] },
          \output,{ source = ~mxOutputs[e[1].asSymbol][\bus]; group = ~mxMatrixPhysical });
        out = switch(e[3], \bus,{ ~mxLaneBuses[e[4]][\bus].index }, \physical,{ 0 },
          \output,{ if(e[4] == "master") { ~mxMasterBus.index } { ~mxCueBus.index } });
        args = [\in,source.index+e[2],\out,e[9] ?? { out+e[5] },\level,e[6],
          \meterChannel,if(e[9].isNil) { e[8] ? -1 } { -1 }];
        add.(group,args,if(e[9].isNil) { e[7] } { nil });
        if(e[9].notNil and: { keys[e[7] ++ "/" ++ e[8]].last === e }) {
          summed.add([group,e[9],out+e[5],e[8],e[7]]);
        };
      };
      summed.do { |entry|
        add.(entry[0],[\in,entry[1],\out,entry[2],\level,1,\meterChannel,entry[3]],entry[4]);
      };
    });
    ~mxCheckMatrix.(checks);
    confirmed = true;
    switchSent = true;
    server.makeBundle(nil,{
      buses.do { |row| ~mxLaneBuses[row[0]][\group].moveToTail(~mxMatrixRoot) };
      ~mxMatrixNodes.do { |node| node.run(false) };
      staged.do { |node| node.run(true) };
      writers.do { |row| ~mxOutputs[row[0]][\writer].set(\level,row[1]) };
    });
    if(writers.isEmpty) { ~mxSync.(server) } {
      ~mxCheckMatrix.(writers.collect { |row| [~mxOutputs[row[0]][\writer],[\level,row[1]]] });
    };
  } { |error|
    server.makeBundle(nil,{
      staged.do(_.free); scratch.do(_.free);
      if(switchSent) {
        oldOrder.do { |id| Group.basicNew(server, id).moveToTail(~mxMatrixRoot) };
        oldNodes.do { |node| node.run(true) };
        writers.do { |row,i| ~mxOutputs[row[0]][\writer].set(\level,oldLevels[i]) };
      };
      created.do { |id| var item = ~mxLaneBuses.removeAt(id); item[\group].free; item[\bus].free };
      if(rootCreated) {
        ~mxMatrixPhysical !? { ~mxMatrixPhysical.free };
        ~mxMatrixRoot !? { ~mxMatrixRoot.free };
        ~mxMatrixRoot = nil; ~mxMatrixSource = nil; ~mxMatrixPhysical = nil;
      };
    });
    if(confirmed.not) { ~mxForgetDefs.(added) };
    error.throw;
  };
  // Le basculement et les gains écrivains sont confirmés : les anciens nœuds peuvent être libérés.
  // Une perte de réponse pendant leur libération ne permet plus de réactiver ces nœuds.
  // Conserver la signature réellement basculée pour que la transaction appelante puisse
  // rétablir l'ancien plan si nécessaire, sans libérer les nouveaux nœuds par erreur.
  ~mxMatrixSignature = signature;
  ~mxMatrixNodes = staged;
  ~mxMatrixScratch = scratch;
  writers.do { |row| ~mxOutputs[row[0]][\destinationLevel] = row[1] };
  ~mxLaneMeterTargets = ~mxLaneMeterTargets ?? { Dictionary.new };
  oldNodes.do { |node| ~mxLaneMeterTargets.removeAt(node.nodeID); node.free };
  targets.keysValuesDo { |id,target| ~mxLaneMeterTargets[id] = target };
  oldScratch.do(_.free);
  ~mxLaneBuses.keys.copy.do { |id|
    if(used.includes(id).not) {
      var item = ~mxLaneBuses.removeAt(id); ~mxLaneForget.(item[\laneProgram]); item[\group].free; item[\bus].free;
    };
  };
  if(buses.isEmpty and: { edges.isEmpty }) {
    ~mxMatrixPhysical !? { ~mxMatrixPhysical.free };
    ~mxMatrixRoot !? { ~mxMatrixRoot.free };
    ~mxMatrixRoot = nil; ~mxMatrixSource = nil; ~mxMatrixPhysical = nil;
  };
  ~mxSync.(server);
};

// Replacing a source reallocates its private bus. Unrelated controls leave the matrix in place.
~mxApplyMatrix = { |buses,edges,writers|
  var signature = [buses,edges,writers,edges.select { |e| e[0] == \source }.collect { |e| ~mxSource.(e[1])[\bus].index }].asCompileString;
  if(signature != ~mxMatrixSignature) {
    ~mxRebuildMatrix.(buses,edges,writers,signature);
  };
};
