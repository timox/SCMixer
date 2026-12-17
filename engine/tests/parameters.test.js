import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { parse } from 'yaml';
import {
  SourceProcessing,
  Output,
  EQ_EXTRA_BANDS,
  defaultSourceProcessing,
  defaultOutput,
} from '../src/contract/schemas.js';
import {
  SOURCE_SYNTH_GROUPS,
  OUTPUT_GROUPS,
  controlName,
  sourceControls,
  outputControls,
} from '../src/contract/controls.js';
import { INVENTORY, DOCUMENTED_ARGS, EXCLUSIONS, FIXED_CONSTANTS } from './helpers/exposure-inventory.js';
import { buildParameterCatalog, graphStages } from '../src/contract/descriptors.js';
import { SYNTHDEF_CATALOG } from '../src/contract/synthdef-catalog.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');
const sclang = process.env.SCLANG_PATH || 'C:\\Program Files\\SuperCollider-3.14.1\\sclang.exe';
const TEST_PORT = '57153'; // port UDP propre à ce sclang : jamais 57110, 57120, 57130

function runSclang(file) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-ctl-'));
  const conf = path.join(dir, 'sclang_conf.yaml');
  fs.writeFileSync(
    conf,
    `includePaths:\n  - '${path.join(root, 'sc', 'plugins')}'\nexcludePaths: []\npostInlineWarnings: false\n`,
  );
  return new Promise((resolve) => {
    const library = path.join(path.dirname(sclang), 'SCClassLibrary');
    const child = spawn(sclang, ['-a', '--include-path', library, '-u', TEST_PORT, '-l', conf, file], {
      windowsHide: true,
    });
    let output = '';
    child.stdout.on('data', (c) => {
      output += String(c);
    });
    child.stderr.on('data', (c) => {
      output += String(c);
    });
    const timer = setTimeout(() => child.kill(), 100000);
    child.on('close', () => {
      clearTimeout(timer);
      fs.rmSync(dir, { recursive: true, force: true });
      resolve(output);
    });
  });
}

/** Introspection sclang unique pour tout le fichier (sans serveur). */
let introspection;
let dispatch;
const negatives = new Map();
const defs = async () => {
  introspection ??= runSclang(path.join(here, 'sc', 'controls.scd')).then((out) => {
    assert.ok(/^MX-TEST-OK$/m.test(out), out.slice(-3000));
    dispatch = [...out.matchAll(/^MX-MODEL (\S+) (\S+) (\S+) (\S+)/gm)]
      .map(([, family, slot, id, def]) => `${family}.${slot}.${id}=${def}`)
      .sort();
    const byDef = new Map();
    const entry = (name) => {
      if (!byDef.has(name))
        byDef.set(name, { controls: new Map(), unused: new Set(), consts: [], hidden: [], path: [] });
      return byDef.get(name);
    };
    for (const m of out.matchAll(/^MX-CTL (\S+) (\S+) (\S+) (\S+)/gm))
      entry(m[1]).controls.set(m[2], { value: Number(m[3]), rate: m[4] });
    for (const m of out.matchAll(/^MX-UNUSED (\S+) (\S+)/gm)) entry(m[1]).unused.add(m[2]);
    for (const m of out.matchAll(/^MX-CONST (\S+) (\S+) (\d+) (\S+)/gm))
      entry(m[1]).consts.push({ ugen: m[2], index: Number(m[3]), value: Number(m[4]) });
    for (const m of out.matchAll(/^MX-PATH (\S+) (\S+) (\d+) (\S+)/gm))
      entry(m[1]).path.push({ op: m[2], index: Number(m[3]), value: Number(m[4]) });
    for (const m of out.matchAll(/^MX-HIDDEN (\S+) (\S+) (\d+) (\S+)/gm))
      entry(m[1]).hidden.push({ op: m[2], index: Number(m[3]), value: Number(m[4]) });
    // Cas négatifs volontaires : retirés des SynthDefs du moteur, vérifiés à part.
    for (const name of ['mx_hidden_bad', 'mx_hidden_bad_add', 'mx_hidden_bad_sum']) {
      negatives.set(name, byDef.get(name));
      byDef.delete(name);
    }
    for (const [, width, filters, values, rate] of out.matchAll(/^MX-SPECTRUM (\d+) (\d+) (\d+) ([\d.]+)/gm))
      entry('mx_laneSpectrum_' + width).spectrum = {
        filters: Number(filters),
        values: Number(values),
        rate: Number(rate),
      };
    return byDef;
  });
  return introspection;
};

