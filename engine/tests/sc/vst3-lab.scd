(
// Signaux de banc sur des bus privés ; aucun Out vers les sorties matérielles.
var dir = "SCMIXER_VST_LAB".getenv, ext = "SCMIXER_VST_EXT".getenv, path = "SCMIXER_VST_EFFECT".getenv;
var param = "SCMIXER_VST_PARAMETER".getenv, value = "SCMIXER_VST_VALUE".getenv.asFloat;
var s = Server(\vstLab, NetAddr("127.0.0.1", "SCMIXER_VST_SERVER_PORT".getenv.asInteger));
var check = { |ok, why| if(ok.not) { Error(why).throw } };
var marker = { |name| File.use(dir +/+ name, "w", { |f| f.write("ok") }) };
var waitFor = { |predicate, why, timeout=15|
    var deadline = Main.elapsedTime + timeout, satisfied = predicate.value;
    while { satisfied.not and: { Main.elapsedTime < deadline } } { 0.02.wait; satisfied = predicate.value };
    check.(satisfied, why);
};
var finish = { |status| status.postln; s.quit; SystemClock.sched(1.5, { 0.exit; nil }) };
s.options.device = "MME : Mappeur de sons Microsoft - Output";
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
        ctrl[0].getProgramData({ |data| snapshot = data });
        waitFor.({ snapshot.notNil }, "état absent");
        check.(snapshot.size > 0, "état vide");
        index !? {
            ctrl[0].set(index, original);
            waitFor.({
                ctrl[0].get(index, { |v| changed = v });
                (changed-original).abs < 0.001
            }, "paramètre non rétabli avant le rappel");
        };
        ctrl[0].setProgramData(snapshot, { |controller, ok| restored = ok });
        waitFor.({ restored.notNil }, "délai restauration");
        check.(restored, "restauration refusée");
        index !? {
            0.6.wait;
            ctrl[0].get(index, { |v| recalled = v });
            waitFor.({ recalled.notNil }, "lecture après rappel");
            recallOK = (recalled-value).abs < 0.001 and: { ((last[2] / last[0])-gainRatio).abs < 0.02 };
            ("MX-VST-RECALL original=" ++ original ++ " saved=" ++ value ++ " read=" ++ recalled ++ " audioGainBefore=" ++ gainRatio ++ " after=" ++ (last[2] / last[0])).postln;
            if(recallOK.not) { ctrl[0].set(index, value) };
        };
        ("MX-VST-STATE bytes=" ++ snapshot.size).postln;
        waitFor.({ last.notNil and: { last[0..5].minItem > 0.001 } }, "signal absent sur un canal");
        check.(last[6..7].maxItem < 0.00001, "le retour privé a modifié le direct");
        tap.set(\useWet, 1);
        0.35.wait;
        index !? { waitFor.({ last[6..7].minItem > 0.001 }, "effet inaudible sur un canal") };
        ("MX-VST-LEVELS dry/wet/healthy/difference " ++ last).postln;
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
        check.(recallOK, "rappel opaque non confirmé par le paramètre et l’audio");
        finish.("MX-VST-OK reprise");
    } { |error| finish.("MX-VST-FAIL " ++ error.errorString) }
}, onFailure: { finish.("MX-VST-FAIL boot") });
)
