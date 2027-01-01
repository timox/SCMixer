import { isDeepStrictEqual } from 'node:util';
import { createHash } from 'node:crypto';
import { ApiError, parse } from '../contract/errors.js';
import { CircuitContent } from './circuit-model.js';
import { laneChanges } from './session-lanes.js';
import { portableReview } from './portable.js';

export const circuitRevision = (preset) =>
  createHash('sha256')
    .update(JSON.stringify(['stable-maquette-v1', preset]))
    .digest('hex');

// Authoring control plane. The store remains the sole owner of each circuit.
// No compiled plugin, audio engine or graphical layout is required to edit it.
export class CircuitSupervisor {
  constructor(store, notifyLane) {
    this.store = store;
    this.notifyLane = notifyLane;
  }

  read(id) {
    return this.store.circuit(id);
  }

  async create(name, content, draft, checkCapabilities) {
    const prepared = this.store.prepareCircuit(name, content);
    await checkCapabilities(prepared.content);
    return this.store.insert(prepared.name, prepared.content, undefined, draft);
  }

  review(preset) {
    return portableReview(preset.content);
  }

  mutate(id, edit, notifyModel, expectedRevision) {
    const preset = this.read(id);
    if (expectedRevision !== undefined && circuitRevision(preset) !== expectedRevision)
      throw new ApiError('MODEL_LAYOUT_CHANGED', 409, 'Le circuit a changé : reprendre la révision courante.');
    const previous = preset.content;
    const { session } = edit(previous);
    const content = parse(CircuitContent, session, 'Circuit');
    if (isDeepStrictEqual(content, previous)) return preset;
    const updated = this.store.commitCircuit(preset, content);
    for (const { lane: _lane, ...change } of laneChanges(previous, content))
      this.notifyLane({ ...change, modelId: id });
    notifyModel(updated);
    return updated;
  }
}
