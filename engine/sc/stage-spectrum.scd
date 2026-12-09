(
// Capture deux bus sur le même bloc, de part et d’autre du nœud. Réutilise la sonde mono de l’onde.
var capture = { |nodeID, inputBus, outputBus, frames, filename, attached|
  var server = ~mxServer, target = Synth.basicNew(\probeTarget, server, nodeID);
  var buffers = List.new, taps = List.new, phaseBus, responder, lostTarget, phases, result;
  var invalid = false, filled = false, rate = server.sampleRate, window = Signal.hanningWindow(frames);
  var table = Signal.fftCosTable(frames), spectra;
  ~mxVizEnsure.(server, 1);
  protect {
    2.do { buffers.add(Buffer.alloc(server, frames * 2, 1)) };
    phaseBus = Bus.control(server, 2);
    phaseBus.setn([-1, -1]);
    ~mxSync.(server);
    lostTarget = OSCFunc({ invalid = true }, '/n_end', server.addr, argTemplate: [nodeID]);
    server.makeBundle(nil, {
      [inputBus, outputBus].do { |bus, i|
        var args = [\bus0, bus, \buffer, buffers[i], \phaseBus, phaseBus.index + i];
        taps.add(Synth(\mx_viz_1, args, target, [\addBefore, \addAfter][i]));
      };
    });
    ~mxSync.(server);
    attached.value;
    ((frames + server.options.blockSize) / rate).wait;
    // A wall-clock wait alone does not guarantee that the audio driver rendered a full window.
    100.do {
      if(filled.not) {
        filled = phaseBus.getnSynchronous(2).every { |cursor| cursor >= (frames + server.options.blockSize) };
        if(filled.not) { 0.01.wait };
      };
    };
    if(filled.not) { Error("Fenêtre spectrale incomplète").throw };
    responder = OSCFunc({ |msg| phases = msg[3..4] }, '/c_setn', server.addr,
      argTemplate: [phaseBus.index, 2]).oneShot;
    server.listSendBundle(nil, taps.collect { |tap| tap.runMsg(false) }.asArray ++ [phaseBus.getnMsg(2)]);
    100.do { if(phases.isNil) { 0.01.wait } };
    if(phases.isNil or: { phases[0] < 0 or: { phases[0] != phases[1] } }) {
      Error("Acquisition avant/après non confirmée").throw
    };
    if(invalid) { Error("Nœud remplacé pendant l’acquisition").throw };
    spectra = buffers.collect { |buf|
      var levels;
      buf.loadToFloatArray(action: { |data|
        var signal = Signal.fill(frames, { |i| data.wrapAt(phases[0].asInteger - frames + i) * window[i] });
        var magnitudes = signal.fft(Signal.newClear(frames), table).magnitude;
        var scale = 2 / window.sum;
        levels = Array.fill(frames.div(2) - 1, { |i| (magnitudes[i + 1] * scale).ampdb.max(-120) });
      });
      levels
    };
    File.use(filename, "w", { |file| file.write([rate, spectra[0], spectra[1]].asCompileString) });
    result = "ok";
  } {
    lostTarget !? { lostTarget.free };
    responder !? { responder.free };
    server.makeBundle(nil, { taps.do(_.free); buffers.do(_.free) });
    ~mxSync.(server);
    phaseBus !? { phaseBus.free };
  };
  result
};
{ |nodeID, inputBus, outputBus, frames, filename, doneFile|
  var ready = Condition(false);
  var attached = { ready.test = true; ready.signal };
  Routine({
    var status = try { capture.(nodeID, inputBus, outputBus, frames, filename, attached) }
      { |error| error.errorString };
    protect { File.use(doneFile, "w", { |file| file.write(status) }) } { attached.value };
  }).play(SystemClock);
  ready.wait;
  "started"
}
)
