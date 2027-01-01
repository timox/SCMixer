import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { CircuitSupervisor } from '../src/session/circuit-supervisor.js';
import { PresetStore } from '../src/session/preset-store.js';
import { newCircuit } from '../src/session/circuit-model.js';
import { insertHostEffect } from '../src/session/host-model.js';
import { removeLaneStep } from '../src/session/lane-steps.js';
import { materialize } from '../src/session/session-lanes.js';

test('superviseur : édition avant compilation, retrait ciblé et événements confirmés', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'scmixer-supervisor-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const store = new PresetStore(dir);
  const preset = store.createCircuit('Coquille', newCircuit('vst3', undefined, undefined, { withTransit: true }), true);
  const events = [];
  const supervisor = new CircuitSupervisor(store, (event) => events.push(['lane', event]));
  const publish = (preset) => events.push(['model', preset.id]);
  const edit = (operation) =>
    supervisor.mutate(
      preset.id,
      (previous) => {
        const session = structuredClone(previous);
        operation(
          session,
          session.lanes.find((lane) => lane.kind === 'bus'),
        );
        return { session: materialize(session, previous) };
      },
      publish,
    ).content;

  const first = edit((session, lane) => {
    insertHostEffect(session, lane, 'faust.lowend', 2);
    insertHostEffect(session, lane, 'faust.lowend', 2);
    lane.steps[1].values.mix = 35;
  });
  const transit = first.lanes.find((lane) => lane.kind === 'bus');
  const [removed, retained] = transit.steps;
  events.length = 0;
  const second = edit((session, lane) => removeLaneStep(session, lane, removed.id));
  assert.deepEqual(second.lanes.find((lane) => lane.id === transit.id).steps, [retained]);
  assert.deepEqual(
    second.lanes.filter((lane) => lane.kind !== 'bus'),
    first.lanes.filter((lane) => lane.kind !== 'bus'),
  );
  assert.deepEqual(events, [
    ['lane', { laneId: transit.id, revision: transit.revision + 1, modelId: preset.id }],
    ['model', preset.id],
  ]);
  assert.equal(supervisor.review(supervisor.read(preset.id)).portable.defs.length, 1);

  events.length = 0;
  assert.throws(
    () =>
      edit((_session, lane) => {
        lane.destinations[0].laneId = lane.id;
      }),
    /boucle/i,
  );
  assert.deepEqual(supervisor.read(preset.id).content, second);
  edit(() => {});
  assert.deepEqual(events, []);
  assert.equal(fs.existsSync(store.fileOf(preset.id)), false);
});
