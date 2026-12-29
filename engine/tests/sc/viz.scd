// Test avec un serveur dédié et un signal de contrôle interne. Sorties matérielles inutilisées.
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxVizTest, NetAddr("127.0.0.1", 57141));
var receiver, received = [nil, nil], packets = 0, finished = false, finish, check, waitFor;
finish = { |verdict|
  if(finished.not) {
    finished = true;
    verdict.postln;
    receiver !? { receiver.free };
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
  var input, bus, group, source, tone, route, ids, buffers, tree, query, bufferFrames, verifyFreed, name, desc;
  try {
    ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
    ~mxServer = server;
    ~mxRelayPort = NetAddr.langPort;
    ~mxSources = Dictionary.new;
    input = Bus.audio(server, 2);
    bus = Bus.audio(server, 2);
    SynthDef(\mxVizToneTest, { |bus| Out.ar(bus, SinOsc.ar(997, 0, 0.1) ! 2) }).add;
    SynthDef(\mxVizRouteTest, { |input, bus| Out.ar(bus, In.ar(input, 2) * 2) }).add;
    ~mxSync.(server);
    tone = Synth.head(server.defaultGroup, \mxVizToneTest, [\bus, input.index]);
    group = Group.after(tone);
    route = Synth.head(group, \mxVizRouteTest, [\input, input.index, \bus, bus.index]);
    source = (group: group, bus: bus, width: 2, inputChannels: [1, 2], nodes: (mix: route, input: route));
    ~mxSources["src-1"] = source;
    receiver = OSCFunc({ |msg|
      packets = packets + 1;
      received[msg[2]] = msg;
    }, '/viz');
    query = {
      var callback;
      tree = nil;
      callback = OSCFunc({ |msg| tree = msg }, '/g_queryTree.reply', server.addr).oneShot;
      server.sendMsg('/g_queryTree', 0, 0);
      waitFor.({ tree.notNil });
      callback.free;
      check.(tree.notNil, "arbre introuvable");
    };
    verifyFreed = {
      query.value;
      check.(ids.every { |id| tree.includes(id).not }, "sondes restantes dans l'arbre");
      buffers.do { |bufnum|
        var callback;
        bufferFrames = nil;
        callback = OSCFunc({ |msg| bufferFrames = msg[2] }, '/b_info', server.addr, argTemplate: [bufnum]).oneShot;
        server.sendMsg('/b_query', bufnum);
        waitFor.({ bufferFrames.notNil });
        callback.free;
        check.(bufferFrames == 0, "buffer non libéré : " ++ bufnum);
      };
    };
    check.(source[\viz].isNil and: { packets == 0 }, "télémétrie présente avant activation");
    // La définition chargée appartient à la bibliothèque, pas au script de présentation.
    name = ~mxVizEnsure.(server, source[\width]);
    desc = SynthDescLib.global.at(name);
    (root +/+ "sc" +/+ "viz.scd").load;
    ~mxSetViz.("src-1", true, 2048, 12);
    check.(SynthDescLib.global.at(name) === desc, "définition d'onde recréée malgré sa présence");
    waitFor.({ received.every(_.notNil) });
    check.(received.every(_.notNil), "trames pré/post manquantes");
    received.do { |msg|
      var phase = msg[3], ordered;
      check.(msg[1].asString == "src-1" and: { msg.size == 2052 }, "format ou longueur OSC");
      check.(phase.inclusivelyBetween(0, 2047), "curseur hors buffer");
      ordered = msg[4..].rotate(phase.neg);
      // differentiate conserve le premier échantillon, qui peut être à pleine amplitude.
      check.(ordered.differentiate.drop(1).abs.maxItem < 0.08, "discontinuité au curseur du buffer");
    };
    check.(received[0][4..].abs.maxItem.inclusivelyBetween(0.09, 0.11), "niveau pré");
    check.(received[1][4..].abs.maxItem.inclusivelyBetween(0.19, 0.21), "niveau post");
    ids = source[\viz][\nodes].collect(_.nodeID);
    buffers = source[\viz][\buffers].collect(_.bufnum);
    ~mxSetViz.("src-1", false);
    verifyFreed.value;
    packets = 0;
    0.15.wait;
    check.(source[\viz].isNil and: { packets == 0 }, "télémétrie après désactivation");

    {
      var filename = PathName.tmp +/+ ("scmixer-spectrum-test-" ++ thisProcess.pid ++ ".json");
      var measure = (root +/+ "sc" +/+ "stage-spectrum.scd").load;
      var rate, pre, post, peak, nodesBefore, done = filename ++ ".done";
      query.value; nodesBefore = tree.copy;
      protect {
        check.(measure.(route.nodeID, input.index, bus.index, 8192, filename, done) == "started", "démarrage de la sonde");
        waitFor.({ File.exists(done) });
        check.(File.exists(done), "capture spectrale sans confirmation");
        check.(File.readAllString(done) == "ok", "capture spectrale : " ++ File.readAllString(done));
        #rate, pre, post = File.readAllString(filename).interpret;
        peak = pre.maxIndex;
        check.((((peak + 1) * rate / 8192) - 997).abs <= (rate / 8192), "fréquence de la sonde");
        check.(pre[peak].inclusivelyBetween(-22, -19), "niveau calibré : " ++ pre[peak]);
        check.((post[peak] - pre[peak] - 6.0206).abs < 0.02, "gain avant/après");
        query.value; check.(nodesBefore == tree, "sondes spectrales restantes");
      } { File.delete(filename); File.delete(done) };
    }.value;
    ~mxSetViz.("src-1", true, 2048, 12);
    ids = source[\viz][\nodes].collect(_.nodeID);
    buffers = source[\viz][\buffers].collect(_.bufnum);
    ~mxRemoveSource.("src-1");
    ~mxSync.(server);
    verifyFreed.value;
    packets = 0;
    0.1.wait;
    check.(~mxSources["src-1"].isNil and: { packets == 0 }, "télémétrie après suppression");
    finish.("MX-TEST-OK");
  } { |error| finish.("MX-TEST-FAIL " ++ error.errorString) };
}, onFailure: { finish.("MX-TEST-FAIL le serveur audio de test n'a pas démarré") });
)
