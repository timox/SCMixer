// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * Portable piloté par SuperCollider : monte dans scsynth le graphe décrit par plan.scd (sc_plan.py), avec les SynthDefs
 * du moteur compilées dans defs/, puis applique les réglages reçus de la console, d'un contrôleur MIDI ou en OSC.
 *
 * La console (ScEngine.h) lance ce script avec ces variables d'environnement :
 *   SCMIXER_UI_PORT     port UDP local de la console
 *   SCMIXER_PLAN        dossier de plan.scd et defs/, vide pour celui de ce script
 *   SCMIXER_DEVICE      périphérique audio, vide pour celui par défaut
 *   SCMIXER_BUFFER      taille du tampon matériel, 0 pour celle du pilote
 *   SCMIXER_INPUTS      canal physique de chaque voie logique d'entrée (1..n, 0 : non utilisée), séparés par des virgules
 *   SCMIXER_OUTPUTS     canal physique de chaque voie logique de sortie, même règle
 *   SCMIXER_PORT        port UDP de scsynth
 *
 * Console vers script : /mx/set indice valeur …, /mx/midi/list, /mx/midi/open, /mx/midi/learn, /mx/map/…, /mx/osc/open,
 * /mx/sync, /mx/quit. Script vers console : /mx/hello, /mx/ready, /mx/fail, /mx/changed indice valeur, /mx/frame rang mesures,
 * /mx/midi/devices, /mx/midi/state ports non ouverts, /mx/midi/seen, /mx/synced, /mx/notice.
 * Un réglage est une valeur du graphe (graph::values) : même indice et même unité des deux côtés.
 */
