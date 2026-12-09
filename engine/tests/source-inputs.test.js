import test from 'node:test';
import assert from 'node:assert/strict';
import {
  addSource,
  emptySession,
  patchSource,
  applyPreset,
  migrateLegacyOutputFields,
} from '../src/session/session-model.js';
import { storedSession } from '../src/session/session-lanes.js';
import { describeSources, inputChannels } from '../src/session/source-inputs.js';
import { Session } from '../src/contract/schemas.js';

const pair = (first, name) => ({ first, width: 2, ...(name && { name }) });

test('IDs indépendants du nom, de la position et des canaux ; compteur durable', () => {
  const { session: initial } = addSource(emptySession(), { inputs: [pair(14, 'A'), pair(3), pair(9)] });
  const [a, b, c] = initial.sources[0].inputs;
  let session = patchSource(initial, 'src-1', {
    inputs: [
      { ...c, first: 5 },
      { ...a, name: 'Z' },
    ],
  });
  assert.deepEqual(inputChannels(session.sources[0]), [5, 6, 14, 15]);
  session = patchSource(Session.parse(storedSession(session)), 'src-1', {
    inputs: [session.sources[0].inputs[1], pair(20)],
  });
  assert.deepEqual(
    session.sources[0].inputs.map((i) => i.id),
    [a.id, 'src-1.in4'],
  );
  assert.throws(() => patchSource(session, 'src-1', { inputs: [b] }), { code: 'VALIDATION' });
  assert.throws(() => patchSource(session, 'src-1', { inputs: [a, a] }), { code: 'VALIDATION' });
  assert.throws(() => patchSource(session, 'src-1', { inputs: [pair(13), pair(14)] }), { code: 'CHANNEL_OVERLAP' });
  session = applyPreset(session, storedSession(initial));
  session = patchSource(session, 'src-1', { inputs: [...session.sources[0].inputs, pair(22)] });
  assert.equal(session.sources[0].inputs.at(-1).id, 'src-1.in5');
});

test('partages partiels, homonymes, défauts et valeurs saisies', () => {
  let { session } = addSource(emptySession(), {
    name: 'Source 1',
    inputs: [pair(12, 'Batterie'), pair(18, 'Batterie')],
  });
  ({ session } = addSource(session, { inputs: [pair(13, 'Batterie')] }));
  const device = { applicationByChannel: { 13: 'Application' } };
  const [a, b] = describeSources(session.sources, device);
  assert.deepEqual(a.inputs[0].sameNameAs, ['src-1.in2', 'src-2.in1']);
  assert.deepEqual(a.inputs[0].sharedWith, ['src-2.in1']);
  assert.equal(a.warnings[0].with, b.id);
  assert.equal(b.defaultName, 'Application');
  assert.equal(b.inputs[0].defaultName, 'Application');
  assert.equal(describeSources(session.sources)[1].displayName, 'Source 2');
  const next = patchSource(session, a.id, {
    inputs: [{ ...session.sources[0].inputs[0], name: '' }, session.sources[0].inputs[1]],
  });
  assert.equal(describeSources(next.sources)[0].inputs[0].displayName, 'Entrées 12–13');
  assert.equal(next.sources[0].inputs[0].name, undefined);
  assert.equal(next.sources[1].name, undefined);
});

test('migration contiguë impaire et limites du périphérique et du registre TimoxVasio', () => {
  const { session } = addSource(emptySession(), { firstChannel: 7, width: 5 });
  const stored = storedSession(session);
  const { inputs, nextInputSeq, ...old } = stored.sources[0];
  const migrated = Session.parse(migrateLegacyOutputFields({ ...stored, sources: [old] }));
  assert.deepEqual(migrated.sources[0].inputs, inputs);
  assert.equal(inputs.at(-1).width, 1);
  assert.throws(() => addSource(emptySession(), { inputs: [pair(8)] }, 8), { code: 'CHANNEL_LIMIT' });
  const max = Array.from({ length: 64 }, (_, i) => pair(2 * i + 1));
  assert.doesNotThrow(() => addSource(emptySession(), { inputs: max }));
  assert.throws(() => addSource(emptySession(), { inputs: [...max, pair(130)] }), { code: 'CHANNEL_LIMIT' });
});
