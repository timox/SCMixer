import { sclang, sclangArgs, scsynth } from './helpers/supercollider.js';
import { renderLane } from '../src/runtime/lane-render.js';
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { computeServerOptions, SYNTHDEF_TIMEOUT_SECONDS } from '../src/runtime/server-options.js';
import { OUTPUT_STAGES, defaultOutput, defaultSourceProcessing } from '../src/contract/schemas.js';
import {
  outputStageEventCode,
  processingEventCode,
  sourceLaneCode,
  sourceConvergeCode,
  outputLaneCode,
  outputConvergeCode,
} from '../src/sc/commands.js';
import {
  emptySession,
  addSource,
  setSourceStage,
  setOutputStage,
  setSourcePresence,
  OPTIONAL_SOURCE_STAGES,
} from '../src/session/session-model.js';
import { reorderLane } from '../src/session/session-lanes.js';
import { sourceFixedPlan, outputFixedPlan } from '../src/sc/lane-plan.js';
import { variantSessionCode, nativeVariantFormula } from '../src/sc/variant-code.js';

import { readSynthDefGraph } from '../src/sc/synthdef-graph.js';

const here = path.dirname(fileURLToPath(import.meta.url));

// Port UDP propre au sclang de test : jamais 57120 ni 57110.
const SCLANG_TEST_PORT = '57150';
const TIMEOUT_MS = 60000;

// Le test du graphe reconstruit toute la chaîne en parallèle de la banque à 256 canaux.
const GRAPH_TIMEOUT_MS = process.platform === 'linux' ? 95000 : TIMEOUT_MS;

function runSclang(file, timeout = TIMEOUT_MS, env = process.env) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-sclang-'));
  const conf = path.join(dir, 'sclang_conf.yaml');
  return new Promise((resolve) => {
    const child = spawn(sclang, sclangArgs(conf, SCLANG_TEST_PORT, file), {
      windowsHide: true,
      env,
      detached: process.platform === 'linux',
    });
    let output = '';
    let timedOut = false;
    const collect = (chunk) => {
      output += String(chunk);
    };
    child.stdout.on('data', collect);
    child.stderr.on('data', collect);
    const timer = setTimeout(() => {
      timedOut = true;
      // Arrête uniquement les processus lancés par ce test.
      if (process.platform === 'linux' && child.pid) {
        try {
          process.kill(-child.pid, 'SIGKILL');
        } catch (error) {
          if (error.code !== 'ESRCH') throw error;
        }
        return;
      }
      const pid = /MX-TEST-SCSYNTH-PID (\d+)/.exec(output)?.[1];
      if (pid) {
        try {
          execFileSync('taskkill', ['/PID', pid, '/F']);
        } catch {
          /* déjà arrêté */
        }
      }
      child.kill();
    }, timeout);
    child.on('close', (code) => {
      clearTimeout(timer);
      fs.rmSync(dir, { recursive: true, force: true });
      resolve({ code, output, timedOut });
    });
  });
}

/** Étages facultatifs présents (sauf filtres) : le graphe d'avant le couloir vide, que ce test vérifie. */
function withStages(processing) {
  for (const stage of ['smoothing', 'inputCompressor', 'eq', 'pitch', 'bandCompressor'])
    processing[stage].inserted = true;
  return processing;
}

/**
 * Script d'amorce : ~mxFixture porte le traitement par défaut et les étages de sortie par défaut du contrat
 * (noms de contrôles produits par src/sc/commands.js), puis charge le test sclang.
 */
