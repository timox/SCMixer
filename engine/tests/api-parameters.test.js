import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { z } from 'zod';
import { BeatCue, LaneTone, LaneClip, LaneFile, LaneRecord, defaultLaneClip } from '../src/contract/lanes.js';
import { startHarness } from './helpers/api-harness.js';
import {
  SourceProcessing,
  Output,
  EqBench,
  defaultSourceProcessing,
  defaultOutput,
  defaultEqBench,
} from '../src/contract/schemas.js';
import { buildParameterCatalog } from '../src/contract/descriptors.js';

test('aide locale SuperCollider : lit la classe du moteur configuré et affiche ses arguments', async (t) => {
  const scDir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-sc-help-'));
  t.after(() => fs.rm(scDir, { recursive: true, force: true }));
  const classes = path.join(scDir, 'HelpSource', 'Classes');
  await fs.mkdir(classes, { recursive: true });
  await fs.writeFile(
    path.join(classes, 'SOS.schelp'),
    'class:: SOS\nsummary:: Filtre\nmethod:: ar, kr\nargument:: a0\nCoefficient local\ncode::valeur:: du filtre.\nWARNING: borne\ncode::\n1 < 2\n::\n',
  );
  const h = await startHarness({ running: false, engineOptions: { scDir } });
  t.after(() => h.close());
  const response = await fetch(h.base + '/api/supercollider/help/SOS');
  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type'), /text\/html/);
  const structured = await fetch(h.base + '/api/supercollider/help/SOS?format=json');
  assert.deepEqual(await structured.json(), {
    title: 'SOS',
    summary: 'Filtre',
    description: '',
    methods: ['ar', 'kr'],
    arguments: [{ name: 'a0', text: 'Coefficient local valeur du filtre.' }],
    warnings: ['borne'],
    examples: ['1 < 2'],
  });
  const html = await response.text();
  assert.match(html, /<h2>a0<\/h2>/);
  assert.match(html, /Coefficient local/);
  assert.match(html, /<pre>1 &lt; 2<\/pre>/);
  assert.equal((await fetch(h.base + '/api/supercollider/help/%2e%2e%2fSOS')).status, 404);
});

/** Chemins feuilles d'un schéma zod objet, sous la forme « a.b.c ». */
function leaves(schema, prefix = '') {
  if (schema.unwrap?.().shape) schema = schema.unwrap();
  if (!schema.shape) return [prefix];
  return Object.keys(schema.shape).flatMap((key) => leaves(schema.shape[key], prefix ? `${prefix}.${key}` : key));
}

function schemaAt(schema, dotted) {
  return dotted.split('.').reduce((s, k) => (s.shape || s.unwrap().shape)[k], schema);
}

function valueAt(obj, dotted) {
  return dotted.split('.').reduce((o, k) => o[k], obj);
}

/** Descripteurs à plat : « groupe.champ » (source) ou « étage.champ » (sortie) -> Field. */
function flatten(catalog) {
  const out = new Map();
  for (const [scope, stages] of Object.entries(catalog)) {
    if (scope === 'sections') continue;
    for (const [stage, value] of Object.entries(stages)) {
      for (const field of value.fields ?? []) out.set(`${scope}:${stage}.${field.key}`, field);
      // Multibande : ses propres champs (présence) et ses groupes (bandes, répartition).
      if (!value.fields || stage === 'bandCompressor') {
        for (const [band, stage2] of Object.entries(value)) {
          if (['ui', 'fields', 'label'].includes(band)) continue;
          for (const field of stage2.fields) out.set(`${scope}:${stage}.${band}.${field.key}`, field);
        }
      }
    }
  }
  return out;
}

