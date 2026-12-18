// Exécuter dans un sclang distinct. Écoute seulement, aucun envoi MIDI.
(
var args = thisProcess.argv, index, bpm, expected, input, receiver;
var last, received = 0, errors = List.new;
MIDIClient.init(1, 0, verbose:false);
MIDIClient.sources.do { |ep,i| [i,ep.device,ep.name].postln };
if(args.isEmpty) { 0.exit } {
  index = args.first.asInteger;
  bpm = args.last.asFloat;
  input = MIDIClient.sources[index];
  if(args.size != 2 or: { index < 0 } or: { input.isNil } or: { index.asString != args.first }
      or: { bpm < 1 } or: { bpm > 600 }) {
    "Arguments attendus : indice de l’entrée et tempo de référence (1 à 600 BPM)".warn;
    1.exit
  } {
    expected = 60000 / (24 * bpm);
    MIDIIn.connect(0, input);
    receiver = MIDIFunc.midiClock({
      var now = Main.elapsedTime;
      if(last.notNil) { errors.add(((now - last) * 1000 - expected).abs) };
      last = now;
      received = received + 1;
    }, input.uid);
    "Écoute des impulsions F8 pendant 30 s…".postln;
    SystemClock.sched(30,{
      receiver.free;
      ["Impulsions reçues",received,"attendues environ",12*bpm].postln;
      if(errors.isEmpty) {
        "Mesure impossible, vérifier le retour MIDI.".warn; 1.exit
      } {
        errors.sort;
        ["Écart absolu des intervalles (ms)", "moyenne",errors.mean,
          "p95",errors[((errors.size-1)*0.95).round.asInteger],"maximum",errors.last].postln;
        0.exit
      };
      nil
    });
  }
};
)
