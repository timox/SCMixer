import path from 'node:path';
import { ParameterLinks } from '../../session/circuit-model.js';
import { circuitParameters } from '../../session/portable-graph.js';
import { interpolationModes } from '../../runtime/render-interpolation.js';
import { documentVariant } from '../../sc/variant-documentation.js';
import { effectCategory, laneEffects, laneEffect, scDspSheets } from '../../contract/sc-dsp.js';
import { MAX_CHANNELS, Lanes, HostEffectSelection } from '../../contract/schemas.js';
import {
  NativeFaustModulations,
  nativeFaustEffect,
  nativeFaustSheets,
  nativeFaustValues,
} from '../../contract/faust-dsp.js';
import { insertHostEffect } from '../../session/host-model.js';
import { VariantValues, setVariantValues } from '../../contract/variant-controls.js';
import { BeatBpm, BeatCue, pairGain } from '../../contract/lanes.js';
import { ApiError, parse } from '../../contract/errors.js';
import { z } from 'zod';
import { randomUUID } from 'node:crypto';
import {
  routePairs,
  checkLaneFile,
  library,
  locateStep,
  addLaneStep,
  removeLaneStep,
  editCut,
  editCustomStep,
  customMoveTargets,
  replaceLaneStep,
} from '../../session/lane-steps.js';
import {
  reaches,
  routingIssue,
  rootLane,
  routedWidth,
  laneRenderInput,
  splitterOwner,
  LaneFile,
  LaneRecord,
  LaneChannels,
  canRouteChannels,
  countsChannels,
  LaneDestination,
  LANE_LIMITS,
  HOST_EQUALIZER,
  HOST_SIDECHAIN,
  PHYSICAL_PAIRS,
  SPLITTER_MODES,
} from '../../contract/lanes.js';
import {
  setOutputStage,
  setSourceStage,
  setSourceBand,
  setSourcePresence,
  OPTIONAL_SOURCE_STAGES,
  patchSource,
} from '../../session/session-model.js';
import { outputChannelsCode } from '../../sc/commands.js';
import { assertModelsAvailable } from '../../contract/models.js';
import { inputPairs, moveTargets, reorderLane, materialize } from '../../session/session-lanes.js';
import { route } from '../async-route.js';
import { assertLocal } from '../local-request.js';

function findLane(session, id) {
  const lane = session.lanes.find((entry) => entry.id === id);
  if (!lane) throw new ApiError('NOT_FOUND', 404, 'Couloir inconnu : ' + id);
  return lane;
}

/** Couloirs de bande issus des répartiteurs de `lane`, à toute profondeur. */
function bandsUnder(lanes, lane) {
  return lane.steps
    .filter((s) => s.type === 'splitter')
    .flatMap((s) => s.bands.map((b) => lanes.find((l) => l.id === b.laneId)).filter(Boolean))
    .flatMap((band) => [band, ...bandsUnder(lanes, band)]);
}

function widthOf(session, lane) {
  lane = rootLane(session.lanes, lane) ?? lane;
  return lane.kind === 'source' ? session.sources.find((s) => s.id === lane.sourceId).width : (lane.width ?? 2);
}
function validateDestinations(session, lane, rows) {
  const issue = routingIssue(session.lanes, lane, rows, widthOf(session, lane));
  if (issue) throw new ApiError(issue[0], issue[0] === 'VALIDATION' ? 400 : 409, issue[1]);
}