test('les sections publiées pointent sur des étages réels et couvrent les familles du catalogue', () => {
  const catalog = buildParameterCatalog();
  const paths = catalog.sections.map(({ label, path }) => {
    assert.ok(label);
    const group = path.reduce((value, key) => value[key], catalog);
    assert.ok(Object.values(group).some((stage) => Array.isArray(stage.fields)));
    return path.join('.');
  });
  assert.equal(new Set(paths).size, paths.length);
  assert.deepEqual(
    new Set(paths),
    new Set(['source', 'output', 'internalSynthDefs', 'bench', 'source.bandCompressor']),
  );
});

test('les pages de la chaîne sont publiées par le catalogue', () => {
  const { source, output } = buildParameterCatalog();
  for (const descriptor of [...Object.values(source), ...Object.values(output)]) {
    assert.ok(
      ['compact', 'eq', 'filters', 'dynamics', 'multiband', 'highpass', 'limiter'].includes(descriptor.ui.page),
    );
  }
  for (const key of ['hp', 'lp']) {
    assert.equal(source[key].ui.page, 'filters');
    assert.equal(source[key].ui.group, undefined);
  }
  assert.equal(source.smoothing.ui.page, 'compact');
  assert.equal(output.sideHpf.ui.graph, 'highPassResponse');
  assert.equal(source.mix.ui.indicator, 'stereo');
  assert.equal(output.mix.ui.indicator, undefined);
});

const SOURCE_PATHS = leaves(SourceProcessing).map((p) => `source:${p}`);
const OUTPUT_PATHS = leaves(Output).map((p) => `output:${p}`);
const BENCH_PATHS = ['bench:eq.method', 'bench:eq.low', 'bench:eq.mid', 'bench:eq.high'];

const CLICK_PATHS = [
  'internalSynthDefs:mx_beatClick.bpm',
  ...leaves(BeatCue).map((p) => 'internalSynthDefs:mx_beatClick.' + p),
  'internalSynthDefs:mx_laneBeat_{width}.lowHz',
];
const SIDECHAIN_PATHS = ['internalSynthDefs:mx_audition_key.active'];
const WET_DRY_PATHS = ['internalSynthDefs:mx_laneSum_{width}.wetPct'];
const PAIR_PATHS = ['mode', 'gain'].map((p) => 'internalSynthDefs:mx_laneTap_{width}.' + p);
const TONE_PATHS = leaves(LaneTone).map((p) => 'internalSynthDefs:mx_laneTone_{width}.' + p);
const FILE_PATHS = leaves(LaneFile).map((p) => 'internalSynthDefs:mx_laneFile_{width}.' + p);
const RECORD_PATHS = leaves(LaneRecord).map((p) => 'internalSynthDefs:mx_laneRecord_{width}.' + p);
const CLIP_PATHS = ['mx_laneClip_{width}', 'mx_laneClip2x_{width}'].flatMap((name) =>
  leaves(LaneClip).map((p) => 'internalSynthDefs:' + name + '.' + p),
);
test('écrêteur : réglages, fiche et contrôles liés dans les deux modes', () => {
  for (const name of ['mx_laneClip_{width}', 'mx_laneClip2x_{width}']) {
    const entry = buildParameterCatalog().internalSynthDefs[name];
    const keys = new Set(entry.implementation.functions.flatMap((fn) => fn.parameters.flatMap((p) => p.controls)));
    assert.deepEqual([...keys].sort(), [...leaves(LaneClip), 'channels'].sort());
    for (const field of entry.fields) assert.equal(field.default, defaultLaneClip()[field.key]);
  }
});
test('chaque champ du contrat a un descripteur, et aucun descripteur ne désigne un champ absent', () => {
  const flat = flatten(buildParameterCatalog());
  assert.deepEqual(
    [...flat.keys()].sort(),
    [
      ...SOURCE_PATHS,
      ...OUTPUT_PATHS,
      ...BENCH_PATHS,
      ...CLIP_PATHS,
      ...TONE_PATHS,
      ...PAIR_PATHS,
      ...WET_DRY_PATHS,
      ...SIDECHAIN_PATHS,
      ...CLICK_PATHS,
      ...FILE_PATHS,
      ...RECORD_PATHS,
    ].sort(),
  );
});

