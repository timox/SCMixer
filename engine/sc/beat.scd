// Sonde en lecture seule. La détection et l'horloge restent dans SuperCollider,
// même quand la carte est fermée. Aucune connexion réseau ou MIDI au chargement.
~mxBeatDef = { |width, fs|
  var name = ~mxDefName.(\laneBeat, width);
  // dsp:begin mx_laneBeat_{width}
  SynthDef(name, { |bus|
    var input = Sanitize.ar(In.ar(bus, width));
    var fft = FFT(LocalBuf(if(fs > 48000) { 2048 } { 1024 }), Mix(input) / width);
    var beat = BeatTrack.kr(fft);
    var attack = Onsets.kr(fft);
    SendReply.kr(attack, '/mx/attack', [Timer.kr(attack), beat[3]]);
  })
  // dsp:end mx_laneBeat_{width}
};

// BeatTrack fournit une période candidate, même dans le silence. Exiger une
// suite d'attaques alignées et mesurer leur durée dans le temps audio.
~mxBeatAttack = { |state, interval, hint|
  var period = hint.max(0.001).reciprocal;
  var elapsed = (state[\elapsed] ? 0) + interval;
  var times = state[\times] ? List.new;
  var matches, duration, count;
  state[\elapsed] = elapsed;
  times.add(elapsed);
  while { (times.size > 64) or: { elapsed - times.first > (period * 12.15) } } { times.removeAt(0) };
  state[\times] = times;
  matches = times.select { |t|
    var distance = (elapsed - t) / period;
    (distance - distance.round).abs < 0.15
  };
  duration = elapsed - matches.first;
  count = (duration / period).round;
  if((count >= 4) and: { matches.size >= (count * 0.7 + 1) } and: { matches.size >= (times.size * 0.3) }) {
    count / duration
  } { nil }
};

~mxBeatStop = {
  var state = ~mxBeat;
  ~mxBeat = nil;
  OSCdef.all[\mxBeatAttack] !? { |def| def.free };
  state !? {
    state[\routine] !? { |task| task.stop };
    state[\observer] !? { |observer| observer.remove };
    state[\clock] !? { |clock| clock.stop };
    state[\node] !? { |node| node.free };
  };
  "ok"
};

~mxBeatPorts = {
  if(MIDIClient.initialized.not) { MIDIClient.init(0, verbose: false) };
  MIDIClient.destinations.collect { |ep| (ep.device + ep.name).replace("\n", " ") }.join("\n")
};

~mxBeatPlace = { |entry|
  var state = ~mxBeat;
  state !? {
    var place = entry !? { ~mxLaneSpectrumAfter.(entry[1], entry[2], entry[3]) };
    var fs = ~mxServer.sampleRate, node = state[\node], key, width, offset;
    if(place.isNil or: { place[1].isNil } or: { place[2].isNil }) { Error("Point de tempo indisponible").throw };
    width = entry[5]; offset = entry[4];
    if(offset + width > place[3]) { Error("Canaux de tempo indisponibles").throw };
    key = [place[0], place[1].nodeID, place[2].index + offset, width];
    if(key != state[\key]) {
      var def = ~mxBeatDef.(width, fs);
      if([44100,48000,88200,96000].includes(fs.round.asInteger).not) { Error("BeatTrack : fréquence non prise en charge").throw };
      def.send(~mxServer); ~mxSync.(~mxServer);
      node !? { node.free };
      state[\node] = Synth(def.name, [\bus, key[2]], place[1], place[0]);
      state[\key] = key;
      state[\first] = nil;
      state[\marks].clear;
      state[\times] = nil;
    } {
      switch(place[0],
        \addAfter, { node.moveAfter(place[1]) },
        \addBefore, { node.moveBefore(place[1]) },
        \addToHead, { node.moveToHead(place[1]) });
    };
    state[\entry] = entry;
  };
};
~mxBeatRefresh = { |entry|
  if(~mxBeat.notNil) {
    try { ~mxBeatPlace.(entry) } { |err| err.reportError; NetAddr("127.0.0.1",~mxRelayPort).sendMsg('/mx/beat',~mxBeat[\entry][0],-1,0); ~mxBeatStop.() };
  };
};

