// Mesure hors serveur uniquement : node engine/tools/benchmark-lane-library.mjs <checkout-avant> [nombre-essais]
// Les commandes de compilation sont celles générées par les deux versions; les échanges audio sont exclus.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import { sclang, sclangArgs } from '../tests/helpers/supercollider.js';
import { emptySession, addSource } from '../src/session/session-model.js';
import { laneEffects, laneEffect } from '../src/contract/sc-dsp.js';
import { materialize } from '../src/session/session-lanes.js';
import { addLaneStep } from '../src/session/lane-steps.js';
import { laneSplitterCode as after } from '../src/sc/lane-splitters.js';
const [baseline, count = '30'] = process.argv.slice(2);
if (!baseline || !/^\d+$/.test(count) || Number(count) < 2)
  throw Error('Checkout de référence et nombre d’essais (>= 2) attendus.');
const trials = Number(count);
const { laneSplitterCode: before } = await import(
  pathToFileURL(path.resolve(baseline, 'engine/src/sc/lane-splitters.js')).href
);
const graph = JSON.stringify(fileURLToPath(new URL('../sc/graph.scd', import.meta.url)).replaceAll('\\', '/'));

let s = structuredClone(addSource(emptySession(), { firstChannel: 1, width: 2 }).session);
const effects = laneEffects()
  .slice(0, 8)
  .map((e) => laneEffect(e.id));
const names = effects.map((e) => '\\' + e.def.replace('{width}', 2));
let lane = s.lanes.find((l) => l.sourceId === 'src-1');
let anchor = lane.steps.find((x) => x.stage === 'input').id;
const pairs = [];
for (const v of effects) {
  let prev = structuredClone(s);
  const step = addLaneStep(s, lane, { type: 'processing', stage: v.stage, after: anchor }, 24000, null, v);
  anchor = step.id;
  s = materialize(s, prev);
  lane = s.lanes.find((l) => l.sourceId === 'src-1');
  pairs.push([before(s, prev), after(s, prev)]);
}
const oldBuilds = pairs.map(([a]) => (a.match(/\)\.add/g) ?? []).length);
assert.deepEqual(
  oldBuilds,
  [1, 2, 3, 4, 5, 6, 7, 8],
  'Le checkout de référence doit utiliser le chargement systématique.',
);
const coldBuilds = oldBuilds.reduce((sum, n) => sum + n, 0);
const warmBuilds = oldBuilds.at(-1) * 20;
const old = pairs.map(([a]) => a).join(';\n');
const next = pairs.map(([, b]) => b).join(';\n');
const script = String.raw`(
var start, names=[${names.join(',')}], ages = [List.new,List.new], warm = [List.new,List.new], syncs=0, built=0, counts=[nil,nil], warmCounts=[nil,nil];
var before, after, clear, laneNames, trial, measureWarm;
${graph}.load;
~mxServer = Server.default;
laneNames = ~mxLaneFactories.(2).collect { |e| ~mxDefName.(e[0],2) };
~mxSync = { syncs = syncs + 1 };
clear = { (names ++ laneNames).do { |n| SynthDescLib.global.removeAt(n) }; syncs = 0; built = 0 };
before = {
  // Chemin d'origine : huit natives dès la première insertion, plus toutes les variantes du couloir à chaque fois.
  ~mxLaneInstall = { |scope,id,plan| nil };
  ~mxLaneDefs.(2).do { |d| d.add; built = built + 1 };
  ~mxSync.(~mxServer);
  ${old}
};
after = {
  // Même plan émis, seul le serveur réel est remplacé par le chargeur : aucune attente réseau mesurée.
  ~mxLaneInstall = { |scope,id,plan,variants|
    built = built + ~mxLoadDefs.(variants ? []).size
  };
  ${next}
};
trial = { |i|
  clear.(); start = Main.elapsedTime;
  [before,after][i].value;
  ages[i].add((Main.elapsedTime-start)*1000);
  counts[i] = [syncs, if(i == 0) { built + ${coldBuilds} } { built }];
};
measureWarm = { |i|
  // 20 réinstallations d'un couloir à huit variantes, bibliothèque déjà pleine.
  syncs=0; built=0; start=Main.elapsedTime;
  20.do {
    if(i==0) { ${pairs.at(-1)[0]} } { ${pairs.at(-1)[1]} };
  };
  warm[i].add((Main.elapsedTime-start)*1000);
  warmCounts[i]=[syncs,if(i==0){${warmBuilds}}{built}];
};
4.do { trial.(0); trial.(1) }; ages.do(_.clear);
${trials}.do { |i| [i%2,1-(i%2)].do { |j| trial.(j); measureWarm.(j) } };
["MX-COLD",ages.collect { |r| r.asArray.sort[${Math.floor(trials / 2)}] },counts].postln;
["MX-WARM-20",warm.collect { |r| r.asArray.sort[${Math.floor(trials / 2)}] },warmCounts].postln;
0.exit;
)
`;
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-library-bench-'));
try {
  const file = path.join(dir, 'benchmark.scd');
  fs.writeFileSync(file, script);
  const result = spawnSync(sclang, sclangArgs(path.join(dir, 'sclang_conf.yaml'), '57157', file), {
    encoding: 'utf8',
    windowsHide: true,
    timeout: 300000,
  });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stdout.slice(-7000));
  const rows = result.stdout.split('\n').filter((line) => /^\[ MX-(COLD|WARM-20)/.test(line));
  assert.equal(rows.length, 2, result.stdout.slice(-7000));
  console.log('Médianes ms [avant, après], puis couples [attentes simulées, constructions].');
  console.log(rows.join('\n'));
} finally {
  fs.rmSync(dir, { recursive: true, force: true });
}