test('banc EQ : méthode et bandes tirées du schéma EqBench et de defaultEqBench', () => {
  const flat = flatten(buildParameterCatalog());
  const method = flat.get('bench:eq.method');
  assert.equal(method.type, 'enum');
  assert.deepEqual(method.options, EqBench.shape.method.options);
  assert.equal(method.default, defaultEqBench().method);
  for (const band of ['low', 'mid', 'high']) {
    const field = flat.get(`bench:eq.${band}`);
    const json = z.toJSONSchema(EqBench.shape.parameters.shape[band]);
    assert.equal(field.min, json.minimum);
    assert.equal(field.max, json.maximum);
    assert.equal(field.default, defaultEqBench().parameters[band]);
  }
});

test('bornes, options et défauts égaux au schéma zod et aux fonctions de défaut', () => {
  const flat = flatten(buildParameterCatalog());
  const sourceDefaults = defaultSourceProcessing();
  const outputDefaults = defaultOutput();
  for (const p of leaves(SourceProcessing)) {
    const field = flat.get(`source:${p}`);
    const json = z.toJSONSchema(schemaAt(SourceProcessing, p));
    assert.equal(field.min, json.minimum, `min ${p}`);
    assert.equal(field.max, json.maximum, `max ${p}`);
    assert.deepEqual(field.options, json.enum, `options ${p}`);
    assert.deepEqual(field.default, valueAt(sourceDefaults, p), `défaut ${p}`);
  }
  for (const p of leaves(Output)) {
    const field = flat.get(`output:${p}`);
    const json = z.toJSONSchema(schemaAt(Output, p));
    assert.equal(field.min, json.minimum, `min ${p}`);
    assert.equal(field.max, json.maximum, `max ${p}`);
    assert.deepEqual(field.options, json.enum, `options ${p}`);
    assert.deepEqual(field.default, valueAt(outputDefaults, p), `défaut ${p}`);
  }
});

test('chaque champ a un libellé et une description non vides ; les champs numériques ont une échelle', () => {
  const flat = flatten(buildParameterCatalog());
  for (const [key, field] of flat) {
    assert.ok(field.label && field.label.length > 0, `libellé ${key}`);
    assert.ok(field.description && field.description.length > 0, `description ${key}`);
    if (field.type === 'number' || field.type === 'integer') {
      assert.ok(['linear', 'log'].includes(field.scale), `échelle ${key}`);
    }
  }
});

test("les champs en Hz sont en échelle logarithmique avec l'unité Hz", () => {
  const flat = flatten(buildParameterCatalog());
  const hzFields = [
    'source:eq.lowFreq',
    'source:eq.midFreq',
    'source:eq.highFreq',
    'source:hp.minHz',
    'source:hp.maxHz',
    'source:hp.floorHz',
    'source:lp.minHz',
    'source:lp.maxHz',
    'output:eq.lowFreq',
    'output:eq.midFreq',
    'output:eq.highFreq',
    'output:infraHpf.hz',
    'output:sideHpf.hz',
    'source:bandCompressor.crossover.lowMidFreq',
    'source:bandCompressor.crossover.midHighFreq',
  ];
  for (const key of hzFields) {
    const field = flat.get(key);
    assert.ok(field, key);
    assert.equal(field.unit, 'Hz', key);
    assert.equal(field.scale, 'log', key);
  }
});

test("conditions d'usage : panLevel pour la largeur 1, gain du MoogFF, floorHz pour RHPF", () => {
  const flat = flatten(buildParameterCatalog());
  assert.deepEqual(flat.get('source:mix.panLevel').appliesTo, { width: { min: 1, max: 1 } });
  assert.deepEqual(flat.get('source:lp.gain').appliesTo, { model: ['MoogFF'] });
  assert.deepEqual(flat.get('source:hp.floorHz').appliesTo, { model: ['RHPF'] });
});