function presentLane(lane, session, engine, variants) {
  const { lanes } = session;
  const circuit = session.deliveryTarget !== undefined;
  lane = structuredClone(lane);
  const width = widthOf(session, lane);
  const host = circuit && session.deliveryTarget === 'vst3';
  const models = host
    ? laneEffects().filter((v) => laneEffect(v.id, 'vst3'))
    : variants
      ? [...variants.natives, ...laneEffects(), ...variants.read()].filter((v) => v.scope === 'source' || width === 2)
      : [];
  if (lane.kind === 'source') lane.masterRender = engine.laneRecording('master-render-' + lane.id);
  if (lane.kind === 'source') {
    const file = session.sources.find((s) => s.id === lane.sourceId)?.file;
    if (file) lane.sourceFile = file.path;
    const pairs = inputPairs(session, lane);
    if (pairs) lane.inputPairs = pairs;
  }
  const band = lane.kind === 'band';
  if (!circuit)
    lane.instrumented =
      band || lane.kind === 'bus'
        ? { event: 'laneMeter', target: lane.id }
        : lane.kind === 'source'
          ? { event: 'sourceMeter', target: lane.sourceId }
          : { event: 'outputMeter', target: lane.outputId };
  const endpoint = ['entry', 'exit'].includes(lane.kind);
  lane.solo = !!lane.solo;
  lane.mute = !!lane.mute;
  lane.canSolo = !endpoint;
  lane.canMute = !endpoint;
  if (band) lane.parentLaneId = splitterOwner(lanes, lane.splitterId)?.id;
  const baseOffers = library(lanes, lane);
  const offers = host
    ? baseOffers.flatMap((e) =>
        e.type !== 'processing'
          ? [e]
          : e.stage === HOST_SIDECHAIN.stage
            ? [{ type: 'effect', selection: e.stage, label: e.label + ' · sidechain externe', after: e.after }]
            : [],
      )
    : baseOffers;
  const anchors = baseOffers.find((e) => e.type === 'processing')?.after;
  if (anchors)
    offers.push(
      ...models.map((v) => ({
        type: 'processing',
        stage: v.stage,
        variantId: v.id,
        label: v.name,
        category: effectCategory(v.originEffectId ?? v.id),
        after: anchors,
      })),
    );
  lane.moveTargets = Object.fromEntries(
    lane.steps.map((s) => [
      s.id,
      s.custom || ['splitter', 'selector', 'vst3'].includes(s.type)
        ? customMoveTargets(lanes, lane, s)
        : moveTargets(lane, s),
    ]),
  );
  if (host && anchors && routedWidth(session, lane) === HOST_EQUALIZER.width)
    offers.push({ type: 'effect', selection: HOST_EQUALIZER.id, label: 'Égaliseur', after: anchors });
  if (circuit && anchors)
    for (const effect of Object.values(nativeFaustSheets))
      if (effect.inputs === routedWidth(session, lane) && effect.outputs === effect.inputs)
        offers.push({
          type: 'effect',
          selection: effect.id,
          label: effect.name,
          category: effect.category,
          after: anchors,
        });
  lane.library = !circuit && engine.vstAvailable() ? offers : offers.filter((e) => e.type !== 'vst3');
  const owner = band ? lane.id : (lane.sourceId ?? lane.outputId ?? lane.id);
  const inserts = lane.steps.some((s) => s.type === 'vst3') ? engine.vstInserts(owner) : [];
  const parameters = host && circuitParameters(session, lane);
  for (const step of lane.steps) {
    if (parameters && parameters.has(step.id)) step.hostParameters = parameters.get(step.id);
    if (
      !circuit &&
      !step.variantId &&
      (['inputCompressor', 'bandCompressor', 'limiter', 'clipper', 'laneClip'].includes(step.stage) ||
        (step.stage === 'compressor' && ['Compander', 'CompanderD', 'FaustRMS'].includes(step.model)))
    )
      step.gainReduction = { event: 'laneGainReduction', target: step.id };
    // Étage fixe facultatif d'une source : « Retirer » le sort de scsynth (inserted false), ses réglages restent.
    const fixedOptional =
      lane.kind === 'source' &&
      step.type === 'processing' &&
      !step.custom &&
      OPTIONAL_SOURCE_STAGES.includes(step.stage);
    if (fixedOptional) step.inserted = step.settings?.inserted !== false;
    step.canRemove =
      !!step.custom ||
      ['splitter', 'vst3', 'selector'].includes(step.type) ||
      (fixedOptional && step.inserted && !step.variantId);
    step.canBypass =
      step.canRemove ||
      step.type === 'vst3' ||
      step.stage === 'bandCompressor' ||
      typeof step.settings?.enabled === 'boolean' ||
      typeof step.settings?.bypass === 'boolean';
    if (!circuit && step.stage === 'laneRecord') {
      step.recording = engine.laneRecording(step.id);
      const input = laneRenderInput(session, lane, step.id);
      if (input) step.recording.canRender = true;
      if (input?.readerId) step.recording.readerId = input.readerId;
    }
    const effect = scDspSheets[step.variant?.def];
    if (effect) step.effectId = effect.id;
    if (step.variant?.originEffectId) step.variant = documentVariant(step.variant);
    if (width > 1 && canRouteChannels(lane, step)) step.canRouteChannels = true;
    if (step.canRouteChannels || step.type === 'vst3') step.routedWidth = routedWidth(session, lane);
    if (step.type === 'vst3') {
      const state = inserts.find((r) => r.instanceId === step.id);
      step.status = state?.status ?? 'unavailable';
      step.canBypass = state?.status === 'active';
      if (step.canBypass) step.pluginWidth = state.pluginWidth ?? width;
      // Inspecteur : propriétaire et génération de l'instance (paramètres, interface du plug-in).
      step.insertOwner = owner;
      if (state) step.generation = state.generation;
      if (state?.reason) step.reason = state.reason;
      else if (!state)
        step.reason =
          engine.state().status === 'running'
            ? 'Aucune instance de cet effet n’est ouverte dans le moteur (voir le journal, catégorie service).'
            : 'Moteur arrêté : l’effet sera ouvert au démarrage.';
    }
    if (step.type === 'splitter') {
      step.mode = step.mode ?? 'bands';
      if (step.mode === 'pairs') step.canBypass = false;
      step.canEditCuts = step.mode === 'bands';
      step.cutLimits = { min: Math.max(step.bands[0].fromHz, LANE_LIMITS.minCutHz), max: step.bands.at(-1).toHz };
    }
  }
  const selection = lane.kind === 'output' ? engine.state().audioSelection : null;
  const direct = selection?.driver || selection?.backend === 'wasapi' ? selection : null;
  const destinationTargets =
    lane.kind === 'output'
      ? PHYSICAL_PAIRS.filter((n) => !direct || (!direct.only && n < direct.outputs)).map((firstChannel) => ({
          kind: 'physical',
          firstChannel,
          width: 2,
        }))
      : band || lane.kind === 'exit'
        ? []
        : lanes
            .filter((l) => !['source', 'band', 'entry'].includes(l.kind))
            .map((l) => ({
              kind: 'lane',
              laneId: l.id,
              levelDb: 0,
              mute: false,
              width: l.width ?? 2,
              allowed: !reaches(lanes, l.id, lane.id),
              ...(reaches(lanes, l.id, lane.id) && { reason: 'Créerait une boucle.' }),
            }));
  const inUse = lanes.some((l) => l.destinations.some((d) => d.laneId === lane.id));
  if (!circuit)
    lane.destinationMeters = lane.destinations.map((_, i) => ({
      event: 'laneMeter',
      target: lane.id + '/destination/' + i,
    }));
  return {
    ...lane,
    width: widthOf(session, lane),
    canRemove: lane.kind === 'bus' && !inUse,
    ...(lane.kind === 'bus' && inUse && { removeReason: 'Ce bus reçoit encore des envois.' }),
    destinationTargets,
  };
}

