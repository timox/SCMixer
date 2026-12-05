import { ApiError } from '../../contract/errors.js';

export function registerLaneRoutes(api, engine) {
  api.get('/lanes', (req, res) => res.json(engine.session().lanes));
  api.get('/lanes/:id', (req, res) => {
    const lane = engine.session().lanes.find(entry => entry.id === req.params.id);
    if (!lane) throw new ApiError('NOT_FOUND', 404, 'Couloir inconnu : ' + req.params.id);
    res.json(lane);
  });
}
