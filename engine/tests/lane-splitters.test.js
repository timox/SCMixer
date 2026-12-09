import test from 'node:test';
import assert from 'node:assert/strict';
import { emptySession, addSource } from '../src/session/session-model.js';
import { materialize } from '../src/session/session-lanes.js';
import { laneSplitterCode } from '../src/sc/lane-splitters.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';

// Source avec une copie utilisateur d'un étage, insérée avant le mixage.
function withCopy(stage) {
  const s = structuredClone(addSource(emptySession(), { name: 'A', firstChannel: 1, width: 2 }).session);
  const lane = s.lanes.find((l) => l.sourceId === 'src-1');
  const at = lane.steps.findIndex((x) => x.stage === 'mix');
  lane.steps.splice(at, 0, {
    id: 'step-copie',
    type: 'processing',
    custom: true,
    stage,
    model: stage,
    bypass: false,
    settings: structuredClone(defaultSourceProcessing()[stage]),
  });
  return materialize(s);
}

function edit(session, change) {
  const next = structuredClone(session);
  change(next.lanes.find((l) => l.sourceId === 'src-1').steps.find((x) => x.id === 'step-copie').settings);
  return materialize(next, session);
}

test('copie utilisateur : un réglage modifié règle le nœud en place, sans reconstruire le couloir', () => {
  const s = withCopy('bandCompressor');
  const next = edit(s, (settings) => (settings.mid.thresholdDb = -30));
  const code = laneSplitterCode(next, s);
  assert.match(code, /^~mxLaneSet\.\("source", "src-1", "step-copie", \(midThresholdDb: -30\)\)$/);
  assert.doesNotMatch(code, /~mxLaneInstall/);
  assert.equal(laneSplitterCode(s, s), '');
});

test('copie utilisateur : un argument lu à la création (windowSize) reconstruit le couloir', () => {
  const s = withCopy('pitch');
  const code = laneSplitterCode(
    edit(s, (settings) => (settings.windowSize = 0.1)),
    s,
  );
  assert.match(code, /~mxLaneInstall\./);
  assert.doesNotMatch(code, /~mxLaneSet/);
});