test('semitones est un entier de pas 1', () => {
  const field = flatten(buildParameterCatalog()).get('source:pitch.semitones');
  assert.equal(field.type, 'integer');
  assert.equal(field.step, 1);
});

test('les bandes paramétriques et le lissage passent par le catalogue et les schémas ordinaires', () => {
  const flat = flatten(buildParameterCatalog());
  for (const scope of ['source', 'output']) {
    assert.equal(flat.get(`${scope}:eq.band1Freq`).unit, 'Hz');
    assert.equal(flat.get(`${scope}:eq.band3Notch`).default, false);
    assert.equal(flat.get(`${scope}:eq.band3BandPass`).default, false);
  }
  const previous = defaultSourceProcessing();
  delete previous.smoothing;
  assert.equal(SourceProcessing.parse(previous).smoothing.enabled, false);
  assert.equal(flat.get('source:smoothing.amount').default, 0.5);
  assert.equal(SourceProcessing.shape.eq.safeParse({ ...previous.eq, band1Freq: 0 }).success, false);
});

test('GET /api/parameters : options selon les modèles chargés', async (t) => {
  const h = await startHarness({ running: false });
  t.after(() => h.close());
  let r = await h.call('GET', '/api/parameters');
  assert.equal(r.status, 200);
  const key = r.body.internalSynthDefs.mx_audition_key;
  assert.equal(flatten(r.body).get(SIDECHAIN_PATHS[0]).default, true);
  assert.match(key.implementation.code, /\* connected/);
  assert.ok(key.implementation.functions.some((f) => f.parameters.some((p) => p.controls.includes('active'))));
  const { min, max, step, default: wet, unit } = flatten(r.body).get(WET_DRY_PATHS[0]);
  assert.deepEqual([min, max, step, wet, unit], [0, 100, 1, 100, '%']);
  assert.equal(Object.keys(r.body.source).length, 9);
  assert.ok(r.body.source.bandCompressor.crossover.fields.length > 0);
  assert.deepEqual(r.body.output.compressor.fields.find((f) => f.key === 'model').options, ['Compander']);
  assert.deepEqual(
    r.body.output.compressor.synthDefs.map((model) => model.id),
    ['Compander'],
  );
  await h.call('POST', '/api/engine/start');
  r = await h.call('GET', '/api/parameters');
  assert.deepEqual(r.body.output.compressor.fields.find((f) => f.key === 'model').options, ['Compander', 'CompanderD']);
  assert.deepEqual(
    r.body.output.compressor.synthDefs.map((model) => model.id),
    ['Compander', 'CompanderD'],
  );
  assert.equal(
    flatten(r.body).size,
    SOURCE_PATHS.length +
      OUTPUT_PATHS.length +
      BENCH_PATHS.length +
      CLIP_PATHS.length +
      TONE_PATHS.length +
      PAIR_PATHS.length +
      WET_DRY_PATHS.length +
      SIDECHAIN_PATHS.length +
      CLICK_PATHS.length +
      FILE_PATHS.length +
      RECORD_PATHS.length,
  );
});

test("étages : libellé non vide ; champ d'état enabled (actif à true) ou bypass (actif à false)", () => {
  const catalog = buildParameterCatalog();
  const stages = [
    ...Object.entries(catalog.source).flatMap(([name, v]) =>
      name !== 'bandCompressor'
        ? [[name, v]]
        : [[name, v], ...Object.entries(v).filter(([key]) => !['ui', 'fields', 'label'].includes(key))],
    ),
    ...Object.entries(catalog.output),
  ];
  for (const [name, stage] of stages) {
    assert.ok(stage.label && stage.label.length > 0, `libellé ${name}`);
    const keys = stage.fields.map((f) => f.key);
    if (keys.includes('enabled')) assert.deepEqual(stage.state, { field: 'enabled', active: true }, name);
    else if (keys.includes('bypass')) assert.deepEqual(stage.state, { field: 'bypass', active: false }, name);
    else assert.equal(stage.state, undefined, name);
  }
  assert.equal(catalog.source.bandCompressor.crossover.label, 'Répartition');
  assert.equal(catalog.output.infraHpf.label, 'Passe-haut infra');
});

