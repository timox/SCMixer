// Test avec un serveur dédié et des sinusoïdes internes. Sorties matérielles inutilisées.
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxLaneSpectrumTest, NetAddr("127.0.0.1", 57148));
var loudness = Dictionary.new, loudnessReceiver, receiver, received = Dictionary.new, finished = false, finish, check, waitFor;
finish = { |verdict|
  if(finished.not) {
    finished = true;
    verdict.postln;
    receiver !? { receiver.free };
    loudnessReceiver !? { loudnessReceiver.free };
    server.quit({ 0.exit }, { 1.exit });
    AppClock.sched(2, { 0.exit; nil });
  };
};
check = { |value, reason| if(value.not) { Error(reason).throw } };
waitFor = { |predicate|
  var remaining = 100;
  while { predicate.value.not and: { remaining > 0 } } { 0.02.wait; remaining = remaining - 1 };
};
SystemClock.sched(18, { finish.("MX-TEST-FAIL délai"); nil });
server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 8;
Server.default = server;
~mxSynthDefTimeout = 5;
(root +/+ "sc" +/+ "graph.scd").load;

server.waitForBoot({
  var tone, sourceId, input, bus, outBus, group, route, writer, reply, bands, db, peakOf, tree, query, nodes, name, desc;
  try {
    ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
    ~mxServer = server;
    ~mxSources = Dictionary.new;
    ~mxOutputs = IdentityDictionary.new;
    ~mxLaneBuses = Dictionary.new;
    ~mxLaneBands = Dictionary.new;
    bands = Array.fill(31, { |i| 1000 * (2 ** ((i - 17) / 3)) });
    input = Bus.audio(server, 2);
    bus = Bus.audio(server, 8); // les six derniers canaux restent silencieux
    outBus = Bus.audio(server, 2);
    SynthDef(\mxLaneSpectrumToneTest, { |bus, freq, bad=0, offset=0, test=0|
      var sine = SinOsc.ar(freq,0,0.1);
      var other = SinOsc.ar(SampleRate.ir / 4, pi/4, 0.1);
      Out.ar(bus, (Select.ar(test, [sine ! 2, [other,other.neg]]) + offset) / K2A.ar(1 - bad))
    }).add;
    SynthDef(\mxLaneSpectrumRouteTest, { |input, bus| Out.ar(bus, In.ar(input, 2) * 2) }).add;
    SynthDef(\mxLaneSpectrumSinkTest, { |bus| In.ar(bus, 2) }).add;
    ~mxSync.(server);
    // Source : la sinusoïde de 997 Hz est doublée dans le groupe ; la fin du couloir est après le groupe.
    tone = Synth.head(server.defaultGroup, \mxLaneSpectrumToneTest, [\bus, input.index, \freq, 997]);
    group = Group.tail(server.defaultGroup);
    route = Synth.head(group, \mxLaneSpectrumRouteTest, [\input, input.index, \bus, bus.index]);
    ~mxSources["src-1"] = (group: group, bus: bus, width: 2);
    // Sortie : 125 Hz sur le bus de sortie, lu avant le writer.
    Synth.tail(server.defaultGroup, \mxLaneSpectrumToneTest, [\bus, outBus.index, \freq, 125]);
    writer = Synth.tail(server.defaultGroup, \mxLaneSpectrumSinkTest, [\bus, outBus.index]);
    ~mxOutputs[\cue] = (bus: outBus, writer: writer);
    ~mxSync.(server);

    query = {
      var callback;
      tree = nil;
      callback = OSCFunc({ |msg| tree = msg }, '/g_queryTree.reply', server.addr).oneShot;
      server.sendMsg('/g_queryTree', 0, 0);
      waitFor.({ tree.notNil });
      callback.free;
      check.(tree.notNil, "arbre introuvable");
    };
    receiver = OSCFunc({ |msg| received[msg[1]] = msg[3..] }, '/mx/lane-spectrum', server.addr);
    loudnessReceiver = OSCFunc({ |msg| loudness[msg[1]] = msg[3..] }, '/mx/lane-loudness', server.addr);
    db = { |amp| if(amp > 0) { 20 * amp.log10 } { -120 } };
    peakOf = { |values| values.keep(31).maxIndex };

    // Une définition déjà chargée demeure celle de SynthDescLib global après relecture du script.
    name = ~mxLaneSpectrumEnsure.(server, 2, bands, 15);
    desc = SynthDescLib.global.at(name);
    (root +/+ "sc" +/+ "lane-spectrum.scd").load;
    reply = ~mxLaneSpectrumSet.([["l-src", "source", "src-1"], ["l-out", "output", "cue"], ["l-bus", "bus", "absent"]], bands, 15);
    check.(SynthDescLib.global.at(name) === desc, "définition d'analyse recréée malgré sa présence");
    // Le test d'onde audio est ignoré sur la carte virtuelle CI ; vérifier son chargement ici,
    // sur le même serveur réel, sans dépendre de l'horloge de lecture de la forme d'onde.
    name = ~mxVizEnsure.(server, 2);
    desc = SynthDescLib.global.at(name);
    (root +/+ "sc" +/+ "viz.scd").load;
    check.(~mxVizEnsure.(server, 2) == name and: { SynthDescLib.global.at(name) === desc },
      "définition d'onde recréée malgré sa présence");
    check.(reply == "ok|l-bus", "réponse : " ++ reply);
    check.(~mxLaneSpectrumTargets.size == 2, "deux nœuds d'analyse");
    nodes = ~mxLaneSpectrumTargets.keys.asArray;
    0.5.wait;
    waitFor.({ nodes.every { |id| received[id].notNil } });
    ~mxLaneSpectrumTargets.keysValuesDo { |id, lane|
      var values = received[id];
      check.(values.notNil and: { values.size == 40 }, "trame absente ou incomplète : " ++ lane);
      if(lane == "l-src") {
        check.(peakOf.(values) == 17, "bande de 1 kHz attendue pour la source : " ++ peakOf.(values));
        check.(values[31].inclusivelyBetween(0.199, 0.201), "crête stéréo : " ++ values[31]);
        check.(((10 * values[32].log10) - 0.691).inclusivelyBetween(-14.3, -13.7), "puissance K : " ++ values[32]);
        sourceId = id;
        check.(values[33] == 0, "signal valide");
        check.(values[34].inclusivelyBetween(0.14,0.143), "RMS stéréo");
        check.(values[35] < 0.001, "composante continue");
        check.(values[36].inclusivelyBetween(0.999,1), "corrélation");
        check.(values[37].inclusivelyBetween(0.199,0.201), "crête interpolée");
        check.(values[38].inclusivelyBetween(0.14,0.143) and: { values[39].inclusivelyBetween(0.14,0.143) }, "niveau alternatif par canal");
        // Mid après le groupe : amplitude 0,2, soit −17 dB RMS ; avant le groupe on lirait −23 dB.
        check.(db.(values[17]).inclusivelyBetween(-19, -15), "niveau en fin de couloir : " ++ db.(values[17]));
        check.(db.(values[17]) - db.(values[8]) > 20, "sélectivité de la bande de 1 kHz");
      } {
        check.(lane == "l-out", "couloir inconnu : " ++ lane);
        check.(peakOf.(values) == 8, "bande de 125 Hz attendue pour la sortie : " ++ peakOf.(values));
      };
    };
    query.value;
    check.(nodes.every { |id| tree.includes(id) }, "nœuds d'analyse absents de l'arbre");

    // Après 3 secondes de sinusoïde stable, les deux fenêtres K doivent coïncider.
    2.wait;
    waitFor.({ loudness[sourceId].notNil and: { loudness[sourceId][0] >= 32 } });
    check.(loudness[sourceId][0] >= 32, "horloge de sonie");
    check.((loudness[sourceId][1] - loudness[sourceId][2]).abs < 0.001, "fenêtre de 3 secondes");
    // Même signal sur un bus de huit canaux, lu en stéréo ou sur le bus entier.
    ~mxSources["wide"] = (group:group, bus:bus, width:8);
    reply = ~mxLaneSpectrumSet.([["l-src","source","src-1"],["l-out","output","cue"],
      ["pair#1:2","source","wide",nil,0,2],["all","source","wide"]],bands,15);
    check.(reply == "ok|", "placement sur huit canaux");
    0.8.wait;
    ~mxLaneSpectrumTargets.keysValuesDo { |id, lane|
      var values = received[id], ref = received[sourceId];
      if(lane == "pair#1:2") {
        check.(values.size == 40, "paire attendue");
        [17,31,32,34,37].do { |n| check.((values[n] - ref[n]).abs < 0.002, "écart stéréo " ++ n) };
      };
      if(lane == "all") {
        check.(values.size == 46 and: { values[32] < 0 }, "LUFS multicanal");
        check.((values[17] * 4 - ref[17]).abs < 0.002, "moyenne spectrale sur huit canaux");
        check.((values[34] * 2 - ref[34]).abs < 0.002, "RMS sur huit canaux");
      };
    };
    ~mxSources.removeAt("wide");
    ~mxLaneSpectrumSet.([["l-src","source","src-1"],["l-out","output","cue"]],bands,15);
    // Crête entre échantillons, opposition de phase : le mid est silencieux, pas les canaux.
    tone.set(\test,1);
    0.6.wait;
    check.(received[sourceId][36] < -0.99, "opposition de phase");
    check.(received[sourceId][31].inclusivelyBetween(0.139,0.144), "crête échantillonnée");
    check.(received[sourceId][37].inclusivelyBetween(0.19,0.21), "crête entre échantillons");
    tone.set(\offset,0.2); 0.6.wait;
    check.(received[sourceId][35].inclusivelyBetween(0.399,0.401), "continu après gain");
    tone.set(\bad,1);
    waitFor.({ received[sourceId][33] > 0 });
    check.(received[sourceId][33] > 0, "anomalie absente");
    tone.set(\bad,0); 0.6.wait;
    check.(received[sourceId][33] == 0 and: { received[sourceId][34] > 0.4 }, "reprise de mesure");
    // Une mutation pendant la mesure conserve les nœuds et leurs fenêtres.
    reply = ~mxLaneSpectrumSet.([["l-src", "source", "src-1"], ["l-out", "output", "cue"]], bands, 15);
    check.(reply == "ok|", "repositionnement");
    check.(nodes.every { |id| ~mxLaneSpectrumTargets[id].notNil }, "sondes reconstruites");
    received.clear;
    waitFor.({ received[sourceId].notNil });
    check.(received[sourceId][34] > 0.4, "fenêtre RMS perdue");
    // Retirer une sonde préserve les autres.
    reply = ~mxLaneSpectrumSet.([["l-out", "output", "cue"]], bands, 15);
    check.(reply == "ok|", "réponse après reconstruction : " ++ reply);
    query.value;
    check.(tree.includes(sourceId).not and: { nodes.any { |id| tree.includes(id) } }, "retrait non sélectif");
    check.(~mxLaneSpectrumTargets.values.asArray == ["l-out"], "cible après reconstruction");

    // Mesures avant et après un filtre de répartition, y compris les bandes sans traitement.
    tone.set(\test,0,\offset,0);
    ~mxBuiltWidths = Set[2]; // la source est le doubleur du test, aucun étage fixe à construire.
    ~mxSources["src-1"][\nodes] = (input:route,mix:Synth.tail(group,\mxLaneSpectrumSinkTest,[\bus,bus.index]));
    ~mxLaneInstall.("source","src-1",(busCount:2,blocks:[(anchors:["mix"],ops:[
      (kind:"laneSplit",id:"split",bus:0,low:1,high:2,hz:300),
      (kind:"laneMeter",meter:"bass",bus:1),
      (kind:"laneMeter",meter:"high",bus:2),
      (kind:"laneSum",sumId:"sum",bus:0,left:1,right:2,bands:[["bass",1],["high",2]])
    ])]));
    reply = ~mxLaneSpectrumSet.([
      ["src@entry","source","src-1",\laneEntry],["bass@entry","band","bass",\laneEntry],
      ["high@entry","band","high",\laneEntry],["src@sum","source","src-1","sum"]
    ],bands,15);
    check.(reply == "ok|", "points intermédiaires : " ++ reply);
    0.6.wait;
    check.(~mxLaneSpectrumTargets.size == 4,"nombre de points intermédiaires");
    ~mxLaneSpectrumTargets.keysValuesDo { |id,point|
      var peak = received[id][31];
      check.(if(point == "bass@entry") { peak < 0.01 } { peak.inclusivelyBetween(0.18,0.21) },point ++ " : crête " ++ peak);
    };

    // Ensemble vide : plus aucun nœud ni message.
    nodes = ~mxLaneSpectrumTargets.keys.asArray;
    reply = ~mxLaneSpectrumSet.([], bands, 15);
    check.(reply == "ok|", "réponse à l'arrêt : " ++ reply);
    query.value;
    check.(nodes.every { |id| tree.includes(id).not }, "nœud restant après l'arrêt");
    received.clear;
    0.3.wait;
    check.(received.isEmpty and: { ~mxLaneSpectrumTargets.isEmpty }, "messages après l'arrêt");
    // Un refus de chargement arrête l'analyse. L'ouverture/retrait d'un insert
    // (refresh) ne doit pas rejouer la demande refusée, même si le serveur est de nouveau prêt.
    {
      var confirm = ~mxSynthDefLoaded, confirmations = 0;
      ~mxSynthDefLoaded = { |s, defName, timeout|
        confirmations = confirmations + 1;
        if(confirmations == 1) { false } { confirm.(s, defName, timeout) };
      };
      protect {
        reply = ~mxLaneSpectrumSet.([["refused","source","src-1",nil,0,1]],bands,15);
        check.(reply.beginsWith("failed|"), "refus de chargement attendu : " ++ reply);
        ~mxLaneSpectrumRefresh.();
      } { ~mxSynthDefLoaded = confirm };
      check.(confirmations == 1 and: { ~mxLaneSpectrumTargets.isEmpty }, "demande refusée rejouée");
    }.value;
    // Une ouverture d'insert rend un point posable, mais le nouveau chargement est refusé.
    // Le résultat doit parvenir au moteur sur le canal de placement, même sans commande API.
    {
      var confirm = ~mxSynthDefLoaded, port = ~mxRelayPort, slots = ~mxVstSlots, placement, event;
      var failures = List.new, failureReceiver;
      ~mxVstSlots = Dictionary.new;
      ~mxVstSlots["test-prepare"] = (direct:true, selector:route, bus:bus, width:2);
      ~mxVstSlots["test-pending"] = (direct:true, selector:route, bus:bus, width:3);
      ~mxRelayPort = NetAddr.langPort;
      placement = OSCFunc({ |msg| event = msg[1] }, '/mx/lane-spectrum-placement');
      failureReceiver = OSCFunc({ |msg| if(msg[1].asString == "/n_free") { failures.add(msg) } }, '/fail', server.addr);
      protect {
        reply = ~mxLaneSpectrumSet.([["active","source","src-1"],["prepared","source","src-1","test-prepare"],
          ["pending","source","src-1","test-pending"]],bands,15);
        check.(reply == "ok|prepared,pending", "points en attente : " ++ reply);
        nodes = ~mxLaneSpectrumTargets.keys.asArray;
        check.(nodes.size == 1, "une sonde active attendue");
        ~mxVstSlots["test-prepare"][\direct] = false;
        ~mxVstSlots["test-pending"][\direct] = false;
        ~mxSynthDefLoaded = { |s, defName, timeout|
          if(defName == ~mxDefName.(\laneSpectrum, 3)) { false } { confirm.(s, defName, timeout) };
        };
        ~mxLaneSpectrumRefresh.();
        waitFor.({ event.notNil });
        check.(event.notNil and: { event.asString.beginsWith("failed|") }, "cause du refus non relayée : " ++ event);
        query.value;
        check.(nodes.every { |id| tree.includes(id).not }, "sonde restante après le refus");
        check.(failures.isEmpty, "libération d'un nœud non engagé : " ++ failures);
      } {
        failureReceiver.free;
        placement.free;
        ~mxSynthDefLoaded = confirm;
        ~mxRelayPort = port;
        ~mxVstSlots = slots;
      };
    }.value;
    finish.("MX-TEST-OK");
  } { |error|
    finish.("MX-TEST-FAIL " ++ error.errorString);
  };
});
)
