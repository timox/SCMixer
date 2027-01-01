import { z } from 'zod';
import { FaustComposition, isCompositionId } from '../contract/faust-composition.js';
import { randomUUID } from 'node:crypto';
import {
  nativeFaustEffect,
  nativeFaustValues,
  nativeFaustFields,
  nativeFaustModulation,
  NativeFaustModulations,
} from '../contract/faust-dsp.js';
import { isDeepStrictEqual } from 'node:util';
import { ApiError, codes } from '../contract/errors.js';
import {
  HOST_EQUALIZER,
  HOST_SIDECHAIN,
  bandLaneSchema,
  processingLaneStepSchema,
  splitterStep,
  sumStep,
  validateLanes,
} from '../contract/lanes.js';
import { defaultOutput, ProcessingVariantSnapshot, variantSettingsSchema } from '../contract/schemas.js';
import { hostLaneEffect, supportsHostGainMax } from '../contract/sc-dsp.js';
import { addLaneStep, library } from './lane-steps.js';
import { validValues } from '../contract/variant-controls.js';

// Un circuit d'effet VST3 possède un couloir principal alimenté par l'hôte.
// Les étapes sont les mêmes instantanés que dans les couloirs SCMixer : ni source physique,
// ni Master/Cue artificiels. La largeur est celle des deux bus principaux.
const processing = processingLaneStepSchema(ProcessingVariantSnapshot);
export const nativeFaustStep = z.strictObject({
  type: z.literal('faust'),
  id: z.string().min(1),
  effect: z.string().min(1),
  sourceSha256: z.string().regex(/^[0-9a-f]{64}$/),
  composition: FaustComposition.optional(),
  profile: z.string().optional(),
  modulation: NativeFaustModulations.optional(),
  values: z.record(z.string(), z.number()),
  bypass: z.boolean(),
  custom: z.literal(true),
});
const hostStep = z.union([
  processing,
  nativeFaustStep,
  splitterStep.refine((step) => step.mode === 'copy', 'Seule la copie parallèle est admise dans un circuit hôte.'),
  sumStep,
]);
export const HostContent = z
  .strictObject({
    deliveryTarget: z.enum(['vst3', 'standalone']),
    lanes: z
      .tuple([
        z.strictObject({
          kind: z.literal('host'),
          id: z.literal('host-main'),
          name: z.string().min(1),
          revision: z.literal(1),
          width: z.union([z.literal(1), z.literal(2)]),
          steps: z
            .array(hostStep)
            .min(1)
            .refine(
              (steps) => steps.filter((step) => step.type !== 'sum').length <= 256,
              '256 traitements au maximum.',
            ),
          destinations: z.tuple([]),
        }),
      ])
      .rest(bandLaneSchema(hostStep))
      .superRefine(validateLanes),
  })
  .superRefine(({ lanes, deliveryTarget }, ctx) => {
    const { width } = lanes[0];
    for (const [laneIndex, lane] of lanes.entries()) {
      for (const [i, step] of lane.steps.entries()) {
        const issue = hostStepIssue(step, width, deliveryTarget);
        if (issue) ctx.addIssue({ code: 'custom', path: ['lanes', laneIndex, 'steps', i], message: issue });
      }
    }
  });

