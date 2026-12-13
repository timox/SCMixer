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
const edits = { name: VariantName.optional(), note: VariantNote.optional(), formula: VariantFormula.optional() };
const Selection = z.strictObject(selection);
const Create = z.union([
  z.strictObject({ ...selection, ...target, ...edits }),
  z.strictObject({ variantId: z.string().min(1), ...edits }),
]);
const Edit = z.strictObject(edits).refine((value) => Object.keys(value).length > 0, 'aucune modification');
const Apply = z.strictObject(target);
const Validation = z.strictObject({ formula: VariantFormula });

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

function revision(entry, formula, variants) {
  return entry.native
    ? variants.prepare(entry, { formula })
    : { ...entry, formula, def: variantDefName(entry.id, entry.scope, formula) };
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
      ...(removed && { removed }),
    });
  api.get(
    '/processing-variants',
    route((req, res) => {
      const { scope, stage } = parse(Selection, req.query, 'Catalogue de variantes');
      checkStage(scope, stage);
      res.json(variants.list(scope, stage));
    }),
  );

  api.post(
    '/processing-variants',
    route(async (req, res) => {
      const data = parse(Create, req.body, 'Copie de variante');
      let template;
      if ('variantId' in data) {
        template = variants.get(data.variantId);
      } else {
        checkStage(data.scope, data.stage);
        template = templateFromTarget(engine.session(), data.scope, data.stage, data.target, variants);
      }
      const draft = variants.prepare(template, data);
      await engine.validateProcessingVariant(draft);
      const created = variants.add(draft, data.name);
      changed(created);
      res.status(201).json(created);
    }),
  );

  api.patch(
    '/processing-variants/:id',
    route(async (req, res) => {
      const entry = variants.editable(req.params.id);
      const changes = parse(Edit, req.body, 'Modifications de la variante');
      if (changes.formula !== undefined && changes.formula !== entry.formula) {
        await engine.validateProcessingVariant(revision(entry, changes.formula, variants));
      }
      const updated = variants.update(entry.id, changes);
      changed(updated);
      res.json(updated);
    }),
  );

  api.post(
    '/processing-variants/:id/validate',
    route(async (req, res) => {
      const entry = variants.get(req.params.id);
      const { formula } = parse(Validation, req.body, 'Validation de la formule');
      await engine.validateProcessingVariant(revision(entry, formula, variants));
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
