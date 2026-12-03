import { z } from 'zod';
import { ApiError } from '../../contract/errors.js';
import { parse } from '../../session/session-model.js';
import { buildParameterCatalog } from '../../contract/descriptors.js';
import { evaluate, filterPair } from '../../contract/curve-response.mjs';

const catalog = buildParameterCatalog();
const querySchema = z.strictObject({
  stage: z.string().min(1).optional(),
  points: z.string().regex(/^[0-9]+$/).transform(Number).pipe(z.int().min(2).max(2048)).optional(),
});

// Instantané de présentation. La lecture fonctionne aussi moteur arrêté pour les courbes de transfert.
export function stageResponse(query, scope, processing, variants, engine) {
  const {stage, points = 160} = parse(querySchema, query, 'Courbe de traitement');
  const stages = catalog[scope];
  const rate = engine.runtime()?.sampleRateActual || engine.state().audioClock?.sampleRate || 0;
  if (stage === undefined)
    return {stage:null, graph:'chainResponse', points:evaluate('chainResponse', [
      stages, processing, variants, scope === 'source', rate, points,
    ])};
  if (Object.values(stages).some(d => d.ui?.group === stage && d.ui.graph === 'filterResponse'))
    return {stage, graph:'filterResponse', points:filterPair(stages, processing, variants, rate, points)};
  const [parent, band, ...rest] = stage.split('/');
  const unknown = () => new ApiError('NOT_FOUND', 404, 'Étage inconnu : ' + stage);
  if (!Object.hasOwn(stages, parent) || rest.length) throw unknown();
  let descriptor = stages[parent];
  let kind = descriptor.ui.graph;
  let value = processing[parent];
  if (band !== undefined) {
    if (kind !== 'crossoverResponse' || !Object.hasOwn(descriptor, band)
        || !descriptor[band]?.fields?.some(field => field.key === 'thresholdDb')) throw unknown();
    descriptor = descriptor[band];
    kind = 'compressorCurve';
    value = value?.[band];
  }
  const result = {stage, graph:kind ?? null, points:[]};
  if (!kind || !value || variants?.[parent]) return result;
  const bounds = key => descriptor.fields.find(field => field.key === key);
  let args;
  switch (kind) {
    case 'filterResponse': {
      const model = descriptor.synthDefs.find(model => model.id === value.model);
      const filter = {...value, response:model?.response};
      args = descriptor.ui.filter === 'highpass' ? [filter, {}, rate, points] : [{}, filter, rate, points];
      break;
    }
    case 'crossoverResponse': args = [value.crossover, rate, points]; break;
    case 'compressorCurve': args = [value, bounds('thresholdDb').min, bounds('thresholdDb').max, points]; break;
    case 'limiterCurve': args = [value, bounds('ceilingDb').min, bounds('ceilingDb').max + 12, points]; break;
    case 'clipperCurve': {
      const lo = bounds('lo'), hi = bounds('hi');
      args = [value, Math.min(lo.min, hi.min), Math.max(lo.max, hi.max), points];
      break;
    }
    default: args = [value, rate, points];
  }
  result.points = evaluate(kind, args);
  return result;
}
