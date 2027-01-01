import { sclang, sclangArgs, scsynth } from './helpers/supercollider.js';
import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import dgram from 'node:dgram';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { outputControls } from '../src/contract/controls.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';
import { processingEventCode, sourceLaneCode, toScEvent } from '../src/sc/commands.js';
import {
  emptySession,
  addSource,
  setSourceStage,
  setSourcePresence,
  OPTIONAL_SOURCE_STAGES,
} from '../src/session/session-model.js';
import { variantSessionCode, nativeVariantFormula } from '../src/sc/variant-code.js';
import { laneSplitterCode } from '../src/sc/lane-splitters.js';
import { renderImpulse } from '../src/runtime/impulse-render.js';
import { responseSettings, previewCode } from '../src/runtime/measured-response.js';
import { responsePoints, measuredMarks, warmupFrames, impulseFrames } from '../src/runtime/impulse-spectrum.js';

const execute = promisify(execFile);
const engine = fileURLToPath(new URL('../', import.meta.url));

const executable = scsynth;
const scPath = (value) => JSON.stringify(value.replaceAll('\\', '/'));
const sampleRate = 48000,
  blockSize = 64;
const seconds = (output) => ((warmupFrames + impulseFrames) * (output ? 2 : 1) + blockSize) / sampleRate;

