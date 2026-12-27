import test from 'node:test';
import assert from 'node:assert/strict';
import { emptySession, addSource } from '../src/session/session-model.js';
import { materialize } from '../src/session/session-lanes.js';
import { laneSplitterCode } from '../src/sc/lane-splitters.js';
import { defaultSourceProcessing } from '../src/contract/schemas.js';
import { laneEffects, laneEffect } from '../src/contract/sc-dsp.js';
import { buildVariant } from '../src/sc/variant-code.js';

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

test('source fichier : un autre fichier reconstruit la source, donc son programme de couloir est réinstallé', () => {
  const s = withCopy('bandCompressor');
  const source = s.sources.find((x) => x.id === 'src-1');
  Object.assign(source, { inputs: [], file: { path: 'C:/a.wav', playing: false, loop: true } });
  delete source.firstChannel;
  const next = structuredClone(s);
  next.sources.find((x) => x.id === 'src-1').file.path = 'C:/b.wav';
  assert.match(laneSplitterCode(next, s), /~mxLaneInstall\.\("source", "src-1"/);
  // Lecture ou boucle seules ne reconstruisent rien.
  const played = structuredClone(s);
  played.sources.find((x) => x.id === 'src-1').file.playing = true;
  assert.equal(laneSplitterCode(played, s), '');
});

test('variantes de couloir : chargement paresseux unique et uniquement pour les étapes actives', () => {
  const s = withCopy('lp');
  const lane = s.lanes.find((l) => l.sourceId === 'src-1');
  const step = lane.steps.find((x) => x.id === 'step-copie');
  const variant = laneEffect(laneEffects()[0].id);
  const inactive = laneEffect(laneEffects()[1].id);
  Object.assign(step, { variantId: variant.id, variant, model: variant.model, settings: variant.settings });
  lane.steps.splice(
    lane.steps.indexOf(step) + 1,
    0,
    { ...structuredClone(step), id: 'step-double' },
    { ...structuredClone(step), id: 'step-inactif', bypass: true, variant: inactive, variantId: inactive.id },
  );
  const code = laneSplitterCode(s, undefined, true);
  assert.match(code, /~mxLaneInstall\./);
  assert.equal(code.split(buildVariant(variant, 2)).length - 1, 1);
  assert.ok(!code.includes(inactive.def.replace('{width}', 2)));
  assert.doesNotMatch(code, /\)\.add|~mxSync/);
  const invalid = structuredClone(s);
  delete invalid.lanes.find((l) => l.sourceId === 'src-1').steps.find((x) => x.id === 'step-copie').variant;
  invalid.variants = [variant]; // Une autre bibliothèque ne répare pas une étape incohérente.
  assert.throws(() => laneSplitterCode(invalid), /Définition de variante absente ou incohérente/);
});