function fixtureScript(testFile) {
  const outputs = OUTPUT_STAGES.map((stage) => `${stage}: ${outputStageEventCode(stage, defaultOutput()[stage])}`).join(
    ', ',
  );
  const forward = testFile.split(path.sep).join('/');
  // Traitement des sources du test : étages fixes présents (chaîne d'avant le couloir vide), passe-haut inséré.
  const processing = withStages(defaultSourceProcessing());
  processing.hp.inserted = true;
  const model = processing.hp.model;
  const session = {
    sources: [{ id: 'src-1', width: 1, processing }],
    outputs: { master: defaultOutput(), cue: defaultOutput() },
  };
  const custom = structuredClone(session);
  custom.sources[0].variants = {
    hp: {
      model,
      scope: 'source',
      stage: 'hp',
      def: 'mx_variant_test_{width}',
      formula: `(${nativeVariantFormula('source', 'hp', model)}) * gain_perso`,
      controls: [{ name: 'gain_perso', default: 1, min: 0, max: 2 }],
      values: { gain_perso: 0.5 },
    },
  };
  const adjusted = structuredClone(custom);
  adjusted.sources[0].variants.hp.values.gain_perso = 0.25;
  // Plan de couloir (lot 2b) : séquence d'opérations calculées par le moteur pour une source src-7.
  const base = { ...emptySession(), nextSourceSeq: 7 };
  // Couloir vide (source neuve : lecture, gain, mix), puis tous ses étages fixes insérés.
  const empty = addSource(base, { name: 'Ops', firstChannel: 1, width: 3 }).session;
  const s0 = OPTIONAL_SOURCE_STAGES.filter((stage) => !['hp', 'lp'].includes(stage)).reduce(
    (s, stage) => setSourcePresence(s, 'src-7', stage, true),
    empty,
  );
  const lane = (s) => s.lanes.find((l) => l.sourceId === 'src-7');
  const step = (s, stage) => lane(s).steps.find((x) => x.stage === stage);
  let s1 = setSourceStage(s0, 'src-7', 'hp', { inserted: true, enabled: true, model: 'RHPF' }, true);
  s1 = setSourceStage(s1, 'src-7', 'lp', { inserted: true, enabled: true }, true);
  s1 = setSourceStage(s1, 'src-7', 'eq', { low: 0.7 }, true);
  const s2 = reorderLane(s1, lane(s1), step(s1, 'smoothing'), step(s1, 'eq').id);
  const s3 = setSourceStage(s2, 'src-7', 'pitch', { windowSize: 0.1, blend: 0.5 }, true);
  const ops = [
    [sourceConvergeCode(empty, 'src-7'), empty, false],
    [sourceLaneCode(s0, empty), s0, false],
    [sourceLaneCode(s1, s0), s1, false],
    [sourceLaneCode(s2, s1), s2, true],
    [sourceLaneCode(s3, s2), s3, false],
    [sourceLaneCode(s0, s3), s0, false],
    [sourceLaneCode(empty, s0), empty, false],
  ].map(
    ([code, s, stable]) =>
      `(code: { ${code} }, defs: [${sourceFixedPlan(lane(s))
        .map((n) => '\\' + n.def)
        .join(', ')}], stable: ${stable})`,
  );
  // Plan de couloir (lot 2c) : séquence d'opérations sur Master (volume 0 comme le reste du test).
  const m0 = setOutputStage(emptySession(), 'master', 'mix', { volume: 0 }, true);
  let m1 = setOutputStage(m0, 'master', 'compressor', { inserted: true, model: 'CompanderD' }, true);
  m1 = setOutputStage(m1, 'master', 'limiter', { inserted: true, enabled: true }, true);
  const m2 = setOutputStage(m1, 'master', 'limiter', { durMs: 20 }, true);
  const m3 = setOutputStage(m2, 'master', 'eq', { low: 0.6 }, true);
  const master = (s) => s.lanes.find((l) => l.outputId === 'master');
  const outputOps = [
    [outputConvergeCode(m0, 'master'), m0],
    [outputLaneCode(m1, m0), m1],
    [outputLaneCode(m2, m1), m2],
    [outputLaneCode(m3, m2), m3],
    [outputLaneCode(m0, m3), m0],
  ].map(
    ([code, s]) =>
      `(code: { ${code} }, defs: [${outputFixedPlan(master(s))
        .map((n) => JSON.stringify(n.def))
        .join(', ')}, "mx_output_writer"])`,
  );
  return `~mxFixture = (proc: ${processingEventCode(withStages(defaultSourceProcessing()))}, outputs: (${outputs}),
    adjustCopy: { ${variantSessionCode(adjusted, custom)} },
    applyCopy: { ${variantSessionCode(custom, session)} }, restoreNative: { ${variantSessionCode(session, custom)} },
    opsProc: ${processingEventCode(empty.sources[0].processing)}, sourceOps: [${ops.join(', ')}],
    outputOps: [${outputOps.join(', ')}]);
    "${forward}".load;\n`;
}

