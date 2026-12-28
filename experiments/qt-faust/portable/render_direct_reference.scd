(
// Offline reference only. The original, unmodified SC-VST SynthDef is loaded.
// Arguments: definition, score, frames, sample rate, then physical bus values 0..18, optional physical-slot schedule.
var args = thisProcess.argv, definition = args[0], score = args[1];
var frames = args[2].asInteger, rate = args[3].asInteger, values = args.copyRange(4, 22).collect(_.asFloat);
var bytes, schedule, count, slots, valuesByBlock, events;
if((args.size != 23) and: { args.size != 24 }) { "Expected 19 physical controls".error; 2.exit };
if((frames <= 0) or: { frames % 64 != 0 } or: { rate <= 0 }) { "Invalid reference frames or sample rate".error; 2.exit };
File.use(definition, "rb", { |file|
    bytes = Int8Array.newClear(file.length);
    file.read(bytes);
});
events = [
    [0.0, [\d_recv, bytes]],
    [0.0, [\c_setn, 0, values.size] ++ values],
    [0.0, [\s_new, \timoxDirect, 1000, 0, 0]],
    [frames / rate, [\n_free, 1000]]
];
if(args.size == 24) {
    schedule = File.readAllString(args[23]).split(Char.nl).reject(_.isEmpty);
    count = schedule[0].asInteger;
    if((count < 1) or: { count > values.size }) { "Invalid schedule columns".error; 2.exit };
    slots = schedule.copyRange(1, count).collect { |line| line.split(Char.space)[0].asInteger };
    valuesByBlock = schedule.drop(count + 1).collect { |line| line.split(Char.space).collect(_.asFloat) };
    if(valuesByBlock.size != frames.div(64)
        or: { valuesByBlock.any { |row| row.size != count } }) {
        "Invalid physical control schedule".error; 2.exit
    };
    valuesByBlock.do { |row, index|
        if(index > 0) {
            // NRT executes bundles up to and including the end of the current block
            // before World_Run. Use the interior of the intended control block.
            events = events.add([(index * 64 + 32) / rate, [\c_set] ++ slots.collect { |slot, c| [slot, row[c]] }.flat]);
        }
    };
    events = events.sortBy(0);
};
Score.write(events, score, (tempo: 1));
0.exit;
)
