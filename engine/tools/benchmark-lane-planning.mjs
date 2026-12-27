import assert from 'node:assert/strict';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
// node engine/tools/benchmark-lane-planning.mjs /chemin/vers/le-worktree-avant
if (!process.argv[2]) throw Error('Indiquer le worktree SCMixer avant le changement de planification.');
const base = path.resolve(process.argv[2], 'engine/src');
const patch = fileURLToPath(new URL('../src', import.meta.url));
const { emptySession, addSource } = await import(base + '/session/session-model.js');
const { laneEffects, laneEffect } = await import(base + '/contract/sc-dsp.js');
const { materialize } = await import(base + '/session/session-lanes.js');
const { addLaneStep } = await import(base + '/session/lane-steps.js');
const { laneSplitterCode: before } = await import(base + '/sc/lane-splitters.js');
const { laneSplitterCode: after } = await import(patch + '/sc/lane-splitters.js');
const v = laneEffect(laneEffects()[0].id);
for (const count of [16, 64]) {
  let session = emptySession();
  for (let i = 0; i < count; i++) session = addSource(session, { firstChannel: 2 * i + 1, width: 2 }).session;
  const draft = structuredClone(session);
  const lane = draft.lanes.find((l) => l.sourceId === 'src-1');
  addLaneStep(
    draft,
    lane,
    { type: 'processing', stage: v.stage, after: lane.steps.find((s) => s.stage === 'input').id },
    24000,
    null,
    v,
  );
  const next = materialize(draft, session);
  assert.equal(before(next, session), after(next, session));
  const times = [[], []];
  for (let i = 0; i < 240; i++)
    for (const j of [i % 2, 1 - (i % 2)]) {
      const t = performance.now();
      [before, after][j](next, session);
      if (i >= 40) times[j].push(performance.now() - t);
    }
  const ms = times.map((a) => a.sort((a, b) => a - b)[Math.floor(a.length / 2)]);
  console.log(
    JSON.stringify({ sources: count, before_ms: ms[0], after_ms: ms[1], gain_percent: 100 * (1 - ms[1] / ms[0]) }),
  );
}
