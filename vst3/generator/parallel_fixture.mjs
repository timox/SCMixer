// CI only. Build from the pinned host contract, never publish this synthetic preset.
import { mkdirSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
const session = name => import(pathToFileURL(resolve('engine/src/session', name + '.js')));
const { hostModel, HostContent } = await session('host-model');
const { portableModel } = await session('portable');
const content = hostModel(2, ['faust.lowend', { id: 'faust.lowend', parallel: true }]);
const wet = content.lanes.find(lane => lane.kind !== 'host' && lane.steps.some(s => s.type === 'faust'));
wet.steps.find(s => s.type === 'faust').bypass = true;
const hostContent = HostContent.parse(content);
const { graph } = portableModel({ content: hostContent });
const lane = graph.lanes[0];
const inserted = lane.ops.filter(op => op.inserted);
const gain = band => ({ kind: 'control', lane: 's0', op: band.id, control: 'band.level', render: 'fader', shape: 'marker' });
const active = op => ({ kind: 'control', lane: 's0', op: op.id, control: op.family + '.active', render: 'switch', shape: 'power' });
const modelName = 'CI Parallel Inserts';
const dir = resolve(process.argv[2], modelName);
mkdirSync(dir);
writeFileSync(resolve(dir, 'model.json'), JSON.stringify({
  format: 'scmixer.mixer.v3', deliveryTarget: 'vst3', modelName, hostContent, graph,
  model: { id: 'preset-1', revision: 'a'.repeat(64), layoutRevision: 'b'.repeat(64) },
  layout: { interface: { tabs: ['Signal hôte'], blocks: { s0: { tab: 1 } },
    pages: { '0': { columns: 8, elements: {
      '#1': gain(lane.bands[0]), '#2': gain(lane.bands[1]), '#3': active(inserted[0]), '#4': active(inserted[1]),
    } } },
    probes: { s0: ['entry:host-main', 'end'] } } },
}));
