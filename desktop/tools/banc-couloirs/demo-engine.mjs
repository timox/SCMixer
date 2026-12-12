// Moteur de démonstration (faux sclang, aucun SuperCollider) pour essayer la vue Couloirs hors Windows :
// 10 sources, un « Bus batterie » qui reçoit les 4 premières, un compresseur ajouté sur Kick et un
// répartiteur 3 bandes sur Master. Reste lancé ; --once s'arrête après avoir écrit .banc/.
import { startHarness } from '../../../engine/tests/helpers/api-harness.js';
const h = await startHarness();
const names = ['Kick', 'Caisse claire', 'Overheads', 'Toms', 'Basse DI', 'Guitare G', 'Guitare D', 'Voix lead', 'Synthé pad', 'Talkback'];
for (let i = 0; i < names.length; i++) {
  const r = await h.call('POST', '/api/sources', { firstChannel: 1 + 2 * i, width: 2, name: names[i] });
  if (r.status >= 300) console.error('source', r.status, JSON.stringify(r.body).slice(0, 300));
}
let lanes = (await h.call('GET', '/api/lanes')).body;
const master = lanes.find((l) => l.kind === 'output' && l.outputId === 'master');
const srcs = lanes.filter((l) => l.kind === 'source');
// Bus batterie : reçoit les 4 premières sources.
const bus = await h.call('POST', '/api/lanes', { name: 'Bus batterie', width: 2, destinations: [{ kind: 'lane', laneId: master.id, levelDb: 0, mute: false, channelMap: [{ from: 1, to: 1 }, { from: 2, to: 2 }] }] });
if (bus.status >= 300) console.error('bus', bus.status, JSON.stringify(bus.body).slice(0, 400));
lanes = (await h.call('GET', '/api/lanes')).body;
const busLane = lanes.find((l) => l.kind === 'bus');
for (const s of lanes.filter((l) => l.kind === 'source').slice(0, 4)) {
  const dest = s.destinations.filter((d) => !(d.kind === 'lane' && d.laneId === master.id)).concat([{ kind: 'lane', laneId: busLane.id, levelDb: 0, mute: false, channelMap: [{ from: 1, to: 1 }, { from: 2, to: 2 }] }]);
  const r = await h.call('PUT', `/api/lanes/${s.id}/destinations`, { destinations: dest, revision: s.revision });
  if (r.status >= 300) console.error('dest', r.status, JSON.stringify(r.body).slice(0, 400));
}
// Kick : un compresseur ajouté après l'égaliseur.
lanes = (await h.call('GET', '/api/lanes')).body;
const kick = lanes.find((l) => l.kind === 'source');
const comp = kick.library.find((e) => e.stage === 'compressor' || e.stage === 'inputCompressor');
const eqId = kick.steps.find((s) => s.stage === 'eq').id;
const ins = await h.call('POST', `/api/lanes/${kick.id}/steps`, { revision: kick.revision, type: comp?.type || 'processing', stage: comp?.stage, after: eqId, ...(comp?.variantId ? { variantId: comp.variantId } : {}) });
if (ins.status >= 300) console.error('insert', ins.status, JSON.stringify(ins.body).slice(0, 400), JSON.stringify(kick.library.map((e) => [e.type, e.stage, e.reason])).slice(0, 600));
// Master : répartiteur 3 bandes.
lanes = (await h.call('GET', '/api/lanes')).body;
const m = lanes.find((l) => l.id === master.id);
const sp = await h.call('POST', `/api/lanes/${m.id}/steps`, { revision: m.revision, type: 'splitter', bands: 3, cuts: [250, 4000], after: m.steps.find((s) => s.stage === 'volume' || s.stage === 'eq')?.id });
if (sp.status >= 300) console.error('split', sp.status, JSON.stringify(sp.body).slice(0, 400));
const fs = await import('node:fs');
const out = new URL('./.banc/', import.meta.url);
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(new URL('demo-base.txt', out), h.base);
fs.writeFileSync(new URL('parameters.json', out), JSON.stringify((await h.call('GET', '/api/parameters')).body));
console.log('ready', h.base);
if (process.argv.includes('--once')) { await h.close(); process.exit(0); }