async function runWithFixture(testFile) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-fixture-'));
  const file = path.join(dir, 'fixture.scd');
  fs.writeFileSync(file, '~mxOfflineDir = thisProcess.nowExecutingPath.dirname;\n' + fixtureScript(testFile), 'utf8');
  try {
    const result = await runSclang(file, GRAPH_TIMEOUT_MS);
    if (result.output.includes('MX-TEST-OK')) {
      const duration = /MX-TEST-RENDER (\d+\|input)/.exec(result.output)?.[1];
      const frames = Number(duration?.split('|')[0]);
      assert.ok(frames > 0);
      // Même fichier externe, même source en pause. Seul le gain du Master double.
      const master = /MX-MASTER (\d+\|master\|2\|32000\|32000)/.exec(result.output)?.[1];
      assert.ok(master);
      const wide = /MX-WIDE (4096\|masterDisk\|16\|\d+\|4096)/.exec(result.output)?.[1];
      assert.ok(wide);
      const peaks = [];
      for (const i of [0, 1, 2, 3]) {
        const multichannel = i >= 2;
        const name = multichannel ? 'wide' + (i - 2) : 'master' + i;
        const output = path.join(dir, 'out' + i + '.wav');
        const stages = new Set();
        await renderLane({
          onProgress: ({ stage }) => stages.add(stage),
          file: output,
          input: path.join(dir, multichannel ? 'wide-input.wav' : 'master-input.wav'),
          interpolation: 'sinc',
          channels: 2,
          sampleRate: frames,
          sampleFormat: 'float',
          options: { blockSize: 64, numAudioBusChannels: 2048, numWireBufs: 256, maxNodes: 1024, memSize: 65536 },
          signal: AbortSignal.timeout(10000),
          executable: scsynth,
          prepare: (score) => {
            for (const ext of multichannel || frames === 32000 ? [''] : ['', '.decode'])
              fs.copyFileSync(path.join(dir, name + '.osc' + ext), score + ext);
            return multichannel ? wide : master;
          },
        });
        assert.deepEqual(
          [...stages],
          multichannel || frames === 32000 ? ['render', 'finish'] : ['decode', 'convert', 'render', 'finish'],
        );
        const wave = fs.readFileSync(output);
        const start = wave.indexOf('data') + 8;
        if (multichannel) {
          assert.equal(wave.length - start, 4096 * 8);
          // La coupure doit être totale, et le premier échantillon non coupé doit
          // déjà avoir son niveau nominal, sans fondu de création de source.
          const steady = wave.readFloatLE(start + 2048 * 8);
          if (i === 2) assert.ok(steady > 0.01);
          for (let offset = start; offset < wave.length; offset += 4)
            assert.ok(Math.abs(wave.readFloatLE(offset) - (i === 2 ? steady : 0)) < 0.0001);
          continue;
        }
        assert.equal(wave.length - start, frames * 8);
        let peak = 0;
        for (let n = Math.floor(frames / 2); n < frames - 128; n++)
          peak = Math.max(peak, Math.abs(wave.readFloatLE(start + n * 8)));
        peaks.push(peak);
      }
      assert.ok(peaks[0] > 0.001 && Math.abs(peaks[1] / peaks[0] - 2) < 0.01, JSON.stringify(peaks));
      // Source écrêtée, puis lecteur de couloir avec son propre niveau et un gain en aval.
      for (const [name, expected] of [
        ['score', 0.1 * Math.tanh(0.5)],
        ['reader', 0.25 * 0.5 * 0.25],
      ]) {
        const output = path.join(dir, name + '.wav');
        await renderLane({
          file: output,
          input: path.join(dir, 'mx-source-file-test.wav'),
          channels: 2,
          sampleRate: frames,
          sampleFormat: 'float',
          options: { blockSize: 64, numAudioBusChannels: 2048, numWireBufs: 256, maxNodes: 1024, memSize: 65536 },
          signal: AbortSignal.timeout(8000),
          executable: scsynth,
          prepare: (score) => {
            fs.copyFileSync(path.join(dir, name + '.osc'), score);
            return duration;
          },
        });
        const wave = fs.readFileSync(output);
        const start = wave.indexOf('data') + 8;
        assert.equal(wave.length - start, frames * 8);
        for (let i = 128; i < frames - 128; i++)
          for (const offset of [0, 4])
            assert.ok(Math.abs(wave.readFloatLE(start + i * 8 + offset) - expected) < 0.001, name + ' trame ' + i);
      }
    }
    return result;
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

test(
  'graphe SuperCollider : sources par largeur, ordre des étages, retrait',
  { timeout: GRAPH_TIMEOUT_MS + 10000 },
  async (t) => {
    const { output, timedOut } = await runWithFixture(path.resolve(here, 'sc', 'source-defs.scd'));
    const verdict = output.split(/\r?\n/).filter((line) => line.startsWith('MX-TEST-'));
    const measurement = verdict.find((line) => line.startsWith('MX-TEST-MOVE '));
    if (measurement) t.diagnostic(measurement);
    assert.equal(timedOut, false, `sclang n'a pas terminé en ${GRAPH_TIMEOUT_MS} ms\n${output.slice(-4000)}`);
    assert.ok(
      verdict.includes('MX-TEST-OK'),
      `verdict absent ou en échec : ${verdict.join(' | ')}\n${output.slice(-4000)}`,
    );
  },
);

test(
  'isolation audio : activation des trois bandes et envois Master, Cue et matrice',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'source-isolation.scd'));
    assert.equal(timedOut, false, output.slice(-4000));
    assert.match(output, /^MX-TEST-OK$/m, output.slice(-4000));
  },
);

test(
  'matrice réelle : sommation, ordre, refus avant/après basculement et nettoyage',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'lane-matrix-lab.scd'), TIMEOUT_MS, {
      ...process.env,
      SCMIXER_MATRIX_PORT: '57157',
    });
    assert.equal(timedOut, false, output.slice(-4000));
    assert.match(output, /^MX-MATRIX-PASS$/m, output.slice(-4000));
  },
);