// Validate the real catalogue identity for a step, at the width of its owning bus.
// New editable circuits may change declared control values; historical model snapshots
// retain their previous validation contract.
export function hostStepIssue(step, width, deliveryTarget, editable = false) {
  if (step.type === 'splitter' || step.type === 'sum' || (editable && step.type === 'selector')) return;
  if (step.type === 'faust') {
    if (Boolean(step.composition) !== isCompositionId(step.effect)) return 'Composition Faust absente ou inattendue.';
    const effect = nativeFaustEffect(step.effect, step.composition);
    if (
      editable &&
      deliveryTarget === 'vst3' &&
      effect?.descriptor.spectral &&
      step.modulation?.some((m) => m.source === 'envelope')
    )
      return 'Adaptateur spectral incompatible avec la clé stéréo : enveloppe auxiliaire non qualifiée.';
    const defaults = effect && nativeFaustValues(effect, step.profile);
    const fields = effect && nativeFaustFields(effect).map((f) => ({ ...f, name: f.id }));
    const valid =
      defaults &&
      (editable
        ? Object.keys(step.values).length === fields.length &&
          validValues(fields, step.values) &&
          Object.values(step.values).every((v) => Number.isFinite(Math.fround(v)))
        : isDeepStrictEqual(step.values, defaults));
    if (
      !effect ||
      (deliveryTarget === 'standalone' && step.modulation?.some((m) => m.source === 'envelope')) ||
      effect.descriptor.inputs !== width ||
      effect.descriptor.outputs !== width ||
      effect.descriptor.sourceSha256 !== step.sourceSha256 ||
      !valid ||
      !nativeFaustModulation(effect, step.modulation)
    )
      return 'DSP Faust natif ou profil invalide.';
    return;
  }
  if (step.type !== 'processing') return 'Traitement non admis dans le circuit VST3.';
  const sidechain = step.stage === HOST_SIDECHAIN.stage && !step.variantId;
  const equalizer = step.scope === HOST_EQUALIZER.scope && step.stage === HOST_EQUALIZER.stage;
  const gainMax = supportsHostGainMax(step.variantId) ? step.variant?.controls?.[0]?.max : undefined;
  const effect = sidechain || equalizer ? undefined : hostLaneEffect(step.variantId, gainMax);
  const admitted = sidechain
    ? deliveryTarget === 'vst3' &&
      step.model === HOST_SIDECHAIN.stage &&
      !step.variant &&
      !step.scope &&
      step.settings.inserted === true &&
      variantSettingsSchema('source', step.stage).safeParse(step.settings).success
    : equalizer
      ? width === HOST_EQUALIZER.width &&
        step.model === HOST_EQUALIZER.stage &&
        (editable || !step.bypass) &&
        !step.variantId &&
        !step.variant &&
        variantSettingsSchema(HOST_EQUALIZER.scope, HOST_EQUALIZER.stage).safeParse(step.settings).success
      : effect &&
        step.variant?.id === effect.id &&
        step.variant.def === effect.def &&
        step.stage === effect.stage &&
        step.model === effect.model &&
        step.scope === effect.scope &&
        isDeepStrictEqual(step.settings, step.variant.settings);
  // Les circuits éditables passent par validateLanes, qui vérifie déjà l’admissibilité du routage.
  const invalidChannels = step.channels && (!editable || step.channels.first + step.channels.width - 1 > width);
  if (!admitted || !step.custom || invalidChannels || step.inputFold)
    return 'Traitement non admis dans le circuit VST3.';
  if (
    editable &&
    effect &&
    (!isDeepStrictEqual(step.variant.controls, effect.controls) ||
      step.variant.formula !== effect.formula ||
      !validValues(effect.controls, step.variant.values))
  )
    return 'Identité ou réglages de variante invalides.';
}

export function hostModel(width, effects, deliveryTarget = 'vst3', resolveComposition) {
  const lane = { kind: 'host', id: 'host-main', name: 'Signal hôte', revision: 1, width, steps: [], destinations: [] };
  if (deliveryTarget === 'standalone') lane.name = 'Entrée audio';
  const content = { deliveryTarget, lanes: [lane] };
  for (const selection of effects) insertHostEffect(content, lane, selection, width, undefined, resolveComposition);
  return content;
}

