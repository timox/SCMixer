import { z } from 'zod';
import { circuitParameters } from './portable-graph.js';
import { checkPublicParameters, PublicParameters } from './circuit-interface.js';
import { ApiError, parse } from '../contract/errors.js';
import {
  bandLaneSchema,
  busLaneSchema,
  LaneDestination,
  laneFields,
  laneStepSchema,
  routedWidth,
  validateLanes,
} from '../contract/lanes.js';
import { MAX_CHANNELS, ProcessingVariantSnapshot, SourceIdentity } from '../contract/schemas.js';
import { checkSourceInputs } from './source-inputs.js';
import { hostStepIssue, nativeFaustStep } from './host-model.js';

// Les ports sont des extrémités, pas des couloirs de traitement. Les transits et
// les bandes utilisent exactement les types, les étapes et le validateur existants.
export const ParameterLinks = z
  .array(
    z.strictObject({
      sourceStep: z.string().min(1),
      sourceControl: z.string().min(1),
      targetControl: z.string().min(1),
      depth: z.number().refine((n) => Number.isFinite(Math.fround(n))),
    }),
  )
  .min(1);
const linkFields = { parameterLinks: ParameterLinks.optional() };
export const CircuitComponent = z.discriminatedUnion('type', [
  ...laneStepSchema(ProcessingVariantSnapshot).options.map((schema) =>
    schema.shape.type.value === 'processing' ? schema.extend(linkFields) : schema,
  ),
  nativeFaustStep.extend(linkFields),
]);

function checkParameterLinks(model, issue) {
  const links = model.lanes.flatMap((l) => l.steps.filter((s) => s.parameterLinks));
  if (!links.length) return;
  if (model.deliveryTarget !== 'vst3') return issue(['lanes'], 'Les liaisons de réglages exigent un circuit VST3.');
  const controls = new Map();
  for (const lane of model.lanes) {
    for (const [id, params] of circuitParameters(model, lane))
      controls.set(id, new Set(params.controls.map((c) => c.control)));
  }
  for (const step of links) {
    const targets = new Set();
    for (const { sourceStep, sourceControl, targetControl } of step.parameterLinks) {
      if (sourceStep === step.id) return issue(['lanes'], 'Choisissez un autre traitement comme source.');
      if (!controls.get(sourceStep)?.has(sourceControl))
        return issue(
          ['lanes'],
          'Source de liaison absente : ' +
            sourceStep +
            ' / ' +
            sourceControl +
            '. Retirez la liaison sur ' +
            step.id +
            '.',
        );
      if (!controls.get(step.id)?.has(targetControl))
        return issue(['lanes'], 'Cible de liaison absente : ' + step.id + ' / ' + targetControl + '.');
      if (targets.has(targetControl))
        return issue(['lanes'], 'Une seule liaison par réglage cible : ' + targetControl + '.');
      targets.add(targetControl);
    }
  }
  // The graph of control dependencies is also acyclic. Internal feedback
  // inside a Faust definition is not a connection between circuit instances.
  const dependencies = new Map(links.map((step) => [step.id, step.parameterLinks.map((link) => link.sourceStep)]));
  const finished = new Set();
  const active = new Set();
  const visit = (id) => {
    if (active.has(id)) return false;
    if (finished.has(id)) return true;
    active.add(id);
    for (const source of dependencies.get(id) ?? []) if (!visit(source)) return false;
    active.delete(id);
    finished.add(id);
    return true;
  };
  for (const id of dependencies.keys())
    if (!visit(id)) return issue(['lanes'], 'Boucle de liaisons de réglages : ' + id + '.');
}
const width = z.number().int().min(1).max(MAX_CHANNELS);
const port = z
  .strictObject({ ...laneFields(CircuitComponent), steps: z.tuple([]), width })
  .omit({ solo: true, mute: true }).shape;
const entry = z.strictObject({
  ...port,
  kind: z.literal('entry'),
  sourceId: z.string().min(1).optional(),
  destinations: z.array(LaneDestination),
});
const exit = z.strictObject({
  ...port,
  kind: z.literal('exit'),
  firstChannel: width.optional(),
  destinations: z.tuple([]),
});

export const CircuitLane = z.discriminatedUnion('kind', [
  entry,
  exit,
  busLaneSchema(CircuitComponent),
  bandLaneSchema(CircuitComponent),
]);

