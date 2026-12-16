/*
 * Rendu hors ligne du Master (engine/sc/master-render.scd) sur un vrai scsynth, puis scsynth -N.
 *
 * Serveur dédié \mxrender sur 127.0.0.1:57148, sortie MME (jamais ASIO), sans entrée matérielle. Une source
 * fichier (sinusoïde de 1 s, à l'arrêt dans le direct) passe par la chaîne Master par défaut. Vérifie :
 * refus sans source fichier, refus d'une source qui boucle sans durée, partition écrite, fichier rendu en
 * stéréo, durée = fichier + queue, signal présent pendant le fichier, silence dans la queue, rien n'est
 * laissé sur le serveur en direct.
 * Verdict : "MX-TEST-OK" ou "MX-TEST-FAIL <raison>", puis 0.exit.
 */
(
var root = thisProcess.nowExecutingPath.dirname.dirname.dirname;
var server = Server(\mxrender, NetAddr("127.0.0.1", 57148));
var done = false;
var finish, fail, check, defaultProc, render, nrt;

finish = { |line|
  if(done.not) {
    done = true;
    line.postln;
    server.quit;
    SystemClock.sched(1.5, { 0.exit; nil });
  };
};
fail = { |reason| finish.("MX-TEST-FAIL " ++ reason) };
check = { |condition, reason| if(condition.not) { Error(reason).throw } };
defaultProc = { ~mxFixture[\proc].copy };
render = (root +/+ "sc" +/+ "master-render.scd").load;
// scsynth -N avec les options rendues par la partition (mêmes arguments que src/runtime/master-render.js).
nrt = { |reply, score, output|
  var p = reply.split($|).drop(1).collect(_.asFloat);
  var exe = if(thisProcess.platform.name == \windows) { (Platform.resourceDir +/+ "scsynth.exe").quote } { "scsynth" };
  var cmd = [exe, "-i", (p[2] - 2).asInteger, "-o", 2, "-a", p[1].asInteger, "-b", p[3].asInteger,
    "-w", p[4].asInteger, "-m", p[5].asInteger, "-n", p[6].asInteger, "-z", p[7].asInteger, "-D", 0,
    "-N", score.quote, "_", output.quote, p[8].asInteger, "WAV", "float"].join(" ");
  cmd.systemCmd
};

SystemClock.sched(55, { fail.("délai dépassé dans le test sclang"); nil });

server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
server.options.numInputBusChannels = 0;
server.options.numOutputBusChannels = 8;
server.options.ugenPluginsPath = [Platform.resourceDir +/+ "plugins", root +/+ "sc" +/+ "plugins"];

~mxSynthDefTimeout = 5;
(root +/+ "sc" +/+ "graph.scd").load;

server.waitForBoot({
  try {
    var dir = (Platform.defaultTempDir +/+ ("mx-render-" ++ Date.getDate.stamp)).replace("\\", "/");
    var wav = dir +/+ "sinus.wav", score = dir +/+ "master.osc", output = dir +/+ "rendu.wav";
    var sr = server.sampleRate.asInteger, file, raised, reply, seconds, data, frames, peak, tailPeak, nodesBefore;
    ("MX-TEST-SCSYNTH-PID " ++ server.pid).postln;
    File.mkdir(dir);
    ~mxInit.(server, 256);
    server.sync;

    raised = nil;
    try { render.(score, nil, 0.5) } { |error| raised = error.errorString };
    check.(raised.notNil and: { raised.find("Aucune source fichier").notNil }, "sans source fichier : " ++ raised);

    file = SoundFile.new.headerFormat_("WAV").sampleFormat_("float").numChannels_(2).sampleRate_(sr);
    check.(file.openWrite(wav), "fichier de test non écrit");
    file.writeData(FloatArray.fill(sr * 2, { |i| sin(2pi * 1000 * (i div: 2) / sr) * 0.25 }));
    file.close;
    ~mxAddSource.("file", 24, [], 2, defaultProc.(), [-1, 1], (path: wav, playing: false, loop: true));
    server.sync;

    raised = nil;
    try { render.(score, nil, 0.5) } { |error| raised = error.errorString };
    check.(raised.notNil and: { raised.find("boucle").notNil }, "boucle sans durée : " ++ raised);

    ~mxRemoveSource.("file");
    (~mxRemoveRamp.(server) + ~mxFadeMargin.(server) + 0.1).wait;
    ~mxAddSource.("file", 24, [], 2, defaultProc.(), [-1, 1], (path: wav, playing: false, loop: false));
    server.sync;
    nodesBefore = server.numSynths;

    reply = render.(score, nil, 0.5);
    check.(reply.beginsWith("ok|"), "partition : " ++ reply);
    seconds = reply.split($|)[1].asFloat;
    check.((seconds - 1.5).abs < 0.001, "durée de la partition : " ++ seconds);
    check.(File.exists(score), "partition absente");
    server.sync;
    check.(server.numSynths == nodesBefore, "nœuds laissés sur le serveur en direct");

    nrt.(reply, score, output);
    file = SoundFile.openRead(output);
    check.(file.notNil, "fichier rendu absent");
    check.(file.numChannels == 2, "canaux rendus : " ++ file.numChannels);
    frames = file.numFrames;
    check.((frames - (1.5 * sr)).abs <= (sr * 0.01), "durée rendue : " ++ (frames / sr));
    data = FloatArray.newClear(frames * 2);
    file.readData(data);
    file.close;
    check.(data.every { |v| v.isNaN.not }, "échantillons invalides");
    peak = data.copyRange((sr * 0.2).asInteger * 2, (sr * 0.8).asInteger * 2).abs.maxItem;
    tailPeak = data.copyRange((sr * 1.2).asInteger * 2, frames * 2 - 1).abs.maxItem;
    ("MX-TEST-RENDER crête " ++ peak ++ " queue " ++ tailPeak).postln;
    check.(peak > 0.05, "signal absent du rendu : " ++ peak);
    check.(tailPeak < 0.01, "queue non silencieuse : " ++ tailPeak);

    ~mxRemoveSource.("file");
    finish.("MX-TEST-OK");
  } { |error| error.reportError; fail.(error.errorString) };
});
)
