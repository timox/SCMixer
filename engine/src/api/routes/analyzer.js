import { z } from 'zod';
import { route } from '../async-route.js';
import { ApiError } from '../../contract/errors.js';
import { parse } from '../../session/session-model.js';

const EmptyBody = z.strictObject({});
export function registerAnalyzerRoutes(api, engine) {
  api.get(
    '/analyzer',
    route((req, res) => res.json(engine.analyzer.state())),
  );
  for (const action of ['start', 'stop']) {
    api.post(
      `/analyzer/${action}`,
      route(async (req, res) => {
        parse(EmptyBody, req.body ?? {}, 'Corps');
        if (action === 'start' && engine.state().status !== 'running') {
          throw new ApiError('ENGINE_NOT_RUNNING', 409, "Le moteur n'est pas démarré.");
        }
        res.json(await engine.analyzer[action]());
      }),
    );
  }
}