test(
  'visualisation SuperCollider : fenêtres alignées, niveaux pré/post et libération des ressources',
  {
    timeout: TIMEOUT_MS + 10000,
    // La continuité du curseur dépend d'une horloge audio régulière : une carte son virtuelle de CI ne la garantit pas.
    skip: process.env.SCMIXER_VIRTUAL_AUDIO ? 'carte son virtuelle (CI) : horloge audio irrégulière' : false,
  },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'viz.scd'));
    assert.equal(timedOut, false, output.slice(-4000));
    assert.match(output, /^MX-TEST-OK$/m, output.slice(-4000));
  },
);

test(
  'spectre de couloir : bande et niveau mesurés en fin de couloir, reconstruction et arrêt sans nœud restant',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'lane-spectrum.scd'));
    assert.equal(timedOut, false, output.slice(-4000));
    assert.match(output, /^MX-TEST-OK$/m, output.slice(-4000));
  },
);

test(
  'modèles : FaustRMS indisponible si scsynth ne charge pas le plug-in ; échec /d_recv signalé',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'models.scd'));
    const verdict = output.split(/\r?\n/).filter((line) => line.startsWith('MX-TEST-'));
    assert.equal(timedOut, false, `sclang n'a pas terminé en ${TIMEOUT_MS} ms\n${output.slice(-4000)}`);
    assert.ok(
      verdict.includes('MX-TEST-OK'),
      `verdict absent ou en échec : ${verdict.join(' | ')}\n${output.slice(-4000)}`,
    );
  },
);

test(
  'bancs : compresseur (cinq cas, compression mesurée, libération) et cycle du banc EQ',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'benches.scd'));
    const verdict = output.split(/\r?\n/).filter((line) => line.startsWith('MX-TEST-'));
    assert.equal(timedOut, false, `sclang n'a pas terminé en ${TIMEOUT_MS} ms\n${output.slice(-4000)}`);
    assert.ok(
      verdict.includes('MX-TEST-OK'),
      `verdict absent ou en échec : ${verdict.join(' | ')}\n${output.slice(-4000)}`,
    );
  },
);

test(
  'enregistrement : WAV de la sortie Master (int16, int24, float), pause exclue, refus et libération',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'recording.scd'));
    const verdict = output.split(/\r?\n/).filter((line) => line.startsWith('MX-TEST-'));
    assert.equal(timedOut, false, `sclang n'a pas terminé en ${TIMEOUT_MS} ms\n${output.slice(-4000)}`);
    assert.ok(
      verdict.includes('MX-TEST-OK'),
      `verdict absent ou en échec : ${verdict.join(' | ')}\n${output.slice(-4000)}`,
    );
  },
);

/**
 * Copie d'engine.scd avec tous les jetons substitués, pour un serveur de test.
 * Port UDP 57130 -> 57143, sortie MME sans entrée matérielle (numInputBusChannels = 0 : l'ouverture
 * d'une entrée MME échoue sur ce poste). Jamais TimoxVasio, jamais les ports 57110/57120/57130.
 */
function testEngineSource(options) {
  // Copie d'engine.scd sur un serveur de test : port UDP 57130 -> 57143, sortie MME sans entrée matérielle
  // (numInputBusChannels = 0 : l'ouverture d'une entrée MME échoue sur ce poste). Les autres jetons du
  // dimensionnement sont ceux de computeServerOptions.
  const tokens = {
    __MX_SC_DIR__: path.resolve(here, '..', 'sc').replaceAll('\\', '/'),
    __MX_ONLY__: 'nil',
    __MX_WASAPI__: 'nil',
    __MX_EXCLUSIVE_PROGRAM__: 'nil',
    __MX_DEVICE__: process.env.SCMIXER_TEST_AUDIO_DEVICE ?? 'MME : Mappeur de sons Microsoft - Output',
    __MX_SAMPLE_RATE__: '48000',
    __MX_BUFFER__: '1024',
    __MX_RELAY_PORT__: '45999',
    __MX_VST_DIR__: 'nil',
    __MX_NUM_INPUTS__: '0',
    __MX_NUM_OUTPUTS__: String(options.numOutputBusChannels),
    __MX_NUM_AUDIO_BUSES__: String(options.numAudioBusChannels),
    __MX_WIRE_BUFS__: String(options.numWireBufs),
    __MX_MAX_NODES__: String(options.maxNodes),
    __MX_MEM_SIZE_KB__: String(options.memSize),
    __MX_BLOCK_SIZE__: String(options.blockSize),
    __MX_SYNTHDEF_TIMEOUT__: String(SYNTHDEF_TIMEOUT_SECONDS),
  };
  let source = fs.readFileSync(path.resolve(here, '..', 'sc', 'engine.scd'), 'utf8');
  for (const [token, value] of Object.entries(tokens)) {
    assert.ok(source.includes(token), `jeton ${token} absent d'engine.scd`);
    source = source.replaceAll(token, value);
  }
  assert.doesNotMatch(source, /__MX_/);
  assert.ok(source.includes('NetAddr("127.0.0.1", 57130)'));
  return source.replace('NetAddr("127.0.0.1", 57130)', 'NetAddr("127.0.0.1", 57143)');
}

