import { z } from 'zod';
import { ApiError } from '../../contract/errors.js';
import { parse } from '../../session/session-model.js';
import { buildParameterCatalog } from '../../contract/descriptors.js';
import { evaluate, filterPair } from '../../contract/curve-response.mjs';
import { eqBypassesFilters } from '../../sc/lane-plan.js';

const catalog = buildParameterCatalog();
const querySchema = z.strictObject({
  stage: z.string().min(1).optional(),
  points: z
    .string()
    .regex(/^[0-9]+$/)
    .transform(Number)
    .pipe(z.int().min(2).max(2048))
    .optional(),
});

// Instantané de présentation. La lecture fonctionne aussi moteur arrêté pour les courbes de transfert.
export function stageResponse(query, scope, processing, variants, engine) {
  const { stage, points = 160 } = parse(querySchema, query, 'Courbe de traitement');
  const stages = catalog[scope];
  const rate = engine.runtime()?.sampleRateActual || engine.state().audioClock?.sampleRate || 0;
  if (stage === undefined)
    return {
      stage: null,
      graph: 'chainResponse',
      points: evaluate('chainResponse', [stages, processing, variants, scope === 'source', rate, points]),
    };
  if (scope === 'source' && stage === 'filters') {
    const markers = Object.entries(stages).flatMap(([key, descriptor]) => {
      const v = processing[key];
      if (eqBypassesFilters(processing.eq) || !descriptor.ui?.filter || !v?.inserted || !v.enabled || variants?.[key])
        return [];
      const response = descriptor.synthDefs.find((m) => m.id === v.model)?.response;
      const hz = evaluate('cutoffHz', [{ ...v, response }]);
      return Number.isFinite(hz) ? [{ key, hz }] : [];
    });
    return { stage, graph: 'filterResponse', markers, points: filterPair(stages, processing, variants, rate, points) };
  }
  const [parent, band, ...rest] = stage.split('/');
  const unknown = () => new ApiError('NOT_FOUND', 404, 'Étage inconnu : ' + stage);
  if (!Object.hasOwn(stages, parent) || rest.length) throw unknown();
  let descriptor = stages[parent];
  let kind = descriptor.ui.graph;
  let value = processing[parent];
  if (band !== undefined) {
    if (
      kind !== 'crossoverResponse' ||
      !Object.hasOwn(descriptor, band) ||
      !descriptor[band]?.fields?.some((field) => field.key === 'thresholdDb')
    )
      throw unknown();
    descriptor = descriptor[band];
    kind = 'compressorCurve';
    value = value?.[band];
  }
  const result = { stage, graph: kind ?? null, points: [] };
  if (!kind || !value || variants?.[parent]) return result;
  const bounds = (key) => descriptor.fields.find((field) => field.key === key);
  let args;
  switch (kind) {
    case 'filterResponse': {
      const model = descriptor.synthDefs.find((model) => model.id === value.model);
      const filter = {
        ...value,
        enabled: value.enabled && !eqBypassesFilters(processing.eq),
        response: model?.response,
      };
      args = descriptor.ui.filter === 'highpass' ? [filter, {}, rate, points] : [{}, filter, rate, points];
      break;
    }
    case 'crossoverResponse':
      args = [value.crossover, rate, points];
      break;
    case 'compressorCurve':
      args = [value, bounds('thresholdDb').min, bounds('thresholdDb').max, points];
      break;
    case 'limiterCurve':
      args = [value, bounds('ceilingDb').min, bounds('ceilingDb').max + 12, points];
      break;
    case 'clipperCurve': {
      const lo = bounds('lo'),
        hi = bounds('hi');
      args = [value, Math.min(lo.min, hi.min), Math.max(lo.max, hi.max), points];
      break;
    }
    default:
      args = [value, rate, points];
  }
  if (kind === 'eqResponse' && rate > 0) {
    result.markers = ['low', 'mid', 'high', ...(descriptor.extraBands ?? []).filter((k) => value[k + 'Enabled'])].map(
      (key) => ({
        key,
        hz: ['low', 'mid', 'high'].includes(key) ? value[key + 'Freq'] : Math.min(value[key + 'Freq'], rate * 0.45),
        ...(['low', 'mid', 'high'].includes(key)
          ? { db: evaluate('eqBandDb', [value, key]) }
          : value[key + 'BandPass'] || value[key + 'Notch']
            ? {}
            : { db: value[key + 'Gain'] }),
      }),
    );
  }
  result.points = evaluate(kind, args);
  return result;
}
