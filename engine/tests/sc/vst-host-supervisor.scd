(
// Graphe de qualification isolé : deux canaux internes, aucun signal sur les sorties matérielles.
var dir = "SCMIXER_HOST_TEST_DIR".getenv, ext = "SCMIXER_HOST_TEST_EXTENSION".getenv;
var sc = thisProcess.nowExecutingPath.dirname.dirname.dirname +/+ "sc";
var s = Server(\vstSupervisorTest, NetAddr("127.0.0.1", "SCMIXER_HOST_TEST_PORT".getenv.asInteger));
var reply = { |n, text| File.use(dir +/+ ("reply-" ++ n), "w", { |f| f.write(text) }) };
(sc +/+ "graph.scd").load;
(sc +/+ "vst-host.scd").load;
s.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
s.options.numInputBusChannels = 0; s.options.numOutputBusChannels = 2;
s.options.ugenPluginsPath = [Platform.resourceDir +/+ "plugins", ext +/+ "plugins"];
Server.default = s;
s.waitForBoot({
  var group, bus, tone, mix, key, op, idx = 0, path, text, levels = 0, done = false;
  try {
    ~mxServer = s;
    ~mxSynthDefTimeout = 8;
    ~mxSources = Dictionary.new;
    SynthDef(\mxHostTestTone, { |bus| ReplaceOut.ar(bus, SinOsc.ar([213,413], mul: 0.1)) }).add;
    SynthDef(\mxHostTestMix, { |bus, out, cueOut|
      SendReply.kr(Impulse.kr(20), '/mxHostTestLevel', Amplitude.kr(In.ar(bus, 2)));
      Out.ar(out, DC.ar(0)); Out.ar(cueOut, DC.ar(0))
    }).add; ~mxSync.(s);
    bus = Bus.audio(s, 2); group = Group.tail(s.defaultGroup);
    tone = Synth.tail(group, \mxHostTestTone, [\bus, bus.index]);
    mix = Synth.tail(group, \mxHostTestMix, [\bus, bus.index, \out, bus.index, \cueOut, bus.index]);
    ~mxSources["src-test"] = (group: group, bus: bus, width: 2, nodes: (mix: mix, input: tone));
    OSCFunc({ |m| if(m[3].min(m[4]) > 0.001) { levels = levels+1 } }, '/mxHostTestLevel', s.addr);
    reply.(idx, "ready");
    while { done.not } {
      idx = idx+1;
      path = dir +/+ ("request-" ++ idx);
      while { File.exists(path).not } { 0.02.wait };
      text = File.readAllString(path).split($|); op = text[0]; key = text[1];
      try {
        reply.(idx, switch(op,
          "open", { ~mxVstOpen.("src-test", key, "SCMIXER_HOST_TEST_EFFECT".getenv) },
          "controls", {
            ~mxVstControls.("src-test", key, dir +/+ "parameters.json",
              if(text.size > 2) { text[2].asInteger }, if(text.size > 3) { text[3].asFloat })
          },
          "editor", { ~mxVstEditor.("src-test", key, text[2] == "true") },
          "remove", { ~mxVstRemove.("src-test", key) },
          "forget", { ~mxVstForget.("src-test", key) },
          "status", {
            var tree = ~mxQueryStageGroup.(group);
            [tree.count { |row| row[2].asSymbol == \mx_vst3_2 }, levels].join(",")
          },
          "quit", { ~mxVstClear.("src-test"); done = true; "done" },
          { Error("Commande du banc inconnue").throw }
        ));
      } { |err| reply.(idx, "error " ++ err.errorString) };
    };
    s.quit; SystemClock.sched(1.5, { 0.exit; nil });
  } { |err| err.reportError; s.quit; SystemClock.sched(1.5, { 1.exit; nil }) };
}, onFailure: { 1.exit });
)
