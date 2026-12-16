import { z } from 'zod';
import { route } from '../async-route.js';
import { ApiError } from '../../contract/errors.js';
import { RenderStart } from '../../contract/schemas.js';
import { parse } from '../../session/session-model.js';

const EmptyBody = z.strictObject({});
const CANCEL = '/render/cancel';

/**
 * Verrou du rendu hors ligne : tant que le calcul dure, toute requête qui modifie quelque chose est refusée,
 * sauf l'annulation du rendu. Les lectures restent permises.
 */
export function renderLock(engine) {
  return (req, res, next) => {
    if (req.method === 'GET' || req.method === 'HEAD' || req.path === CANCEL || !engine.masterRender.active())
      return next();
    next(new ApiError('RENDER_ACTIVE', 409, 'Rendu hors ligne en cours : attendez la fin ou annulez-le.'));
  };
}

/** Rendu hors ligne du Master vers un fichier WAV : chaque commande répond par l'état du rendu. */
export function registerRenderRoutes(api, engine) {
  const renderer = engine.masterRender;
  api.get(
    '/render',
    route((req, res) => res.json(renderer.state())),
  );
  api.post(
    '/render/start',
    route(async (req, res) => {
      const settings = parse(RenderStart, req.body, 'Rendu');
      if (engine.state().status !== 'running')
        throw new ApiError('ENGINE_NOT_RUNNING', 409, "Le moteur n'est pas démarré.");
      res.json(await renderer.start(settings));
    }),
  );
  api.post(
    CANCEL,
    route((req, res) => {
      parse(EmptyBody, req.body ?? {}, 'Corps');
      res.json(renderer.cancel());
    }),
  );
}