test('réponse réelle : source, variante chargée, aperçu isolé, parité Qt et sorties Mid/Side', async (t) => {
  t.after(() => renderImpulse.dispose());
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-nrt-test-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  // Étages fixes présents (chaîne d'avant le couloir vide), filtres exceptés : la réponse les traverse.
  const fixed = OPTIONAL_SOURCE_STAGES.filter((stage) => !['hp', 'lp'].includes(stage));
  const proc = defaultSourceProcessing();
  for (const stage of fixed) proc[stage].inserted = true;
  Object.assign(proc.hp, { inserted: true, model: 'BHiPass', q: Math.SQRT1_2, freq: Math.log(4) / Math.log(1000) });
  // Réglages appliqués par le plan de couloir (opérations calculées par le moteur, comme en service).
  const created = addSource(emptySession(), { firstChannel: 1, width: 1 }).session;
  const withStages = fixed.reduce((s, stage) => setSourcePresence(s, 'src-1', stage, true), created);
  const base = setSourceStage(withStages, 'src-1', 'hp', proc.hp);
  let active = setSourceStage(base, 'src-1', 'hp', { enabled: true }, true);
  active = setSourceStage(active, 'src-1', 'lp', { enabled: true, inserted: true, freq: 0.6 }, true);
  active = setSourceStage(active, 'src-1', 'eq', { lowMul: 0.5 }, true);
  const bypassed = setSourceStage(active, 'src-1', 'eq', { bypass: true }, true);
  const eqOnly = setSourceStage(base, 'src-1', 'eq', { lowMul: 0.5 }, true);
  const eqPreview = previewCode(responseSettings(base, 'src-1', false, { eq: { lowMul: 0.5 } }).preview);
  const stageCode = {
    eqOnly: sourceLaneCode(eqOnly, base),
    eqNeutral: sourceLaneCode(base, eqOnly),
    active: sourceLaneCode(active, base),
    bypass: sourceLaneCode(bypassed, active),
    restored: sourceLaneCode(active, bypassed),
    flat: sourceLaneCode(base, active),
  };
  const references = JSON.parse(await fs.readFile(new URL('./fixtures/curve-reference.json', import.meta.url), 'utf8'));
  const fixture = references.find((row) => row.method === 'filterResponse' && row.args[0].response.kind === 'biquad');
  const eqFixtures = references.filter((r) => r.method === 'eqResponse');
  const { freq, q, mul } = fixture.args[0];
  const copy = {
    scope: 'source',
    stage: 'hp',
    model: 'BHiPass',
    def: 'mx_variant_nrt_{width}',
    formula: `(${nativeVariantFormula('source', 'hp', 'BHiPass')}) * 0.5`,
  };
  const source = { id: 'src-1', width: 1, processing: proc, variants: { hp: copy } };
  // Bandes en couloirs : chaque répartiteur désigne ses couloirs de nature « band ».
  const band = (id, splitterId, steps = []) => ({ id, kind: 'band', splitterId, revision: 1, steps, destinations: [] });
  function splitter(id, cuts, low = 0) {
    const bounds = [low, ...cuts, 20000];
    const lanes = cuts.concat(20000).map((_, i) => band(id + i, id));
    return {
      steps: [
        {
          id,
          type: 'splitter',
          bands: lanes.map((l, i) => ({ laneId: l.id, fromHz: bounds[i], toHz: bounds[i + 1] })),
        },
        { id: id + '-sum', type: 'sum', splitterId: id },
      ],
      lanes,
    };
  }
  const laneSession = (count, nested, revision) => {
    const cuts =
      count === 2
        ? [1000]
        : count === 3
          ? [120, 2500]
          : Array.from({ length: count - 1 }, (_, i) => 80 * 100 ** (i / (count - 2)));
    const pair = count ? splitter('split', cuts) : { steps: [], lanes: [] };
    const extra = [];
    if (nested) {
      const inner = splitter('nested', [40]);
      pair.lanes[0].steps = inner.steps;
      extra.push(...inner.lanes);
    }
    return {
      sources: [source],
      lanes: [
        {
          id: 'lane',
          revision,
          kind: 'source',
          sourceId: 'src-1',
          steps: [{ type: 'processing', stage: 'input' }, ...pair.steps, { type: 'processing', stage: 'mix' }],
        },
        ...pair.lanes,
        ...extra,
      ],
    };
  };
  const runs = [2, 3, 4, 5, 6].map((count, i) => laneSession(count, false, i + 1)).concat(laneSession(3, true, 6));
  const busPair = splitter('bus-split', [1000]);
  const outPair = splitter('out-split', [1000]);
  const extraLanes = {
    sources: [],
    lanes: [
      { kind: 'bus', id: 'lr4-bus', revision: 1, steps: busPair.steps },
      {
        kind: 'output',
        id: 'lr4-output',
        revision: 1,
        outputId: 'master',
        steps: [{ type: 'processing', stage: 'clipper' }, ...outPair.steps],
      },
      ...busPair.lanes,
      ...outPair.lanes,
    ],
  };
  const emptyExtra = {
    sources: [],
    lanes: extraLanes.lanes
      .filter((l) => l.kind !== 'band')
      .map((lane) => ({ ...lane, revision: lane.revision + 1, steps: [] })),
  };
  const shaped = laneSession(2, false, 7);
  const shapedBand = shaped.lanes.find((l) => l.id === 'split0');
  shapedBand.revision++;
  shapedBand.steps.push({
    id: 'eq-band',
    type: 'processing',
    stage: 'eq',
    settings: { ...proc.eq, lowMul: 0.5 },
  });
  const withTone = structuredClone(shaped);
  withTone.lanes[0].revision++;
  withTone.lanes[0].steps.splice(1, 0, {
    id: 'tone',
    type: 'processing',
    custom: true,
    stage: 'laneTone',
    settings: { frequency: 440, emitting: true, replace: true, fade: false },
  });
  const laneCommands = runs
    .map((session, i) => laneSplitterCode(session, runs[i - 1]) + '; capture.("lane' + i + '");')
    .concat(
      laneSplitterCode(shaped, runs.at(-1)) + '; capture.("laneShaped");',
      laneSplitterCode(withTone, shaped) + '; capture.("laneWithTone");',
      laneSplitterCode(laneSession(0, false, 9), withTone),
    )
    .join('\n');
  const installVariant = variantSessionCode({ sources: [source], outputs: { master: {}, cue: {} } });
  const script = path.join(dir, 'snapshot.scd');
  const conf = path.join(dir, 'sclang_conf.yaml');
  // Let the OS choose an admissible UDP port: Windows runners may reserve
  // ranges including 57331. Release the single reservation before scsynth
  // starts; a subsequent bind failure remains a test failure, never a retry.
  const socket = dgram.createSocket('udp4');
  await new Promise((resolve, reject) => {
    socket.once('error', reject);
    socket.bind(0, '127.0.0.1', resolve);
  });
  const serverPort = socket.address().port;
  await new Promise((resolve) => socket.close(resolve));
  await fs.writeFile(
    script,
    String.raw`(
    var server = Server(\mxNrtTest, NetAddr("127.0.0.1", ${serverPort}));
    var snapshot, capture, getControl, done = false;
    var finish = { |code| if(done.not) { done = true; server.quit; SystemClock.sched(0.7, {code.exit;nil}) } };
    Server.default = server;
    server.options.device = ("SCMIXER_TEST_AUDIO_DEVICE".getenv ? "MME : Mappeur de sons Microsoft - Output");
    server.options.ugenPluginsPath = [if(thisProcess.platform.name == \linux) {
      "SCMIXER_SC_PLUGINS".getenv ? "/usr/lib/SuperCollider/plugins"
    } { Platform.resourceDir +/+ "plugins" }, ${scPath(path.join(engine, 'sc/plugins'))}];
    server.options.sampleRate = ${sampleRate};
    server.options.numInputBusChannels = 0;
    server.options.numOutputBusChannels = 8;
    ~mxSynthDefTimeout = 5;
    ${scPath(path.join(engine, 'sc/graph.scd'))}.load;
    snapshot = ${scPath(path.join(engine, 'sc/response-score.scd'))}.load;
    capture = { |label, output=false, preview|
      var result = snapshot.value(if(output) { "master" } { "src-1" }, output, preview ? (),
        ${scPath(dir)} +/+ (label ++ ".osc"), if(output) { ${seconds(true)} } { ${seconds(false)} });
      if(result != "ok") { Error("snapshot " ++ label).throw }
    };
    getControl = { |node, key|
      var cond = Condition.new, value;
      node.get(key, { |v| value = v; cond.test = true; cond.signal });
      cond.wait; value
    };
    SystemClock.sched(35, { finish.(1); nil });
    server.waitForBoot({
      try {
        var hp, before, after, base, gain, listener, rejected = false, program, privateBus, group, measuredNode, observedPeak, peakListener;
        if(server.sampleRate != ${sampleRate}) { Error("fréquence du serveur de test inattendue").throw };
        ~mxInit.(server, 1);
        // Silence physique garanti pour ce serveur de test, y compris pendant les instantanés.
        ~mxOutputs.values.do { |output| output[\writer].run(false) };
        ~mxAddSource.("src-1", 0, [1], 1, ${processingEventCode(proc)});
        if(SynthDescLib.global.at(\mx_eq_1).notNil) { Error("EQ déjà compilé avant aperçu").throw };
        capture.("unloadedEq", false, ${eqPreview});
        if(SynthDescLib.global.at(\mx_eq_1).notNil) { Error("Aperçu EQ enregistré en live").throw };
        ${stageCode.eqOnly}; server.sync;
        capture.("liveEq");
        ${stageCode.eqNeutral}; server.sync;
        ~mxApplyMatrix.([["lr4-bus",2]],[],[]);
        ${laneSplitterCode(extraLanes)};
        capture.("laneOutput",true);
        program = ~mxLaneBuses["lr4-bus"][\laneProgram];
        if(program[\nodes].size < 4) { Error("Répartiteur de bus absent").throw };
        try { ~mxLaneInstall.("bus","lr4-bus",(busCount:0,blocks:[(anchors:[],ops:[(kind:"lanePhase",bus:0,hz:30000)])])) }
          { |error| rejected = true };
        if(rejected.not or: { ~mxLaneBuses["lr4-bus"][\laneProgram] !== program }) { Error("Refus non atomique").throw };
        ${laneSplitterCode(emptyExtra, extraLanes)};
        SynthDef(\mxTestCompanderGain,{ ~mxCompanderGain.(DC.ar(1),(-12).dbamp,1,0.5,0.001,0.001,0,-1) }).add;
        server.sync;
        listener = OSCFunc({ |message| gain = message[3] },'/mx/gain-reduction',server.addr);
        base = Synth.tail(server.defaultGroup,\mxTestCompanderGain);
        0.4.wait; base.free; listener.free;
        if(gain.isNil or: { (gain.ampdb + 6).abs > 0.1 }) { Error("Mesure du gain incorrecte : " ++ gain).throw };
        group = Group.tail(server.defaultGroup); privateBus = Bus.audio(server,2);
        SynthDef(\mxTestReductionInput,{ |out| ReplaceOut.ar(out,SinOsc.ar(731)!2) }).add; server.sync;
        Synth.tail(group,\mxTestReductionInput,[\out,privateBus.index]);
        [\limiter,\clipper].do { |kind|
          gain = nil;
          measuredNode = if(kind == \limiter) {
            ~mxLoadDefs.(~mxOutputFactoriesFor.(~mxModels[\FaustRMS], [\mx_output_limiter]));
            Synth.tail(group,\mx_output_limiter,[\bus,privateBus.index,\limiterEnabled,1,\limiterCeilingDb,-6])
          } {
            Synth.tail(group,\mx_output_clipper,[\in,privateBus.index,\out,privateBus.index,\clipperEnabled,1,\clipperLo,(-6).dbamp.neg,\clipperHi,(-6).dbamp])
          };
          listener = OSCFunc({ |message| gain = message[3] },'/mx/gain-reduction',server.addr,argTemplate:[measuredNode.nodeID]);
          0.4.wait; listener.free; measuredNode.free; server.sync;
          if(gain.isNil or: { (gain.ampdb + 6).abs > 0.1 }) { Error("Mesure incorrecte " ++ kind ++ ": " ++ gain).throw };
        };
        if(~mxModels[\FaustRMS] == true) {
          SynthDef(\mxTestReductionRead,{ |bus| SendPeakRMS.kr(In.ar(bus,1),10,0,'/mx/test-faust-level') }).add; server.sync;
          ~mxLoadDefs.(~mxOutputFactoriesFor.(true, [\mx_output_faustRMS]));
          measuredNode = Synth.tail(group,\mx_output_faustRMS,[\bus,privateBus.index,\compressorBypass,0,\compressorThresholdDb,-12]);
          gain = nil;
          listener = OSCFunc({ |message| gain = message[3] },'/mx/gain-reduction',server.addr,argTemplate:[measuredNode.nodeID]);
          Synth.tail(group,\mxTestReductionRead,[\bus,privateBus.index]);
          peakListener = OSCFunc({ |message| observedPeak = message[3] },'/mx/test-faust-level',server.addr);
          0.7.wait; listener.free; peakListener.free;
          if(gain.isNil or: { observedPeak.isNil } or: { observedPeak >= 0.9 } or: { (gain.ampdb - observedPeak.ampdb).abs > 0.1 }) {
            Error("Gain FaustRMS incorrect : " ++ gain ++ " / " ++ observedPeak).throw
          };
          ("MX-FAUST-GAIN " ++ gain.ampdb).postln;
        };
        group.free; privateBus.free;
        hp = ~mxSource.("src-1")[\nodes][\hp];
        ${stageCode.active}; server.sync;
        capture.("eqGroupActive");
        ${stageCode.bypass}; server.sync;
        capture.("eqGroupBypass");
        if(getControl.(hp,\enabled) != 1 or: { getControl.(~mxSource.("src-1")[\nodes][\lp],\enabled) != 1 }) { Error("Coupures contournées implicitement").throw };
        ${stageCode.restored}; server.sync;
        capture.("eqGroupRestored");
        ${stageCode.flat}; server.sync;
        capture.("flat");
        ${laneCommands};
        hp.set(\enabled, 1); server.sync;
        before = getControl.(hp, \freq);
        capture.("highpass");
        capture.("parity", false, (hp: ${toScEvent({ freq, q, mul })}));
        [\mx_hpBHiPass4_1,\mx_hpRHPF_1].do { |name|
          if(SynthDescLib.global.at(name).notNil) { Error("Filtre déjà compilé avant aperçu : " ++ name).throw };
        };
        capture.("parity4", false, (hp: (freq: ${freq}, q: ${q}, mul: ${mul}, definition: \mx_hpBHiPass4_1)));
        capture.("resonant", false, (hp: (definition: \mx_hpRHPF_1, q: 4)));
        [\mx_hpBHiPass4_1,\mx_hpRHPF_1].do { |name|
          if(SynthDescLib.global.at(name).notNil) { Error("Aperçu de filtre enregistré en live : " ++ name).throw };
        };
        after = getControl.(hp, \freq);
        if((after != before) or: { getControl.(hp, \mul) != 1 }) { Error("live HP changed").throw };
        ${installVariant};
        ~mxSource.("src-1")[\nodes][\hp].set(\enabled, 1); server.sync;
        capture.("variant");
        capture.("outputFlat", true);
        capture.("outputEqBypass", true, (eq:(eqBypass:1,eqLowSolo:1,eqMidMute:1),sideHpf:(sideHpfEnabled:1,sideHpfHz:800)));
        ${eqFixtures.map((ref, i) => `capture.("outputEq${i}", true, (eq: ${toScEvent(outputControls('eq', ref.args[0]))}));`).join(' ')}
        capture.("outputInfra", true, (infraHpf: (infraHpfEnabled: 1, infraHpfHz: 120, infraHpfMul: 0.9)));
        capture.("outputSide", true, (sideHpf: (sideHpfEnabled: 1, sideHpfHz: 800)));
        if(getControl.(~mxOutputs[\master][\nodes][\sideHpf], \sideHpfEnabled) != 0) { Error("live Side changed").throw };
        base = ~mxOutputs[\master][\nodes][\eq];
        [\eqLowSolo, \eqMidSolo, \eqHighSolo].do { |solo|
          base.set(solo, 1); server.sync;
          if(getControl.(base, solo) != 1) { Error("solo absent: " ++ solo).throw };
          capture.(solo.asString, true);
          base.set(solo, 0)
        };
        base.set(\eqLowSolo, 1, \eqMidSolo, 1, \eqMidMute, 1); server.sync;
        capture.("twoSolosWithMidMuted", true);
        base.set(\eqLowSolo, 0, \eqMidSolo, 0, \eqMidMute, 0); server.sync;
        capture.("solosOff", true);
        base.set(\eqHighMute, 1); server.sync;
        capture.("highMuteOnly", true);
        base.set(\eqHighMute, 0); server.sync;
        Score.write([[0,[\s_new,\mxAbsentFromCapturedScore,1042,0,0]],[0.2,[0]]],
          ${scPath(dir)} +/+ "invalid.osc",(tempo:1));
        File.use(${scPath(dir)} +/+ "ready","w",{});
        6.do { |i|
          var request = ${scPath(dir)} +/+ ("request" ++ i), output = i.odd;
          while { File.exists(request).not } { 0.005.wait };
          capture.("live" ++ i,output,if(output) {
            (sideHpf:(sideHpfEnabled:1,sideHpfHz:400 + (i*40)))
          } { (hp:(freq:0.2 + (i/20))) });
          File.use(request ++ ".done","w",{})
        };
        "MX-NRT-SNAPSHOT-OK".postln; finish.(0)
      } { |error| error.reportError; finish.(1) }
    });
  )`,
  );
  try {
    const session = execute(sclang, sclangArgs(conf, '0', script), {
      windowsHide: true,
      timeout: 45000,
      maxBuffer: 2 ** 21,
    });
    let sessionFinished = false;
    session.then(
      () => {
        sessionFinished = true;
      },
      () => {
        sessionFinished = true;
      },
    );
    async function waitForFile(file) {
      while (!sessionFinished) {
        if (
          await fs.stat(file).then(
            () => true,
            (e) => {
              if (e.code !== 'ENOENT') throw e;
              return false;
            },
          )
        )
          return;
        await delay(3);
      }
      await session;
      throw Error('Session de test terminée avant ' + file);
    }
    await Promise.race([waitForFile(path.join(dir, 'ready')), session]);
    await renderImpulse.warm({ width: 2, sampleRate, blockSize, executable });
    for (let i = 0; i < 6; i++) {
      const output = i % 2 === 1;
      const start = performance.now();
      const request = path.join(dir, 'request' + i);
      const wave = await renderImpulse({
        output,
        width: output ? 2 : 1,
        sampleRate,
        blockSize,
        executable,
        prepare: async (filename) => {
          await fs.writeFile(request, '');
          await Promise.race([waitForFile(request + '.done'), session]);
          await fs.copyFile(path.join(dir, 'live' + i + '.osc'), filename);
          return 'ok';
        },
      });
      const points = responsePoints(wave, sampleRate, output, 160);
      assert.ok(points.length === 160 && (output ? points[0].side < -30 : points[0].mid < -10));
      t.diagnostic(
        'Aperçu ' +
          (output ? 'Master' : 'source avec variante') +
          ' : requête SC + score + NRT + FFT ' +
          (performance.now() - start).toFixed(1) +
          ' ms',
      );
    }
    const { stdout } = await session;
    assert.match(stdout, /MX-NRT-SNAPSHOT-OK/);
    if (stdout.includes('MX-FAUST-GAIN')) t.diagnostic(stdout.match(/MX-FAUST-GAIN [^\r\n]+/)[0]);
  } catch (error) {
    throw Error((error.stdout || '') + (error.stderr || '') + error.message, { cause: error });
  }
  // The queried server has quit. All scores can still render from their captured definitions.
  async function measure(label, output = false, count = 256) {
    const start = performance.now();
    const wave = await renderImpulse({
      target: output ? 'master' : 'src-1',
      output,
      width: output ? 2 : 1,
      sampleRate,
      blockSize,
      executable,
      prepare: async (filename, duration) => {
        assert.equal(duration, seconds(output));
        await fs.copyFile(path.join(dir, label + '.osc'), filename);
        return 'ok';
      },
    });
    const points = responsePoints(wave, sampleRate, output, count);
    t.diagnostic(label + ' rendu NRT + FFT ' + (performance.now() - start).toFixed(1) + ' ms');
    return points;
  }
  function assertSameResponse(actual, expected) {
    // Separate FFT renders can differ at floating-point roundoff. One microdecibel
    // remains well below both the displayed precision and the filter parity bounds.
    assert.equal(actual.length, expected.length);
    actual.forEach((point, index) => {
      const reference = expected[index];
      assert.equal(point.hz, reference.hz);
      for (const channel of Object.keys(reference).filter((key) => key !== 'hz'))
        assert.ok(
          Math.abs(point[channel] - reference[channel]) < 1e-6,
          channel + ' at ' + point.hz + ' Hz: ' + point[channel] + ' vs ' + reference[channel],
        );
    });
  }
  const flat = await measure('flat');
  const laneOutput = await measure('laneOutput', true);
  assert.ok(laneOutput.every((p) => Math.abs(p.mid) < 0.1 && Math.abs(p.side) < 0.1));
  for (const [i] of runs.entries()) {
    const points = await measure('lane' + i);
    const deviation = Math.max(...points.map((p) => Math.abs(p.mid)));
    assert.ok(deviation <= 0.1, 'Somme LR4 : ' + deviation + ' dB');
    t.diagnostic('Somme LR4 ' + (i === 5 ? 'imbriquée' : i + 2 + ' bandes') + ' : ' + deviation.toFixed(4) + ' dB');
  }
  const shapedPoints = await measure('laneShaped');
  assertSameResponse(await measure('laneWithTone'), shapedPoints);
  assert.ok(
    Math.abs(shapedPoints[0].mid + 6.02) < 0.1 && Math.abs(shapedPoints.at(-1).mid) < 0.1,
    'Traitement limité au bus grave : ' + shapedPoints[0].mid + ' / ' + shapedPoints.at(-1).mid,
  );
  assert.ok(
    flat.every((p) => Number.isFinite(p.mid) && Math.abs(p.mid) < 0.1),
    JSON.stringify(flat.slice(0, 3)),
  );
  const eqPreviewPoints = await measure('unloadedEq');
  assertSameResponse(eqPreviewPoints, await measure('liveEq'));
  assert.ok(Math.abs(eqPreviewPoints[0].mid + 6.02) < 0.1);
  const eqGroup = await measure('eqGroupActive');
  assert.ok(eqGroup[0].mid < -10 && eqGroup.at(-1).mid < -10);
  const filtered = await measure('eqGroupBypass');
  assert.ok(filtered[0].mid < -10 && filtered.at(-1).mid < -10);
  assertSameResponse(await measure('eqGroupRestored'), eqGroup);
  const hp = await measure('highpass');
  const cutoff = measuredMarks(hp).find((mark) => mark.kind === 'cutoff');
  assert.ok(cutoff && Math.abs(cutoff.hz / 80 - 1) < 0.02, JSON.stringify(cutoff));
  const parity = await measure('parity', false, fixture.expected.length);
  const error = Math.max(...parity.map((p, i) => Math.abs(p.mid - fixture.expected[i].hpDb)));
  t.diagnostic('écart maximal BHiPass / CurveMath Qt sur les 13 fréquences : ' + error.toFixed(3) + ' dB');
  assert.ok(error < 0.5);
  const parity4 = await measure('parity4', false, fixture.expected.length);
  const twoSections = references.find((r) => r.method === 'filterResponse' && r.args[0].response.sections === 2);
  const fourthOrderError = Math.max(...parity4.map((p, i) => Math.abs(p.mid - twoSections.expected[i].hpDb)));
  t.diagnostic('écart maximal BHiPass4 / CurveMath Qt : ' + fourthOrderError.toFixed(3) + ' dB');
  assert.ok(
    parity4.every((p, i) => twoSections.expected[i].hpDb < -80 || Math.abs(p.mid - twoSections.expected[i].hpDb) < 0.5),
  );
  const resonant = await measure('resonant');
  assert.ok(Math.max(...resonant.map((p) => p.mid)) > 8);
  const variant = await measure('variant');
  assert.ok(variant.every((p, i) => Math.abs(p.mid - hp[i].mid + 6.0206) < 0.1));
  const outputFlat = await measure('outputFlat', true);
  assert.ok(outputFlat.every((p) => Math.abs(p.mid) < 0.1 && Math.abs(p.side) < 0.1));
  for (const [index, ref] of eqFixtures.entries()) {
    const eq = await measure('outputEq' + index, true, ref.expected.length);
    const difference = Math.max(...eq.map((p, i) => Math.abs(p.mid - ref.expected[i].db)));
    t.diagnostic('écart maximal EQ ' + ref.label + ' / CurveMath Qt : ' + difference.toFixed(3) + ' dB');
    assert.ok(
      eq.every((p) => Number.isFinite(p.mid) && (Math.abs(p.mid - p.side) < 0.15 || (p.mid < -80 && p.side < -80))),
    );
    const worst = eq.find((p, i) => Math.abs(p.mid - ref.expected[i].db) === difference);
    t.diagnostic('écart maximal à ' + worst.hz.toFixed(1) + ' Hz, mesure ' + worst.mid.toFixed(2) + ' dB');
    for (const [i, p] of eq.entries()) {
      // The reference is a point response, the capture averages a 1/24-octave band.
      const nearNotch = ref.args[0].band1Notch && Math.abs(Math.log2(p.hz / ref.args[0].band1Freq)) < 1 / 24;
      if (nearNotch) assert.ok(p.mid < -20);
      else if (ref.expected[i].db < -80) assert.ok(p.mid < -75);
      else assert.ok(Math.abs(p.mid - ref.expected[i].db) < 0.5, ref.label + ' at ' + p.hz + ' Hz');
    }
  }
  const infra = await measure('outputInfra', true, fixture.expected.length);
  const infraRef = references.find((r) => r.method === 'highPassResponse');
  const infraError = Math.max(...infra.map((p, i) => Math.abs(p.mid - infraRef.expected[i].db)));
  t.diagnostic('écart maximal HPF de sortie / CurveMath Qt : ' + infraError.toFixed(3) + ' dB');
  assert.ok(infraError < 0.5);
  const solos = [];
  for (const stage of ['eqLowSolo', 'eqMidSolo', 'eqHighSolo']) {
    const points = await measure(stage, true);
    const levels = [40, 1100, 16000].map(
      (hz) => points.reduce((a, b) => (Math.abs(a.hz - hz) < Math.abs(b.hz - hz) ? a : b)).mid,
    );
    t.diagnostic(stage + ' à 40, 1100, 16000 Hz : ' + levels.map((v) => v.toFixed(2)).join(', ') + ' dB');
    levels.forEach((v, i) => assert.ok(i === solos.length ? Math.abs(v) < 0.15 : v < -24, stage + ' ' + levels));
    solos.push(points);
  }
  const muted = await measure('twoSolosWithMidMuted', true);
  assert.deepEqual(muted, solos[0]);
  assert.deepEqual(await measure('solosOff', true), outputFlat);
  const highMuted = await measure('highMuteOnly', true);
  assert.ok(Math.abs(highMuted[0].mid) < 0.1 && highMuted.at(-1).mid < -40);
  t.diagnostic(
    'coupure aiguë seule : ' +
      highMuted[0].mid.toFixed(2) +
      ' dB à 20 Hz, ' +
      highMuted.at(-1).mid.toFixed(2) +
      ' dB à 20 kHz',
  );
  const side = await measure('outputSide', true);
  assertSameResponse(await measure('outputEqBypass', true), side);
  assert.ok(side.every((p) => Math.abs(p.mid) < 0.1) && side[0].side < -50 && side.at(-1).side > -0.1);
  await assert.rejects(measure('invalid'), /SynthDef|FAILURE IN SERVER/);
  assert.deepEqual(await measure('flat'), flat);
});

