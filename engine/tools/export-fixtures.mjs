/**
 * Données de test de l'interface Qt, produites par l'API elle-même (service moteur avec faux sclang,
 * aucun SuperCollider démarré) : desktop/tests/fixtures/state.json, parameters.json et graphs.json
 * (chaînes de traitement de chaque source et des sorties), engine-topology.json (topologie d'exemple projetée par
 * le moteur, voir example-topology.mjs).
 *
 *   node tools/export-fixtures.mjs
 *
 * Contenu de state.json : trois sources de largeurs 1, 2 et 5 (src-1, src-2, src-3), EQ de src-2 neutre.
 * portable-model.json : modèle de départ Mix tel que GET /api/models/{id} le sert à la maquette portable.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { startHarness } from '../tests/helpers/api-harness.js';
import { exampleTopology } from './example-topology.mjs';
import { addSource, emptySession, setSourcePresence, setSourceStage } from '../src/session/session-model.js';
import { storedSession } from '../src/session/session-lanes.js';
import { portableGraph } from '../src/session/portable-graph.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.resolve(here, '..', '..', 'desktop', 'tests', 'fixtures');

// Exercer aussi les fiches des modèles optionnels dans les tests de l’interface.
const h = await startHarness({ lang: { faustRMS: true } });
try {
  const ok = async (method, url, body) => {
    const r = await h.call(method, url, body);
    if (r.status >= 300) throw new Error(`${method} ${url} : ${r.status} ${JSON.stringify(r.body)}`);
    return r.body;
  };
  await ok('POST', '/api/sources', { name: 'Source mono', firstChannel: 1, width: 1 });
  await ok('POST', '/api/sources', { name: 'Source stéréo', firstChannel: 2, width: 2 });
  await ok('POST', '/api/sources', { name: 'Source cinq canaux', firstChannel: 4, width: 5 });
  fs.mkdirSync(out, { recursive: true });
  fs.writeFileSync(path.join(out, 'state.json'), `${JSON.stringify(await ok('GET', '/api/state'), null, 2)}\n`);
  const parameters = await ok('GET', '/api/parameters');
  fs.writeFileSync(path.join(out, 'parameters.json'), `${JSON.stringify(parameters, null, 2)}\n`);
  const graphs = { sources: {}, outputs: {} };
  for (const id of ['src-1', 'src-2', 'src-3'])
    graphs.sources[id] = await ok('GET', `/api/sources/${id}/processing-graph`);
  for (const name of ['master', 'cue']) graphs.outputs[name] = await ok('GET', `/api/outputs/${name}/processing-graph`);
  fs.writeFileSync(
    path.join(out, 'graphs.json'),
    `${JSON.stringify(graphs, null, 2)}
`,
  );
  fs.writeFileSync(path.join(out, 'engine-topology.json'), `${JSON.stringify(exampleTopology(), null, 2)}\n`);
  const model = await ok('POST', '/api/presets', { name: 'Mix', template: 'fourStereo' });
  const { graph: _graph, ...portable } = await ok('GET', `/api/models/${model.id}`);
  fs.writeFileSync(path.join(out, 'portable-model.json'), `${JSON.stringify(portable, null, 2)}\n`);
  // Deux EQ de source réels (les variantes DJ du modèle Mix ne portent pas cette famille).
  let sourceEq = emptySession();
  for (const [firstChannel, lowFreq] of [
    [1, 80],
    [3, 320],
  ]) {
    const { session, source } = addSource(sourceEq, { name: 'EQ ' + firstChannel, firstChannel, width: 2 });
    sourceEq = setSourcePresence(session, source.id, 'eq', true);
    sourceEq = setSourceStage(sourceEq, source.id, 'eq', { lowFreq }, true);
  }
  fs.writeFileSync(
    path.join(out, 'source-eq-graph.json'),
    `${JSON.stringify(portableGraph(storedSession(sourceEq)), null, 2)}\n`,
  );
  const effects = Object.values(parameters.source.lp.scDsp);
  const warm = effects.find((effect) => effect.id === 'scmixer.mixwarmchannel');
  const vst = await ok('POST', '/api/presets', {
    name: 'Warm Channel',
    template: 'vst3',
    width: 2,
    effects: [warm.variantId],
  });
  const { graph: _host, ...host } = await ok('GET', `/api/models/${vst.id}`);
  fs.writeFileSync(path.join(out, 'vst3-model.json'), `${JSON.stringify(host, null, 2)}\n`);
  console.log(`Données de test écrites dans ${out}.`);
} finally {
  await h.close();
}
