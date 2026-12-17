import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  computeServerOptions,
  wireBufsNeeded,
  serverNeeds,
  assertSessionFitsSizing,
  DEFAULT_SIZING,
} from '../src/runtime/server-options.js';
import { emptySession, addSource } from '../src/session/session-model.js';

test('dimensionnement par défaut (256 sources, largeur 256, 48 kHz) : valeurs épinglées', () => {
  assert.deepEqual(computeServerOptions({}), {
    numInputBusChannels: 256,
    numOutputBusChannels: 8,
    numAudioBusChannels: 1024, // besoin 784 (264 + 8 + 256 + 256), puissance de deux suivante
    numWireBufs: 2048, // besoin mesuré 1540 (mx_dyn_256), marge 25 % = 1925, puissance de deux suivante
    maxNodes: 8192, // besoin 11 x 256 + 24 = 2840, marge 50 % = 4260, puissance de deux suivante
    memSize: 163840, // Ko : 106 576 060 octets de besoin (dont une sonde transitoire de largeur 256 ; Synths mis à l'échelle des UGens de 8b-2) x 1,5, arrondi au multiple de 8192 Ko
    blockSize: 64,
  });
});

test("les besoins sont ceux de l'audit : bus 784, interconnexions 1540, nœuds 2840", () => {
  const needs = serverNeeds({ maxSourceWidth: 256, maxSources: 256 });
  assert.equal(needs.audioBuses, 784);
  assert.equal(needs.wireBufs, 1540);
  assert.equal(needs.nodes, 2840);
  assert.equal(needs.firstPrivateBus, 264);
});

test('wireBufsNeeded : borne mesurée par sclang (6 w + 4, au moins 14 pour les SynthDefs de sortie)', () => {
  assert.equal(wireBufsNeeded(256), 1540);
  assert.equal(wireBufsNeeded(64), 388);
  assert.equal(wireBufsNeeded(8), 52);
  assert.equal(wireBufsNeeded(1), 14);
});

test('dimensionnement minimal : les plafonds de SuperCollider servent de plancher pour les nœuds et les tampons', () => {
  const o = computeServerOptions({ maxSourceWidth: 1, maxSources: 1 });
  assert.equal(o.numAudioBusChannels, 512); // 264 + 8 + 1 + 1 = 274
  assert.equal(o.numWireBufs, 64); // plancher = défaut ServerOptions
  assert.equal(o.maxNodes, 1024); // plancher = défaut ServerOptions
  assert.ok(o.memSize >= 8192);
});

test("la mémoire temps réel croît avec la fréquence d'échantillonnage (tampons de PitchShift et de DelayN)", () => {
  const at = (sampleRate) => computeServerOptions({ sampleRate }).memSize;
  assert.ok(at(96000) > at(48000));
  assert.ok(at(192000) > at(96000));
  assert.equal(at(44100), at(48000)); // même puissance de deux de tampon, même arrondi
});

test('mêmes paramètres, mêmes valeurs ; entrées invalides refusées', () => {
  assert.deepEqual(
    computeServerOptions({ maxSourceWidth: 64, maxSources: 32 }),
    computeServerOptions({ maxSourceWidth: 64, maxSources: 32 }),
  );
  for (const bad of [
    { maxSourceWidth: 0 },
    { maxSourceWidth: 257 },
    { maxSources: 0 },
    { maxSources: 257 },
    { maxSources: 1.5 },
    { sampleRate: 100 },
  ]) {
    assert.throws(() => computeServerOptions(bad), RangeError, JSON.stringify(bad));
  }
});

test('DEFAULT_SIZING reprend les bornes du contrat (256 canaux, 256 sources)', () => {
  assert.deepEqual(DEFAULT_SIZING, { maxSourceWidth: 256, maxSources: 256 });
});

