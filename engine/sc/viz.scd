// Sondes de télémétrie : seules les sources activées possèdent des nœuds, buffers et une routine.
(
~mxVizDefName = { |width| ("mx_viz_" ++ width).asSymbol };

~mxVizEnsure = { |server, width|
  var name = ~mxVizDefName.(width);
  var added = ~mxLoadDefs.([[name, {
    SynthDef(name, { |buffer, phaseBus|
      var channels = Array.fill(width, { |i| ("bus" ++ i).asSymbol.ir(i) });
      var frames = BufFrames.kr(buffer);
      var head = Phasor.ar(0, 1, 0, frames);
      BufWr.ar(Mix(In.ar(channels, 1)) / width, buffer, head);
      // A2K prend le début du bloc, le curseur exporté pointe le prochain échantillon à écrire.
      ReplaceOut.kr(phaseBus, (A2K.kr(head) + BlockSize.ir) % frames);
    })
  }]]);
  if(added.notEmpty) {
    try {
      if(~mxSynthDefLoaded.(server, name, ~mxSynthDefTimeout).not) {
        Error("Sonde d'onde non chargée : " ++ name).throw;
      };
    } { |error| ~mxForgetDefs.(added); error.throw };
  };
  name
};

~mxVizAttach = { |source, monitor|
  var server = ~mxServer, group = source[\group], def = ~mxVizDefName.(source[\width]);
  var input = server.options.numOutputBusChannels + source[\inputChannels] - 1;
  var output = source[\bus].index + (0..(source[\width]-1));
  var controls = { |buses| buses.collect { |b, i| [("bus" ++ i).asSymbol, b] }.flat };
  server.makeBundle(nil, {
    monitor[\nodes].do(_.free);
    monitor[\nodes] = [
      Synth.before(group, def, controls.(input) ++ [\buffer, monitor[\buffers][0], \phaseBus, monitor[\phaseBus].index]),
      Synth.after(group, def, controls.(output) ++ [\buffer, monitor[\buffers][1], \phaseBus, monitor[\phaseBus].index + 1])
    ];
  });
  source[\viz] = monitor;
};

~mxVizClear = { |source|
  var monitor = source.removeAt(\viz);
  if(monitor.notNil) {
    monitor[\routine] !? { |routine| routine.stop };
    monitor[\responders].do(_.free);
    ~mxServer.makeBundle(nil, {
      monitor[\nodes].do(_.free);
      monitor[\buffers].do(_.free);
      monitor[\phaseBus] !? { |bus| bus.free };
    });
  };
};

~mxVizStart = { |source, id, frames, rate, relay|
  var server = ~mxServer, half = frames.div(2), monitor, phase, chunks, commands, publish, clear;
  ~mxVizEnsure.(server, source[\width]);
  monitor = (nodes: [], buffers: List.new, responders: List.new);
  source[\viz] = monitor;
  clear = { phase = nil; chunks = [Array.newClear(2), Array.newClear(2)] };
  clear.value;
  publish = { |tap|
    if(phase.notNil and: { chunks[tap].every(_.notNil) }) {
      relay.sendMsg('/viz', id, tap, phase[tap], *chunks[tap].flatten);
      chunks[tap] = Array.newClear(2);
    };
  };
  try {
    2.do { monitor[\buffers].add(Buffer.alloc(server, frames, 1)) };
    monitor[\phaseBus] = Bus.control(server, 2);
    ~mxSync.(server);
    ~mxVizAttach.(source, monitor);
    ~mxSync.(server);
    commands = List[monitor[\phaseBus].getnMsg(2)];
    monitor[\responders].add(OSCFunc({ |msg|
      phase = msg[3..4].collect { |value| value.asInteger % frames };
      2.do(publish);
    }, '/c_setn', server.addr, argTemplate: [monitor[\phaseBus].index, 2]));
    monitor[\buffers].do { |buffer, tap|
      2.do { |part|
        var offset = part * half;
        commands.add(buffer.getnMsg(offset, half));
        monitor[\responders].add(OSCFunc({ |msg|
          if(msg.size == (half + 4)) {
            chunks[tap][part] = msg[4..];
            publish.(tap);
          };
        }, '/b_setn', server.addr, argTemplate: [buffer.bufnum, offset, half]));
      };
    };
    // Le bundle prélève les deux phases et les quatre demi-buffers sur le même bloc du serveur.
    monitor[\routine] = Routine({
      (frames / (server.sampleRate ? server.options.sampleRate ? 48000)).wait;
      loop {
        clear.value;
        server.listSendBundle(nil, commands);
        (1 / rate).wait;
      }
    }).play(SystemClock);
  } { |error|
    ~mxVizClear.(source);
    error.throw;
  };
};

~mxSetViz = { |id, enabled, frames, rate|
  var source = ~mxSource.(id);
  if(enabled) {
    if(source[\viz].isNil) {
      ~mxVizStart.(source, id, frames, rate, NetAddr("127.0.0.1", ~mxRelayPort));
    };
  } {
    ~mxVizClear.(source);
  };
  ~mxSync.(~mxServer);
  source[\viz].notNil
};
)
