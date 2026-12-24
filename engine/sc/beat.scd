// Sonde en lecture seule. La détection et l'horloge restent dans SuperCollider,
// même quand la carte est fermée. Aucune connexion réseau ou MIDI au chargement.
~mxBeatDef = { |width, fs|
  var name = ~mxDefName.(\laneBeat, width);
  // dsp:begin mx_laneBeat_{width}
  SynthDef(name, { |bus, lowHz=0|
    var input = Sanitize.ar(In.ar(bus, width));
    var mono = Mix(input) / width;
    var analysis = Select.ar(lowHz > 0, [mono, LPF.ar(mono, lowHz.max(20))]);
    var pulse = Impulse.kr(50);
    var fft = FFT(LocalBuf(if(fs > 48000) { 2048 } { 1024 }), analysis);
    var beat = BeatTrack.kr(fft);
    var attack = Onsets.kr(fft);
    SendReply.kr(pulse, '/mx/beatPeak', Peak.kr(analysis, pulse));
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
  state[\confidence] = if(times.size >= 5) { (matches.size * 100 / times.size).round.asInteger } { 0 };
  duration = elapsed - matches.first;
  count = (duration / period).round;
  if((count >= 4) and: { matches.size >= (count * 0.7 + 1) } and: { matches.size >= (times.size * 0.3) }) {
    count / duration
  } { nil }
};

// Nœud persistant, avant la lecture de Cue. Le retrait annule aussi les clics à venir.
~mxBeatClickDef = {
  // dsp:begin mx_beatClick
  SynthDef(\mx_beatClick, { |bus, t_click=0, level=0|
    var env = Decay2.kr(t_click, 0.001, 0.025);
    Out.ar(bus, (SinOsc.ar(1000) * env * level) ! 2);
  })
  // dsp:end mx_beatClick
};

// Régression de l'écart de phase sur les attaques proches d'un temps.
// Un point par temps, fenêtre glissante de 60 s, pente en ms/min.
~mxBeatDrift = { |state, mark|
  var period = 1000 / state[\fixedRate];
  var beat = ((mark - state[\anchor]) / period).round;
  var error = mark - state[\anchor] - (period * beat);
  var points = state[\errors] ?? { List.new };
  var x, y;
  while { points.notEmpty and: { mark - points.first[0] > 60000 } } { points.removeAt(0) };
  if((error.abs < (period * 0.2)) and: { points.isEmpty or: { points.last[2] != beat } }) {
    points.add([mark, error, beat]);
  };
  state[\errors] = points;
  state[\phase] = if(points.notEmpty and: { mark - points.last[0] <= (period * 2) }) { points.last[1] };
  state[\drift] = if(state[\phase].notNil and: { points.size >= 8 } and: { points.last[0] - points.first[0] >= 10000 }) {
    x = points.collect { |pt| pt[0] }; y = points.collect { |pt| pt[1] };
    x = x - x.mean;
    60000 * (x * (y - y.mean)).sum / (x * x).sum
  };
};

~mxBeatStop = {
  var state = ~mxBeat;
  ~mxBeat = nil;
  ~mxBeatStream !? { |task| task.stop; ~mxBeatStream = nil };
  OSCdef.all[\mxBeatPeak] !? { |def| def.free };
  OSCdef.all[\mxBeatAttack] !? { |def| def.free };
  state !? {
    state[\observer] !? { |observer| observer.remove };
    state[\clock] !? { |clock| clock.stop };
    state[\click] !? { |node| node.free };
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
      state[\node] = Synth(def.name, [\bus, key[2], \lowHz, state[\lowHz]], place[1], place[0]);
      state[\key] = key;
      state[\first] = nil;
      state[\marks].clear;
      state[\wave].clear; state[\batch].clear;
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
  // dsp:begin beatClock
  var clock = state[\clock] ?? {
    if(state[\mode] == \audio) { TempoClock.new(tempo) } { \LinkClock.asClass.new(tempo) }
  };
  // dsp:end beatClock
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
        ~mxBeatReport.(state);
      });
    };
  };
  // Tempo et pairs Link changent sans attaque (suivi, réseau) : l'état part aussi à ces changements.
  if(state[\observer].isNil) { state[\observer] = SimpleController(clock).put(\numPeers, { ~mxBeatReport.(state) }) };
  state[\observer].put(\tempo, { ~mxBeatReport.(state) });
  clock.clear;
  if(anchor.notNil) {
    state[\fixedRate] = tempo;
    state[\errors] = nil; state[\phase] = nil; state[\drift] = nil;
    clock.tempo = tempo;
    clock.beats = (thisThread.seconds - anchor - (state[\linkDelay] ? 0)) * tempo;
  };
  state[\clock] = clock;
  // Deux départs indépendants. Une avance décale le prochain temps futur.
  [0, state[\midiDelay] ? 0].do { |delay, index|
    var shift = (delay - (state[\linkDelay] ? 0)) * clock.tempo;
    var beat = (clock.beats - shift).ceil;
    var step = if(index == 0) { 1 } { 1/24 };
    if(index == 0 or: { state[\midi].notNil }) {
      clock.schedAbs(beat + shift, {
        if(~mxBeat === state) {
          var late = Main.elapsedTime - thisThread.seconds;
          var next;
          if(state[\sending] and: { late < (1 / (24 * clock.tempo)) }) {
            if(index == 0) {
              state[\tick] = true;
              state[\click] !? { |node|
                var accent = if(beat.round.asInteger % state[\meter] == 0) { state[\accent] } { 0 };
                node.set(\level, (state[\level] + accent).dbamp, \t_click, 1);
              };
            } {
              state[\midi].midiClock;
              state[\previousLate] !? { |last|
                state[\jitter] = (state[\jitter] ? 0).max((late - last).abs * 1000)
              };
              state[\previousLate] = late;
              state[\late] = (state[\late] ? 0).max(late * 1000);
            };
          };
          beat = beat + step;
          next = beat + ((delay - (state[\linkDelay] ? 0)) * clock.tempo);
          if(next <= thisThread.beats) {
            beat = beat + ((((thisThread.beats - next) / step).floor + 1) * step);
            next = beat + ((delay - (state[\linkDelay] ? 0)) * clock.tempo);
          };
          next - thisThread.beats
        } { nil }
      });
    };
  };
};

