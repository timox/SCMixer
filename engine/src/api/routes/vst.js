import { z } from 'zod';
import { route } from '../async-route.js';
import { ApiError } from '../../contract/errors.js';
import { parse } from '../../session/session-model.js';

const insert = z.strictObject({ pluginPath: z.string().min(1), beforeStage: z.literal('mix') });
const generation = z.strictObject({ generation: z.number().int().positive().safe() });
const instance = z.string().uuid();

export function registerVstRoutes(api, engine) {
  api.get('/plugins', route((req, res) => res.json({ available: engine.vstAvailable() })));
  const resource = '/sources/:id/inserts/:instanceId';
  const validate = (req, res, next) => {
    const { host, origin } = req.headers;
    if (!/^(localhost|127\.0\.0\.1)(:\d+)?$/i.test(host ?? '') || (origin && origin !== `http://${host}`)) {
      return next(new ApiError('VALIDATION', 400, 'Commande VST3 locale attendue.'));
    }
    const result = instance.safeParse(req.params.instanceId);
    if (!result.success) return next(new ApiError('VALIDATION', 400, 'Identifiant d’instance VST3 invalide.'));
    next();
  };
  api.put(resource, validate, route(async (req, res) => {
    const { id, instanceId } = req.params;
    const body = parse(insert, req.body, 'Insert VST3');
    const { created, record } = await engine.openVst(id, instanceId, body.pluginPath);
    res.status(created ? 201 : 200).json(record);
  }));
  api.post(resource + '/eject', validate, route(async (req, res) => {
    const { generation: expected } = parse(generation, req.body, 'Génération VST3');
    res.json(await engine.ejectVst(req.params.id, req.params.instanceId, expected));
  }));
  api.delete(resource, validate, route(async (req, res) => {
    await engine.removeVst(req.params.id, req.params.instanceId);
    res.status(204).end();
  }));
}