test('flux NRT autonome : 35 partitions, données binaires, relève et refus SC', async (t) => {
  t.after(() => renderImpulse.dispose());
  // SynthDef(\mxNrtWire, { Out.ar(0, In.ar(2, 2)) }); SCgf version 2.
  const definition = Buffer.from(
    'U0NnZgAAAAIAAQlteE5ydFdpcmUAAAACQAAAAAAAAAAAAAAAAAAAAAAAAAICSW4CAAAAAQAAAAIAAP////8AAAAAAgIDT3V0AgAAAAMAAAAAAAD/////AAAAAQAAAAAAAAAAAAAAAAAAAAEAAA==',
    'base64',
  );
  function int(value) {
    const b = Buffer.alloc(4);
    b.writeInt32BE(value);
    return b;
  }
  function string(value) {
    const b = Buffer.alloc(Math.ceil((value.length + 1) / 4) * 4);
    b.write(value);
    return b;
  }
  function field(bytes) {
    return Buffer.concat([int(bytes.length), bytes]);
  }
  const load = Buffer.concat([
    string('/d_recv'),
    string(',b'),
    field(definition),
    Buffer.alloc((4 - (definition.length % 4)) % 4),
  ]);
  const synth = (name) => Buffer.concat([string('/s_new'), string(',siii'), string(name), int(26), int(0), int(0)]);
  const score = (...messages) => field(Buffer.concat([string('#bundle'), Buffer.alloc(8), ...messages.map(field)]));
  const options = { output: true, width: 2, sampleRate, blockSize, executable };
  const render = (bytes) =>
    renderImpulse({
      ...options,
      prepare: async (file) => {
        await fs.writeFile(file, bytes);
        return 'ok';
      },
    });
  const boot = performance.now();
  await renderImpulse.warm(options);
  t.diagnostic('Préchauffage NRT : ' + (performance.now() - boot).toFixed(1) + ' ms');
  const times = [];
  for (let i = 0; i < 35; i++) {
    const start = performance.now();
    const audible = i % 2 === 0;
    const wave = await render(audible ? score(load, synth('mxNrtWire')) : score());
    const points = responsePoints(wave, sampleRate, true, 160);
    times.push(performance.now() - start);
    assert.ok(
      points.every((p) =>
        audible ? Math.abs(p.mid) < 0.001 && Math.abs(p.side) < 0.001 : p.mid === null && p.side === null,
      ),
      'partition ' + i,
    );
  }
  t.diagnostic(
    '35 calculs NRT + FFT en ms, premier ' +
      times[0].toFixed(1) +
      ', médiane ' +
      times.toSorted((a, b) => a - b)[17].toFixed(1) +
      ', max ' +
      Math.max(...times).toFixed(1) +
      ', relève ' +
      times[32].toFixed(1),
  );
  await assert.rejects(render(score(synth('mxAbsentFromCapturedScore'))), /SynthDef|FAILURE IN SERVER/);
  // UGen inconnu : le rendu doit échouer sur le jeu de modules sélectionné, pas redémarrer sans -U.
  const unknown = Buffer.from(load);
  const position = unknown.indexOf(Buffer.from('Out'));
  assert.ok(position >= 0);
  unknown.write('ZZZ', position);
  await assert.rejects(
    render(score(unknown, synth('mxNrtWire'))),
    /UGen ['"]?ZZZ['"]? (?:not installed|not defined)|unknown UGen ['"]?ZZZ/i,
  );

  const recovered = responsePoints(await render(score(load, synth('mxNrtWire'))), sampleRate, true, 32);
  assert.ok(recovered.every((p) => Math.abs(p.mid) < 0.001 && Math.abs(p.side) < 0.001));
});

