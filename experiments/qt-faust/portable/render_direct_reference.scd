(
// Offline reference only. The original, unmodified SC-VST SynthDef is loaded.
// Arguments: definition, score, duration, then physical bus values 0..18, optional schedule of phase values.
var args = thisProcess.argv, definition = args[0], score = args[1];
var duration = args[2].asFloat, values = args.copyRange(3, 21).collect(_.asFloat);
var bytes, phase, events;
if((args.size != 22) and: { args.size != 23 }) { "Expected 19 physical controls".error; 2.exit };
File.use(definition, "rb", { |file|
    bytes = Int8Array.newClear(file.length);
    file.read(bytes);
});
events = [
    [0.0, [\d_recv, bytes]],
    [0.0, [\c_setn, 0, values.size] ++ values],
    [0.0, [\s_new, \timoxDirect, 1000, 0, 0]],
    [duration, [\n_free, 1000]]
];
if(args.size == 23) {
    phase = File.readAllString(args[22]).split(Char.nl).reject(_.isEmpty).collect(_.asFloat);
    if((phase.size != (duration * 48000 / 64).asInteger) or: { phase[0] != values[17] }) {
        "Invalid phase schedule".error; 2.exit
    };
    phase.do { |value, index|
        if(index > 0) { events = events.add([index * 64 / 48000, [\c_set, 17, value]]) };
    };
    events = events.sortBy(0);
};
Score.write(events, score, (tempo: 1));
0.exit;
)