test('groupes : réglages principaux et avancés', () => {
  const flat = flatten(buildParameterCatalog());
  for (const [key, field] of flat) assert.ok(['main', 'advanced'].includes(field.group), key);
  for (const key of [
    'source:hp.freq',
    'source:eq.low',
    'source:inputCompressor.thresholdDb',
    'source:mix.volume',
    'output:limiter.ceilingDb',
  ]) {
    assert.equal(flat.get(key).group, 'main', key);
  }
  for (const key of [
    'source:hp.minHz',
    'source:eq.lowMul',
    'source:eq.controlLag',
    'source:pitch.windowSize',
    'source:pitch.mul',
    'source:bandCompressor.crossover.lowLp1Mul',
    'source:smoothing.controlLag',
    'output:infraHpf.add',
  ]) {
    assert.equal(flat.get(key).group, 'advanced', key);
  }
});

test("conversions publiées : fréquence des filtres en linexp, gains d'EQ en bipolaire ; rien sur le banc EQ", () => {
  const flat = flatten(buildParameterCatalog());
  const linexp = { kind: 'linexp', minField: 'minHz', maxField: 'maxHz', unit: 'Hz' };
  const bipolar = { kind: 'bipolar', rangeField: 'rangeDb', unit: 'dB' };
  assert.deepEqual(flat.get('source:hp.freq').display, linexp);
  assert.deepEqual(flat.get('source:lp.freq').display, linexp);
  for (const band of ['low', 'mid', 'high']) {
    assert.deepEqual(flat.get(`source:eq.${band}`).display, bipolar);
    assert.deepEqual(flat.get(`output:eq.${band}`).display, bipolar);
    assert.equal(flat.get(`bench:eq.${band}`).display, undefined);
  }
  assert.deepEqual(flat.get('source:mix.balance').display, {
    kind: 'bipolar',
    range: 100,
    unit: '%',
    format: 'balance',
  });
  for (const scope of ['source', 'output']) {
    assert.deepEqual(flat.get(scope + ':mix.volume').display, { kind: 'db', unit: 'dB' });
  }
  // Gain d'entrée : amplitude multipliée au signal, lue en décibels (carte des couloirs, 12 décembre 2026).
  const inputGains = [...flat.entries()].filter(([key]) => key.endsWith(':input.gain'));
  assert.ok(inputGains.length > 0);
  for (const [, field] of inputGains) assert.deepEqual(field.display, { kind: 'db', unit: 'dB' });
  // Transposition : niveau en dB, mélange en pourcentage de signal transposé (XFade2).
  assert.deepEqual(flat.get('source:pitch.level').display, { kind: 'db', unit: 'dB' });
  assert.deepEqual(flat.get('source:pitch.blend').display, { kind: 'crossfade', unit: '%' });
  assert.equal([...flat.values()].filter((f) => f.display).length, 13 + inputGains.length);
});

test('les étapes à variantes relient le nom utilisateur au NamedControl de la SynthDef', () => {
  const catalog = buildParameterCatalog();
  for (const stage of [catalog.source.hp, catalog.source.lp, catalog.output.compressor, catalog.output.limiter]) {
    const { argument, functions, calls } = stage.variantControl;
    assert.equal(argument, 'mxVar{index}');
    assert.deepEqual(calls, [
      { name: 'NamedControl.kr', arguments: ['name', 'values', 'lags', 'fixedLag', 'spec'], doc: 'NamedControl' },
    ]);
    assert.deepEqual(
      functions[0].parameters.map((p) => [p.name, p.controls]),
      [
        ['name', ['{control}']],
        ['values', ['{control}']],
      ],
    );
  }
});
