import { z } from 'zod';
import { route } from '../async-route.js';
import { ApiError } from '../../contract/errors.js';

import { previewSession } from '../../runtime/measured-response.js';
import { stageResponse } from './curve-response.js';

const count = z.int().min(32).max(512).default(160);
const query = z.strictObject({ points: z.string().regex(/^\d+$/).transform(Number).pipe(count).optional() });
const preview = z.strictObject({ points: count, overrides: z.record(z.string(), z.record(z.string(), z.unknown())) });

export function registerResponseRoutes(api, engine) {
  for (const [path, output, param] of [
    ['/sources/:id', false, 'id'],
    ['/outputs/:output', true, 'output'],
  ]) {
    const read = (isPreview) =>
      route(async (req, res) => {
        const result = isPreview ? preview.safeParse(req.body) : query.safeParse(req.query);
        if (!result.success) throw new ApiError('VALIDATION', isPreview ? 422 : 400, result.error.message);
        const target = req.params[param];
        if (output && !['master', 'cue'].includes(target)) throw new ApiError('NOT_FOUND', 404, 'Sortie inconnue.');
        res.json(
          await engine.measureResponse(
            target,
            output,
            result.data.points ?? 160,
            isPreview ? result.data.overrides : null,
          ),
        );
      });
    api.post(
      path + '/processing-graph/response/preview',
      route((req, res) => {
        const body = preview
          .extend({ stage: z.string().min(1), points: z.int().min(2).max(2048).default(160) })
          .safeParse(req.body);
        if (!body.success) throw new ApiError('VALIDATION', 422, body.error.message);
        const target = req.params[param],
          session = engine.session();
        if (!(output ? Object.hasOwn(session.outputs, target) : session.sources.some((s) => s.id === target)))
          throw new ApiError('NOT_FOUND', 404, 'Cible inconnue.');
        const { stage, points, overrides } = body.data;
        const snapshot = previewSession(session, target, output, overrides);
        const obj = output ? snapshot.outputs[target] : snapshot.sources.find((s) => s.id === target);
        res.json(
          stageResponse(
            { stage, points: String(points) },
            output ? 'output' : 'source',
            output ? obj : obj.processing,
            obj.variants,
            engine,
          ),
        );
      }),
    );
    api.get(path + '/response', read(false));
    api.post(path + '/response/preview', read(true));
  }
}
