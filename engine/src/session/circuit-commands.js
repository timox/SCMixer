import { z } from 'zod';
import { ParameterReference, PublicParameters } from './circuit-interface.js';
import { ApiError } from '../contract/errors.js';
import { HostEffectSelection } from '../contract/schemas.js';
import { routedWidth, wetPct, LaneDestination } from '../contract/lanes.js';
import { addLaneStep, removeLaneStep, editCustomStep, moveCustomStep, editCut } from './lane-steps.js';
import { NativeFaustModulations } from '../contract/faust-dsp.js';
import { setComponentValues, ComponentValuesPatch, controlKey } from '../contract/variant-controls.js';
import { controlName } from '../contract/controls.js';
import { insertHostEffect } from './host-model.js';
import { materialize } from './session-lanes.js';
import { BusCreate, newBus, validateDestinations, assertRemovableBus, replaceDestinations } from './lane-routing.js';

// Public commands name model objects and ports, not storage positions.
export const CircuitRevision = z.string().regex(/^[0-9a-f]{64}$/);
export const CircuitEndpoint = z.strictObject({
  objectId: z.string().min(1),
  portId: z.string().min(1),
});
export const PublicInterfaceEdit = z.strictObject({
  revision: CircuitRevision,
  parameters: PublicParameters.nullable(),
});
const ParameterBinding = z.strictObject({
  source: ParameterReference,
  destination: ParameterReference,
  depth: z.number().refine((value) => Number.isFinite(Math.fround(value))),
});
const placement = { revision: CircuitRevision, after: CircuitEndpoint };
export const ComponentInsert = z.discriminatedUnion('type', [
  z.strictObject({ ...placement, type: z.literal('effect'), selection: HostEffectSelection }),
  z.strictObject({ ...placement, type: z.literal('wetDry'), dry: CircuitEndpoint, wetPct }),
  z.strictObject({
    ...placement,
    type: z.literal('splitter'),
    mode: z.enum(['bands', 'copy']),
    bands: z.number().int().min(2),
    cuts: z.array(z.number().positive()).optional(),
  }),
]);
export const ComponentEdit = z.union([
  z.strictObject({ revision: CircuitRevision, values: ComponentValuesPatch }),
  z.strictObject({ revision: CircuitRevision, bypass: z.boolean() }),
  z.strictObject({ revision: CircuitRevision, after: CircuitEndpoint }),
  z.strictObject({ revision: CircuitRevision, parameterBindings: z.array(ParameterBinding) }),
  z.strictObject({ revision: CircuitRevision, modulation: NativeFaustModulations.nullable() }),
  z.strictObject({
    revision: CircuitRevision,
    cut: z.strictObject({ hz: z.number().positive(), remove: z.boolean() }),
  }),
]);

function owner(content, id) {
  const lane = content.lanes.find((candidate) => candidate.steps.some((step) => step.id === id));
  if (!lane) throw new ApiError('NOT_FOUND', 404, 'Instance inconnue : ' + id);
  return { lane, step: lane.steps.find((step) => step.id === id) };
}

function anchor(content, port) {
  const bus = content.lanes.find((lane) => lane.kind === 'bus' && lane.id === port.objectId);
  if (bus && port.portId === 'out') return { lane: bus, after: null };
  const { lane, step } = owner(content, port.objectId);
  if (step.type === 'splitter' && step.bands.some((b) => b.laneId === port.portId))
    return { lane: content.lanes.find((l) => l.id === port.portId), after: null };
  if (step.type !== 'splitter' && port.portId === 'out') return { lane, after: step.id };
  throw new ApiError('VALIDATION', 400, 'Choisir un port de sortie de traitement ou de répartiteur.');
}

// Apply exactly the existing insertion/removal and validation path.
export function insertComponent(previous, command, resolveComposition) {
  const session = structuredClone(previous);
  const { lane, after } = anchor(session, command.after);
  if (command.type === 'effect') {
    insertHostEffect(session, lane, command.selection, routedWidth(session, lane), after, resolveComposition);
  } else if (command.type === 'wetDry') {
    const dry = anchor(session, command.dry);
    if (dry.lane !== lane) throw new ApiError('VALIDATION', 400, 'Le point Dry doit appartenir au même couloir.');
    const step = addLaneStep(
      session,
      lane,
      { type: 'selector', mode: 'wetDry', after: after ?? undefined, pointB: dry.after ?? 'entry' },
      48000 / 2,
    );
    editCustomStep(step, { settings: { wetPct: command.wetPct } });
  } else {
    addLaneStep(session, lane, { ...command, after: after ?? undefined }, 48000 / 2);
  }
  return { session: materialize(session, previous) };
}

