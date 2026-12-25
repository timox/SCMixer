import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { portableModel } from '../src/session/portable.js';
import { graphWithValues, portableSettings } from '../src/session/portable-values.js';
import { storedSession } from '../src/session/session-lanes.js';
import { fourStereoSession } from '../src/session/dj-four.js';
import { emptySession } from '../src/session/session-model.js';

/*
 * La maquette est une présentation. Le code qui calcule le son ne la connaît pas, et elle n'en appelle rien : le seul
 * point de contact est la valeur d'un réglage figé, écrite dans une copie du graphe exporté.
 */
const root = fileURLToPath(new URL('../../', import.meta.url));
// Un commentaire peut citer l'autre côté : seul le code compte.
const read = (file) =>
  fs.readFileSync(path.join(root, file), 'utf8').replace(file.endsWith('.py') ? /#.*$/gm : /\/\/.*$/gm, '');
const filesOf = (dir, pattern) =>
  fs.readdirSync(path.join(root, dir), { recursive: true }).flatMap((name) => {
    const file = path.join(dir, name);
    return pattern.test(name) && fs.statSync(path.join(root, file)).isFile() ? [file] : [];
  });
const PORTABLE = 'experiments/qt-faust/portable/';
const SOUND = ['Audio.cpp', 'Audio.h', 'Driver.h', 'Graph.h', 'GraphTypes.h', 'GraphValues.h', 'MixArithmetic.h']
  .concat(['NativeBiquad.h', 'OriginalGraph.h', 'Routing.h', 'StereoEq.h', 'Timox.h'])
  .concat(['graph_data.py', 'native_biquads.py', 'portable_defs.py', 'stereo_eq.py', 'translate_portable.py'])
  .map((name) => PORTABLE + name);

test('Le traitement du son ne dépend pas de la maquette', () => {
  const engine = [...filesOf('engine/sc', /\.scd$/), ...filesOf('engine/src/sc', /\.js$/)];
  const runtime = filesOf('engine/src/runtime', /\.js$/);
  assert.ok(engine.length && runtime.length);
  const presentation =
    /portable-(?:layout|values)|github-settings|MixerSurface|Bricks\.h|Maquette|QtWidgets|validate_layout/;
  for (const file of [...engine, ...runtime, ...SOUND]) assert.doesNotMatch(read(file), presentation, file);
});

test('La maquette n’appelle pas le traitement du son', () => {
  const maquette = filesOf('desktop/src', /^Maquette\w*\.h$/);
  assert.ok(maquette.length >= 5);
  const sound =
    /#include "[^"]*(?:Audio|Driver|Graph|GraphData|GraphValues|OriginalGraph|Routing|StereoEq|Timox|Dsps)\.h"/;
  for (const file of [...maquette, PORTABLE + 'MixerSurface.h', PORTABLE + 'Bricks.h'])
    assert.doesNotMatch(read(file), sound, file);
  for (const name of ['portable-layout', 'portable-values', 'github-settings'])
    assert.doesNotMatch(read(`engine/src/session/${name}.js`), /from '[^']*\/(?:sc|runtime)\//, name);
});

test('Une valeur figée ne change ni les SynthDefs, ni le routage, ni l’ordre de calcul', () => {
  const { graph } = portableModel({ content: storedSession(fourStereoSession(emptySession())) });
  const before = structuredClone(graph);
  assert.equal(graphWithValues(graph), graph);
  const values = Object.fromEntries([...portableSettings(graph)].map(([key, setting]) => [key, setting.max]));
  const valued = graphWithValues(graph, values);
  assert.deepEqual(graph, before);
  // Une fois retirés les réglages (arguments, contournements, sourdines), les deux graphes sont identiques.
  const structure = ({ lanes, ...rest }) => ({
    ...rest,
    lanes: lanes.map(({ mute: _mute, ops, destinations, ...lane }) => ({
      ...lane,
      ops: ops.map(({ args, bypass: _bypass, ...op }) => ({ ...op, args: Object.keys(args ?? {}) })),
      destinations: destinations.map(({ mute: _sent, ...send }) => send),
    })),
  });
  assert.notDeepEqual(valued, graph);
  assert.deepEqual(structure(valued), structure(graph));
});
