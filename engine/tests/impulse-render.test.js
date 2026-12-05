import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';
import { outputControls } from '../src/contract/controls.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';
import { processingEventCode, toScEvent } from '../src/sc/commands.js';
import { variantSessionCode, nativeVariantFormula } from '../src/sc/variant-code.js';
import { renderImpulse } from '../src/runtime/impulse-render.js';
import { responsePoints, measuredMarks, warmupFrames, impulseFrames } from '../src/runtime/impulse-spectrum.js';

const execute = promisify(execFile);
const engine = fileURLToPath(new URL('../', import.meta.url));
const sclang = process.env.SCLANG_PATH || 'C:/Program Files/SuperCollider-3.14.1/sclang.exe';
const executable = process.env.SCSYNTH_PATH || path.join(path.dirname(sclang), 'scsynth.exe');
const scPath = value => JSON.stringify(value.replaceAll('\\', '/'));
const sampleRate = 48000, blockSize = 64;
const seconds = output => ((warmupFrames + impulseFrames) * (output ? 2 : 1) + blockSize) / sampleRate;

test('réponse réelle : source, variante chargée, aperçu isolé, parité Qt et sorties Mid/Side', async t => {
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-nrt-test-'));
  t.after(() => fs.rm(dir, {recursive:true, force:true}));
  const proc = defaultSourceProcessing();
  Object.assign(proc.hp, {inserted:true, model:'BHiPass', q:Math.SQRT1_2, freq:Math.log(4)/Math.log(1000)});
  const references = JSON.parse(await fs.readFile(new URL('./fixtures/curve-reference.json', import.meta.url), 'utf8'));
  const fixture = references.find(row => row.method === 'filterResponse' && row.args[0].response.kind === 'biquad');
  const eqFixtures = references.filter(r => r.method === 'eqResponse');
  const {freq, q, mul} = fixture.args[0];
  const copy = {scope:'source', stage:'hp', model:'BHiPass', def:'mx_variant_nrt_{width}',
    formula:`(${nativeVariantFormula('source', 'hp', 'BHiPass')}) * 0.5`};
  const source = {id:'src-1', width:1, processing:proc, variants:{hp:copy}};
  const installVariant = variantSessionCode({sources:[source], outputs:{master:{},cue:{}}});
  const script = path.join(dir,'snapshot.scd');
  const conf = path.join(dir,'sclang_conf.yaml');
  await fs.writeFile(conf,`includePaths:\n  - '${path.join(engine,'sc/plugins').replaceAll('\\','/')}'\nexcludePaths: []\npostInlineWarnings: false\n`);
  await fs.writeFile(script,String.raw`(
    var server = Server(\mxNrtTest, NetAddr("127.0.0.1", 57331));
    var snapshot, capture, getControl, done = false;
    var finish = { |code| if(done.not) { done = true; server.quit; SystemClock.sched(0.7, {code.exit;nil}) } };
    Server.default = server;
    server.options.device = "MME : Mappeur de sons Microsoft - Output";
    server.options.ugenPluginsPath = [Platform.resourceDir +/+ "plugins", ${scPath(path.join(engine,'sc/plugins'))}];
    server.options.sampleRate = ${sampleRate};
    server.options.numInputBusChannels = 0;
    server.options.numOutputBusChannels = 8;
    ~mxSynthDefTimeout = 5;
    ${scPath(path.join(engine,'sc/graph.scd'))}.load;
    snapshot = ${scPath(path.join(engine,'sc/response-score.scd'))}.load;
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
        var hp, before, after, base;
        if(server.sampleRate != ${sampleRate}) { Error("fréquence du serveur de test inattendue").throw };
        ~mxInit.(server, 1);
        // Silence physique garanti pour ce serveur de test, y compris pendant les instantanés.
        ~mxOutputs.values.do { |output| output[\writer].run(false) };
        ~mxAddSource.("src-1", 0, [1], 1, ${processingEventCode(proc)});
        hp = ~mxSource.("src-1")[\nodes][\hp];
        capture.("flat");
        hp.set(\enabled, 1); server.sync;
        before = getControl.(hp, \freq);
        capture.("highpass");
        capture.("parity", false, (hp: ${toScEvent({freq,q,mul})}));
        capture.("parity4", false, (hp: (freq: ${freq}, q: ${q}, mul: ${mul}, definition: \mx_hpBHiPass4_1)));
        capture.("resonant", false, (hp: (definition: \mx_hpRHPF_1, q: 4)));
        after = getControl.(hp, \freq);
        if((after != before) or: { getControl.(hp, \mul) != 1 }) { Error("live HP changed").throw };
        ${installVariant};
        ~mxSource.("src-1")[\nodes][\hp].set(\enabled, 1); server.sync;
        capture.("variant");
        capture.("outputFlat", true);
        ${eqFixtures.map((ref,i) => `capture.("outputEq${i}", true, (base: ${toScEvent(outputControls('eq', ref.args[0]))}));`).join(' ')}
        capture.("outputInfra", true, (base: (infraHpfEnabled: 1, infraHpfHz: 120, infraHpfMul: 0.9)));
        capture.("outputSide", true, (base: (sideHpfEnabled: 1, sideHpfHz: 800)));
        if(getControl.(~mxOutputs[\master][\nodes][\base], \sideHpfEnabled) != 0) { Error("live Side changed").throw };
        base = ~mxOutputs[\master][\nodes][\base];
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
        "MX-NRT-SNAPSHOT-OK".postln; finish.(0)
      } { |error| error.reportError; finish.(1) }
    });
  )`);
  try {
    const {stdout} = await execute(sclang, ['-a','--include-path',path.join(path.dirname(sclang),'SCClassLibrary'),
      '-u','57332','-l',conf,script], {windowsHide:true, timeout:45000, maxBuffer:2**21});
    assert.match(stdout,/MX-NRT-SNAPSHOT-OK/);
  } catch (error) { throw Error((error.stdout || '') + (error.stderr || '') + error.message, {cause:error}); }
  // The queried server has quit. All scores can still render from their captured definitions.
  async function measure(label, output=false, count=256) {
    const start = performance.now();
    const wave = await renderImpulse({target:output ? 'master' : 'src-1', output, width:output ? 2 : 1,
      sampleRate, blockSize, executable, prepare: async (filename, duration) => {
        assert.equal(duration, seconds(output));
        await fs.copyFile(path.join(dir,label + '.osc'), filename);
        return 'ok';
      }});
    const points = responsePoints(wave,sampleRate,output,count);
    t.diagnostic(label + ' rendu NRT + FFT ' + (performance.now()-start).toFixed(1) + ' ms');
    return points;
  }
  const flat = await measure('flat');
  assert.ok(flat.every(p => Number.isFinite(p.mid) && Math.abs(p.mid) < 0.1), JSON.stringify(flat.slice(0,3)));
  const hp = await measure('highpass');
  const cutoff = measuredMarks(hp).find(mark => mark.kind === 'cutoff');
  assert.ok(cutoff && Math.abs(cutoff.hz / 80 - 1) < 0.02, JSON.stringify(cutoff));
  const parity = await measure('parity',false,fixture.expected.length);
  const error = Math.max(...parity.map((p,i) => Math.abs(p.mid - fixture.expected[i].hpDb)));
  t.diagnostic('écart maximal BHiPass / CurveMath Qt sur les 13 fréquences : ' + error.toFixed(3) + ' dB');
  assert.ok(error < 0.5);
  const parity4 = await measure('parity4',false,fixture.expected.length);
  const twoSections = references.find(r => r.method === 'filterResponse' && r.args[0].response.sections === 2);
  const fourthOrderError = Math.max(...parity4.map((p,i) => Math.abs(p.mid - twoSections.expected[i].hpDb)));
  t.diagnostic('écart maximal BHiPass4 / CurveMath Qt : ' + fourthOrderError.toFixed(3) + ' dB');
  assert.ok(parity4.every((p,i) => twoSections.expected[i].hpDb < -80 || Math.abs(p.mid - twoSections.expected[i].hpDb) < 0.5));
  const resonant = await measure('resonant');
  assert.ok(Math.max(...resonant.map(p => p.mid)) > 8);
  const variant = await measure('variant');
  assert.ok(variant.every((p,i) => Math.abs((p.mid - hp[i].mid) + 6.0206) < 0.1));
  const outputFlat = await measure('outputFlat',true);
  assert.ok(outputFlat.every(p => Math.abs(p.mid) < 0.1 && Math.abs(p.side) < 0.1));
  for (const [index, ref] of eqFixtures.entries()) {
    const eq = await measure('outputEq'+index,true,ref.expected.length);
    const difference = Math.max(...eq.map((p,i) => Math.abs(p.mid - ref.expected[i].db)));
    t.diagnostic('écart maximal EQ ' + ref.label + ' / CurveMath Qt : ' + difference.toFixed(3) + ' dB');
    assert.ok(eq.every(p => Number.isFinite(p.mid) && (Math.abs(p.mid - p.side) < 0.15 || (p.mid < -80 && p.side < -80))));
    const worst = eq.find((p,i) => Math.abs(p.mid - ref.expected[i].db) === difference);
    t.diagnostic('écart maximal à ' + worst.hz.toFixed(1) + ' Hz, mesure ' + worst.mid.toFixed(2) + ' dB');
    for (const [i, p] of eq.entries()) {
      // The reference is a point response, the capture averages a 1/24-octave band.
      const nearNotch = ref.args[0].band1Notch && Math.abs(Math.log2(p.hz / ref.args[0].band1Freq)) < 1 / 24;
      if (nearNotch) assert.ok(p.mid < -20);
      else if (ref.expected[i].db < -80) assert.ok(p.mid < -75);
      else assert.ok(Math.abs(p.mid - ref.expected[i].db) < 0.5, ref.label + ' at ' + p.hz + ' Hz');
    }
  }
  const infra = await measure('outputInfra',true,fixture.expected.length);
  const infraRef = references.find(r => r.method === 'highPassResponse');
  const infraError = Math.max(...infra.map((p,i) => Math.abs(p.mid - infraRef.expected[i].db)));
  t.diagnostic('écart maximal HPF de sortie / CurveMath Qt : ' + infraError.toFixed(3) + ' dB');
  assert.ok(infraError < 0.5);
  const solos = [];
  for (const stage of ['eqLowSolo','eqMidSolo','eqHighSolo']) {
    const points = await measure(stage,true);
    const levels = [40,1100,16000].map(hz => points.reduce((a,b) =>
      Math.abs(a.hz - hz) < Math.abs(b.hz - hz) ? a : b).mid);
    t.diagnostic(stage + ' à 40, 1100, 16000 Hz : ' + levels.map(v => v.toFixed(2)).join(', ') + ' dB');
    levels.forEach((v,i) => assert.ok(i === solos.length ? Math.abs(v) < 0.15 : v < -24, stage + ' ' + levels));
    solos.push(points);
  }
  const muted = await measure('twoSolosWithMidMuted',true);
  assert.deepEqual(muted,solos[0]);
  assert.deepEqual(await measure('solosOff',true),outputFlat);
  const highMuted = await measure('highMuteOnly',true);
  assert.ok(Math.abs(highMuted[0].mid) < 0.1 && highMuted.at(-1).mid < -40);
  t.diagnostic('coupure aiguë seule : ' + highMuted[0].mid.toFixed(2) + ' dB à 20 Hz, '
    + highMuted.at(-1).mid.toFixed(2) + ' dB à 20 kHz');
  const side = await measure('outputSide',true);
  assert.ok(side.every(p => Math.abs(p.mid) < 0.1) && side[0].side < -50 && side.at(-1).side > -0.1);
});
