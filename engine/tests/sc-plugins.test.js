import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { standardPlugins } from '../src/runtime/sc-plugins.js';

test('rendu Linux : modules standard pour scsynth sur le PATH et en chemin absolu', () => {
  for (const executable of ['scsynth', '/usr/bin/scsynth']) {
    assert.equal(standardPlugins(executable, 'linux', {}), '/usr/lib/SuperCollider/plugins');
    assert.equal(standardPlugins(executable, 'linux', { SCMIXER_SC_PLUGINS: '/opt/sc/plugins' }), '/opt/sc/plugins');
  }
});

test('rendu Windows : modules distribués à côté de scsynth.exe', () => {
  const dir = path.resolve('SuperCollider');
  assert.equal(standardPlugins(path.join(dir, 'scsynth.exe'), 'win32', {}), path.join(dir, 'plugins'));
});
