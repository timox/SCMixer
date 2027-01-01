import { z } from 'zod';
import { ApiError } from '../contract/errors.js';
import { circuitParameters, wetDryControls } from './portable-graph.js';
import { controlKey } from '../contract/variant-controls.js';

// The selected references belong to CircuitContent, not to the maquette.
export const ParameterReference = z.strictObject({
  instanceId: z.string().min(1),
  parameterId: z.string().min(1),
});
export const PublicParameters = z.array(ParameterReference).superRefine((references, ctx) => {
  const keys = new Set();
  for (const reference of references) {
    const key = referenceKey(reference);
    if (keys.has(key)) ctx.addIssue({ code: 'custom', message: 'Paramètre public déclaré plusieurs fois : ' + key });
    keys.add(key);
  }
});
export const referenceKey = ({ instanceId, parameterId }) => JSON.stringify([instanceId, parameterId]);
export function publicParameterId(step, control) {
  if (step?.variant && control.startsWith('mxVar'))
    return step.variant.controls.find((_, index) => controlKey(index) === control)?.name;
  return control;
}

export function circuitPublicCandidates(content, resolved) {
  const result = [];
  for (const lane of content.lanes) {
    const parameters = resolved?.get(lane.id) ?? circuitParameters(content, lane, true);
    for (const step of lane.steps) {
      const field = parameters.get(step.id);
      const wet = step.type === 'selector' && step.wetPct !== undefined;
      const controls = wet ? wetDryControls(step.wetPct) : [...(field?.controls ?? [])];
      if (field || wet) controls.push({ control: '@bypass', label: 'Contournement', type: 'boolean' });
      for (const { control, ...descriptor } of controls) {
        const parameterId = publicParameterId(step, control);
        if (!parameterId) throw new ApiError('VALIDATION', 400, 'Identité de réglage absente : ' + control);
        const value = control === '@bypass' ? step.bypass : wet ? step.wetPct : field.values[control];
        result.push({
          instanceId: step.id,
          parameterId,
          ...descriptor,
          value: descriptor.type === 'boolean' ? Boolean(value) : value,
        });
      }
    }
  }
  return result;
}

export function checkPublicParameters(content, issue) {
  if (content.publicParameters === undefined) return;
  if (content.deliveryTarget !== 'vst3') return issue(['publicParameters'], 'Interface hôte réservée au VST3.');
  if (!content.publicParameters?.length) return;
  const available = new Set(circuitPublicCandidates(content).map(referenceKey));
  for (const ref of content.publicParameters)
    if (!available.has(referenceKey(ref)))
      issue(['publicParameters'], 'Paramètre public indisponible : ' + referenceKey(ref));
}

// One stable identity to one slot in the compiled plan, independently of the delivery target.
export function parameterSlotManifest(content, graph) {
  const steps = new Map(content.lanes.flatMap((lane) => lane.steps.map((step) => [step.id, step])));
  const parameters = [];
  const identities = new Set();
  const append = (key, instanceId, parameterId) => {
    const identity = referenceKey({ instanceId, parameterId });
    if (!instanceId || !parameterId || identities.has(identity))
      throw new ApiError('VALIDATION', 400, 'Identité de réglage compilé absente ou répétée : ' + identity);
    identities.add(identity);
    parameters.push({ key, identity });
  };
  for (const lane of graph.lanes) {
    for (const [index, op] of lane.ops.entries()) {
      if (!op.family) continue;
      const prefix = lane.id + ':' + index + ':';
      for (const control of op.controls ?? [])
        append(prefix + control.control, op.id, publicParameterId(steps.get(op.id), control.control));
      if (op.inserted) append(prefix + '@bypass', op.id, '@bypass');
    }
    for (const band of lane.bands ?? [])
      append(lane.id + ':' + band.gain.op + ':' + band.gain.control, band.id, '@level');
  }
  return parameters;
}

// The selection is only a projection of the common slot manifest. Hidden
// graphical controls do not remove executor values or host parameters.
export function hostParameterManifest(content, graph, slots) {
  if (content.publicParameters === undefined) return undefined;
  if (content.publicParameters === null)
    throw new ApiError(
      'VALIDATION',
      400,
      'Définissez l’interface publique avant de fabriquer le VST3 (une liste vide est possible).',
    );
  const pending = new Set(content.publicParameters.map(referenceKey));
  const parameters = (slots ?? parameterSlotManifest(content, graph)).map((slot) => ({
    ...slot,
    automatable: pending.delete(slot.identity),
  }));
  if (pending.size)
    throw new ApiError('VALIDATION', 400, 'Paramètre public absent du graphe compilable : ' + [...pending].join(', '));
  return parameters;
}