function editSettings(current, lane, step, patch, models) {
  const stage = step.stage;
  if (
    step.type !== 'processing' ||
    lane.kind === 'bus' ||
    lane.kind === 'band' ||
    lane.steps.find((s) => !s.custom && s.stage === stage) !== step
  )
    throw new ApiError('VALIDATION', 400, 'Cette étape ne possède pas de réglages natifs adressables.');
  if (step.variantId && (patch.inserted === false || (patch.model !== undefined && patch.model !== step.model)))
    throw new ApiError('VALIDATION', 400, 'Utiliser le sélecteur de variante pour remplacer ce modèle.');
  if (lane.kind === 'output') {
    const id = lane.outputId;
    const session = setOutputStage(current, id, stage, patch, true);
    if (stage === 'compressor') assertModelsAvailable({ [id]: session.outputs[id] }, models);
    // Les nœuds de la sortie sont réglés par le plan de couloir (outputLaneCode, à l'application).
    return { session };
  }
  // Source : les nœuds sont réglés par le plan de couloir (sourceLaneCode, à l'application).
  const id = lane.sourceId;
  let session = current;
  // Présence dans scsynth (couloir vide) : appliquée d'abord, les réglages éventuels ensuite.
  const { inserted, ...rest } = patch;
  if (inserted !== undefined) {
    session = setSourcePresence(session, id, stage, inserted);
    patch = rest;
    if (!Object.keys(patch).length) return { session };
  }
  if (stage !== 'bandCompressor') return { session: setSourceStage(session, id, stage, patch, true) };
  for (const [band, fields] of Object.entries(patch)) session = setSourceBand(session, id, band, fields, true);
  return { session };
}

