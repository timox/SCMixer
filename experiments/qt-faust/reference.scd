// Windows offline reference. The two functions are populated from the contract.
(
var path = thisProcess.nowExecutingPath.dirname;
var eq = { |input| __EQ__ };
var vcf = { |input| __VCF__ };
var output = { |input| BHiShelf.ar(BPeakEQ.ar(BLowShelf.ar(input,200,0.5,0),1000,0.7,0),8000,0.5,0) };
var bands = Array.fill(31,{|i| 1000 * (2 ** ((i - 17) / 3)) });
var probe;
~mxDefName = { |kind, width| ("mx_" ++ kind ++ "_" ++ width).asSymbol };
(path +/+ "lane-spectrum.scd").load;
probe = ~mxLaneSpectrumDef.(2, bands, 15, 48000, 64);
[false,true].do { |active|
    [false,true].do { |buses|
        var mode = if(active) { "vcf" } { "flat" };
        var route = if(buses) { "bus" } { "direct" };
        var messages = List.new;
        var id = 100;
        var make = { |def|
            messages.add([0.0, [\d_recv, def.asBytes]]);
            messages.add([0.0, [\s_new, def.name, id, 1, 1]]);
            id = id + 1;
        };
        var process = { |input| if(active) { vcf.(eq.(input)) } { eq.(input) } };
        messages.add([0.0,[\g_new,1,0,0]]);
        if(buses) {
            4.do { |i|
                make.(SynthDef(("input" ++ i).asSymbol, {
                    Out.ar(16+(i*2),eq.(In.ar(4+(i*2),2)))
                }));
                if(active) {
                    make.(SynthDef(("filter" ++ i).asSymbol, {
                        ReplaceOut.ar(16+(i*2),vcf.(In.ar(16+(i*2),2)))
                    }));
                };
                make.(SynthDef(("send" ++ i).asSymbol, {
                    var pair = In.ar(16+(i*2),2) * 0.7071067811865475;
                    Out.ar(24,pair);
                    if(i==0){ Out.ar(26,pair) };
                }));
            };
            make.(SynthDef(\mixOut, { Out.ar(0,output.(In.ar(24,4))) }));
        } {
            make.(SynthDef(\one, {
                var parts = Array.fill(4,{|i| process.(In.ar(4+(i*2),2)) * 0.7071067811865475 });
                var master = parts.reduce({|a,b| a+b });
                Out.ar(0,output.(master ++ parts[0]));
            }));
        };
        messages.add([0.0,[\d_recv,probe.asBytes]]);
        [4,6,8,10,0,2].do { |bus|
            messages.add([0.0,[\s_new,probe.name,id,1,1,\bus,bus]]);
            id=id+1;
        };
        // Release nodes before scsynth unloads UGen libraries (see lane-render.scd).
        messages.add([(393216 + 32) / 48000,[\n_free,1]]);
        Score.write(messages.asArray,path +/+ (mode ++ "-" ++ route ++ ".osc"), (tempo:1));
    };
};
0.exit;
)