// Les deux repères doivent appartenir à cette analyse. Le premier fixe la
// phase, le nombre d'intervalles fixe le tempo, sans rejouer les temps passés.
~mxBeatConfirm = { |a, b, count, bpm=0, offset=0, keepPhase=false|
  var state = ~mxBeat, tempo = count * 1000 / (b - a);
  if(state.isNil or: { state[\mode] == \follow } or: { keepPhase and: { state[\clock].isNil } } or: { [a,b].any { |x| state[\marks].includes(x).not } }) {
    "Repères expirés. Reprendre la grille."
  } {
    if(bpm > 0) { tempo = bpm / 60 };
    a = if(keepPhase) { state[\anchor] } { a + offset };
    ~mxBeatClock.(state, tempo, state[\origin] + (a / 1000));
    state[\manual] = true;
    state[\anchor] = a;
    state[\last] = state[\lastAttack];
    state[\sending] = state[\hold] or: { Main.elapsedTime - state[\last] <= (2 / tempo) };
    ~mxBeatExpect.(state);
    ~mxBeatReport.(state);
    "ok"
  }
};

~mxBeatCue = { |enabled, level, meter, accent|
  var state = ~mxBeat;
  if(state.isNil) { "Horloge arrêtée" } {
    if(enabled) {
      if(state[\click].isNil) {
        ~mxBeatClickDef.().send(~mxServer); ~mxSync.(~mxServer);
        if(~mxBeat === state) {
          state[\click] = Synth.before(~mxOutputGroup, \mx_beatClick, [\bus, ~mxCueBus.index]);
        };
      };
      state[\level] = level; state[\meter] = meter; state[\accent] = accent;
    } {
      state[\click] !? { |node| node.free; state[\click] = nil };
    };
    if(~mxBeat === state) { "ok" } { "Horloge arrêtée" }
  }
};