export function registerLaneRoutes(api, engine, variants, presets, circuitChanged) {
  const modelId = (req) =>
    req.query.model === undefined ? undefined : parse(z.string().regex(/^preset-[1-9]\d*$/), req.query.model, 'Modèle');
  const currentSession = (req) => (modelId(req) ? presets.circuit(modelId(req)).content : engine.session());
  const liveOnly = (req) => {
    if (modelId(req)) throw new ApiError('VALIDATION', 400, 'Commande réservée à la session audio active.');
  };
  const nyquist = (req) => (modelId(req) ? 48000 / 2 : engine.state().audioClock.sampleRate / 2);
  const mutate = (req, edit) =>
    modelId(req)
      ? presets.mutateCircuit(modelId(req), edit, (change) => engine.emit('lanes.changed', change), circuitChanged)
      : engine.mutate(edit);
  const undoKey = (req, id = req.params.id) => (modelId(req) ?? 'live') + '/' + id;
  const laneView = (lane, session) => presentLane(lane, session, engine, variants);
  const undos = new Map();
  const revision = z.number().int().positive();
  const cut = z.strictObject({ hz: z.number().positive(), revision });
  const placement = { after: z.string().optional(), revision };
  const insert = z.discriminatedUnion('type', [
    z.strictObject({ ...placement, type: z.literal('effect'), selection: HostEffectSelection }),
    z.strictObject({
      ...placement,
      type: z.literal('splitter'),
      mode: z.enum(SPLITTER_MODES).optional(),
      bands: z.number().int().min(2).optional(),
      cuts: z.array(z.number().positive()).optional(),
    }),
    z.strictObject({
      ...placement,
      type: z.literal('processing'),
      stage: z.string(),
      variantId: z.string().optional(),
      // Réglages de l'étape copiée (« Dupliquer vers un autre couloir ») ; validés par le schéma de l'étage.
      settings: z.record(z.string(), z.json()).optional(),
    }),
    z.strictObject({
      ...placement,
      type: z.literal('selector'),
      mode: z.literal('wetDry').optional(),
      pointB: z.string().min(1),
    }),
    z.strictObject({
      ...placement,
      type: z.literal('vst3'),
      pluginPath: z.string().min(1),
      firstChannel: z.number().int().min(1).max(MAX_CHANNELS).optional(),
    }),
  ]);
  async function change(req, res, version, edit) {
    const token = randomUUID();
    let before;
    const session = await mutate(req, (current) => {
      const lane = findLane(current, req.params.id);
      if (lane.revision !== version) throw new ApiError('LANE_CHANGED', 409, 'Le couloir a changé.');
      const next = structuredClone(current);
      // Les couloirs de bande suivent leur répartiteur : l'annulation les rétablit avec lui.
      before = {
        ...(lane.kind === 'source' ? { sidechainSourceId: lane.sidechainSourceId } : {}),
        ...(lane.kind === 'band' ? { levelDb: lane.levelDb } : {}),
        steps: lane.steps,
        solo: lane.solo,
        mute: lane.mute,
        bands: bandsUnder(current.lanes, lane),
      };
      const step = edit(findLane(next, lane.id), next);
      if (!modelId(req)) parse(Lanes, next.lanes, 'Couloirs');
      return { session: materialize(next, current), strictVst: step?.type === 'vst3' ? step.id : undefined };
    });
    const row = findLane(session, req.params.id);
    undos.set(undoKey(req, row.id), { token, revision: row.revision, before });
    res.json({ lane: laneView(row, session, engine), inverse: { token, revision: row.revision } });
  }
  api.post(
    '/lanes/:id/steps',
    route(async (req, res) => {
      const data = parse(insert, req.body, 'Insertion');
      if (data.type === 'effect') {
        if (!modelId(req)) throw new ApiError('VALIDATION', 400, 'Choisir un circuit.');
        return change(req, res, data.revision, (lane, next) =>
          insertHostEffect(next, lane, data.selection, routedWidth(next, lane), data.after ?? null),
        );
      }
      if (data.settings?.path) assertLocal(req, 'Choix de fichier local attendu.');
      let effect;
      if (data.type === 'vst3') {
        liveOnly(req);
        assertLocal(req, 'Commande VST3 locale attendue.');
        effect = await engine.vstCatalog.describe(data.pluginPath);
      }
      const variant = data.variantId ? (laneEffect(data.variantId) ?? variants.get(data.variantId)) : undefined;
      await change(req, res, data.revision, (lane, next) => {
        if (variant && (variant.stage !== data.stage || (variant.scope === 'output' && routedWidth(next, lane) !== 2)))
          throw new ApiError('VALIDATION', 400, 'Cette variante est incompatible avec cet étage ou sa largeur.');
        if (!modelId(req) && variant?.scope === 'output' && variant.stage === 'compressor')
          assertModelsAvailable(
            { master: { compressor: { ...variant.settings, inserted: true } } },
            engine.state().models,
          );
        return addLaneStep(next, lane, data, nyquist(req), effect, variant);
      });
    }),
  );
  // « Remplacer par » : nouvelle étape de la bibliothèque à la place d'une étape ajoutée, en une révision.
  api.post(
    '/lanes/:id/steps/:stepId/replace',
    route(async (req, res) => {
      const data = parse(insert, req.body, 'Remplacement');
      if (!['processing', 'vst3', 'effect'].includes(data.type) || data.after !== undefined)
        throw new ApiError('VALIDATION', 400, 'Remplacer par un traitement ou un VST3, sans position.');
      if (data.type === 'effect') {
        if (!modelId(req)) throw new ApiError('VALIDATION', 400, 'Choisir un circuit.');
        return change(req, res, data.revision, (lane, next) => {
          return replaceLaneStep(next, lane, req.params.stepId, (after) =>
            insertHostEffect(next, lane, data.selection, routedWidth(next, lane), after),
          );
        });
      }
      let effect;
      if (data.settings?.path) assertLocal(req, 'Choix de fichier local attendu.');
      if (data.type === 'vst3') {
        liveOnly(req);
        assertLocal(req, 'Commande VST3 locale attendue.');
        effect = await engine.vstCatalog.describe(data.pluginPath);
      }
      const variant = data.variantId ? (laneEffect(data.variantId) ?? variants.get(data.variantId)) : undefined;
      await change(req, res, data.revision, (lane, next) => {
        if (variant && (variant.stage !== data.stage || (variant.scope === 'output' && routedWidth(next, lane) !== 2)))
          throw new ApiError('VALIDATION', 400, 'Cette variante est incompatible avec cet étage ou sa largeur routée.');
        return replaceLaneStep(next, lane, req.params.stepId, (after) =>
          addLaneStep(next, lane, { ...data, after: after ?? undefined }, nyquist(req), effect, variant),
        );
      });
    }),
  );
  // Renommer un couloir : le nom d'un bus est celui du couloir, celui d'une source est le nom de la source.
  // Sorties et bandes ont un nom fixe.
  api.patch(
    '/lanes/:id',
    route(async (req, res) => {
      const { name, revision } = parse(
        z.strictObject({ name: z.string().trim().min(1).max(64), revision: z.number().int().positive() }),
        req.body,
        'Nom du couloir',
      );
      const session = await mutate(req, (current) => {
        const lane = findLane(current, req.params.id);
        if (lane.revision !== revision) throw new ApiError('LANE_CHANGED', 409, 'Le couloir a changé.');
        if (lane.kind === 'source') return { session: patchSource(current, lane.sourceId, { name }) };
        if (lane.kind !== 'bus') throw new ApiError('VALIDATION', 400, 'Le nom de ce couloir est fixe.');
        const next = structuredClone(current);
        findLane(next, lane.id).name = name;
        return { session: materialize(next, current) };
      });
      res.json({ lane: laneView(findLane(session, req.params.id), session, engine) });
    }),
  );
  api.delete(
    '/lanes/:id/steps/:stepId',
    route(async (req, res) => {
      const version = parse(z.coerce.number().int().positive(), req.query.revision, 'Révision');
      const initial = findLane(currentSession(req), req.params.id);
      const selected = locateStep(initial, req.params.stepId).step;
      if (
        initial.kind === 'source' &&
        selected.type === 'processing' &&
        !selected.custom &&
        OPTIONAL_SOURCE_STAGES.includes(selected.stage)
      ) {
        // Étage fixe : retiré de scsynth, réglages gardés ; l'inverse le réinsère avec ces réglages.
        let inverse;
        const session = await mutate(req, (current) => {
          const lane = findLane(current, req.params.id);
          if (lane.revision !== version) throw new ApiError('LANE_CHANGED', 409, 'Le couloir a changé.');
          const { step } = locateStep(lane, selected.id);
          if (step.variantId)
            throw new ApiError('VALIDATION', 400, 'Utiliser le sélecteur de variante pour remplacer ce modèle.');
          inverse = { settings: step.settings };
          return editSettings(current, lane, step, { inserted: false }, engine.state().models);
        });
        return res.json({ lane: laneView(findLane(session, req.params.id), session, engine), inverse });
      }
      await change(req, res, version, (lane, next) => removeLaneStep(next, lane, req.params.stepId));
    }),
  );
  api.post(
    '/lanes/:id/steps/:stepId/restart',
    route(async (req, res) => {
      liveOnly(req);
      await engine.restartLaneFile(req.params.id, req.params.stepId);
      res.status(204).end();
    }),
  );
  api.post(
    '/lanes/:id/render/start',
    route(async (req, res) => {
      liveOnly(req);
      assertLocal(req, 'Choix de fichier local attendu.');
      const render = parse(
        LaneRecord.extend({
          path: LaneFile.shape.path.refine((p) => !!p && Array.from(p).every((ch) => ch.charCodeAt(0) >= 32)),
          outputPath: z
            .string()
            .refine(
              (p) =>
                path.isAbsolute(p) &&
                /\.wav$/i.test(p) &&
                Array.from(p).every((ch) => ch.charCodeAt(0) >= 32) &&
                (process.platform !== 'win32' || (/^[a-z]:[\\/]/i.test(p) && !p.slice(2).includes(':'))),
              'Choisissez un nouveau WAV sur un disque local.',
            ),
          interpolation: z.enum(interpolationModes),
        }),
        req.body,
        'Rendu Master',
      );
      checkLaneFile(render.path);
      const lane = findLane(currentSession(req), req.params.id);
      if (lane.kind !== 'source') throw new ApiError('VALIDATION', 400, 'Choisir un couloir source.');
      res.json(await engine.startLaneRecording(lane.id, 'master-render-' + lane.id, true, render));
    }),
  );
  api.post(
    '/lanes/:id/render/stop',
    route(async (req, res) => {
      liveOnly(req);
      res.json(await engine.stopLaneRecording(req.params.id, 'master-render-' + req.params.id));
    }),
  );
  // Enregistreur de fichier : démarrer et arrêter ne changent pas la session (ni révision ni annulation).
  for (const action of ['start', 'stop'])
    api.post(
      `/lanes/:id/steps/:stepId/record/${action}`,
      route(async (req, res) => {
        liveOnly(req);
        const body = parse(
          z.strictObject(action === 'start' ? { offline: z.boolean().optional() } : {}),
          req.body ?? {},
          'Corps',
        );
        const { id, stepId } = req.params;
        res.json(
          action === 'start'
            ? await engine.startLaneRecording(id, stepId, body.offline)
            : await engine.stopLaneRecording(id, stepId),
        );
      }),
    );
  for (const method of ['post', 'delete'])
    api[method](
      '/lanes/:id/steps/:stepId/cuts',
      route(async (req, res) => {
        const data = parse(cut, req.body, 'Coupure');
        await change(req, res, data.revision, (lane, next) =>
          editCut(next, lane, req.params.stepId, data.hz, method === 'delete'),
        );
      }),
    );
  api.post(
    '/lanes/:id/undo',
    route(async (req, res) => {
      const data = parse(z.strictObject({ token: z.uuid(), revision }), req.body, 'Annulation');
      const deleted = undos.get(undoKey(req));
      if (deleted?.removed) {
        const session = await mutate(req, (current) => {
          if (
            deleted !== undos.get(undoKey(req)) ||
            deleted.token !== data.token ||
            deleted.revision !== data.revision ||
            current.lanes.some((l) => l.id === req.params.id)
          )
            throw new ApiError('LANE_CHANGED', 409, 'Action inverse périmée.');
          const lane = { ...deleted.removed, revision: data.revision + 1 };
          validateDestinations(current, lane, lane.destinations);
          const lanes = [...current.lanes];
          lanes.splice(Math.min(deleted.index, lanes.length), 0, lane);
          return { session: materialize({ ...current, lanes }, current) };
        });
        undos.delete(undoKey(req));
        const lane = findLane(session, req.params.id);
        return res.json({ lane: laneView(lane, session, engine), inverse: { remove: true, revision: lane.revision } });
      }
      await change(req, res, data.revision, (lane, next) => {
        const undo = undos.get(undoKey(req, lane.id));
        if (undo?.token !== data.token || undo.revision !== lane.revision)
          throw new ApiError('LANE_CHANGED', 409, 'Action inverse périmée.');
        // L'annulation rétablit la structure du couloir ; les réglages des étapes fixes restent ceux en cours
        // (ils passent par leurs propres routes, qui transmettent les commandes à scsynth).
        const current = new Map(lane.steps.filter((s) => s.type === 'processing' && !s.custom).map((s) => [s.id, s]));
        const { bands, ...content } = structuredClone(undo.before);
        const dropped = new Set(bandsUnder(next.lanes, lane).map((l) => l.id));
        next.lanes = [...next.lanes.filter((l) => !dropped.has(l.id)), ...bands];
        Object.assign(lane, content);
        for (const step of lane.steps) {
          const now = current.get(step.id);
          if (!now || step.type !== 'processing' || step.custom) continue;
          step.settings = structuredClone(now.settings);
          if (now.variant) step.variant = structuredClone(now.variant);
          else delete step.variant;
        }
      });
    }),
  );
  api.patch(
    '/lanes/:id/monitor',
    route(async (req, res) => {
      const data = parse(
        z
          .strictObject({
            revision,
            sidechainSourceId: z.string().min(1).nullable().optional(),
            solo: z.boolean().optional(),
            mute: z.boolean().optional(),
            levelDb: z.number().min(LANE_LIMITS.minBandLevelDb).max(LANE_LIMITS.maxBandLevelDb).optional(),
          })
          .refine((v) => 'solo' in v || 'mute' in v || 'sidechainSourceId' in v || 'levelDb' in v),
        req.body,
        'Écoute',
      );
      await change(req, res, data.revision, (lane) => {
        if (['entry', 'exit'].includes(lane.kind)) throw new ApiError('VALIDATION', 400, 'Port neutre.');
        if ('sidechainSourceId' in data) {
          if (lane.kind !== 'source') throw new ApiError('VALIDATION', 400, 'Une source est requise.');
          if (data.sidechainSourceId) lane.sidechainSourceId = data.sidechainSourceId;
          else delete lane.sidechainSourceId;
        }
        if ('levelDb' in data) {
          if (lane.kind !== 'band') throw new ApiError('VALIDATION', 400, 'Le niveau se règle sur une bande.');
          if (data.levelDb) lane.levelDb = data.levelDb;
          else delete lane.levelDb;
        }
        for (const key of ['solo', 'mute'])
          if (key in data) {
            if (data[key]) lane[key] = true;
            else delete lane[key];
          }
      });
    }),
  );
  api.post(
    '/lanes',
    route(async (req, res) => {
      const data = parse(
        z.strictObject({
          name: z.string().trim().min(1),
          width: z.number().int().positive(),
          destinations: z.array(LaneDestination),
        }),
        req.body,
        'Bus',
      );
      const lane = { id: randomUUID(), kind: 'bus', steps: [], revision: 1, ...data };
      const session = await mutate(req, (current) => {
        validateDestinations(current, lane, lane.destinations);
        return { session: materialize({ ...current, lanes: [...current.lanes, lane] }, current) };
      });
      res.status(201).json(laneView(findLane(session, lane.id), session, engine));
    }),
  );
  api.delete(
    '/lanes/:id',
    route(async (req, res) => {
      const version = parse(z.coerce.number().int().positive(), req.query.revision, 'Révision');
      const token = randomUUID();
      let removed, index, view;
      await mutate(req, (current) => {
        const lane = findLane(current, req.params.id);
        if (lane.kind !== 'bus') throw new ApiError('VALIDATION', 400, 'Seul un bus peut être supprimé ici.');
        if (version !== lane.revision) throw new ApiError('LANE_CHANGED', 409, 'Le couloir a changé.');
        if (current.lanes.some((l) => l.destinations.some((d) => d.laneId === lane.id)))
          throw new ApiError('BUS_IN_USE', 409, 'Ce bus reçoit encore des envois.');
        removed = lane;
        index = current.lanes.indexOf(lane);
        view = laneView(lane, current, engine);
        return { session: materialize({ ...current, lanes: current.lanes.filter((l) => l !== lane) }, current) };
      });
      const inverse = { token, revision: version + 1 };
      undos.set(undoKey(req, removed.id), { ...inverse, removed, index });
      res.json({ lane: view, inverse });
    }),
  );
  api.get('/lanes', (req, res) => {
    const session = currentSession(req);
    res.json(session.lanes.map((lane) => laneView(lane, session, engine)));
  });
  api.get('/lanes/limits', (req, res) => res.json(LANE_LIMITS));
  // Spectre : l'interface envoie les points de mesure visibles, le moteur démarre et arrête les analyses.
  api.get(
    '/lanes/beat',
    route(async (req, res) => {
      liveOnly(req);
      res.json(await engine.beatPorts());
    }),
  );
  // Détail du tempo pour un destinataire qui l'affiche (inspecteur Tempo) ; l'état seul arrive sans demande.
  api.put(
    '/lanes/beat/watch',
    route(async (req, res) => {
      liveOnly(req);
      const { watch, client } = parse(
        z.strictObject({
          watch: z.boolean(),
          client: z
            .string()
            .regex(/^[\w-]{1,64}$/)
            .optional(),
        }),
        req.body,
        'Détail du tempo',
      );
      res.json(await engine.setBeatWatch(watch, client ?? ''));
    }),
  );
  const beatPoint = z.string().regex(/^[\w.-]+@[\w.-]+#[1-9]\d{0,2}:[12]$/);
  const beatCue = BeatCue.refine((c) => c.level + c.accent <= 0);
  api.put(
    '/lanes/beat',
    route(async (req, res) => {
      liveOnly(req);
      const config = parse(
        z.union([
          z.strictObject({ mode: z.literal('off') }),
          z.strictObject({ mode: z.literal('click'), cue: beatCue.nullable() }),
          z.strictObject({
            mode: z.literal('metronome'),
            point: beatPoint,
            bpm: BeatBpm,
            cue: beatCue,
          }),
          z
            .strictObject({
              mode: z.literal('grid'),
              bpm: BeatBpm.optional(),
              offset: z.number().int().min(-1000).max(1000).optional(),
              keepPhase: z.boolean().optional(),
              a: z.number().int().nonnegative(),
              b: z.number().int().positive(),
              count: z.number().int().positive(),
            })
            .refine(
              ({ a, b, count, offset = 0, keepPhase }) =>
                b <= 2147483647 && b - a >= 100 * count && a + offset >= 0 && (!keepPhase || offset === 0),
            ),
          z
            .strictObject({
              mode: z.enum(['audio', 'publish', 'follow']),
              point: beatPoint,
              port: z.number().int().min(-1).max(65535),
              loss: z.enum(['hold', 'pause']),
              review: z.boolean().optional(),
              lowHz: z.number().int().min(20).max(20000).optional(),
              midiMs: z.number().int().min(-1000).max(1000).optional(),
              linkMs: z.number().int().min(-1000).max(1000).optional(),
              cue: beatCue.optional(),
            })
            .refine(
              (c) =>
                (!c.lowHz || c.mode !== 'follow') && (!c.linkMs || c.mode === 'publish') && (!c.midiMs || c.port >= 0),
            ),
        ]),
        req.body,
        'Détection de tempo',
      );
      res.json(await engine.setBeat(config));
    }),
  );
  api.get('/lanes/spectrum', (req, res) => {
    liveOnly(req);
    res.json(engine.laneSpectrumState());
  });
  api.put(
    '/lanes/spectrum',
    route(async (req, res) => {
      liveOnly(req);
      // Points : « couloir » (fin du couloir) ou « couloir@étape » (juste après l'étape).
      const { points } = parse(z.strictObject({ points: z.array(z.string().min(1)) }), req.body, 'Spectre');
      res.json(await engine.setLaneSpectrum([...new Set(points)]));
    }),
  );
  api.get('/lanes/:id', (req, res) => {
    const session = currentSession(req);
    res.json(laneView(findLane(session, req.params.id), session, engine));
  });
  api.patch(
    '/lanes/:id/steps/:stepId',
    route(async (req, res) => {
      const version = { revision: z.number().int().positive().optional() };
      const initial = findLane(currentSession(req), req.params.id);
      const selected = locateStep(initial, req.params.stepId).step;
      const values =
        selected.type === 'faust'
          ? z
              .record(
                z
                  .string()
                  .min(1)
                  .refine((name) => !Object.hasOwn(Object.prototype, name)),
                z.number().refine((v) => Number.isFinite(Math.fround(v))),
              )
              .refine((v) => Object.keys(v).length > 0)
          : VariantValues;
      const edit = parse(
        z.union([
          z.strictObject({ ...version, pointB: z.string().min(1) }),
          z.strictObject({ ...version, after: z.string().min(1).nullable() }),
          z.strictObject({ ...version, bypass: z.boolean() }),
          z.strictObject({
            ...version,
            pairRouting: z.union([
              z.strictObject({ mode: z.literal('all') }),
              z.strictObject({ mode: z.enum(['separate', 'sum']), gain: pairGain }),
            ]),
          }),
          z.strictObject({ ...version, channels: LaneChannels.nullable() }),
          z.strictObject({ ...version, firstChannel: z.number().int().min(1).max(MAX_CHANNELS) }),
          z.strictObject({ ...version, values }),
          z.strictObject({ ...version, parameterLinks: ParameterLinks.nullable() }),
          z.strictObject({ ...version, modulation: NativeFaustModulations.nullable() }),
          z.strictObject({ ...version, profile: z.string().min(1).nullable() }),
          z.strictObject({
            ...version,
            settings: z.record(z.string(), z.json()).refine((v) => Object.keys(v).length > 0),
          }),
        ]),
        req.body,
        'Étape',
      );
      const { after, revision } = edit;
      if ('firstChannel' in edit && selected.type !== 'vst3')
        throw new ApiError('VALIDATION', 400, 'Choix des canaux réservé aux inserts VST3.');
      if ('pointB' in edit)
        return change(req, res, revision ?? initial.revision, (lane, next) => {
          const { step } = locateStep(lane, selected.id);
          const offer = library(next.lanes, lane).find((o) => o.mode === 'wetDry');
          // Les deux derniers points sont la sortie Wet et le sélecteur lui-même.
          const points = offer?.pointsAfter[step.id] ?? [];
          if (step.wetPct === undefined || !points.slice(0, -2).includes(edit.pointB))
            throw new ApiError('VALIDATION', 400, 'Choisir Dry avant le premier traitement et Wet après le dernier.');
          step.pointB = edit.pointB;
        });
      if (edit.pairRouting)
        return change(req, res, revision ?? initial.revision, (lane, next) =>
          routePairs(next, lane, selected.id, edit.pairRouting, nyquist(req)),
        );
      if ('channels' in edit)
        return change(req, res, revision ?? initial.revision, (lane, next) => {
          const { step } = locateStep(lane, selected.id);
          const range = edit.channels;
          if (range && countsChannels(step))
            throw new ApiError(
              'VALIDATION',
              400,
              'Ce traitement dépend du nombre de voies : il s’applique à toutes les voies du couloir.',
            );
          if (!canRouteChannels(lane, step) || (range && range.first + range.width - 1 > routedWidth(next, lane)))
            throw new ApiError('VALIDATION', 400, 'Canaux incompatibles avec le traitement.');
          if (range) step.channels = range;
          else delete step.channels;
        });
      if (selected.stage === 'laneFile' && edit.settings && 'path' in edit.settings)
        assertLocal(req, 'Choix de fichier local attendu.');
      if ('profile' in edit) {
        if (!modelId(req) || selected.type !== 'faust')
          throw new ApiError('VALIDATION', 400, 'Le profil vise un DSP Faust de ce circuit.');
        return change(req, res, revision ?? initial.revision, (lane) => {
          const { step } = locateStep(lane, selected.id);
          const effect = nativeFaustEffect(step.effect);
          const values = effect && nativeFaustValues(effect, edit.profile ?? undefined);
          if (!values) throw new ApiError('VALIDATION', 400, 'Profil Faust inconnu.');
          if (edit.profile === null) delete step.profile;
          else step.profile = edit.profile;
          step.values = values;
        });
      }
      if ('parameterLinks' in edit) {
        if (!modelId(req) || !['processing', 'faust'].includes(selected.type))
          throw new ApiError('VALIDATION', 400, 'Choisissez un traitement du circuit VST3.');
        return change(req, res, revision ?? initial.revision, (lane, next) => {
          if (next.deliveryTarget !== 'vst3') throw new ApiError('VALIDATION', 400, 'Choisissez un circuit VST3.');
          const { step } = locateStep(lane, selected.id);
          if (edit.parameterLinks) step.parameterLinks = edit.parameterLinks;
          else delete step.parameterLinks;
        });
      }
      if ('modulation' in edit) {
        if (!modelId(req) || selected.type !== 'faust')
          throw new ApiError('VALIDATION', 400, 'La modulation vise un DSP Faust de ce circuit.');
        return change(req, res, revision ?? initial.revision, (lane) => {
          const { step } = locateStep(lane, selected.id);
          if (edit.modulation) step.modulation = edit.modulation;
          else delete step.modulation;
        });
      }
      if (edit.values)
        return change(req, res, revision ?? initial.revision, (lane) => {
          const { step } = locateStep(lane, selected.id);
          if (step.type === 'faust') step.values = { ...step.values, ...edit.values };
          else setVariantValues(step, edit.values);
        });
      if (
        selected.custom ||
        ['splitter', 'selector'].includes(selected.type) ||
        (selected.type === 'vst3' && after !== undefined)
      ) {
        return change(req, res, revision ?? initial.revision, (lane, next) => {
          const { step, steps, index } = locateStep(lane, selected.id);
          if (after !== undefined) {
            const end = step.type === 'splitter' ? 2 : 1;
            if (!customMoveTargets(next.lanes, lane, step).includes(after))
              throw new ApiError('VALIDATION', 400, 'Position incompatible.');
            const moved = steps.splice(index, end);
            steps.splice(steps.findIndex((s) => s.id === after) + 1, 0, ...moved);
            return step;
          } else if (step.type === 'splitter' && edit.settings)
            throw new ApiError('VALIDATION', 400, 'Utiliser les coupures du répartiteur.');
          else if (step.type === 'faust') {
            if (edit.settings) throw new ApiError('VALIDATION', 400, 'Utiliser les valeurs de contrôle Faust.');
            if ('bypass' in edit) step.bypass = edit.bypass;
          } else editCustomStep(step, edit);
        });
      }
      let inverse;
      const session = await mutate(req, (current) => {
        const lane = findLane(current, req.params.id);
        const { step } = locateStep(lane, req.params.stepId);
        if (!step || (after && !lane.steps.some((s) => s.id === after)))
          throw new ApiError('NOT_FOUND', 404, 'Étape inconnue dans ce couloir.');
        if (revision !== undefined && lane.revision !== revision)
          throw new ApiError(
            'LANE_CHANGED',
            409,
            'Le couloir a changé. Reprendre le déplacement dans son nouvel ordre.',
          );
        if (after === undefined) {
          if (step.type === 'vst3' && ('bypass' in edit || 'firstChannel' in edit)) {
            const owner = lane.kind === 'band' ? lane.id : (lane.sourceId ?? lane.outputId ?? lane.id);
            const record = engine.vstInserts(owner).find((r) => r.instanceId === step.id);
            if (record?.status !== 'active')
              throw new ApiError('ENGINE_BUSY', 409, 'Cet insert VST3 est indisponible.');
            const next = structuredClone(current);
            if ('firstChannel' in edit) {
              const width = routedWidth(current, lane);
              const n = record.pluginWidth ?? width;
              if (edit.firstChannel - 1 + n > width)
                throw new ApiError(
                  'VALIDATION',
                  400,
                  'Le VST3 dépasse les canaux disponibles à cet endroit du routage.',
                );
              const previous = step.firstChannel ?? 1;
              inverse = { firstChannel: previous };
              if (previous === edit.firstChannel) return { unchanged: true };
              locateStep(findLane(next, lane.id), step.id).step.firstChannel = edit.firstChannel;
              const channels = (first) =>
                `~mxVstChannels.(${JSON.stringify(owner)},${JSON.stringify(step.id)},${first - 1})`;
              return {
                session: materialize(next, current),
                code: channels(edit.firstChannel),
                rollbackCode: channels(previous),
              };
            }
            inverse = { bypass: step.bypass };
            if (step.bypass === edit.bypass) return { unchanged: true };
            locateStep(findLane(next, lane.id), step.id).step.bypass = edit.bypass;
            const bypassCode = (value) => `~mxVstBypass.(${JSON.stringify(owner)},${JSON.stringify(step.id)},${value})`;
            return {
              session: materialize(next, current),
              code: bypassCode(edit.bypass),
              rollbackCode: bypassCode(step.bypass),
            };
          }
          let patch = edit.settings;
          if ('bypass' in edit) {
            if (step.stage === 'bandCompressor') {
              patch = Object.fromEntries(['low', 'mid', 'high'].map((b) => [b, { bypass: edit.bypass }]));
            } else if (typeof step.settings?.bypass === 'boolean') patch = { bypass: edit.bypass };
            else if (typeof step.settings?.enabled === 'boolean') patch = { enabled: !edit.bypass };
            else throw new ApiError('VALIDATION', 400, 'Ce traitement ne publie pas de contournement indépendant.');
            // Réactiver un étage absent du graphe l'insère (couloir vide) ; une sortie exige toujours l'insertion.
            if (!edit.bypass && step.settings?.inserted === false) {
              if (lane.kind !== 'source')
                throw new ApiError('VALIDATION', 400, 'Insérer le traitement avant de l’activer.');
              patch = { ...patch, inserted: true };
            }
          }
          inverse = { settings: step.settings };
          return editSettings(current, lane, step, patch, engine.state().models);
        }
        if (!moveTargets(lane, step).includes(after))
          throw new ApiError('VALIDATION', 400, 'Déplacement incompatible avec le chemin du signal.');
        inverse = { after: lane.steps[lane.steps.indexOf(step) - 1]?.id ?? null };
        return { session: reorderLane(current, lane, step, after) };
      });
      res.json({ lane: laneView(findLane(session, req.params.id), session, engine), inverse });
    }),
  );
  api.put(
    '/lanes/:id/destinations',
    route(async (req, res) => {
      const list = z.array(LaneDestination);
      const { destinations, revision } = Array.isArray(req.body)
        ? { destinations: parse(list, req.body, 'Destinations') }
        : parse(
            z.strictObject({ destinations: list, revision: z.number().int().positive() }),
            req.body,
            'Destinations',
          );
      let inverse;
      const session = await mutate(req, (current) => {
        const lane = findLane(current, req.params.id);
        if (revision !== undefined && lane.revision !== revision)
          throw new ApiError('LANE_CHANGED', 409, 'Le couloir a changé depuis la sélection des destinations.');
        if (lane.kind === 'band')
          throw new ApiError('NO_DESTINATION', 409, 'Une bande sort uniquement par son sommateur.');
        inverse = lane.destinations;
        validateDestinations(current, lane, destinations);
        const next = structuredClone(current);
        findLane(next, lane.id).destinations = destinations;
        if (lane.kind === 'output') next.outputChannels[lane.outputId] = destinations[0].firstChannel;
        return {
          session: materialize(next, current),
          ...(lane.kind === 'output' &&
            current.outputChannels[lane.outputId] !== destinations[0].firstChannel && {
              code: outputChannelsCode(lane.outputId, destinations[0].firstChannel),
            }),
        };
      });
      res.json({ lane: laneView(findLane(session, req.params.id), session, engine), inverse });
    }),
  );
}
