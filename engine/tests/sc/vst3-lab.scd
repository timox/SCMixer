(
// Signaux de banc sur des bus privés ; aucun Out vers les sorties matérielles.
var dir = "SCMIXER_VST_LAB".getenv, ext = "SCMIXER_VST_EXT".getenv, path = "SCMIXER_VST_EFFECT".getenv;
var param = "SCMIXER_VST_PARAMETER".getenv, value = "SCMIXER_VST_VALUE".getenv.asFloat;
var makeScore = (thisProcess.nowExecutingPath.dirname.dirname.dirname +/+ "sc/lane-render.scd").load;
var s = Server(\vstLab, NetAddr("127.0.0.1", "SCMIXER_VST_SERVER_PORT".getenv.asInteger));
var check = { |ok, why| if(ok.not) { Error(why).throw } };
var marker = { |name| File.use(dir +/+ name, "w", { |f| f.write("ok") }) };
var waitFor = { |predicate, why, timeout=15|
    var deadline = Main.elapsedTime + timeout, satisfied = predicate.value;
    while { satisfied.not and: { Main.elapsedTime < deadline } } { 0.02.wait; satisfied = predicate.value };
    check.(satisfied, why);
};
var finish = { |status| status.postln; s.quit; SystemClock.sched(1.5, { 0.exit; nil }) };
(thisProcess.nowExecutingPath.dirname.dirname.dirname +/+ "sc/graph.scd").load;
~mxSyncTimeout = 15;
(thisProcess.nowExecutingPath.dirname.dirname.dirname +/+ "sc/vst-host.scd").load;
s.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
s.options.numInputBusChannels = 0;
s.options.numOutputBusChannels = 2;
s.options.ugenPluginsPath = [Platform.resourceDir +/+ "plugins", ext +/+ "plugins"];
Server.default = s;
s.waitForBoot({
    var dry, returns, tap, slots, ctrl, receiver, count = 0, last, before, index, original, changed, recalled, gainRatio, recallOK=true, crashed = false, snapshot, restored;
    var ready = { |name, timeout=15| marker.(name); waitFor.({ File.exists(dir +/+ (name ++ "-ack")) }, name, timeout) };
    try {
        SynthDef(\vstLabDry, { |bus| Out.ar(bus, SinOsc.ar([223, 419], 0, [0.2, 0.1])) }).add;
        SynthDef(\vstLabReturn, { |dryBus, out| Out.ar(out, VSTPlugin.ar(In.ar(dryBus, 2), 2)) }).add;
        SynthDef(\vstLabTap, { |dryBus, wetBus, healthyBus, useWet=0|
            var drySig = In.ar(dryBus, 2), wet = In.ar(wetBus, 2), healthy = In.ar(healthyBus, 2);
            var monitored = Select.ar(useWet, [drySig, wet]);
            SendReply.kr(Impulse.kr(20), '/vstLabLevels',
                Amplitude.kr(drySig ++ wet ++ healthy ++ (monitored - drySig)));
        }).add;
        s.sync;
        dry = Bus.audio(s, 2);
        returns = Array.fill(2, { Bus.audio(s, 2) });
        Synth.head(s.defaultGroup, \vstLabDry, [\bus, dry.index]);
        slots = returns.collect { |bus| Synth.tail(s.defaultGroup, \vstLabReturn, [\dryBus, dry.index, \out, bus.index]) };
        tap = Synth.tail(s.defaultGroup, \vstLabTap, [\dryBus, dry.index, \wetBus, returns[0].index, \healthyBus, returns[1].index]);
        receiver = OSCFunc({ |msg| count = count + 1; last = msg[3..] }, '/vstLabLevels', s.addr);
        s.sync;
        ctrl = slots.collect { |node, i|
            var fx = VSTPluginController(node), opened;
            fx.open(path, editor: false, mode: \sandbox, action: { |controller, ok| opened = ok });
            waitFor.({ opened.notNil }, "délai ouverture VST", 25);
            check.(opened, "ouverture refusée");
            ("MX-VST-OPEN " ++ i ++ " " ++ fx.info.name ++ " id=" ++ fx.info.id ++ " latency=" ++ fx.latency).postln;
            check.(fx.info.inputs[0].channels == 2 and: { fx.info.outputs[0].channels == 2 }, "configuration stéréo attendue");
            ready.("opened-" ++ i);
            fx
        };
        ctrl[0].pluginCrashed = { crashed = true };
        if(param.notEmpty) {
            index = ctrl[0].info.findParamIndex(param);
            check.(index.notNil, "paramètre inconnu " ++ param ++ " " ++ ctrl[0].info.parameters.collect(_.name));
            ctrl[0].get(index, { |v| original = v });
            waitFor.({ original.notNil }, "valeur initiale absente");
            check.((original - value).abs > 0.001, "choisir une valeur différente du défaut");
            ctrl[0].set(index, value);
            waitFor.({
                ctrl[0].get(index, { |v| changed = v });
                changed.notNil and: { (changed-value).abs < 0.001 }
            }, "valeur modifiée absente");
        };
        if(index.notNil) {
            waitFor.({ last.notNil and: { (last[2] - last[0]).abs > 0.001 } }, "effet avant sauvegarde absent");
        };
        if(index.notNil) { gainRatio = last[2] / last[0] };
        snapshot = dir +/+ "state.vstpreset";
        ~mxVstProgram.(ctrl[0],snapshot,true);
        check.(File.fileSize(snapshot) > 0, "état vide");
        ~mxVstCheckLayout.(ctrl[0].info,2);
        try { ~mxVstCheckLayout.(ctrl[0].info,8) } { |err| restored = err.errorString.contains("VST3_LAYOUT") };
        check.(restored == true,"largeur huit canaux non refusée");
        index !? {
            ctrl[0].set(index, original);
            waitFor.({
                ctrl[0].get(index, { |v| changed = v });
                (changed-original).abs < 0.001
            }, "paramètre non rétabli avant le rappel");
        };
        ~mxVstProgram.(ctrl[0],snapshot,false);
        index !? {
            0.6.wait;
            ctrl[0].get(index, { |v| recalled = v });
            waitFor.({ recalled.notNil }, "lecture après rappel");
            recallOK = (recalled-value).abs < 0.001 and: { ((last[2] / last[0])-gainRatio).abs < 0.02 };
            ("MX-VST-RECALL original=" ++ original ++ " saved=" ++ value ++ " read=" ++ recalled ++ " audioGainBefore=" ++ gainRatio ++ " after=" ++ (last[2] / last[0])).postln;
            if(recallOK.not) { ctrl[0].set(index, value) };
        };
        ("MX-VST-STATE bytes=" ++ File.fileSize(snapshot) ++ " VST3_LAYOUT 8 refuse").postln;
        if("SCMIXER_VST_RECALL_ONLY".getenv == "1") {
            var group = Group.tail(s.defaultGroup), sourceBus = Bus.audio(s,8), dest = Bus.audio(s,2);
            var native, mix, fixture, rejected = false, pluginId = "lab-insert", sourceId = "lab-source";
            var partialDef, returnDef;
            ~mxServer = s; ~mxSynthDefTimeout = 15; ~mxSources = Dictionary.new;
            SynthDef(\vstLabMix,{ |bus,out,cueOut| Out.ar(out,In.ar(bus,2)); Out.ar(cueOut,Silent.ar(2)) }).add;
            s.sync;
            native = Synth.head(group,\vstLabDry,[\bus,sourceBus.index]);
            mix = Synth.tail(group,\vstLabMix,[\bus,sourceBus.index,\out,dest.index,\cueOut,dest.index]);
            fixture = (group:group,bus:sourceBus,width:2,nodes:(input:native,mix:mix));
            ~mxSources[sourceId] = fixture;
            ~mxVstOpen.(sourceId,pluginId,path,snapshot,false,"mix");
            ~mxVstOrder.(sourceId,[\input,pluginId,\mix]);
            // Le mix sert de point de prélèvement après le retour VST3.
            {
                var file = SoundFile.new, rate = s.sampleRate.asInteger, records = Dictionary.new;
                var input = dir +/+ "source.wav";
                file.headerFormat_("WAV").sampleFormat_("float").numChannels_(2).sampleRate_(rate);
                check.(file.openWrite(input), "source du rendu");
                file.writeData(FloatArray.fill(rate * 2, { |i|
                    var ch = i % 2;
                    sin(2pi * [223,419][ch] * i.div(2) / rate) * [0.2,0.1][ch]
                }));
                file.close;
                records["tap"] = (node:mix,bus:sourceBus.index);
                fixture[\laneProgram] = (records:records,info:Dictionary.new);
                fixture[\file] = (path:input); fixture[\order] = [\input,\mix];
                makeScore.(sourceId,"tap",dir +/+ "active.osc");
                ~mxVstBypass.(sourceId,pluginId,true);
                makeScore.(sourceId,"tap",dir +/+ "bypass.osc");
                File.use(dir +/+ "rate", "w", { |f| f.write(rate.asString) });
            }.value;
            ~mxVstRemove.(sourceId,pluginId); ~mxVstForget.(sourceId,pluginId);
            fixture[\width] = 8;
            ~mxVstOpen.(sourceId,pluginId,path,nil,false,"mix",2,2);
            partialDef = SynthDescLib.global.at(\mx_vst3_8_2);
            returnDef = SynthDescLib.global.at(\mx_vst3_return_8);
            check.(partialDef.notNil and: { returnDef.notNil } and: { SynthDescLib.global.at(\mx_vst3_8).isNil },
                "la disposition partielle ne charge pas la définition pleine");
            ~mxVstRemove.(sourceId,pluginId); ~mxVstForget.(sourceId,pluginId);
            try { ~mxVstOpen.(sourceId,pluginId,path) } { |err| rejected = err.errorString.contains("VST3_LAYOUT") };
            check.(rejected and: { ~mxVstSlots[pluginId][\direct] == true },"refus huit canaux ou routage direct absent");
            check.(SynthDescLib.global.at(\mx_vst3_8_2) === partialDef
                and: { SynthDescLib.global.at(\mx_vst3_return_8) === returnDef },
                "les définitions partielle et de retour confirmées restent partagées");
            ~mxVstForget.(sourceId,pluginId);
            ~mxSources.removeAt(sourceId);
            ~mxLaneBuses = Dictionary.new;
            fixture = (group:group,bus:sourceBus,width:2,writer:Group.tail(group));
            ~mxLaneBuses["bus-test"] = fixture;
            ~mxVstOpen.("bus-test",pluginId,path,snapshot,false,"writer");
            ~mxVstBypass.("bus-test",pluginId,true);
            ~mxVstRemove.("bus-test",pluginId); ~mxVstForget.("bus-test",pluginId);
            fixture[\width] = 8; rejected = false;
            try { ~mxVstOpen.("bus-test",pluginId,path,nil,false,"writer") } { |err| rejected = err.errorString.contains("VST3_LAYOUT") };
            check.(rejected and: { ~mxVstSlots[pluginId][\direct] == true },"refus huit canaux du bus non confirmé");
            ~mxVstForget.("bus-test",pluginId);
            "MX-VST-BUS stereo ouvert, bypass, retrait, huit canaux refuses et direct confirme".postln;
            group.free; s.sync; sourceBus.free; dest.free;
            "MX-VST-ROUTE programme ouvert, ordre et bypass confirmes, huit canaux refuses en chemin direct".postln;
        };
        if("SCMIXER_VST_EIGHT".getenv.notNil) {
            var id = "bus-eight", target = "bus-observe", sourceId = "source-eight", insert = "insert-eight";
            var input = Bus.audio(s,8), channels = (1..8) / 16, values, receiver8, sourceGroup, edges;
            var measure = { |gain, label|
                values = nil;
                waitFor.({ values.notNil and: { (values - (channels * gain)).abs.maxItem < 0.000001 } },
                    "signal huit canaux " ++ label);
                ("MX-VST-EIGHT " ++ label ++ " " ++ values).postln;
            };
            ~mxMatrixSendDef.add;
            SynthDef(\vstLabEightDry, { |bus| Out.ar(bus, DC.ar(channels)) }).add;
            SynthDef(\vstLabEightTap, { |bus|
                SendReply.kr(Impulse.kr(20), '/vstLabEight', A2K.kr(In.ar(bus,8)));
            }).add;
            s.sync;
            sourceGroup = Group.tail(s.defaultGroup);
            ~mxBenchGroup = Group.after(sourceGroup); ~mxOutputGroup = Group.after(~mxBenchGroup);
            ~mxSources[sourceId] = (bus:input,width:8);
            Synth.head(sourceGroup,\vstLabEightDry,[\bus,input.index]);
            ~mxMatrixNodes = []; ~mxMatrixScratch = [];
            edges = (0..7).collect { |i| [\source,sourceId,i,\bus,id,i,1] }
                ++ (0..7).collect { |i| [\bus,id,i,\bus,target,i,1] };
            ~mxApplyMatrix.([[id,8],[target,8]],edges,[]);
            receiver8 = OSCFunc({ |msg| values = msg[3..] },'/vstLabEight',s.addr);
            Synth.tail(~mxLaneBuses[target][\writer],\vstLabEightTap,[\bus,~mxLaneBuses[target][\bus].index]);
            measure.(1,"direct");
            ~mxVstOpen.(id,insert,"SCMIXER_VST_EIGHT".getenv,nil,false,"writer");
            measure.(0.5,"actif");
            ~mxVstBypass.(id,insert,true); measure.(1,"bypass");
            ~mxVstBypass.(id,insert,false); measure.(0.5,"reactive");
            ~mxVstRemove.(id,insert); ~mxVstForget.(id,insert); measure.(1,"retrait");
            receiver8.free;
        };
        waitFor.({ last.notNil and: { last[0..5].minItem > 0.001 } }, "signal absent sur un canal");
        check.(last[6..7].maxItem < 0.00001, "le retour privé a modifié le direct");
        tap.set(\useWet, 1);
        0.35.wait;
        index !? { waitFor.({ last[6..7].minItem > 0.001 }, "effet inaudible sur un canal") };
        ("MX-VST-LEVELS dry/wet/healthy/difference " ++ last).postln;
        if("SCMIXER_VST_RECALL_ONLY".getenv != "1") {
            ready.("suspend");
            tap.set(\useWet, 0);
            before = count;
            1.wait;
            ("MX-VST-HANG meterFrames=" ++ (count-before) ++ " dryDifference=" ++ last[6..7]).postln;
            ready.("eject", if("SCMIXER_VST_MANUAL".getenv == "1") { 300 } { 15 });
            waitFor.({ crashed }, "aucune notification de crash du contrôleur");
            before = count;
            waitFor.({ count > (before + 5) and: { last[4..5].minItem > 0.001 } and: { last[6..7].maxItem < 0.00001 } }, "le signal direct ou la seconde instance ne revient pas");
            receiver.free;
            ctrl[1].close;
            s.defaultGroup.freeAll;
            s.sync;
            returns.do(_.free); dry.free;
            "MX-VST-RECOVERY direct et seconde instance actifs".postln;
        };
        check.(recallOK, "rappel opaque non confirmé par le paramètre et l’audio");
        finish.("MX-VST-OK reprise");
    } { |error| finish.("MX-VST-FAIL " ++ error.errorString) }
}, onFailure: { finish.("MX-VST-FAIL boot") });
)
