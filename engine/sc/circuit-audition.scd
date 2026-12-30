// Temporary VST workspace. Both disk readers start in the same server block.
~mxAuditionFaust = { |name, unit, label, params|
  var cls = unit.asClass;
  if(cls.isNil) { Error("Module SuperCollider manquant pour " ++ label).throw };
  SynthDef(name, { |bus, keyBus|
    ReplaceOut.ar(bus, cls.ar(In.ar(bus, 2), params.(keyBus)))
  })
};

~mxAuditionStop = {
  var a = ~mxAudition;
  if(a.notNil) {
    ~mxAudition = nil;
    protect {
      if(a[\group].notNil) { a[\group].free; ~mxSync.(~mxServer) };
    } {
      ~mxLaneFileRelease.(a[\buffers]);
      a[\buses].do(_.free);
    };
  };
};

~mxAuditionStart = { |widths, nodes, factories, entry, exit, settings, host, key, channels|
  var server = ~mxServer, a = (buffers: List.new, buses: List.new, steps: List.new);
  var all = List.new, bundle, tree, aux, detector, file, add, allocate;
  if(~mxAudition.notNil) { Error("Écoute déjà active").throw };
  if(channels > ~mxInputChannels) { Error("Entrée audio indisponible").throw };
  allocate = { |width|
    var b = Bus.audio(server, width);
    if(b.isNil) { Error("Bus audio épuisés").throw };
    a[\buses].add(b); b.index
  };
  add = { |name, args|
    var node = Synth.tail(a[\group], name, args);
    all.add(node); node
  };
  file = { |path|
    var cue = ~mxLaneFileCue.(path, 2);
    a[\buffers].add(cue.buffer); cue
  };
  ~mxAudition = a;
  try {
    var main, side, inputName = ("mx_audition_" ++ channels).asSymbol;
    widths.do(allocate);
    detector = allocate.(1);
    factories = factories ++ [[\mx_lane_send, ~mxMatrixSendDef]];
    if(channels == 0) { main = file.(host) } {
      factories = factories.add([inputName, {
        SynthDef(inputName, { |bus| ReplaceOut.ar(bus, SoundIn.ar(if(channels == 1) { 0 } { [0,1] }).asArray.wrapExtend(2)) })
      }]);
    };
    if(key.size > 0) {
      aux = allocate.(2);
      side = file.(key);
      factories = factories.add([\mx_audition_key, {
        // dsp:begin mx_audition_key
        SynthDef(\mx_audition_key, { |in, out, connected=1|
          ReplaceOut.ar(out, ~mxLinkedControl.(In.ar(in,2), 2) * connected)
        })
        // dsp:end mx_audition_key
      }]);
    };
    ~mxLoadDefs.(factories);
    bundle = server.makeBundle(false, {
      var play = { |cue, bus| add.(cue.name, [\bus,bus,\buf,cue.buffer.bufnum,\playing,1,\replace,1,\loop,1]) };
      a[\group] = Group.before(~mxOutputGroup);
      a[\group].run(false);
      if(main.notNil) { play.(main, a[\buses][entry].index) } { add.(inputName, [\bus,a[\buses][entry].index]) };
      if(side.notNil) {
        play.(side, aux);
        a[\detector] = add.(\mx_audition_key, [\in,aux,\out,detector]);
      };
      nodes.do { |spec, i|
        var name = spec[0], io = spec[1], args, node;
        if(name == \mx_lane_send) {
          args = [\in,a[\buses][io[1]].index + io[2],\out,a[\buses][io[4]].index + io[5]];
        } {
          args = io.collect { |v| if(v.isInteger) { if(v == -1) { detector } { a[\buses][v].index } } { v } };
        };
        node = add.(name, args ++ ~mxForDef.(name,settings[i][0],false));
        if(settings[i][1].not) { node.run(false) };
        a[\steps].add(node);
      };
      2.do { |i| add.(\mx_lane_send, [\in,a[\buses][exit].index + i,\out,~mxMasterBus.index + i]) };
    });
    tree = ~mxQueryStageGroup.(a[\group], bundle);
    if(tree.collect(_.first) != all.asArray.collect(_.nodeID)) { Error("Circuit audio incomplet").throw };
    a[\group].run(true); ~mxSync.(server);
  } { |error| ~mxAuditionStop.(); error.throw };
};

~mxAuditionSet = { |changes|
  ~mxServer.makeBundle(nil, {
    changes.do { |change|
      var node = ~mxAudition[\steps][change[0]], values = change[1];
      node.set(*~mxForDef.(node.defName,values[0],false,true));
      node.run(values[1]);
    }
  });
  ~mxSync.(~mxServer);
};
~mxAuditionKey = { |connected|
  ~mxAudition[\detector].set(\connected, connected);
  ~mxSync.(~mxServer);
};