~mxBeatClock = { |state, tempo, anchor|
  var clock = state[\clock] ?? {
    if(state[\mode] == \audio) { TempoClock.new(tempo) } { \LinkClock.asClass.new(tempo) }
  };
  // À la découverte du premier pair, Link adopte d'abord le tempo du réseau.
  // Réappliquer la grille autorisée une seule fois après la jonction.
  if(state[\mode] == \publish) {
    state[\gridTempo] = tempo;
    state[\gridStart] = anchor;
    if(state[\observer].isNil) {
      state[\observer] = SimpleController(clock).put(\numPeers, {
        var peers = clock.numPeers;
        if(peers > 0 and: { (state[\peers] ? 0) == 0 }) {
          SystemClock.sched(0, {
            if((~mxBeat === state) and: { clock.numPeers > 0 }) {
              ~mxBeatClock.(state, state[\gridTempo], state[\gridStart]);
            };
            nil
          });
        };
        state[\peers] = peers;
      });
    };
  };
  clock.clear;
  if(anchor.notNil) {
    clock.tempo = tempo;
    clock.beats = (thisThread.seconds - anchor) * tempo;
  };
  state[\clock] = clock;

  clock.schedAbs(clock.beats.ceil, {
    if(~mxBeat === state) {
      // Ne pas envoyer de rafale de rattrapage si sclang a pris du retard.
      var late = Main.elapsedTime - thisThread.seconds;
      if((late < (1 / (24 * clock.tempo))) and: { state[\sending] }) {
        state[\midi] !? { |out| out.midiClock };
        if((thisThread.beats - thisThread.beats.round).abs < 0.0001) { state[\tick] = true };
      };
      1/24
    } { nil }
  });
};

// Les deux repères doivent appartenir à cette analyse. Le premier fixe la
// phase, le nombre d'intervalles fixe le tempo, sans rejouer les temps passés.
~mxBeatConfirm = { |a, b, count|
  var state = ~mxBeat, tempo = count * 1000 / (b - a);
  if(state.isNil or: { state[\mode] == \follow } or: { [a,b].any { |x| state[\marks].includes(x).not } }) {
    "Repères expirés. Reprendre la grille."
  } {
    ~mxBeatClock.(state, tempo, state[\origin] + (a / 1000));
    state[\manual] = true;
    state[\anchor] = a;
    state[\last] = state[\lastAttack];
    state[\sending] = state[\hold] or: { Main.elapsedTime - state[\last] <= (2 / tempo) };
    "ok"
  }
};

~mxBeatStart = { |entry, mode, port, hold, review=false|
  var state = (mode: mode, sending: false, tick: false, attack: false, hold: hold,
    origin: Main.elapsedTime, marks: List.new, manual: false);
  var relay = NetAddr("127.0.0.1", ~mxRelayPort);
  ~mxBeatStop.();
  ~mxBeat = state;
  try {
    if((mode != \audio) and: { \LinkClock.asClass.isNil }) { Error("Ableton Link indisponible").throw };
    if(port >= 0) {
      var ep = MIDIClient.destinations[port];
      if(ep.isNil) { Error("Sortie MIDI indisponible").throw };
      state[\midi] = MIDIOut(port, ep.uid).latency_(0);
    };
    if(mode == \follow) {
      ~mxBeatClock.(state, TempoClock.default.tempo);
      state[\sending] = true;
    } {
      ~mxBeatPlace.(entry);
      OSCdef(\mxBeatAttack, { |msg|
        if(msg[1] == state[\node].nodeID) {
          var tempo = ~mxBeatAttack.(state, msg[3], msg[4]);
          var now = Main.elapsedTime, clock = state[\clock];
          var mark;
          state[\first] = state[\first] ?? { now - state[\elapsed] };
          mark = ((state[\first] + state[\elapsed] - state[\origin]) * 1000).round.asInteger;
          state[\marks].add(mark);
          if(state[\marks].size > 512) { state[\marks].removeAt(0) };
          state[\lastAttack] = now;
          state[\attack] = true;
          if(clock.notNil) {
            // Tempo fixe pour le morceau. Une attaque rétablit l'envoi sans déplacer la grille.
            state[\last] = now;
            state[\sending] = true;
          } {
            if(tempo.notNil) {
              state[\estimate] = tempo;
              state[\last] = now;
              state[\anchor] = mark;
              if(review.not and: { state[\times].size >= 9 }) {
                ~mxBeatClock.(state, tempo, state[\origin] + (mark / 1000));
                state[\sending] = true;
              };
            };
          };
        };
      }, '/mx/attack', ~mxServer.addr);
    };
    state[\routine] = Routine({
      while { ~mxBeat === state } {
        var clock = state[\clock], lost = false;
        var rate = if(clock.isNil) { state[\estimate] ? 0 } { clock.tempo };
        if(state[\last].notNil and: { Main.elapsedTime - state[\last] > (2 / rate) }) {
          lost = true;
          if(state[\lost] != true) { state[\times] = nil };
          state[\sending] = hold and: { clock.notNil };
        };
        state[\lost] = lost;
        relay.sendMsg('/mx/beat', entry[0], rate * 60,
          if(mode == \audio or: { clock.isNil }) { 0 } { clock.numPeers },
          state[\attack].asInteger, state[\tick].asInteger, lost.asInteger, state[\sending].asInteger,
          ((Main.elapsedTime - state[\origin]) * 1000).asInteger, state[\marks].last ? -1,
          state[\anchor] ? -1, state[\manual].asInteger);
        state[\attack] = false; state[\tick] = false;
        0.1.wait;
      };
    }).play(SystemClock);
    "ok"
  } { |err| ~mxBeatStop.(); "failed|" ++ err.errorString }
};