export function editComponent(previous, id, command) {
  const session = structuredClone(previous);
  const { lane, step } = owner(session, id);
  if ('after' in command) {
    const target = anchor(session, command.after);
    if (lane !== target.lane || !(step.custom || ['splitter', 'selector'].includes(step.type)))
      throw new ApiError('VALIDATION', 400, 'Déplacer une instance dans son couloir ou sa bande.');
    moveCustomStep(session.lanes, lane, id, target.after);
  } else if ('parameterBindings' in command) {
    const control = (instance, name) => {
      if (!instance.variant) return name;
      const index = instance.variant.controls.findIndex((c) => c.name === name);
      if (index < 0) throw new ApiError('VALIDATION', 400, 'Paramètre de variante inconnu : ' + name);
      return controlKey(index);
    };
    const links = command.parameterBindings.map(({ source, destination, depth }) => {
      if (destination.instanceId !== id) throw new ApiError('VALIDATION', 400, 'La liaison doit viser cette instance.');
      return {
        sourceStep: source.instanceId,
        sourceControl: control(owner(session, source.instanceId).step, source.parameterId),
        targetControl: control(step, destination.parameterId),
        depth,
      };
    });
    setCircuitParameterLinks(session, step, links.length ? links : null);
  } else if ('modulation' in command) {
    setCircuitModulation(step, command.modulation);
  } else if ('cut' in command) {
    if (step.type !== 'splitter') throw new ApiError('VALIDATION', 400, 'Choisir un répartiteur.');
    editCut(session, lane, id, command.cut.hz, command.cut.remove);
  } else if ('values' in command) {
    if (step.type === 'selector' && step.wetPct !== undefined) editCustomStep(step, { settings: command.values });
    else if (step.type === 'processing' && !step.variant) {
      // The public IDs of a native output stage are SynthDef controls, while
      // lane settings use the unprefixed fields. Reuse the canonical naming rule.
      const fields = new Map(
        Object.keys(step.settings).map((field) => [controlName(step.scope === 'output', step.stage, field), field]),
      );
      const settings = Object.fromEntries(
        Object.entries(command.values).map(([control, value]) => {
          const field = fields.get(control);
          if (!field) throw new ApiError('VALIDATION', 400, 'Paramètre natif inconnu : ' + control);
          return [field, value];
        }),
      );
      editCustomStep(step, { settings });
    } else {
      if (Object.values(command.values).some((value) => typeof value === 'boolean'))
        throw new ApiError('VALIDATION', 400, 'Les paramètres de ce composant sont numériques.');
      setComponentValues(step, command.values);
    }
  } else {
    if (step.type === 'sum') throw new ApiError('VALIDATION', 400, 'La somme appartient au répartiteur.');
    editCustomStep(step, command);
  }
  return { session: materialize(session, previous) };
}

export function ejectComponent(previous, id) {
  const session = structuredClone(previous);
  const { lane } = owner(session, id);
  removeLaneStep(session, lane, id);
  return { session: materialize(session, previous) };
}

export function setCircuitModulation(step, modulation) {
  if (step.type !== 'faust') throw new ApiError('VALIDATION', 400, 'La modulation vise un DSP Faust de ce circuit.');
  if (modulation) step.modulation = modulation;
  else delete step.modulation;
}

export function setCircuitParameterLinks(session, step, links) {
  if (session.deliveryTarget !== 'vst3' || !['processing', 'faust'].includes(step.type))
    throw new ApiError('VALIDATION', 400, 'Choisissez un traitement du circuit VST3.');
  if (links) step.parameterLinks = links;
  else delete step.parameterLinks;
}

// A route is edited by its public routing owner (entry or transit) and actual
// destination port. The processing tail remains resolved by the existing model.
const RouteDestination = z.strictObject({
  destination: CircuitEndpoint,
  levelDb: LaneDestination.options[0].shape.levelDb,
  mute: LaneDestination.options[0].shape.mute,
  channelMap: LaneDestination.options[0].shape.channelMap.unwrap(),
});
export const RoutingEdit = z.discriminatedUnion('type', [
  z.strictObject({
    revision: CircuitRevision,
    type: z.literal('createBus'),
    name: BusCreate.shape.name,
    width: BusCreate.shape.width,
    destinations: z.array(RouteDestination),
  }),
  z.strictObject({
    revision: CircuitRevision,
    type: z.literal('destinations'),
    objectId: z.string().min(1),
    destinations: z.array(RouteDestination),
  }),
  z.strictObject({ revision: CircuitRevision, type: z.literal('removeBus'), objectId: z.string().min(1) }),
]);

export function editRouting(previous, command) {
  const session = structuredClone(previous);
  const destinations = (rows) =>
    rows.map(({ destination, ...settings }) => {
      const target = session.lanes.find((lane) => lane.id === destination.objectId);
      if (
        !target ||
        !['bus', 'exit'].includes(target.kind) ||
        destination.portId !== (target.kind === 'exit' ? 'out' : 'main')
      )
        throw new ApiError('VALIDATION', 400, 'Port de destination absent ou incompatible.');
      return { kind: 'lane', laneId: target.id, ...settings };
    });
  if (command.type === 'createBus') {
    const lane = newBus({ name: command.name, width: command.width, destinations: destinations(command.destinations) });
    validateDestinations(session, lane, lane.destinations);
    session.lanes.push(lane);
  } else {
    const lane = session.lanes.find((item) => item.id === command.objectId);
    if (!lane || !['bus', 'entry'].includes(lane.kind))
      throw new ApiError('VALIDATION', 400, 'Objet de routage inconnu.');
    if (command.type === 'removeBus') {
      assertRemovableBus(session, lane);
      if (lane.steps.length)
        throw new ApiError('VALIDATION', 400, 'Retirer les composants du bus avant de le supprimer.');
      session.lanes = session.lanes.filter((item) => item !== lane);
    } else replaceDestinations(session, lane, destinations(command.destinations));
  }
  return { session: materialize(session, previous) };
}