// Message /mx/beat. L'état part vers le moteur à chaque changement (démarrage, tempo estimé, grille, perte,
// reprise, émission). Le détail (attaques, crêtes, temps, phase, dérive) ne part que vers un destinataire qui
// l'a demandé (~mxBeatWatch), comme l'horloge MIDI vers ses destinataires.
~mxBeatFrame = { |state, detail|
  var clock = state[\clock], lost = state[\lost] == true;
  var rate = if(clock.isNil) { state[\estimate] ? 0 } { clock.tempo };
  var batch = if(detail) { state[\batch].asArray } { [] }, wave = if(detail) { state[\wave].asArray } { [] };
  [state[\entry][0], rate * 60,
    if(state[\mode] == \audio or: { clock.isNil }) { 0 } { clock.numPeers },
    (detail and: { state[\attack] }).asInteger, (detail and: { state[\tick] }).asInteger, lost.asInteger,
    state[\sending].asInteger,
    ((Main.elapsedTime - state[\origin]) * 1000).asInteger, state[\marks].last ? -1,
    state[\anchor] ? -1, state[\manual].asInteger,
    (state[\estimate] ? 0) * 60, state[\phase] ? "na", state[\drift] ? "na", state[\late] ? "na",
    state[\jitter] ? "na", if(lost) { 0 } { state[\confidence] ? 0 },
    clock.notNil.asInteger, batch.size] ++ batch ++ wave
};
~mxBeatReport = { |state|
  var clock = state[\clock];
  var rate = if(clock.isNil) { state[\estimate] ? 0 } { clock.tempo };
  // Changement d'état : perte, émission, grille, horloge, et tempo au dixième de BPM.
  var key = [state[\lost] == true, state[\sending], state[\manual], clock.notNil, (rate * 600).round,
    ((state[\estimate] ? 0) * 600).round, state[\anchor],
    if(state[\mode] == \audio or: { clock.isNil }) { 0 } { clock.numPeers }];
  // Sans point de mesure ni relais (horloge construite à part, tests de grille), rien à envoyer.
  if((~mxBeat === state) and: { state[\entry].notNil } and: { ~mxRelayPort.notNil } and: { key != state[\reported] }) {
    state[\reported] = key;
    NetAddr("127.0.0.1", ~mxRelayPort).sendMsg('/mx/beat', *~mxBeatFrame.(state, false));
  };
};
// Perte du signal : une seule échéance, deux périodes après la dernière attaque, repoussée par chaque attaque.
~mxBeatExpect = { |state|
  var token = (state[\expect] ? 0) + 1;
  var clock = state[\clock];
  var rate = if(clock.isNil) { state[\estimate] ? 0 } { clock.tempo };
  state[\expect] = token;
  // Sans tempo ni horloge, aucune échéance : les attaques reconstituent l'historique.
  if(state[\last].notNil and: { rate > 0 }) {
    SystemClock.sched(2 / rate, {
      if((~mxBeat === state) and: { state[\expect] == token } and: { state[\lost] != true }) {
        state[\lost] = true;
        state[\times] = nil; state[\estimate] = nil; state[\errors] = nil;
        state[\phase] = nil; state[\drift] = nil;
        state[\sending] = state[\hold] and: { state[\clock].notNil };
        ~mxBeatReport.(state);
      };
      nil
    });
  };
};
// Détail demandé par un destinataire (inspecteur Tempo ouvert) : envoyé tous les dixièmes de seconde tant
// qu'il le demande, et seulement pendant une détection.
~mxBeatWatch = { |on|
  ~mxBeatWatching = on;
  ~mxBeatStream !? { |task| task.stop; ~mxBeatStream = nil };
  if(on and: { ~mxBeat.notNil }) {
    var state = ~mxBeat, relay = NetAddr("127.0.0.1", ~mxRelayPort);
    state[\wave].clear; state[\batch].clear;
    ~mxBeatStream = Routine({
      while { (~mxBeat === state) and: { ~mxBeatWatching == true } } {
        relay.sendMsg('/mx/beat', *~mxBeatFrame.(state, true));
        state[\late] = nil; state[\jitter] = nil;
        state[\wave].clear; state[\batch].clear;
        state[\attack] = false; state[\tick] = false;
        0.1.wait;
      };
    }).play(SystemClock);
  };
  "ok"
};

