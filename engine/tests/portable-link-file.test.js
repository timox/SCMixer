import test from 'node:test';
import assert from 'node:assert/strict';
import { emptySession } from '../src/session/session-model.js';
import { fourStereoSession } from '../src/session/dj-four.js';
import { storedSession } from '../src/session/session-lanes.js';
import { portableModel } from '../src/session/portable.js';
import { validatePortableLayout } from '../src/session/portable-layout.js';

export function linkFileModel() {
  const content = storedSession(fourStereoSession(emptySession()));
  for (const [index, source] of content.sources.entries()) {
    if (index > 1) continue;
    source.inputs = [];
    delete source.firstChannel;
    source.file = { path: 'reference.wav', loop: true, playing: false, ...(index === 1 && { link: true }) };
  }
  return portableModel({ content });
}

test('la brique Lecteur Link Audio lie une source existante et conserve le lecteur simple', () => {
  const { graph, bricks } = linkFileModel();
  const files = graph.lanes.filter((lane) => lane.file);
  assert.equal(files.length, 2);
  assert.deepEqual(
    files.map((lane) => !!lane.file.link),
    [false, true],
  );
  assert.deepEqual(
    files.map((lane) => graph.defs[lane.ops[0].def].faust.id),
    ['scmixer.file-player.2', 'scmixer.file-source.2'],
  );
  assert.ok(
    bricks.some(
      (family) => family.id === 'fileLink' && family.params.some((param) => param.key === 'fileLink.gridFrozen'),
    ),
  );
  const component = { kind: 'link-player', lane: 's1', span: [2, 2] };
  const layout = { interface: { pages: { 0: { columns: 4, elements: { '#1': component }, cells: { '#1': 0 } } } } };
  assert.doesNotThrow(() => validatePortableLayout(graph, bricks, { layout }));
  const wrong = structuredClone(layout);
  wrong.interface.pages[0].elements['#1'].lane = 's0';
  assert.throws(() => validatePortableLayout(graph, bricks, { layout: wrong }), /source fichier Link/);
  const repeated = structuredClone(layout);
  repeated.interface.pages[0].elements['#2'] = component;
  assert.throws(() => validatePortableLayout(graph, bricks, { layout: repeated }), /qu’une brique/);
});