test('garde : une session au-delà du dimensionnement est refusée par ENGINE_RESTART_REQUIRED (409)', () => {
  let session = emptySession();
  session = addSource(session, { name: 'A', firstChannel: 1, width: 2 }).session;
  session = addSource(session, { name: 'B', firstChannel: 3, width: 4 }).session;
  assertSessionFitsSizing(session, { maxSourceWidth: 4, maxSources: 2 });
  assert.throws(
    () => assertSessionFitsSizing(session, { maxSourceWidth: 3, maxSources: 2 }),
    (e) =>
      e.code === 'ENGINE_RESTART_REQUIRED' &&
      e.status === 409 &&
      /largeur/i.test(e.message) &&
      /redémarr/i.test(e.message),
  );
  assert.throws(
    () => assertSessionFitsSizing(session, { maxSourceWidth: 4, maxSources: 1 }),
    (e) => e.code === 'ENGINE_RESTART_REQUIRED' && e.status === 409 && /sources/i.test(e.message),
  );
});

// --- Mesure par sclang (sans serveur) : le dimensionnement doit majorer chaque SynthDef mesuré. ---
const here = path.dirname(fileURLToPath(import.meta.url));
const sclang = process.env.SCLANG_PATH || 'C:\\Program Files\\SuperCollider-3.14.1\\sclang.exe';
// Port UDP propre à ce sclang : ni 57120 ni 57150 (autre test d'intégration).
const WIRE_TEST_PORT = '57151';

// La construction de toute la banque à 256 canaux peut dépasser 100 s dans la suite complète.
const WIRE_MEASURE_TIMEOUT_MS = 240_000;
test(
  'numWireBufs majore le maximum mesuré de chaque SynthDef (sclang sans serveur)',
  { timeout: WIRE_MEASURE_TIMEOUT_MS + 10000 },
  async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-wire-'));
    const conf = path.join(dir, 'sclang_conf.yaml');
    fs.writeFileSync(
      conf,
      `includePaths:\n  - '${path.resolve(here, '..', 'sc', 'plugins')}'\nexcludePaths: []\npostInlineWarnings: false\n`,
    );
    const result = await new Promise((resolve) => {
      const library = path.join(path.dirname(sclang), 'SCClassLibrary');
      const child = spawn(
        sclang,
        ['-a', '--include-path', library, '-u', WIRE_TEST_PORT, '-l', conf, path.resolve(here, 'sc', 'wirebufs.scd')],
        { windowsHide: true },
      );
      let output = '';
      const collect = (c) => {
        output += String(c);
      };
      child.stdout.on('data', collect);
      child.stderr.on('data', collect);
      const timer = setTimeout(() => child.kill(), WIRE_MEASURE_TIMEOUT_MS);
      child.on('close', () => {
        clearTimeout(timer);
        resolve(output);
      });
    });
    fs.rmSync(dir, { recursive: true, force: true });
    assert.match(result, /MX-TEST-OK/, result.slice(-2000));
    const rows = [...result.matchAll(/^MX-WIRE (\d+) (\S+) (\d+)/gm)].map((m) => ({
      width: Number(m[1]),
      name: m[2],
      max: Number(m[3]),
    }));
    assert.ok(
      rows.some((r) => r.width === 256 && r.name === 'mx_dyn_256' && r.max === 1540),
      'mx_dyn_256 doit mesurer 1540',
    );
    for (const row of rows) {
      const bound = wireBufsNeeded(row.width);
      assert.ok(row.max <= bound, `${row.name} : mesure ${row.max} > borne ${bound}`);
    }
    const widest = Math.max(...rows.filter((r) => r.width > 0).map((r) => r.max));
    assert.ok(computeServerOptions({}).numWireBufs >= widest * 1.25);
  },
);

test('entrées ouvertes : canal le plus haut de la session, une paire au moins, bus privés décalés', async () => {
  const { inputChannelsNeeded } = await import('../src/runtime/server-options.js');
  assert.equal(inputChannelsNeeded({ sources: [] }), 2);
  assert.equal(
    inputChannelsNeeded({
      sources: [
        {
          inputs: [
            { first: 1, width: 2 },
            { first: 13, width: 1 },
          ],
        },
        { inputs: [{ first: 5, width: 2 }] },
      ],
    }),
    13,
  );
  const options = computeServerOptions({ inputChannels: 13 });
  assert.equal(options.numInputBusChannels, 13);
  assert.equal(serverNeeds({ inputChannels: 13 }).firstPrivateBus, 21);
  assert.throws(() => computeServerOptions({ inputChannels: 257 }), RangeError);
});
