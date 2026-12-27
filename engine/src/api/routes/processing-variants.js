import { VariantControls, VariantValues, setVariantValues } from '../../contract/variant-controls.js';
import { documentVariant } from '../../sc/variant-documentation.js';
import { effectCategory, laneEffect } from '../../contract/sc-dsp.js';
import { ownerLane, materialize } from '../../session/session-lanes.js';
import { z } from 'zod';
import { ApiError } from '../../contract/errors.js';
import { assertModelsAvailable } from '../../contract/models.js';
import { VARIANT_STAGES, VariantFormula, VariantName, VariantNote } from '../../contract/schemas.js';
import { variantDefName } from '../../contract/variant-identity.js';
import { parse, selectProcessingVariant } from '../../session/session-model.js';
import { route } from '../async-route.js';
import { statePayload } from './engine.js';

const selection = { scope: z.enum(['source', 'output']), stage: z.string().min(1) };
const target = { target: z.string().regex(/^(?:src-\d+|master|cue)$/) };
const edits = {
  controls: VariantControls.optional(),
  name: VariantName.optional(),
  note: VariantNote.optional(),
  formula: VariantFormula.optional(),
};
const Selection = z.strictObject(selection);
const Create = z.union([
  z.strictObject({ ...selection, ...target, ...edits }),
  z.strictObject({ variantId: z.string().min(1), ...edits }),
]);
const Edit = z
  .strictObject({ ...edits, published: z.boolean().optional() })
  .refine((value) => Object.keys(value).length > 0, 'aucune modification');
const Apply = z.strictObject(target);
const Validation = z.strictObject({ formula: VariantFormula, controls: VariantControls.optional() });
const Values = z.strictObject({ ...target, values: VariantValues, def: z.string().optional() });

function checkStage(scope, stage) {
  if (!VARIANT_STAGES[scope].includes(stage)) {
    throw new ApiError('VALIDATION', 400, `L’étage ${scope}.${stage} ne permet pas de copier une SynthDef.`);
  }
}

function templateFromTarget(session, scope, stage, id, variants) {
  const targetState = scope === 'source' ? session.sources.find((source) => source.id === id) : session.outputs[id];
  if (!targetState || !Object.hasOwn(scope === 'source' ? targetState.processing : targetState, stage)) {
    throw new ApiError('NOT_FOUND', 404, `Cible inconnue : ${id}.`);
  }
  const settings = scope === 'source' ? targetState.processing[stage] : targetState[stage];
  const active = targetState.variants?.[stage];
  const native = variants.natives.find(
    (entry) =>
      entry.scope === scope &&
      entry.stage === stage &&
      (settings.model === undefined || entry.model === settings.model),
  );
  return { ...(active ?? native), settings };
}

function revision(entry, { formula = entry.formula, controls = entry.controls }, variants) {
  return entry.native
    ? variants.prepare(entry, { formula, controls })
    : { ...entry, formula, controls, def: variantDefName(entry.id, entry.scope, formula, controls) };
}

export function registerProcessingVariantRoutes(api, engine, variants) {
  // V9 : la bibliothèque d'un étage change aussi depuis une autre fiche ou l'API ; chaque copie,
  // modification ou suppression s'annonce par dspVariants.changed { id: "<portée>.<étage>", revision, variantId }.
  let eventRevision = 0;
  const changed = (entry, removed) =>
    engine.emit('dspVariants.changed', {
      id: `${entry.scope}.${entry.stage}`,
      revision: ++eventRevision,
      variantId: entry.id,
      ...(removed ? { removed } : { label: entry.name, category: effectCategory(entry.originEffectId) }),
    });
  api.get(
    '/processing-variants',
    route((req, res) => {
      const { scope, stage } = parse(Selection, req.query, 'Catalogue de variantes');
      checkStage(scope, stage);
      res.json(variants.list(scope, stage).map(documentVariant));
    }),
  );

  api.post(
    '/processing-variants',
    route(async (req, res) => {
      const data = parse(Create, req.body, 'Copie de variante');
      let template;
      if ('variantId' in data) {
        const effect = laneEffect(data.variantId);
        template = effect ? { ...effect, originEffectId: effect.id } : variants.get(data.variantId);
      } else {
        checkStage(data.scope, data.stage);
        template = templateFromTarget(engine.session(), data.scope, data.stage, data.target, variants);
      }
      const draft = variants.prepare(template, data);
      await engine.validateProcessingVariant(draft);
      const created = variants.add(draft, data.name);
      changed(created);
      res.status(201).json(documentVariant(created));
    }),
  );

  api.patch(
    '/processing-variants/:id',
    route(async (req, res) => {
      const entry = variants.editable(req.params.id);
      const changes = parse(Edit, req.body, 'Modifications de la variante');
      if (changes.controls || (changes.formula !== undefined && changes.formula !== entry.formula)) {
        await engine.validateProcessingVariant(revision(entry, changes, variants));
        // Une autre révision peut être enregistrée pendant la compilation. Ne jamais associer
        // la formule à des déclarations différentes de celles que sclang vient de valider.
        if (variants.editable(entry.id).def !== entry.def)
          throw new ApiError('LANE_CHANGED', 409, 'La variante a changé pendant la validation.');
      }
      const updated = variants.update(entry.id, changes);
      changed(updated);
      res.json(documentVariant(updated));
    }),
  );

  api.post(
    '/processing-variants/:id/validate',
    route(async (req, res) => {
      const entry = variants.get(req.params.id);
      const draft = parse(Validation, req.body, 'Validation de la formule');
      await engine.validateProcessingVariant(revision(entry, draft, variants));
      res.json({ valid: true });
    }),
  );

  api.delete(
    '/processing-variants/:id',
    route((req, res) => {
      const entry = variants.get(req.params.id);
      variants.remove(req.params.id);
      changed(entry, true);
      res.status(204).end();
    }),
  );

  api.patch(
    '/processing-variants/:id/values',
    route(async (req, res) => {
      const { target, values, def } = parse(Values, req.body, 'Réglages de variante');
      const session = await engine.mutate((current) => {
        // La copie appliquée reste autonome même après suppression de la bibliothèque.
        const next = structuredClone(current);
        const lane = ownerLane(next, target.startsWith('src-') ? 'source' : 'output', target);
        const step = lane?.steps.find((s) => !s.custom && s.variant?.id === req.params.id);
        if (!step || (def && step.variant.def !== def))
          throw new ApiError('LANE_CHANGED', 409, 'La variante appliquée a changé.');
        setVariantValues(step, values);
        return { session: materialize(next, current) };
      });
      res.json(statePayload(engine, session));
    }),
  );
  api.post(
    '/processing-variants/:id/apply',
    route(async (req, res) => {
      const variant = variants.get(req.params.id);
      const { target: id } = parse(Apply, req.body, 'Application de la variante');
      // Les nœuds sont réglés par le plan de couloir et la variante installée par variantSessionCode.
      const session = await engine.mutate((current) => {
        const next = selectProcessingVariant(current, id, variant);
        if (variant.scope === 'output') assertModelsAvailable({ [id]: next.outputs[id] }, engine.state().models);
        return { session: next };
      });
      res.json(statePayload(engine, session));
    }),
  );
}