(
var env = { |name| ("SCMIXER_" ++ name).getenv ? "" };
var channels = { |name| env.(name).split($,).reject(_.isEmpty).collect(_.asInteger) };
var ui = NetAddr("127.0.0.1", env.("UI_PORT").asInteger);
// Sans dossier demandé, le modèle est à côté de ce script : son chemin passe ainsi intact, même accentué.
var folder = if(env.("PLAN").isEmpty) { thisProcess.nowExecutingPath.dirname } { env.("PLAN").standardizePath };
var plan = (folder +/+ "plan.scd").load;
var inputs = channels.("INPUTS"), outputs = channels.("OUTPUTS");
var values = plan[\values].asArray.copy, names = plan[\controls];
var setters = Array.fill(values.size, { List.new });
var absent = "SuperCollider n’a pas ouvert le périphérique audio.", playing = false;
var fail, server, options, build, set, own, quit, played, wiring;
// Contrôleurs : associations par message reçu, retours par réglage.
var midiMap = Dictionary.new, oscMap = Dictionary.new, oscDefs = Dictionary.new, tables = Dictionary.new, positions = Dictionary.new;
var midiOuts = List.new, deviceOut = List.new, feedback = Dictionary.new, oscReply, oscPort = 0, learning = false, silent = false;
var files = Dictionary.new, openFile, fileTold;
var fromUnit, toUnit, moved, publish, midiReceived, midiReady = false, midiInit, portNames, portDevice, midiSources;

fail = { |text|
  ("MX-PORTABLE-FAIL " ++ text).postln;
  ui.sendMsg('/mx/fail', text);
};
// Commandes de la console seulement : le port de sclang est commun à tous les messages OSC.
own = { |path, action| OSCdef(path.asSymbol, { |msg, time, addr| action.(msg.drop(1)) }, path, ui) };

if(plan.isNil) { fail.("Modèle illisible : " ++ folder); 1.exit };

server = Server(\scmixerPortable, NetAddr("127.0.0.1", env.("PORT").asInteger), ServerOptions.new);
Server.default = server;
options = server.options;
if(env.("DEVICE").notEmpty) { options.device = env.("DEVICE") };
options.sampleRate = 48000;
options.blockSize = 64;
if(env.("BUFFER").asInteger > 0) { options.hardwareBufferSize = env.("BUFFER").asInteger };
options.numInputBusChannels = (inputs.maxItem ? 0).max(2);
options.numOutputBusChannels = (outputs.maxItem ? 0).max(2);
// Bus des couloirs, sorties des Mix, clés de compression, plus une réserve fixe.
options.numAudioBusChannels = options.numInputBusChannels + options.numOutputBusChannels + 64
  + plan[\lanes].collect { |lane| (lane[1] * (lane[2] + 1)) + 8 }.sum;
options.memSize = 262144;
options.numWireBufs = 512;
options.maxNodes = 4096;
// Les seuls greffons livrés avec le portable, sans ceux d'une installation de SuperCollider.
if(thisProcess.platform.name == \windows) {
  options.ugenPluginsPath = [thisProcess.platform.resourceDir +/+ "plugins"] };

// ---- Graphe
// Contrôles réglables : les bus et les fondus restent ceux posés ici, @… appartient au montage. Un même nom peut être un
// bus pour une opération et un réglage pour une autre : « low » d'un répartiteur, « low » d'un égaliseur.
wiring = (
  dsp: #[\bus, \in, \out, \keyBus, \meterId],
  split: #[\bus, \low, \high],
  mix: #[\bus, \out, \cueOut, \cue, \cueOverride, \masterSend, \keyOut, \fadeGate, \fadeSeconds],
  tap: #[\bus, \left], sum: #[\bus, \left, \right], select: #[\bus, \left], input: #[\bus]);
played = { |kind, name|
  name.asString.beginsWith("@").not and: { (wiring[kind] ? #[]).includes(name).not } };
set = { |index, value|
  if((index >= 0) and: { index < values.size }) {
    values[index] = value;
    setters[index].do { |action| action.(value) };
  };
};
build = {
  var hardware = { |list, logical, first, silence| // bus d'une voie logique, ou un bus muet
    var physical = list[logical] ? 0;
    if(physical > 0) { first + physical - 1 } { silence } };
  var silence = Bus.audio(server, 2), scrap = Bus.audio(server, 2);
  var lanes = plan[\lanes].collect { |lane|
    (kind: lane[0], width: lane[1], mute: lane[3], input: lane[4], ops: lane[5], sends: lane[6],
      buses: Array.fill(lane[2] + 1, { Bus.audio(server, lane[1]) }), post: Bus.audio(server, 2), key: Bus.audio(server, 1)) };
  var definition = { |id| if(id.isNumber) { ("s" ++ id).asSymbol } { id } };
  var root = Group.head(server.defaultGroup);
  var measure = { |rank, target, action, bus, width|
    // L'analyse est stéréo, comme celle du portable compilé : une voie seule est lue des deux côtés.
    var source = bus, node = target;
    if(width == 1) {
      source = Bus.audio(server, 2);
      node = Synth(\mxp_dual, [\in, bus, \out, source], target, action);
      action = \addAfter;
    };
    node = Synth(\mx_laneSpectrum_2, [\bus, source], node, action);
    OSCdef(("frame" ++ rank).asSymbol, { |msg| ui.sendMsg('/mx/frame', rank, *msg.drop(3)) },
      '/mx/lane-spectrum', server.addr, argTemplate: [node.nodeID]);
    node
  };
  (1..16).do { |width|
    if(lanes.any { |lane| lane[\width] == width }) {
      SynthDef(("mxp_in_" ++ width).asSymbol, { |bus, mul = 1, add = 0|
        var sig = Array.fill(width, { |i| In.ar(("in" ++ i).asSymbol.ir(0)) });
        ReplaceOut.ar(bus, Sanitize.ar((sig * mul) + add))
      }).add;
    };
  };
  SynthDef(\mxp_dual, { |in, out| ReplaceOut.ar(out, In.ar(in, 1) ! 2) }).add;
  SynthDef(\mxp_send, { |in, out, level = 1|
    Out.ar(out, In.ar(in, 1) * VarLag.kr(level, 0.005, warp: \linear)) }).add;
  PathName(folder +/+ "defs").files.do { |file|
    if(file.extension == "scsyndef") { server.sendMsg('/d_load', file.fullPath) } };
  server.sync;
  plan[\order].do { |which|
    var lane = lanes[which], group = Group.tail(root), bus = lane[\buses], tail = group, mixed = false;
    var add = { |def, args, target|
      tail = Synth(def, args, target ? group, \addToTail);
      tail
    };
    lane[\ops].do { |op, rank|
      var kind = op[0], first = op[6], count = op[7], here = bus[op[2]], node, point = op[10];
      var pairs = List.newFrom(op[11]);
      var wetDry = (kind == \sum) and: { names[first] == \wetPct };
      var gains = { |pct| var wet = pct / 100; [\leftGain, wet, \rightGain, 1 - wet] };
      count.do { |i| if(played.(kind, names[first + i])) {
        pairs.add(names[first + i]); pairs.add(values[first + i]) } };
      if(wetDry) { pairs = gains.(values[first]) };
      switch(kind,
        \input, { node = add.(("mxp_in_" ++ lane[\width]).asSymbol, [\bus, here] ++ pairs
          ++ Array.fill(lane[\width], { |i| [("in" ++ i).asSymbol,
            hardware.(inputs, if(lane[\input] < 0) { inputs.size } { lane[\input] + i }, options.numOutputBusChannels, silence.index)] }).flat) },
        \dsp, { node = add.(definition.(op[1]), [\bus, here, \in, here, \out, here,
          \keyBus, if(op[9] >= 0) { lanes[op[9]][\key].index } { 0 }] ++ pairs) },
        \split, { node = add.(definition.(op[1]), [\bus, here, \low, bus[op[3]], \high, bus[op[4]]] ++ pairs) },
        \mix, {
          mixed = true;
          node = add.(definition.(op[1]), [\bus, here, \out, lane[\post], \cueOut, scrap, \masterSend, 1,
            \cueOverride, 0, \keyOut, lane[\key]] ++ pairs) },
        \tap, { node = add.(definition.(op[1]), [\bus, here, \left, bus[op[3]]] ++ pairs) },
        \sum, { node = add.(definition.(op[1]), [\bus, here, \left, bus[op[3]], \right, bus[op[4]]] ++ pairs) },
        \select, { node = add.(definition.(op[1]), [\bus, here, \left, bus[op[3]]] ++ pairs) });
      // Source fichier : le lecteur prend la place de ce silence (openFile).
      if((kind == \input) and: { lane[\input] < 0 }) {
        files[which] = (anchor: node, bus: here, width: lane[\width], turn: 0, playing: false, loop: true) };
      if(node.notNil) {
        count.do { |i|
          var name = names[first + i];
          if(played.(kind, name)) {
            setters[first + i].add({ |v| if(wetDry) { node.set(*gains.(v)) } { node.set(name, v) } })
          } };
        if(op[8] >= 0) {
          // Contourné : le nœud s'arrête et laisse son bus tel quel.
          setters[op[8]].add({ |v| node.run(v == 0) });
          if(values[op[8]] != 0) { node.run(false) };
        };
      };
      if((point >= 0) and: { kind == \skip }) {
        measure.(plan[\lanes].size + point, group, \addToTail, here, lane[\width]) };
      if((point >= 0) and: { node.notNil }) {
        measure.(plan[\lanes].size + point, node, \addAfter, if(kind == \mix) { lane[\post] } { here },
          if(kind == \mix) { 2 } { lane[\width] }) };
    };
    // Une source montre sa stéréo après le Mix et l'envoie aux sorties ; vers un bus, elle part d'avant le Mix.
    measure.(which, group, \addToTail, if((lane[\kind] == \source) and: { mixed }) { lane[\post] } { bus[0] },
      if((lane[\kind] == \source) and: { mixed }) { 2 } { lane[\width] });
    lane[\sends].do { |send|
      var target = send[0], pairs = send[5], stereo = (lane[\kind] == \source) and: { pairs.isNil } and: { mixed };
      var from = if(stereo) { lane[\post] } { bus[0] }, side = if(stereo) { 2 } { lane[\width] };
      var level = { if((values[send[3]] ? 0) > 0 and: { values[send[4]] == 0 } and: { values[lane[\mute]] == 0 }) {
        values[send[3]] } { 0 } };
      var nodes = (pairs ?? { Array.fill(send[2], { |c| [c.min(side - 1), c] }) }).collect { |pair|
        Synth(\mxp_send, [\in, from.index + pair[0], \out, if(target >= 0) { lanes[target][\buses][0].index + pair[1] } {
          hardware.(outputs, send[1] + pair[1], 0, scrap.index) }, \level, level.value], group, \addToTail) };
      [send[3], send[4], lane[\mute]].do { |index| setters[index].add({ nodes.do(_.set(\level, level.value)) }) };
    };
  };
  server.sync;
};

// ---- Sources fichier
// Le fichier est lu en continu depuis le disque, à la vitesse corrigée par sa fréquence. Même lecture que dans SCMixer
// (mxLaneFile, engine/sc/lane-splitters.scd) : un fichier mono alimente toutes les voies, un fichier plus large est replié.
fileTold = { |which|
  var slot = files[which];
  ui.sendMsg('/mx/file/state', which, (slot[\position] ? 0).asFloat, (slot[\duration] ? 0).asFloat, slot[\playing].binaryValue) };
// Ouvre un fichier à `from` secondes, ou reprend le même ailleurs. À appeler dans une routine.
openFile = { |which, path, from|
  var slot = files[which], turn = slot[\turn] + 1, file, channels, rate, frames, name, buffer, node, old = slot[\node], oldBuffer = slot[\buffer];
  slot[\turn] = turn;
  file = SoundFile.openRead(path);
  if(file.notNil) { channels = file.numChannels; rate = file.sampleRate; frames = file.numFrames; file.close };
  if(file.isNil or: { (channels ? 0) < 1 } or: { (frames ? 0) < 1 }) {
    // L'ancien fichier ne reste pas jouable sous le nom du nouveau.
    slot[\playing] = false;
    old !? { old.free };
    oldBuffer !? { SystemClock.sched(0.2, { oldBuffer.close; oldBuffer.free; nil }) };
    [\node, \buffer, \path, \position, \duration].do { |key| slot.removeAt(key) };
    ui.sendMsg('/mx/file/error', which, "Fichier illisible. Formats acceptés : WAV, AIFF, FLAC.");
    fileTold.(which);
  } {
    name = ("mxp_file_" ++ channels ++ "_" ++ slot[\width]).asSymbol;
    SynthDef(name, { |bus, buf, playing = 0, loop = 1|
      var width = slot[\width], run = VarLag.kr(playing, 0.01, warp: \linear);
      var sound = VDiskIn.ar(channels, buf, BufRateScale.kr(buf) * (run > 0), loop).asArray;
      var fold = (width / channels).min(1);
      var sig = Array.fill(width, { |i|
        var from = (0..(channels - 1)).select { |j| (j % width) == i };
        if(from.isEmpty) { sound[i % channels] } { from.collect { |j| sound[j] }.sum * fold } });
      // Position : seulement pendant la lecture, pour la console qui l'affiche.
      SendReply.kr(Impulse.kr(5) * (run > 0), '/mx/file-position', Sweep.kr(Impulse.kr(0), run > 0));
      ReplaceOut.ar(bus, Sanitize.ar(sig) * run)
    }).add;
    from = from.clip(0, frames / rate);
    buffer = Buffer.cueSoundFile(server, path, (from * rate).asInteger.min(frames - 1), channels, 65536);
    server.sync;
    if(slot[\turn] != turn) { buffer.close; buffer.free } {
      node = Synth.after(slot[\anchor], name, [\bus, slot[\bus], \buf, buffer, \playing, slot[\playing].binaryValue,
        \loop, slot[\loop].binaryValue]);
      slot.putAll((node: node, buffer: buffer, path: path, from: from, wraps: 0, position: from, duration: frames / rate));
      OSCdef(("file" ++ which).asSymbol, { |msg| if(slot[\turn] == turn) { // pas l'ancien lecteur pendant une ouverture
        var played = slot[\from] + msg[3], whole = slot[\duration];
        if(slot[\loop]) { slot[\wraps] = (played / whole).floor };
        slot[\position] = played - (slot[\wraps] * whole);
        if(slot[\position] < whole) { fileTold.(which) } {
          // Fin du fichier : prêt à repartir du début.
          slot[\playing] = false;
          fork { openFile.(which, slot[\path], 0) } } }
      }, '/mx/file-position', server.addr, argTemplate: [node.nodeID]);
      fileTold.(which);
      old !? { old.free };
      // Fermé après la fin du nœud qui le lit.
      oldBuffer !? { SystemClock.sched(0.2, { oldBuffer.close; oldBuffer.free; nil }) };
    };
  };
};
own.('/mx/file/open', { |args| // couloir, chemin
  files[args[0].asInteger] !? { |slot| slot[\playing] = false; fork { openFile.(args[0].asInteger, args[1].asString, 0) } } });
own.('/mx/file/play', { |args| // couloir, 0 ou 1
  files[args[0].asInteger] !? { |slot| slot[\node] !? { |node|
    slot[\playing] = args[1].asInteger != 0;
    node.set(\playing, slot[\playing].binaryValue);
    fileTold.(args[0].asInteger) } } });
own.('/mx/file/loop', { |args| // couloir, 0 ou 1
  files[args[0].asInteger] !? { |slot|
    slot[\loop] = args[1].asInteger != 0;
    slot[\node] !? { |node| node.set(\loop, slot[\loop].binaryValue) } } });
own.('/mx/file/seek', { |args| // couloir, secondes
  files[args[0].asInteger] !? { |slot| slot[\path] !? { |path| fork { openFile.(args[0].asInteger, path, args[1].asFloat) } } } });

// ---- Contrôleurs
// Une table de 129 points par réglage, calculée par la console avec l'échelle du bouton : la course d'un contrôleur suit
// exactement celle de la souris, sans copie de ces échelles ici. Deux points : un interrupteur, sans valeur entre les deux.
fromUnit = { |index, unit|
  var table = tables[index], at = unit.clip(0, 1) * (table.size - 1);
  if(table.size == 2) { table[(unit >= 0.5).binaryValue] } { table.blendAt(at) }
};
toUnit = { |index, value|
  var table = tables[index], up = table.last >= table.first, low = 0, high = table.size - 1;
  if(table.size == 2) { (value == table[1]).binaryValue } {
  while { (high - low) > 1 } {
    var middle = (low + high) div: 2;
    if((table[middle] <= value) == up) { low = middle } { high = middle } };
  if(table[high] == table[low]) { low } { low + ((value - table[low]) / (table[high] - table[low])).clip(0, 1) } / (table.size - 1) }
};
// Un réglage a bougé hors de la console : le son d'abord, puis l'affichage et les autres contrôleurs.
moved = { |index, unit, origin|
  var value = fromUnit.(index, unit);
  positions[index] = unit.clip(0, 1);
  set.(index, value);
  ui.sendMsg('/mx/changed', index, value);
  publish.(index, origin);
};
publish = { |index, origin|
  var unit = positions[index] ?? { toUnit.(index, values[index]) };
  feedback[index] !? { |targets|
    targets.do { |target|
      if(target[\kind] == \osc) {
        if(origin != \osc) { oscReply !? { oscReply.sendMsg(target[\path], unit.asFloat) } }
      } {
        (midiOuts ++ deviceOut).do { |port|
          // Le contrôleur qui a bougé connaît sa position, les autres non ; le voyant d'un bouton attend l'état.
          if((port[\device] != origin) or: { target[\type] == \note }) {
            port[\send].(target[\type], target[\channel], target[\number], unit) } } } } };
};
// L'origine d'un geste MIDI est l'appareil de son port, celle d'une commande OSC est \osc.
midiReceived = { |type, channel, number, amount, source|
  if(learning) {
    learning = false;
    ui.sendMsg('/mx/midi/seen', type, channel + 1, number);
  } {
    (midiMap[[type, channel, number].join("/").asSymbol] ? []).do { |entry|
      var index = entry[\index];
      var now = positions[index] ?? { toUnit.(index, values[index]) };
      var origin = if(source == \portable) { source } { midiSources !? { midiSources[source] } };
      switch(entry[\mode],
        \absolute, { moved.(index, amount, origin) },
        \toggle, { if(amount > 0) { moved.(index, if(now >= 0.5) { 0 } { 1 }, origin) } },
        \momentary, { moved.(index, if(amount > 0) { 1 } { 0 }, origin) },
        // Codeurs sans fin : complément à deux sur 7 bits, 1 à 63 vers le haut, 127 à 65 vers le bas.
        \relative, {
          var steps = (amount * 127).round;
          moved.(index, now + (if(steps < 64) { steps } { steps - 128 } / 128), origin) })
    }
  };
};
// Nom d'un port, seul repère d'un lancement à l'autre. Deux ports du même nom sont numérotés.
portNames = { |ports|
  var names = ports.asArray.collect { |port|
    if(port.device.asString == port.name.asString) { port.name.asString } { port.device.asString ++ " " ++ port.name } };
  var taken = List.new;
  names.collect { |name|
    var shown = name, rank = 1;
    // Un numéro ne reprend jamais le nom écrit d'un autre port.
    while { taken.any(_ == shown) or: { (rank > 1) and: { names.any(_ == shown) } } } {
      rank = rank + 1;
      shown = name ++ " (" ++ rank ++ ")" };
    taken.add(shown);
    shown }
};
// Appareil d'un port, commun à son entrée et à sa sortie. Windows ne donne que le nom du port.
portDevice = { |port, name| if(port.device.asString == port.name.asString) { name } { port.device.asString } };
// `outputs` : nombre de sorties ouvertes. Sous Windows, SuperCollider les ouvre dans l'ordre et toutes par défaut, ce qui
// prendrait aux autres logiciels des ports que personne n'a choisis.
midiInit = { |outputs|
  MIDIClient.init(nil, outputs, false);
  if(midiReady.not) {
    midiReady = true;
    MIDIdef.cc(\mxCc, { |value, number, channel, source|
      midiReceived.(\cc, channel, number, value / 127, source) });
    MIDIdef.noteOn(\mxNoteOn, { |value, number, channel, source|
      midiReceived.(\note, channel, number, value / 127, source) });
    MIDIdef.noteOff(\mxNoteOff, { |value, number, channel, source|
      midiReceived.(\note, channel, number, 0, source) });
    MIDIdef.bend(\mxBend, { |value, channel, source|
      midiReceived.(\bend, channel, 0, value / 16383, source) });
  };
};
own.('/mx/set', { |args|
  args.pairsDo { |index, value|
    set.(index.asInteger, value.asFloat);
    positions.removeAt(index.asInteger);
    if(tables[index.asInteger].notNil) { publish.(index.asInteger, nil) } } });
own.('/mx/map/table', { |args| tables[args[0].asInteger] = args.drop(1).collect(_.asFloat).as(FloatArray); positions.removeAt(args[0].asInteger) });
own.('/mx/map/clear', {
  midiMap.clear; feedback.clear; tables.clear; positions.clear;
  oscDefs.do(_.free); oscDefs.clear; oscMap.clear });
own.('/mx/map/midi', { |args| // indice, type, canal 1..16, numéro, mode
  var index = args[0].asInteger, type = args[1].asSymbol, channel = args[2].asInteger - 1, number = args[3].asInteger;
  var key = [type, channel, number].join("/").asSymbol;
  midiMap[key] = (midiMap[key] ? []).add((index: index, mode: args[4].asSymbol));
  if(args[4].asSymbol != \relative) {
    feedback[index] = (feedback[index] ? []).add((kind: \midi, type: type, channel: channel, number: number)) } });
own.('/mx/map/osc', { |args| // indice, adresse
  var index = args[0].asInteger, path = args[1].asSymbol;
  feedback[index] = (feedback[index] ? []).add((kind: \osc, path: path));
  if(oscPort > 0) {
    // Plusieurs réglages peuvent répondre à la même adresse.
    oscMap[path] = (oscMap[path] ? []).add(index);
    oscDefs[path] ?? { oscDefs[path] = OSCFunc({ |msg|
      // Une commande sans nombre valide ne change rien.
      if(msg[1].isNumber and: { msg[1].isNaN.not }) { oscMap[path].do { |which| moved.(which, msg[1], \osc) } }
    }, path, recvPort: oscPort) } } });
// La console attend cette réponse avant d'envoyer la suite d'une longue série : aucun message perdu.
own.('/mx/sync', { |args| ui.sendMsg('/mx/synced', args[0]) });
// Montre l'état de tous les réglages sur les contrôleurs, une fois la carte reçue.
own.('/mx/map/show', { tables.keys.do { |index| publish.(index, nil) } });
own.('/mx/osc/open', { |args| // port d'écoute (0 : fermé), hôte et port de retour (vide : aucun)
  oscPort = args[0].asInteger;
  oscReply = if(args[1].asString.notEmpty and: { args[2].asInteger > 0 }) { NetAddr(args[1].asString, args[2].asInteger) };
  if((oscPort > 0) and: { thisProcess.openUDPPort(oscPort).not }) {
    ui.sendMsg('/mx/notice', "OSC · Port " ++ oscPort ++ " déjà pris. Choisissez-en un autre.");
    oscPort = 0 } });
// Ports présents au lancement. La console rouvre ensuite les siens.
own.('/mx/midi/list', { fork {
  midiOuts.clear;
  try {
    midiInit.(1);
    ui.sendMsg('/mx/midi/devices', MIDIClient.sources.size,
      *(portNames.(MIDIClient.sources) ++ portNames.(MIDIClient.destinations)));
  } { |error| ui.sendMsg('/mx/notice', "MIDI indisponible · " ++ error.errorString) } } });
own.('/mx/midi/open', { |args| fork { // nombre d'entrées, entrées puis sorties, nommées comme dans la liste
  var count = args[0].asInteger, wanted = args.drop(1).collect(_.asString), refused = List.new;
  var linux = thisProcess.platform.name == \linux;
  var find = { |ports, name| portNames.(ports).detectIndex(_ == name) };
  try {
    var ranks, needed;
    midiOuts.clear;
    if(midiReady.not) { midiInit.(1) };
    ranks = wanted.drop(count).collect { |name| find.(MIDIClient.destinations, name) };
    needed = if(linux) { 1 } { (ranks.reject(_.isNil).maxItem ? 0) + 1 };
    if(needed != MIDIClient.myoutports) { midiInit.(needed) } { MIDIIn.disconnectAll };
    midiSources = Dictionary.new;
    wanted.keep(count).do { |name|
      var at = find.(MIDIClient.sources, name);
      if(at.isNil) { refused.add(name ++ " (absent)") } {
        // Un port tenu par un autre logiciel n'empêche pas les suivants.
        try { MIDIIn.connect(at, at); midiSources[MIDIClient.sources[at].uid] = portDevice.(MIDIClient.sources[at], name) } {
          refused.add(name ++ " (occupé)") } } };
    wanted.drop(count).do { |name|
      var at = find.(MIDIClient.destinations, name);
      if(at.isNil) { refused.add(name ++ " (absent)") } {
        var out = MIDIOut(if(linux) { 0 } { at }, MIDIClient.destinations[at].uid);
        out.latency = 0;
        if(linux) { try { out.connect(at) } };
        midiOuts.add((device: portDevice.(MIDIClient.destinations[at], name), send: { |type, channel, number, unit|
          switch(type,
            \cc, { out.control(channel, number, (unit * 127).round.asInteger) },
            \note, { out.noteOn(channel, number, if(unit >= 0.5) { 127 } { 0 }) },
            \bend, { out.bend(channel, (unit * 16383).round.asInteger) }) })) } };
    tables.keys.do { |index| publish.(index, nil) };
    ui.sendMsg('/mx/midi/state', refused.join(", "));
  } { |error| ui.sendMsg('/mx/notice', "MIDI indisponible · " ++ error.errorString) } } });
// Périphérique MIDI du portable (midi/device.cpp), quand il existe : son port UDP, 0 pour aucun. Trois octets par message.
own.('/mx/device/open', { |args|
  var address = NetAddr("127.0.0.1", args[0].asInteger);
  deviceOut.clear;
  OSCdef(\device).free;
  if(address.port > 0) {
    OSCdef(\device, { |msg|
      var status = msg[1].asInteger, first = msg[2].asInteger, second = msg[3].asInteger;
      var channel = status & 15;
      switch(status >> 4,
        8, { midiReceived.(\note, channel, first, 0, \portable) },
        9, { midiReceived.(\note, channel, first, second / 127, \portable) },
        11, { midiReceived.(\cc, channel, first, second / 127, \portable) },
        14, { midiReceived.(\bend, channel, 0, ((second << 7) + first) / 16383, \portable) })
    }, '/mx/device/in', address);
    deviceOut.add((device: \portable, send: { |type, channel, number, unit|
      switch(type,
        \cc, { address.sendMsg('/mx/device/out', 176 + channel, number, (unit * 127).round.asInteger) },
        \note, { address.sendMsg('/mx/device/out', 144 + channel, number, if(unit >= 0.5) { 127 } { 0 }) },
        \bend, { var value = (unit * 16383).round.asInteger;
          address.sendMsg('/mx/device/out', 224 + channel, value & 127, value >> 7) }) }));
    tables.keys.do { |index| publish.(index, nil) } } });
own.('/mx/midi/learn', { |args| learning = args[0].asInteger != 0 });
own.('/mx/quit', { quit.value });

quit = {
  if(silent.not) {
    silent = true;
    server.quit(onComplete: { 0.exit }, onFailure: { 0.exit });
    SystemClock.sched(3, { 0.exit });
  } };

// Port de ce script, avant l'ouverture du pilote : la console peut arrêter une ouverture qui tourne mal.
ui.sendMsg('/mx/hello');
server.waitForBoot({
  try {
    // Un arrêt demandé pendant l’ouverture : aucun son.
    if(silent.not) { build.value };
    if((server.sampleRate - 48000).abs > 1) {
      fail.("Fréquence " ++ server.sampleRate ++ " Hz. Réglez le pilote sur 48 kHz.");
      quit.value;
    } {
      playing = true;
      "MX-PORTABLE-READY".postln;
      ui.sendMsg('/mx/ready', NetAddr.langPort, server.pid ? 0, server.options.hardwareBufferSize ? 0);
    };
  } { |error|
    error.reportError;
    fail.("Montage du modèle : " ++ error.errorString);
    quit.value;
  };
}, limit: 150, onFailure: {
  if(silent.not) { silent = true; fail.(absent) };
  0.exit;
});
// Perte du serveur en cours de jeu : la console l'apprend au lieu de rester muette.
ServerQuit.add({ if(silent.not) { silent = true; fail.(if(playing) { "Le serveur audio s’est arrêté." } { absent }); 0.exit } }, server);
)