async function runEngineSource(source) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-engine-scd-'));
  const file = path.join(dir, 'engine-test.scd');
  fs.writeFileSync(file, source, 'utf8');
  try {
    return await runSclang(file);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

test(
  'engine.scd : Bus.audio alloué avant le boot est refusé avant tout démarrage de scsynth',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    let source = testEngineSource(computeServerOptions({ sampleRate: 48000 }));
    assert.ok(source.includes('// Garde : aucune allocation'));
    source = source.replace('// Garde : aucune allocation', 'Bus.audio(s, 2);\n// Garde : aucune allocation');
    source = source.replace('var options;', 'var options;\nSystemClock.sched(6, { 0.exit; nil });');
    const { output } = await runEngineSource(source);
    assert.match(output, /Bus\.audio alloué avant le boot du serveur/, output.slice(-3000));
    assert.doesNotMatch(output, /MX-ENGINE-READY/);
    assert.doesNotMatch(output, /Booting with/);
  },
);

test(
  'engine.scd : les jetons de dimensionnement sont appliqués au serveur (serveur de test, jamais TimoxVasio)',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const options = computeServerOptions({ sampleRate: 48000 });
    let source = testEngineSource(options);
    source += `
// Épilogue de test : attend la fin du démarrage, relit les options passées à scsynth, vérifie les bus.
fork {
  var tries = 0;
  ("MX-TEST-SCSYNTH-PID " ++ s.pid).postln;
  while { ~mxBootState == 0 and: { tries < 400 } } { 0.1.wait; tries = tries + 1 };
  ("MX-TEST-BOOTSTATE " ++ ~mxBootState).postln;
  if(~mxBootState != 1) { s.quit; 1.wait; 1.exit };
  ("MX-TEST-CMDLINE " ++ s.options.asOptionsString(57143)).postln;
  ("MX-TEST-MASTER " ++ ~mxMasterBus.index ++ " FIRST " ++ s.options.firstPrivateBus).postln;
  ("MX-TEST-FAUST " ++ ~mxModels[\\FaustRMS]).postln;
  s.quit;
  1.wait;
  0.exit;
};
`;
    const { output, timedOut } = await runEngineSource(source);
    assert.equal(timedOut, false, `sclang n'a pas terminé en ${TIMEOUT_MS} ms\n${output.slice(-4000)}`);
    assert.match(output, /MX-TEST-BOOTSTATE 1/, output.slice(-4000));
    assert.match(output, /MX-ENGINE-READY/);
    // Journal des options relues depuis ServerOptions.
    const logged = /MX-ENGINE-OPTIONS (.*)/.exec(output)?.[1] ?? '';
    for (const [key, value] of Object.entries({
      numInputBusChannels: 0,
      numOutputBusChannels: 8,
      numAudioBusChannels: options.numAudioBusChannels,
      firstPrivateBus: 8,
      numWireBufs: options.numWireBufs,
      maxNodes: options.maxNodes,
      memSize: options.memSize,
      blockSize: 64,
    }))
      assert.match(logged, new RegExp(`${key}=${value}(\\s|$)`), `${key} : ${logged}`);
    // Ligne de commande effectivement passée à scsynth (-a bus audio, -w interconnexions, -n nœuds, -m mémoire, -Z tampon matériel ; -z absent = bloc de 64 par défaut).
    const cmd = /MX-TEST-CMDLINE (.*)/.exec(output)?.[1] ?? '';
    for (const flag of [
      `-a ${options.numAudioBusChannels}`,
      `-w ${options.numWireBufs}`,
      `-n ${options.maxNodes}`,
      `-m ${options.memSize}`,
      '-Z 1024',
      '-o 8',
    ]) {
      assert.ok(cmd.includes(`${flag} `) || cmd.endsWith(flag), `${flag} absent de : ${cmd}`);
    }
    assert.match(output, /MX-TEST-MASTER 8 FIRST 8/);
  },
);