test('EQ source et sortie : contournement et réactivation en NRT sans périphérique', async (t) => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-eq-nrt-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  t.after(() => renderImpulse.dispose());
  const script = path.join(dir, 'eq.scd');
  const conf = path.join(dir, 'sclang_conf.yaml');
  await fs.writeFile(
    script,
    String.raw`(
    var dir = ${scPath(dir)}, defs, save, wire;
    ${scPath(path.join(engine, 'sc/graph.scd'))}.load;
    try {
      wire = SynthDef(\mxEqNrtWire,{ ReplaceOut.ar(0,In.ar(2,2)) });
      defs = ~mxBuildSourceDefs.(2) ++ [~mxOutputDef.(\mx_output_base),wire];
      defs = defs.select { |def| [\mx_eq_2,\mx_hpBHiPass_2,\mx_lpBLowPass_2,\mx_output_base,\mxEqNrtWire].includes(def.name) };
      if(defs.size != 5) { Error("SynthDef EQ manquante").throw };
      defs.do { |def|
        if(def.name == \mx_output_base) { def = SynthDef(def.name,def.func,metadata:(mxOfflineResponse:true)) };
        File.use(dir +/+ (def.name ++ ".scsyndef"),"wb",{ |file| file.write(def.asBytes) })
      };
      save = { |label, nodes, changes|
        var load = defs.collect { |def| [\d_load, dir +/+ (def.name ++ ".scsyndef")] };
        Score.write([[0,[\g_new,1,0,0]],[0] ++ load ++ nodes] ++ changes ++ [[${seconds(true)},[0]]],
          dir +/+ (label ++ ".osc"),(tempo:1))
      };
      {
        var wireNode = [\s_new,\mxEqNrtWire,1000,1,1];
        var nodes = [wireNode,[\s_new,\mx_eq_2,1001,1,1,\bus,0,\lowMul,0.5],
          [\s_new,\mx_hpBHiPass_2,1002,1,1,\bus,0,\enabled,1,\freq,0.22],
          [\s_new,\mx_lpBLowPass_2,1003,1,1,\bus,0,\enabled,1,\freq,0.65]];
        var switch = { |time,bypass|
          [time,[\n_set,1001,\bypass,bypass]]
        };
        var side = [\s_new,\mx_output_base,1001,1,1,\in,2,\out,0,\sideHpfEnabled,1,\sideHpfHz,800];
        save.("dry",[wireNode],[]);
        save.("filters",[wireNode,nodes[2],nodes[3]],[]);
        save.("active",nodes,[]);
        save.("bypass",nodes,[switch.(0.001,1)]);
        save.("restored",nodes,[switch.(0.001,1),switch.(0.002,0)]);
        save.("side",[side],[]);
        save.("master",[side ++ [\eqLowSolo,1,\eqMidMute,1]],[[0.001,[\n_set,1001,\eqBypass,1]]]);
      }.value;
      0.exit;
    } { |error| error.reportError; 1.exit };
  )`,
  );
  try {
    await execute(sclang, sclangArgs(conf, '0', script), { windowsHide: true, timeout: 30000, maxBuffer: 2 ** 21 });
  } catch (error) {
    throw new Error(error.stdout || error.message);
  }
  async function measure(label) {
    const wave = await renderImpulse({
      output: true,
      width: 2,
      sampleRate,
      blockSize,
      executable,
      prepare: async (file) => {
        await fs.copyFile(path.join(dir, label + '.osc'), file);
        return 'ok';
      },
    });
    return responsePoints(wave, sampleRate, true, 64);
  }
  async function compareCurves(label, reference) {
    const actual = await measure(label);
    const error = Math.max(
      ...actual.flatMap((p, i) => ['mid', 'side'].map((ch) => Math.abs(p[ch] - reference[i][ch]))),
    );
    t.diagnostic(label + ' : écart maximal ' + error + ' dB');
    assert.ok(error < 1e-6);
  }
  const dry = await measure('dry');
  assert.ok(dry.every((p) => Math.abs(p.mid) < 0.001 && Math.abs(p.side) < 0.001));
  const active = await measure('active');
  assert.ok(active[0].mid < -10 && active.at(-1).mid < -10);
  await compareCurves('bypass', await measure('filters'));
  await compareCurves('restored', active);
  const side = await measure('side');
  assert.ok(side[0].side < -50 && side.every((p) => Math.abs(p.mid) < 0.001));
  await compareCurves('master', side);
});