export const CircuitContent = z
  .strictObject({
    deliveryTarget: z.enum(['standalone', 'vst3']),
    sources: z.array(SourceIdentity).max(1),
    lanes: z.array(CircuitLane).superRefine(validateLanes),
    publicParameters: PublicParameters.nullable().optional(),
  })
  .superRefine((model, ctx) => {
    const { lanes, sources, deliveryTarget } = model;
    const inputs = lanes.filter((lane) => lane.kind === 'entry');
    const outputs = lanes.filter((lane) => lane.kind === 'exit');
    const host = deliveryTarget === 'vst3';
    const issue = (path, message) => ctx.addIssue({ code: 'custom', path, message });
    if (inputs.length !== 1 || !outputs.length || (host && outputs.length !== 1))
      issue(['lanes'], 'Une entrée et au moins une sortie sont requises (une sortie hôte pour VST3).');
    if (host) {
      if (
        sources.length ||
        inputs.some((l) => l.sourceId || l.width !== 2) ||
        outputs.some((l) => l.firstChannel !== undefined || l.width !== 2)
      )
        issue(['lanes'], 'Les ports principaux du VST3 sont stéréo, sans périphérique physique.');
    } else {
      const source = sources[0];
      if (!source || inputs.some((l) => l.sourceId !== source.id || l.width !== source.width))
        issue(['sources'], 'La largeur d’entrée doit être celle de la source choisie.');
      try {
        checkSourceInputs(sources);
      } catch (error) {
        issue(['sources'], error.message);
      }
      const used = new Set();
      for (const lane of outputs) {
        const first = lane.firstChannel;
        if (first === undefined || first + lane.width - 1 > MAX_CHANNELS)
          issue(['lanes'], 'Port de sortie physique invalide.');
        else
          for (let c = first; c < first + lane.width; c++) {
            if (used.has(c)) issue(['lanes'], 'Deux ports de sortie utilisent le même canal physique.');
            used.add(c);
          }
      }
    }
    for (const [i, lane] of lanes.entries()) {
      for (const [j, value] of lane.steps.entries()) {
        // Un insert VST binaire n'est pas un DSP du circuit à fabriquer.
        const why =
          value.type === 'vst3'
            ? 'Un plugin binaire ne peut pas être embarqué dans ce circuit.'
            : host || value.type === 'faust'
              ? hostStepIssue(value, routedWidth(model, lane), deliveryTarget, true)
              : value.type === 'processing' && !value.custom
                ? 'Utiliser un traitement inséré, sans étage fixe.'
                : undefined;
        if (why) issue(['lanes', i, 'steps', j], why);
      }
    }
    if (!ctx.issues.length) checkParameterLinks(model, issue);
    if (!ctx.issues.length) checkPublicParameters(model, issue);
  });

const route = (laneId, from, to, count) => ({
  kind: 'lane',
  laneId,
  levelDb: 0,
  mute: false,
  channelMap: Array.from({ length: count }, (_, i) => ({ from: from + i, to: to + i })),
});

// No effect is imposed on either endpoint. A stereo host is never interpreted
// as a physical source; the chosen source fixes the standalone input width.
export function newCircuit(deliveryTarget, source, outputPorts, { withTransit = false } = {}) {
  if (deliveryTarget !== 'vst3' && deliveryTarget !== 'standalone')
    throw new ApiError('VALIDATION', 400, 'Cible inconnue.');
  const host = deliveryTarget === 'vst3';
  if (host ? source !== undefined || outputPorts !== undefined : !source || !outputPorts?.length)
    throw new ApiError('VALIDATION', 400, 'Choisir les ports selon la cible du circuit.');
  const input = {
    id: 'circuit-entry',
    kind: 'entry',
    name: host ? 'Entrée hôte' : source.name || 'Entrée',
    revision: 1,
    width: host ? 2 : source.width,
    steps: [],
    destinations: [],
    ...(!host && { sourceId: source.id }),
  };
  const outputs = (host ? [{ width: 2 }] : outputPorts).map((output, i) => ({
    ...output,
    id: 'circuit-exit-' + (i + 1),
    kind: 'exit',
    name: host ? 'Sortie hôte' : 'Sortie ' + (i + 1),
    revision: 1,
    steps: [],
    destinations: [],
  }));
  // Un câblage initial unitaire n'est possible que pour des largeurs égales.
  // Pas de mixage, duplication ou troncature de voies implicites.
  if (outputs.reduce((n, lane) => n + lane.width, 0) === input.width) {
    let sourceChannel = 1;
    for (const lane of outputs) {
      input.destinations.push(route(lane.id, sourceChannel, 1, lane.width));
      sourceChannel += lane.width;
    }
  }
  const lanes = [input, ...outputs];
  if (withTransit) {
    const bus = {
      id: 'circuit-transit',
      kind: 'bus',
      revision: 1,
      name: 'Traitements',
      width: input.width,
      steps: [],
      destinations: input.destinations,
    };
    input.destinations = [route(bus.id, 1, 1, input.width)];
    lanes.push(bus);
  }
  return parse(
    CircuitContent,
    { deliveryTarget, sources: host ? [] : [source], lanes, ...(host && { publicParameters: null }) },
    'Circuit',
  );
}

// Copy the existing stereo host graph, including all band owners and step identities.
// The host's old single root becomes a transit; the two new endpoints are neutral.
export function copyCircuit(content) {
  if (content.lanes.some((lane) => lane.kind === 'entry'))
    return parse(CircuitContent, structuredClone(content), 'Circuit');
  const [host, ...bands] = structuredClone(content.lanes);
  if (content.deliveryTarget !== 'vst3' || host?.kind !== 'host' || host.width !== 2)
    throw new ApiError('VALIDATION', 400, 'Le modèle historique doit avoir une entrée hôte stéréo.');
  const circuit = newCircuit('vst3');
  const [entry, exit] = circuit.lanes;
  entry.destinations = [route(host.id, 1, 1, 2)];
  circuit.lanes.push({ ...host, kind: 'bus', destinations: [route(exit.id, 1, 1, 2)] }, ...bands);
  return parse(CircuitContent, circuit, 'Circuit');
}