test('fiche DSP : graphe compilé, entrée constante et second port du bus stéréo', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-sheet-test-'));
  try {
    const graph = await readSynthDefGraph('mx_inputGain_2', async (query) => {
      const file = path.join(dir, 'sheet.scd');
      fs.writeFileSync(
        file,
        `SynthDef(\\mx_inputGain_2, { |gain=2| Out.ar(6, In.ar(10, 2).reverse * gain) }).asSynthDesc;
        ("MX-GRAPH " ++ (${query})).postln; 0.exit;`,
      );
      const result = await runSclang(file);
      assert.match(result.output, /^MX-GRAPH ok$/m, result.output.slice(-3500));
      return 'ok';
    });
    const input = graph.nodes.find((n) => n.name === 'In');
    const output = graph.nodes.find((n) => n.name === 'Out');
    assert.equal(input.rate, 'audio');
    assert.equal(input.outputs, 2);
    assert.equal(input.calculationRate, 'ar');
    assert.deepEqual(input.inputs, [{ argument: 'bus', value: 10 }]);
    assert.deepEqual(
      output.inputs.map((port) => port.argument),
      ['bus', 'channelsArray', 'channelsArray'],
    );
    assert.equal(output.outputs, 0);
    const products = output.inputs.slice(1).map((port) => graph.nodes[port.node]);
    assert.deepEqual(
      products.map((node) => node.operator),
      ['*', '*'],
    );
    assert.deepEqual(
      products.map((node) => node.inputs.find((port) => port.node === input.id).output),
      [1, 0],
    );
    assert.deepEqual(graph.controls, [
      {
        name: 'gain',
        index: 0,
        rate: 'control',
        default: 2,
        node: graph.nodes.find((n) => n.className === 'Control').id,
        output: 0,
        setting: { scope: 'source', stage: 'input', field: 'gain' },
      },
    ]);
    assert.deepEqual(
      graph.stages.map((s) => s.stage),
      ['input'],
    );
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
test('fiche DSP : provenance des trois SynthDefs composites et identité du binaire audio', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-stage-origins-'));
  const scPath = (value) => JSON.stringify(value.replaceAll('\\', '/'));
  const names = ['mx_output_base', 'mx_in_2', 'mx_smoothing_2', 'mx_inputCompressor_2', 'mx_inputGain_2', 'mx_dyn_2'];
  try {
    const file = path.join(dir, 'compile.scd');
    const graphScript = path.resolve(here, '../sc/graph.scd');
    const exporter = path.resolve(here, '../sc/synthdef-graph.scd');
    fs.writeFileSync(
      file,
      `try {
      var build, traced, plain, audioPath;
      // Canonical identities include every input port, constant, operator and rate in the compiled path.
      audioPath = { |def, identities|
        var codes = Array.newClear(def.children.size), outputs = List.new;
        var intern = { |row|
          var key = row.asCompileString;
          identities[key] ?? { var next = identities.size; identities[key] = next; next }
        };
        var arithmetic = { |op, rate, x, y| intern.([op, rate, [x.asCompileString, y.asCompileString].sort]) };
        def.children.do { |u|
          var inputs = (u.inputs ? #[]).collect { |v|
            if(v.isNumber) { v } { [codes[v.synthIndex], v.outputIndex] }
          };
          var op = u.tryPerform(\\operator);
          // Without a second reader for the clip meter, sclang can fuse multiply and add.
          codes[u.synthIndex] = if(u.class == MulAdd) {
            var product = arithmetic.('*', u.rate, inputs[0], inputs[1]);
            arithmetic.('+', u.rate, [product, 0], inputs[2])
          } {
            if(['*','+'].includes(op)) { arithmetic.(op, u.rate, inputs[0], inputs[1]) } {
              intern.([u.class.name, u.rate, u.specialIndex, u.numOutputs, inputs])
            }
          };
          if(u.isKindOf(AbstractOut)) { outputs.add(codes[u.synthIndex]) }
        };
        outputs.asArray
      };
      ${scPath(graphScript)}.load;
      build = { [~mxOutputDef.(\\mx_output_base)] ++ ~mxBuildSourceDefs.(2) };
      traced = build.value;
      traced.do { |def|
        if(def.children.any { |u| u.class == SendPeakRMS }) {
          var nrt = SynthDef(def.name, def.func, metadata: (mxOfflineResponse: true));
          var identities = Dictionary.new;
          if(nrt.children.any { |u| u.class == SendPeakRMS }) { Error("OSC meter in NRT copy").throw };
          if(audioPath.(def, identities) != audioPath.(nrt, identities)) {
            Error("NRT audio path changed: " ++ def.name).throw
          }
        };
        def.asSynthDesc;
        ${scPath(exporter)}.load.value(def.name, ${scPath(dir)} +/+ (def.name ++ ".jsonl"))
      };
      ~mxTraceStage = { |stage, region, buildStage| buildStage.value };
      ~mxFinalizeTrace = { |def| def };
      plain = build.value;
      traced.do { |def, i|
        if(def.asBytes != plain[i].asBytes) { Error("audio graph changed: " ++ def.name).throw }
      };
      "MX-ORIGINS-OK".postln;
    } { |err| err.reportError }; 0.exit;`,
    );
    const result = await runSclang(file);
    assert.match(result.output, /^MX-ORIGINS-OK$/m, result.output.slice(-4000));
    for (const name of names) {
      const graph = await readSynthDefGraph(name, async (code) => {
        const filename = JSON.parse(/, (".*")\)$/.exec(code)[1]);
        fs.copyFileSync(path.join(dir, name + '.jsonl'), filename);
        return 'ok';
      });
      for (const stage of graph.stages) {
        assert.ok(stage.nodeIndices.length > 0, name + ' ' + stage.stage);
        assert.deepEqual(
          stage.nodeIndices,
          graph.nodes.filter((n) => n.stage === stage.stage).map((n) => n.index),
        );
        if (stage.nodeRange) assert.equal(stage.nodeRange.to - stage.nodeRange.from + 1, stage.nodeIndices.length);
        for (const index of stage.nodeIndices) {
          const range = graph.nodes[index].sourceRange;
          if (!range) continue;
          assert.ok(
            stage.sourceRanges.some((r) => r.file === range.file && r.from === range.from && r.to === range.to),
          );
          const lines = fs.readFileSync(path.resolve(here, '..', range.file), 'utf8').split(/\r?\n/);
          assert.match(lines[range.from - 1], /~mxTraceStage/);
        }
      }
      for (const control of graph.controls) {
        const node = graph.nodes[control.node];
        assert.match(node.className, /Control$/);
        assert.ok(control.output >= 0 && control.output < node.outputs);
      }
      if (graph.stages.length > 1)
        assert.equal(
          graph.nodes.find((n) => n.name === (name === 'mx_output_base' ? 'Out' : 'ReplaceOut')).stage,
          null,
        );
      if (name === 'mx_output_base') {
        assert.deepEqual(
          graph.nodes
            .filter((n) => n.className === 'HPF')
            .map((n) => n.stage)
            .sort(),
          [...Array(8).fill('eq'), 'infraHpf', 'infraHpf', 'sideHpf'],
        );
      }
      if (name === 'mx_inputGain_2') {
        const [bus, meter] = graph.controls;
        assert.equal(bus.node, meter.node);
        assert.deepEqual([bus.output, meter.output], [0, 1]);
      }
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

import { projectTopology } from '../src/contract/signal-topology.js';
import { readTopologyPorts } from '../src/runtime/topology-ports.js';

for (const vstAvailable of [false, true])
  test('topologie : les ports et largeurs proviennent de la définition compilée, VST3 ' + vstAvailable, async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-topology-test-'));
    try {
      const tree = {
        nodes: [
          { kind: 'synth', nodeId: 123, synthDef: 'test_routes' },
          { kind: 'synth', nodeId: 124, synthDef: 'test_input' },
          { kind: 'synth', nodeId: 125, synthDef: 'mx_variant_test_2' },
          { kind: 'synth', nodeId: 126, synthDef: 'unknown' },
        ],
      };
      const session = {
        sources: [
          {
            width: 2,
            variants: { hp: { scope: 'source', stage: 'hp', model: 'HPF', def: 'mx_variant_test_{width}' } },
          },
        ],
      };
      const snapshot = await readTopologyPorts(
        tree,
        async (code) => {
          const file = path.join(dir, 'read.scd');
          fs.writeFileSync(
            file,
            String.raw`var endpoint = NetAddr("127.0.0.1", NetAddr.langPort);
        SystemClock.sched(10, { 1.exit; nil });
        try {
        SynthDef(\test_routes,{ |bus=10| ReplaceOut.ar(6, In.ar(bus, 2)) }).asSynthDesc;
        SynthDef(\test_input,{ Out.ar(6, SoundIn.ar(Array.fill(4, { |i| ("inputChannel" ++ i).asSymbol.ir(i) }))) }).asSynthDesc;
        SynthDef(\mx_hpHPF_2,{ |bus=10, enabled=0| ReplaceOut.ar(bus, In.ar(bus, 2) * enabled) }).asSynthDesc;
        ~mxServer = (addr:endpoint, sendMsg:{ |self ...args| endpoint.sendMsg(*args) });
        OSCFunc({ |msg| endpoint.sendMsg(*(['/n_set',msg[1]] ++ msg.drop(2).collect { |name|
          [name, if(name.asString.beginsWith("inputChannel")) { [12,13,8,9][name.asString.last.digit] } { if(name.asSymbol == \enabled){1}{17} }]
        }.flatten)) }, '/s_get', endpoint);
        ~mxSources = Dictionary.new; ~mxOutputs = Dictionary.new; ~mxVstSlots = ${vstAvailable ? 'Dictionary.new' : 'nil'};
        fork { try { ("MX-TOPOLOGY " ++ { ${code} }.value).postln } { |err| err.reportError }; 0.exit };
        } { |err| err.reportError; 1.exit };`,
          );
          const result = await runSclang(file);
          assert.match(result.output, /^MX-TOPOLOGY ok$/m, result.output.slice(-3500));
          return 'ok';
        },
        session,
      );
      const input = snapshot.definitions.get('test_input').find((port) => port.direction === 'reads');
      const model = projectTopology(
        {
          rootId: 0,
          nodes: [
            {
              kind: 'synth',
              nodeId: 124,
              parentId: 0,
              order: 0,
              synthDef: 'test_input',
              controls: snapshot.controls.get(124),
            },
          ],
        },
        snapshot.definitions,
        new Map(),
        8,
      );
      assert.deepEqual(
        model.nodes[0].reads.map((port) => port.first).sort((a, b) => a - b),
        [16, 17, 20, 21],
        JSON.stringify(input),
      );
      assert.deepEqual(snapshot.controls.get(123), { bus: 17 });
      assert.deepEqual(snapshot.controls.get(125), { bus: 17, enabled: 1 });
      assert.deepEqual(snapshot.definitions.get('mx_variant_test_2'), [
        { direction: 'reads', address: 'bus', width: 2, type: 'In' },
        { direction: 'writes', address: 'bus', width: 2, type: 'ReplaceOut' },
      ]);
      assert.equal(snapshot.definitions.has('unknown'), false);
      assert.deepEqual(snapshot.definitions.get('test_routes'), [
        { direction: 'reads', address: 'bus', width: 2, type: 'In' },
        { direction: 'writes', address: 6, width: 2, type: 'ReplaceOut' },
      ]);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

test(
  'sorties separees : split avant volume, deux bandes et somme obligatoire dans scsynth',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { addLaneStep } = await import('../src/session/lane-steps.js');
    const { laneSplitterCode } = await import('../src/sc/lane-splitters.js');
    const session = emptySession();
    const lane = session.lanes.find((l) => l.outputId === 'master');
    const eq = lane.steps.find((step) => step.stage === 'eq');
    addLaneStep(session, lane, { type: 'splitter', after: eq.id, bands: 2, cuts: [1000] }, 24000);
    const split = lane.steps.find((step) => step.type === 'splitter');
    assert.equal(split.bands.length, 2);
    assert.equal(lane.steps.filter((step) => step.type === 'sum').length, 1);
    const band = session.lanes.find((l) => l.id === split.bands[0].laneId);
    addLaneStep(session, band, { type: 'processing', stage: 'eq' }, 24000);
    let source = testEngineSource(computeServerOptions({ sampleRate: 48000 }));
    source += String.raw`
fork {
  var tries = 0, passed = false, rows, ids;
  ("MX-TEST-SCSYNTH-PID " ++ s.pid).postln;
  try {
    while { ~mxBootState == 0 and: { tries < 400 } } { 0.1.wait; tries = tries + 1 };
    if(~mxBootState != 1) { Error("boot failed").throw };
    ${outputConvergeCode(session, 'master')};
    ${laneSplitterCode(session, null, true)};
    ids = ~mxOutputs[\master][\nodes].values.collect(_.nodeID);
    if(ids.size != 5 or: { ids.asSet.size != 5 }) { Error("stages not independent").throw };
    rows = ~mxSignalLane.("master",true).interpret[5];
    ("MX-SEPARATED-ORDER " ++ rows.collect { |row| row[1] }.asCompileString).postln;
    passed = true;
  } { |error| error.reportError };
  s.quit; 0.5.wait;
  if(passed) { 0.exit } { 1.exit };
};
`;
    const result = await runEngineSource(source);
    assert.equal(result.timedOut, false, result.output.slice(-4000));
    assert.equal(result.code, 0, result.output.slice(-4000));
    const order = JSON.parse(/MX-SEPARATED-ORDER (.*)/.exec(result.output)?.[1] ?? 'null');
    assert.ok(order, result.output.slice(-4000));
    assert.equal(order[0], 'reader');
    assert.equal(order.filter((stage) => stage === 'laneSplit').length, 1);
    assert.equal(order.filter((stage) => stage === 'laneSum').length, 1);
    assert.ok(order.indexOf('eq') < order.indexOf('laneSplit'));
    assert.ok(order.indexOf('laneSplit') < order.indexOf('laneSum'));
    assert.ok(order.indexOf('laneSum') < order.indexOf('mix'));
    assert.ok(order.indexOf('mix') < order.indexOf('clipper'));
  },
);

test(
  'tempo fixe : détection sur canal 2, grille confirmée, perte et reprise',
  { timeout: TIMEOUT_MS + 10000 },
  async () => {
    const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'beat.scd'));
    assert.equal(timedOut, false, output.slice(-4000));
    assert.match(output, /^MX-TEST-OK$/m, output.slice(-4000));
  },
);

test('grille de tempo : contretemps, dérive et phase MIDI compensée', { timeout: TIMEOUT_MS + 10000 }, async () => {
  const { output, timedOut } = await runSclang(path.resolve(here, 'sc', 'beat-grid.scd'));
  assert.equal(timedOut, false, output.slice(-4000));
  assert.match(output, /^MX-TEST-OK$/m, output.slice(-4000));
});
