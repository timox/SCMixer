(
// Offline reference only. The original, unmodified SC-VST SynthDef is loaded.
// Arguments: definition, score, duration, then physical bus values 0..18.
var args = thisProcess.argv, definition = args[0], score = args[1];
var duration = args[2].asFloat, values = args.drop(3).collect(_.asFloat);
var bytes;
if(values.size != 19) { "Expected 19 physical controls".error; 2.exit };
File.use(definition, "rb", { |file|
    bytes = Int8Array.newClear(file.length);
    file.read(bytes);
});
Score.write([
    [0.0, [\d_recv, bytes]],
    [0.0, [\c_setn, 0, values.size] ++ values],
    [0.0, [\s_new, \timoxDirect, 1000, 0, 0]],
    [duration, [\n_free, 1000]]
], score, (tempo: 1));
0.exit;
)