~mxBeatStart = { |entry, mode, port, hold, review=false, midiMs=0, linkMs=0, click=false, level= -24, meter=4, accent=0, lowHz=0, manualBpm=0|
  var state = (entry: entry, mode: mode, sending: false, tick: false, attack: false, hold: hold, lost: false,
    midiDelay: midiMs / 1000, linkDelay: if(mode == \publish) { linkMs / 1000 } { 0 },
    lowHz: lowHz, wave: List.new, batch: List.new,
    level: level, meter: meter, accent: accent, origin: Main.elapsedTime, marks: List.new, manual: false);
  ~mxBeatStop.();
  ~mxBeat = state;
  try {
    if((mode != \audio) and: { \LinkClock.asClass.isNil }) { Error("Ableton Link indisponible").throw };
    if(click) { ~mxBeatCue.(true, level, meter, accent) };
    if(port >= 0) {
      var ep = MIDIClient.destinations[port];
      if(ep.isNil) { Error("Sortie MIDI indisponible").throw };
      state[\midi] = MIDIOut(port, ep.uid).latency_(0);
    };
    if(mode == \follow or: { manualBpm > 0 }) {
      if(manualBpm > 0) {
        // dsp:begin beatManual
        ~mxBeatClock.(state, manualBpm / 60, Main.elapsedTime + 0.05);
        // dsp:end beatManual
      } {
        ~mxBeatClock.(state, TempoClock.default.tempo);
      };
      state[\sending] = true;
    } {
      ~mxBeatPlace.(entry);
      OSCdef(\mxBeatPeak, { |msg|
        if(msg[1] == state[\node].nodeID and: { state[\wave].size < 100 }) {
          state[\wave].add(((Main.elapsedTime - state[\origin]) * 1000).round.asInteger).add(msg[3]);
        };
      }, '/mx/beatPeak', ~mxServer.addr);
      OSCdef(\mxBeatAttack, { |msg|
        if(msg[1] == state[\node].nodeID) {
          var tempo = ~mxBeatAttack.(state, msg[3], msg[4]);
          var now = Main.elapsedTime, clock = state[\clock];
          var mark;
          state[\first] = state[\first] ?? { now - state[\elapsed] };
          mark = ((state[\first] + state[\elapsed] - state[\origin]) * 1000).round.asInteger;
          state[\marks].add(mark);
          if(state[\batch].size < 64) { state[\batch].add(mark) };
          if(state[\marks].size > 512) { state[\marks].removeAt(0) };
          state[\lastAttack] = now;
          state[\attack] = true;
          if(tempo.notNil) { state[\estimate] = tempo };
          // Après une perte sans horloge, l'historique se reconstitue : la reprise attend un nouveau tempo.
          if(tempo.notNil or: { clock.notNil }) { state[\lost] = false };
          if(clock.notNil) {
            ~mxBeatDrift.(state, mark);
            // Tempo fixe pour le morceau. Une attaque rétablit l'envoi sans déplacer la grille.
            state[\last] = now;
            state[\sending] = true;
          } {
            if(tempo.notNil) {
              state[\last] = now;
              state[\anchor] = mark;
              if(review.not and: { state[\times].size >= 9 }) {
                ~mxBeatClock.(state, tempo, state[\origin] + (mark / 1000));
                state[\sending] = true;
              };
            };
          };
          ~mxBeatExpect.(state);
          ~mxBeatReport.(state);
        };
      }, '/mx/attack', ~mxServer.addr);
    };
    ~mxBeatReport.(state);
    if(~mxBeatWatching == true) { ~mxBeatWatch.(true) };
    "ok"
  } { |err| ~mxBeatStop.(); "failed|" ++ err.errorString }
};