const num = (v) => (typeof v === 'boolean' ? Number(v) : v);

/** Contrôles de câblage et internes (pas des paramètres : bus, identifiants, retrait de source). */
const WIRING = {
  in: ['bus'],
  inputGain: ['bus', 'meterId'],
  smoothing: ['bus'],
  inputCompressor: ['bus', 'keyBus'],
  eq: ['bus'],
  eqdirect: ['bus'],
  pitch: ['bus'],
  dyn: ['bus'],
  mix: ['bus', 'keyOut', 'out', 'cueOut', 'fadeGate', 'fadeSeconds'],
  output: ['in', 'out', 'meterId'],
  writer: ['in', 'out', 'meterId', 'level'],
};

const sourceDefaults = defaultSourceProcessing();
const outputDefaults = defaultOutput();
const fixedSourceKinds = ['in', 'inputGain', 'smoothing', 'inputCompressor', 'eq', 'eqdirect', 'pitch', 'dyn', 'mix'];

function sourceExpected(kind) {
  const names = (group, object) =>
    Object.entries(sourceControls(group, object))
      .filter(([key]) => key !== 'model')
      .map(([key, value]) => [key, num(value)]);
  const p = sourceDefaults;
  let list;
  if (kind === 'in') list = names('input', p.input).filter(([field]) => !['gain', 'dcBlock'].includes(field));
  else if (kind === 'inputGain')
    list = names('input', p.input).filter(([field]) => ['gain', 'dcBlock', 'controlLag'].includes(field));
  else if (kind === 'smoothing' || kind === 'inputCompressor') list = names(kind, p[kind]);
  else if (kind === 'eq') list = names('eq', p.eq);
  else if (kind === 'eqdirect') list = [];
  else if (kind === 'pitch') list = names('pitch', p.pitch);
  else if (kind === 'mix') list = names('mix', p.mix);
  else if (kind === 'dyn') {
    list = ['low', 'mid', 'high', 'crossover'].flatMap((g) => names(g, p.bandCompressor[g]));
  }
  return list;
}

function checkControls(def, list, wiring, name) {
  assert.ok(def, `SynthDef ${name} absente`);
  assert.deepEqual(
    [...def.controls.keys()].sort(),
    [...list.map(([control]) => control), ...wiring].sort(),
    `contrôles de ${name}`,
  );
  for (const [control, value] of list) {
    const actual = def.controls.get(control).value;
    assert.ok(Math.abs(actual - value) < 1e-9, `${control} : défaut sclang ${actual}, contrat ${value}`);
  }
}