// Same effect instantiation for the collection and the lane editor, independent of the endpoint.
export function insertHostEffect(
  content,
  lane,
  selection,
  width,
  after = lane.steps.at(-1)?.id ?? null,
  resolveComposition,
) {
  if (['entry', 'exit'].includes(lane.kind))
    throw new ApiError('VALIDATION', codes.VALIDATION, 'Insérer le traitement dans un couloir de transit.');
  if (!library(content.lanes, lane)[0]?.after.includes(after))
    throw new ApiError('VALIDATION', 400, 'Position incompatible avec cette étape.');
  const { deliveryTarget } = content;
  const overrides = typeof selection === 'string' ? undefined : selection.values;
  if (overrides && !content.lanes.some((entry) => entry.kind === 'entry'))
    throw new ApiError('VALIDATION', 400, 'Les valeurs à l’insertion exigent un circuit éditable.');
  const id = typeof selection === 'string' ? selection : selection.id;
  const profile = typeof selection === 'string' ? undefined : selection.profile;
  const modulation = typeof selection === 'string' ? undefined : selection.modulation;
  const gainMax = typeof selection === 'string' ? undefined : selection.gainMax;
  if (gainMax !== undefined && !supportsHostGainMax(id))
    throw new ApiError('VALIDATION', codes.VALIDATION, 'Plage de gain non admise : ' + id);
  let target = lane;
  if (typeof selection !== 'string' && selection.parallel) {
    // La copie transmet le spectre entier. L’intervalle est celui du modèle de référence à 48 kHz.
    const split = addLaneStep(content, lane, { type: 'splitter', mode: 'copy', after: after ?? undefined }, 48000 / 2);
    const [dry, wet] = split.bands.map(({ laneId }) => content.lanes.find(({ id }) => id === laneId));
    dry.name = 'Sec';
    wet.name = 'Traité';
    target = wet;
    after = null;
  }
  const nativeEffect = isCompositionId(id) ? resolveComposition?.(id) : nativeFaustEffect(id);
  if (nativeEffect) {
    const defaults = nativeFaustValues(nativeEffect, profile);
    const values = defaults && { ...defaults, ...overrides };
    const { inputs, outputs, sourceSha256 } = nativeEffect.descriptor;
    if (!values || inputs !== width || outputs !== width)
      throw new ApiError('VALIDATION', codes.VALIDATION, 'Profil ou largeur incompatible avec le DSP Faust : ' + id);
    if (deliveryTarget === 'standalone' && modulation?.some((m) => m.source === 'envelope'))
      throw new ApiError('VALIDATION', codes.VALIDATION, 'Une enveloppe externe nécessite un bus hôte.');
    if (!nativeFaustModulation(nativeEffect, modulation))
      throw new ApiError('VALIDATION', codes.VALIDATION, 'Modulation Faust invalide : ' + id);
    const step = {
      type: 'faust',
      id: 'step-' + randomUUID(),
      effect: id,
      sourceSha256,
      ...(nativeEffect.composition && { composition: nativeEffect.composition }),
      ...(profile !== undefined && { profile }),
      ...(modulation !== undefined && { modulation }),
      values,
      bypass: false,
      custom: true,
    };
    target.steps.splice(target.steps.findIndex((s) => s.id === after) + 1, 0, step);
    return step;
  }
  if (overrides !== undefined)
    throw new ApiError('VALIDATION', 400, 'Les valeurs initiales directes visent un DSP Faust.');
  if (modulation !== undefined) throw new ApiError('VALIDATION', codes.VALIDATION, 'Modulation non admise : ' + id);
  if (profile !== undefined) throw new ApiError('VALIDATION', codes.VALIDATION, 'Profil non admis : ' + id);
  if (id === HOST_EQUALIZER.id) {
    if (width !== HOST_EQUALIZER.width)
      throw new ApiError('VALIDATION', codes.VALIDATION, 'L’égaliseur paramétrique nécessite un bus stéréo.');
    const { stage, scope } = HOST_EQUALIZER;
    return addLaneStep(
      content,
      target,
      { type: 'processing', stage, after: after ?? undefined },
      undefined,
      undefined,
      {
        stage,
        scope,
        model: stage,
        native: true,
        settings: defaultOutput()[stage],
      },
    );
  }
  const sidechain = id === HOST_SIDECHAIN.stage;
  if (sidechain && deliveryTarget === 'standalone')
    throw new ApiError('VALIDATION', codes.VALIDATION, 'Le sidechain externe nécessite un bus hôte.');
  const variant = sidechain ? undefined : hostLaneEffect(id, gainMax);
  if (!variant && !sidechain) throw new ApiError('VALIDATION', codes.VALIDATION, 'DSP non admis pour VST3 : ' + id);
  // Même instanciation des étapes que dans les couloirs. Aucun calcul audio dans l'atelier.
  return addLaneStep(
    content,
    target,
    { type: 'processing', stage: sidechain ? HOST_SIDECHAIN.stage : variant.stage, after: after ?? undefined },
    undefined,
    undefined,
    variant,
  );
}