test('chaque SynthDef introspectée ou nommée dans le moteur dispose d’une fiche DSP', async () => {
  const {
    source: { bandCompressor, ...source },
    output,
    internalSynthDefs,
  } = buildParameterCatalog();
  const stages = [
    ...Object.values(source),
    ...Object.values(bandCompressor),
    ...Object.values(output),
    ...Object.values(internalSynthDefs),
  ];
  const documented = new Set(
    stages.flatMap((stage) => [
      ...(stage.implementation?.functions?.length ? [stage.implementation.synthDef] : []),
      ...(stage.synthDefs || []).filter(({ functions }) => functions?.length).map(({ def }) => def),
    ]),
  );
  const sc = path.join(root, 'sc');
  const named = fs
    .readdirSync(sc)
    .filter((file) => file.endsWith('.scd'))
    .flatMap((file) =>
      [...fs.readFileSync(path.join(sc, file), 'utf8').matchAll(/\bSynthDef\(\s*\\(mx_\w+)/g)].map((match) => match[1]),
    );
  const compiled = [...(await defs()).keys()].map((name) => name.replace(/_\d+$/, '_{width}'));
  assert.deepEqual(
    [...new Set([...named, ...compiled])].filter((name) => !documented.has(name)),
    [],
  );
});

test('règle de nommage : contrôle = champ ; préfixe de groupe si la SynthDef en porte plusieurs', () => {
  assert.equal(controlName(false, 'eq', 'lowFreq'), 'lowFreq');
  assert.equal(controlName(true, 'inputCompressor', 'thresholdDb'), 'inputCompressorThresholdDb');
  assert.equal(controlName(true, 'crossover', 'lowMidFreq'), 'crossoverLowMidFreq');
  assert.deepEqual(SOURCE_SYNTH_GROUPS.in, ['input']);
  assert.deepEqual(SOURCE_SYNTH_GROUPS.dyn, ['low', 'mid', 'high', 'crossover']);
  assert.equal(outputControls('limiter', { durMs: 10 }).limiterDurMs, 10);
  assert.equal(sourceControls('low', { thresholdDb: -20 }).lowThresholdDb, -20);
  assert.equal(sourceControls('eq', { low: 0.5 }).low, 0.5);
  assert.deepEqual(OUTPUT_GROUPS, ['mix', 'eq', 'infraHpf', 'sideHpf', 'clipper', 'compressor', 'limiter']);
});

test('les sélecteurs de modèles SuperCollider pointent vers les SynthDefs du catalogue', async () => {
  await defs();
  const selectable = Object.entries(SYNTHDEF_CATALOG).flatMap(([family, slots]) =>
    Object.values(slots).flatMap(({ slot, models }) =>
      models
        .filter(({ gui }) => gui.includes('model'))
        .map(({ id, def }) => `${family}.${slot}.${id}=${def.replace('{width}', '2')}`),
    ),
  );
  assert.deepEqual(dispatch, selectable.sort());
});

for (const width of [1, 2, 3]) {
  for (const kind of fixedSourceKinds) {
    const name = `mx_${kind}_${width}`;
    test(`SynthDef ${name} : contrôles et défauts du contrat`, async () => {
      const expected = sourceExpected(kind);
      if (['smoothing', 'inputCompressor', 'eq', 'pitch', 'dyn'].includes(kind))
        expected.push(['mxFirst', 0], ['mxCount', 256]);
      if (kind === 'mix') expected.push(['masterSend', 1], ['cueOverride', -1]);
      if (kind === 'mix' && width > 1)
        expected.push(...Array.from({ length: width }, (_, i) => ['pairSide' + i, i % 2 ? 1 : -1]));
      if (kind === 'in') expected.push(...Array.from({ length: width }, (_, i) => ['inputChannel' + i, i]));
      checkControls((await defs()).get(name), expected, WIRING[kind], name);
    });
  }
  for (const { slot, structural, models } of Object.values(SYNTHDEF_CATALOG.source)) {
    for (const model of models) {
      const name = model.def.replace('{width}', width);
      test(`SynthDef ${name} : contrôles et défauts du contrat`, async () => {
        const values = sourceControls(slot, sourceDefaults[slot]);
        const list = Object.entries(values)
          .filter(([key]) => !['model', 'inserted'].includes(key) && model.gui.includes(key))
          .map(([key, value]) => [key, num(value)]);
        list.push(['mxFirst', 0], ['mxCount', 256]);
        checkControls((await defs()).get(name), list, [...structural, ...(model.actions || [])], name);
      });
    }
  }
}

for (const group of OUTPUT_GROUPS.filter((group) => !Object.hasOwn(SYNTHDEF_CATALOG.output, group))) {
  const name = 'mx_output_' + group;
  test('SynthDef independante ' + name + ' : controles et defauts du contrat', async () => {
    const list = Object.entries(outputControls(group, outputDefaults[group])).map(([key, value]) => [key, num(value)]);
    checkControls(
      (await defs()).get(name),
      list,
      group === 'clipper' ? WIRING.output : WIRING.output.filter((key) => key !== 'meterId'),
      name,
    );
  });
}

for (const { slot, structural, models } of Object.values(SYNTHDEF_CATALOG.output)) {
  for (const model of models) {
    const name = model.def;
    test(`SynthDef ${name} : contrôles et défauts du contrat`, async () => {
      const values = Object.fromEntries(
        model.gui.flatMap((key) => (['model', 'inserted'].includes(key) ? [] : [[key, outputDefaults[slot][key]]])),
      );
      const list = Object.entries(outputControls(slot, values)).map(([key, value]) => [key, num(value)]);
      checkControls((await defs()).get(name), list, [...structural, ...(model.actions || [])], name);
    });
  }
}

test('couloirs : contrôles et défauts du répartiteur, de la somme, du sélecteur et des mesures', async () => {
  const all = await defs();
  function defaults(name) {
    return Object.fromEntries([...all.get(name).controls].map(([key, control]) => [key, control.value]));
  }
  for (const width of [1, 2, 3]) {
    const expected = {
      Split: { bus: 0, low: 0, high: 0, hz: 0 },
      Phase: { bus: 0, hz: 0 },
      Sum: { bus: 0, left: 0, right: 0, leftGain: 1, rightGain: 1 },
      Tap: { bus: 0, left: 0 },
      Select: { bus: 0, left: 0, selectedB: 0 },
      Meter: { bus: 0 },
    };
    for (const [kind, controls] of Object.entries(expected)) {
      const name = `mx_lane${kind}_${width}`;
      assert.deepEqual(defaults(name), controls, name);
    }
  }
  assert.deepEqual(defaults('mx_lane_send'), { in: 0, out: 0, level: 1, meterChannel: -1 });
});

test('écrivain de sortie : uniquement les contrôles de câblage et de mesure', async () => {
  const all = await defs();
  assert.deepEqual([...all.get('mx_output_writer').controls.keys()].sort(), [...WIRING.writer].sort());
  assert.equal(all.get('mx_output_limiter').controls.get('limiterDurMs').rate, 'scalar');
  assert.equal(all.get('mx_pitch_1').controls.get('windowSize').rate, 'scalar');
});

test('aucun paramètre caché : tout contrôle déclaré est branché, hors cas documentés', async () => {
  const allowed = new Map([
    // Pan2 (largeur 1) ou Balance2/Splay (autres largeurs) : seuls les contrôles de la branche de largeur utilisée.
    ['mx_mix_1', ['useSplay', 'balanceLevel', 'spread', 'splayLevel', 'center', 'levelComp']],
    ['mx_mix_2', ['panLevel']],
    ['mx_mix_3', ['panLevel']],
  ]);
  for (const [name, def] of await defs()) {
    const extra = [...def.unused].filter((c) => !(allowed.get(name) ?? []).includes(c));
    assert.deepEqual(extra, [], `${name} : contrôles déclarés mais non branchés`);
  }
});

test("aucune constante figée en position d'argument d'un UGen audité", async () => {
  const domainConstants = (c, name) =>
    (/^mx_laneClip(2x)?_\d+$/.test(name) && c.ugen === 'Select' && c.index === 1 && c.value === 1) || // gain unité au silence, mesure seule
    (/^mx_laneTone_/.test(name) &&
      ((c.ugen === 'VarLag' && c.index === 1 && c.value === 0.01) ||
        (c.ugen === 'SinOsc' && c.index === 1 && c.value === 0))) || // transition manuelle, phase commune
    c.ugen === 'SendPeakRMS' || // propriétés de mesure fixes (décision du contrôleur : 10 Hz, 0.25 s, nom de commande)
    (c.ugen === 'LinExp' && (c.index === 1 || c.index === 2)) || // domaine 0..1 du contrat
    (c.ugen === 'VarLag' && c.index >= 2) || // curvature, warp, start : EXCLUSIONS (rampe linéaire fixe, fixée à la construction)
    (c.ugen === 'VarLag' && c.index === 1 && c.value === 0.02 && /^mx_laneSelect_\d+$/.test(name)) || // fondu A/B de 20 ms du contrat Couloirs
    (c.ugen === 'Lag' && c.index === 1 && c.value === 0.01 && /^mx_(eq_|output_(base|eq))/.test(name)) || // anti-clic du sélecteur Mute/Solo
    (c.ugen === 'Select' && c.index >= 1 && [0, 1].includes(c.value) && /^mx_(eq_|output_(base|eq))/.test(name)) || // coefficients 0 ou 1 des formules biquad des points d'EQ (Select.kr), hors chemin audio
    (c.ugen === 'DelayN' && c.index === 1) || // maxdelaytime de CompanderD : borne du contrat (attackMs)
    (c.ugen === 'Pan2' && c.index === 2) || // level interne de Splay (largeur >= 3), vérifié ci-dessous
    (name === 'mx_laneSpectrum_2' &&
      ((c.ugen === 'Clip' && ((c.index === 1 && c.value === -1) || (c.index === 2 && c.value === 1))) ||
        (c.ugen === 'Select' && c.index === 1 && c.value === -2))) || // Domaine de corrélation et sentinelle sans variance, hors signal.
    (c.ugen === 'LPF' && c.index === 1 && c.value === 8 && /^mx_laneSpectrum_\d+$/.test(name)) || // lissage RMS de mesure documenté, hors chemin audio
    (c.ugen === 'Clip' && c.index >= 1 && /^mx_(hp|lp|mix_)/.test(name)); // bornage 0..1 du domaine de linexp (hp, lp) et de levelComp de Splay (mix) ; jamais en sortie
  for (const [name, def] of await defs()) {
    const offenders = def.consts.filter((c) => !domainConstants(c, name));
    assert.deepEqual(offenders, [], `${name} : constantes en position d'argument`);
    const pan = def.consts.filter((c) => c.ugen === 'Pan2');
    if (pan.length > 0) assert.ok(/^mx_mix_([2-9]|[1-9]\d+)$/.test(name), `${name} : Pan2.level constant hors Splay`);
  }
});

test("aucun multiplicateur ni décalage caché appliqué à la sortie d'un filtre, Compander, PitchShift ou lecture (MulAdd, BinaryOpUGen)", async () => {
  for (const [name, def] of await defs()) {
    // La puissance RMS est bornée à zéro avant sqrt : 31 enveloppes de mesure, sans écriture audio.
    const expected = /^mx_laneSpectrum_\d+$/.test(name)
      ? Array.from({ length: 31 }, () => ({ op: 'BinaryOpUGen/max', index: 1, value: 0 }))
      : [];
    assert.deepEqual(def.hidden, expected, `${name} : constante numérique combinée à la sortie d'un UGen à mul/add`);
  }
});

test('aucune constante numérique sur le chemin audio entre traitement et sortie (Select, Sum, XFade, Mix)', async () => {
  // Matrice mid/side des sorties, facteur 0.5 sur (L + R) et (L - R), sans paramètre (structure).
  const msMatrix = (p) => p.op === 'BinaryOpUGen/*' && p.value === 0.5;
  for (const [name, def] of await defs()) {
    if (/^mx_laneTone_\d+$/.test(name)) {
      // Un seul facteur fixe, sur la sinusoïde commune à tous les canaux, à −30 dBFS.
      assert.equal(def.path.length, 1);
      assert.equal(def.path[0].op, 'BinaryOpUGen/*');
      assert.ok(Math.abs(def.path[0].value - 10 ** (-30 / 20)) < 1e-7);
      continue;
    }
    const fir = /^mx_laneClip2x_(\d+)$/.exec(name);
    if (fir) {
      // Deux phases FIR à gain unité et moyenne de décimation, vérifiées coefficient par coefficient.
      const taps = Array.from({ length: 8 }, (_, i) => {
        const t = (i - 3.5) * Math.PI;
        return (Math.sin(t) / t) * (1 + Math.cos(t / 4));
      });
      const weights = taps.map((x) => x / taps.reduce((a, b) => a + b));
      const expected = Array.from({ length: Number(fir[1]) }, () => [...weights, ...weights, 0.5]).flat();
      assert.ok(def.path.every((p) => p.op === 'BinaryOpUGen/*' && p.index === 1));
      const round = (x) => Number(x.toFixed(7));
      assert.deepEqual(def.path.map((p) => round(p.value)).sort(), expected.map(round).sort());
      continue;
    }
    const offenders = def.path.filter((p) => !(['mx_output_base', 'mx_output_sideHpf'].includes(name) && msMatrix(p)));
    assert.deepEqual(offenders, [], `${name} : constante numérique après traitement`);
    if (['mx_output_base', 'mx_output_sideHpf'].includes(name))
      assert.equal(def.path.filter(msMatrix).length, 2, `${name} : matrice mid/side`);
  }
});

test("cas négatif : un * 0.8 ou un décalage 0.1 caché fait échouer l'audit", async () => {
  await defs();
  const mul = negatives.get('mx_hidden_bad');
  const add = negatives.get('mx_hidden_bad_add');
  assert.ok(
    mul.hidden.some((h) => h.value === 0.8),
    JSON.stringify(mul.hidden),
  );
  assert.ok(
    add.hidden.some((h) => h.value === 0.1),
    JSON.stringify(add.hidden),
  );
  // .sum * 0.8 après deux filtres : seul le parcours depuis la sortie le voit.
  const sum = negatives.get('mx_hidden_bad_sum');
  assert.ok(
    sum.path.some((p) => p.value === 0.8),
    JSON.stringify(sum.path),
  );
});

test('inventaire : chaque UGen audité couvre tous ses arguments documentés (exposé ou exclu par écrit)', () => {
  const covered = (ugen, arg) =>
    INVENTORY.some(([u, a]) => u === ugen && a.split(' ')[0] === arg) ||
    FIXED_CONSTANTS.some(([u, a]) => u === ugen && a === arg) ||
    EXCLUSIONS.some(([u, a]) => u === ugen && a === arg);
  for (const [ugen, args] of Object.entries(DOCUMENTED_ARGS)) {
    for (const arg of args) assert.ok(covered(ugen, arg), `${ugen}.${arg} ni exposé ni exclu`);
  }
  for (const [, , justification] of EXCLUSIONS) assert.ok(justification.length > 20);
});

test('inventaire : chaque ligne existe dans le schéma strict et comme contrôle de SynthDef', async () => {
  const all = await defs();
  const stageSchema = (scope, stage) => {
    const [head, group] = stage.split('.');
    const shape = scope === 'source' ? SourceProcessing.shape : Output.shape;
    const schema = shape[head];
    return group ? schema.shape[group] : schema;
  };
  const controlsOf = (scope, stage, field) => {
    const [head, group] = stage.split('.');
    if (scope === 'output') return [outputControls(head, { [field]: 0 })];
    return [sourceControls(group ?? head, { [field]: 0 })];
  };
  for (const [ugen, arg, scope, stage, field] of INVENTORY) {
    const name = field.replace(' (action)', '');
    if (field.endsWith('(action)')) {
      assert.ok(
        [...all.values()].some((d) => d.controls.has('reset')),
        `${ugen}.${arg} : contrôle reset absent`,
      );
      continue;
    }
    const schema = stageSchema(scope, stage);
    assert.ok(schema, `${scope} ${stage} absent du schéma`);
    assert.ok(Object.hasOwn(schema.shape, name), `${ugen}.${arg} : champ ${stage}.${name} absent du schéma`);
    const [control] = Object.keys(controlsOf(scope, stage, name)[0]);
    const prefix = scope === 'output' && name === 'fadeSeconds' ? 'mx_output_writer' : null;
    const found = [...all.entries()].some(
      ([defName, d]) => (prefix ? defName === prefix : true) && d.controls.has(control),
    );
    assert.ok(found, `${ugen}.${arg} : contrôle ${control} absent de toute SynthDef`);
  }
});

test('anciens champs absents des schémas (ratio, makeupDb, ceilingDb sur clipper, hz inchangé)', () => {
  const band = sourceDefaults.inputCompressor;
  assert.ok(!('ratio' in band) && !('makeupDb' in band));
  assert.ok(!('ceilingDb' in outputDefaults.clipper));
  for (const key of [
    'thresholdDb',
    'slopeBelow',
    'slopeAbove',
    'attackMs',
    'releaseMs',
    'mul',
    'add',
    'bypass',
    'controlLag',
  ]) {
    assert.ok(key in band, `${key} absent de CompBand`);
  }
  assert.equal(band.controlLag, 0);
});

test('controlLag : champ de chaque étage, défaut 0 (aucun lissage par défaut)', () => {
  const lagged = [];
  const walk = (prefix, value) => {
    if (value !== null && typeof value === 'object') {
      if ('controlLag' in value) lagged.push(prefix);
      for (const [key, v] of Object.entries(value)) walk(`${prefix}.${key}`, v);
    }
  };
  walk('source', sourceDefaults);
  walk('output', outputDefaults);
  assert.equal(lagged.length, 19, `étages avec controlLag : ${lagged.join(', ')}`);
  const check = (value) => {
    if (value !== null && typeof value === 'object') {
      if ('controlLag' in value) assert.equal(value.controlLag, 0);
      Object.values(value).forEach(check);
    }
  };
  check(sourceDefaults);
  check(outputDefaults);
  for (const stage of ['mix', 'input', 'eq', 'hp', 'lp', 'pitch'])
    assert.ok('controlLag' in sourceDefaults[stage], stage);
  for (const stage of ['mix', 'eq', 'infraHpf', 'sideHpf', 'clipper', 'limiter', 'compressor'])
    assert.ok('controlLag' in outputDefaults[stage], stage);
});

test('openapi.yaml : chaque champ des schémas est documenté avec plage et défaut', () => {
  const spec = parse(fs.readFileSync(path.join(root, 'openapi.yaml'), 'utf8'));
  const components = spec.components.schemas;
  const checks = [
    ['SourceInput', SourceProcessing.shape.input, sourceDefaults.input],
    ['SourceSmoothing', SourceProcessing.shape.smoothing.unwrap(), sourceDefaults.smoothing],
    ['SourceInputCompressor', SourceProcessing.shape.inputCompressor, sourceDefaults.inputCompressor],
    ['CompBand', SourceProcessing.shape.bandCompressor.shape.low, sourceDefaults.bandCompressor.low],
    ['SourceEq', SourceProcessing.shape.eq, sourceDefaults.eq],
    ['Hp', SourceProcessing.shape.hp, sourceDefaults.hp],
    ['Lp', SourceProcessing.shape.lp, sourceDefaults.lp],
    ['Pitch', SourceProcessing.shape.pitch, sourceDefaults.pitch],
    ['Crossover', SourceProcessing.shape.bandCompressor.shape.crossover, sourceDefaults.bandCompressor.crossover],
    ['SourceMix', SourceProcessing.shape.mix, sourceDefaults.mix],
    ['OutputMix', Output.shape.mix, outputDefaults.mix],
    ['OutputEq', Output.shape.eq, outputDefaults.eq],
    ['InfraHpf', Output.shape.infraHpf, outputDefaults.infraHpf],
    ['SideHpf', Output.shape.sideHpf, outputDefaults.sideHpf],
    ['Clipper', Output.shape.clipper, outputDefaults.clipper],
    ['Limiter', Output.shape.limiter, outputDefaults.limiter],
    ['OutputCompressor', Output.shape.compressor, outputDefaults.compressor],
  ];
  for (const [component, schema, defaults] of checks) {
    const doc = components[component];
    assert.ok(doc, `composant ${component} absent`);
    assert.deepEqual(Object.keys(doc.properties).sort(), Object.keys(schema.shape).sort(), `${component} : champs`);
    const required = Object.keys(schema.shape).filter(
      (key) =>
        !(component === 'SourceInput' && key === 'dcBlock') && !EQ_EXTRA_BANDS.some((band) => key.startsWith(band)),
    );
    assert.deepEqual([...doc.required].sort(), required.sort(), `${component} : required`);
    for (const [field, property] of Object.entries(doc.properties)) {
      assert.deepEqual(property.default, defaults[field], `${component}.${field} : défaut`);
      assert.ok(property.description?.length > 3, `${component}.${field} : description`);
      const zod = schema.shape[field];
      if (typeof defaults[field] === 'number') {
        const numeric = zod.unwrap?.() || zod;
        assert.equal(property.minimum, numeric.minValue, `${component}.${field} : minimum`);
        assert.equal(property.maximum, numeric.maxValue, `${component}.${field} : maximum`);
      }
    }
  }
});

test('graphe compilé : plage native et lien de réglage d’une copie appliquée', () => {
  const nodes = [{ index: 0 }, { index: 1 }];
  const controls = [
    { name: 'freq', setting: null },
    { name: 'bus', setting: null },
  ];
  const [native] = graphStages('mx_hpHPF_2', controls, nodes);
  assert.deepEqual(native.nodeRange, { from: 0, to: 1 });
  assert.equal(native.sourceRanges.length, 3);
  assert.equal(controls[1].setting, null);
  const copy = { scope: 'source', stage: 'hp', model: 'HPF', def: 'mx_variant_test_{width}' };
  const copied = [{ name: 'freq' }];
  const [stage] = graphStages('mx_variant_test_2', copied, nodes, copy);
  assert.deepEqual(copied[0].setting, { scope: 'source', stage: 'hp', field: 'freq' });
  assert.deepEqual(stage.sourceRanges, []);
  assert.deepEqual(stage.nodeRange, native.nodeRange);
});

test('spectre de couloir : SynthDefs introspectées en mono, stéréo et trois canaux', async () => {
  const compiled = await defs();
  for (const width of [1, 2, 3]) {
    const def = compiled.get('mx_laneSpectrum_' + width);
    assert.ok(def, 'SynthDef de spectre absente pour ' + width + ' canaux');
    assert.deepEqual([...def.controls.keys()], ['bus']);
    assert.equal(def.controls.get('bus').value, 0);
    assert.deepEqual(def.spectrum, { filters: 62, values: [35, 38, 37][width - 1], rate: 15 });
    assert.deepEqual(
      def.consts,
      Array.from({ length: 31 }, () => ({ ugen: 'LPF', index: 1, value: 8 })).concat(
        width === 2
          ? [
              { ugen: 'Clip', index: 1, value: -1 },
              { ugen: 'Clip', index: 2, value: 1 },
              { ugen: 'Select', index: 1, value: -2 },
            ]
          : [],
      ),
    );
  }
});

test('sélection des canaux : extrait commun, commandes et arguments des traitements compatibles', () => {
  const { source, output, internalSynthDefs } = buildParameterCatalog();
  for (const model of [
    source.eq.implementation,
    source.pitch.implementation,
    source.smoothing.implementation,
    source.inputCompressor.implementation,
    source.bandCompressor.low.implementation,
    ...source.hp.synthDefs,
    ...source.lp.synthDefs,
    internalSynthDefs['mx_laneClip_{width}'].implementation,
  ]) {
    assert.match(model.code, /~mxChannelRoute =/);
    assert.equal(model.mapping.mxFirst, 'channels');
    assert.equal(model.mapping.mxCount, 'channels');
    assert.ok(model.calls.some((c) => c.name === 'Select.ar'));
  }
  assert.doesNotMatch(output.eq.implementation.code, /mxChannelRoute/);
  const controls = [{ name: 'mxFirst' }, { name: 'mxCount' }];
  graphStages('mx_hpHPF_2', controls, []);
  for (const c of controls) assert.equal(c.setting.field, 'channels');
});
