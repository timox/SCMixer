import { ApiError } from '../../contract/errors.js';
import { z } from 'zod';
import { LaneDestination, LANE_LIMITS } from '../../contract/lanes.js';
import { parse, setOutputChannels } from '../../session/session-model.js';
import { outputChannelsCode } from '../../sc/commands.js';
import { route } from '../async-route.js';

function findLane(session, id) {
  const lane = session.lanes.find(entry => entry.id === id);
  if (!lane) throw new ApiError('NOT_FOUND', 404, 'Couloir inconnu : ' + id);
  return lane;
}

export function registerLaneRoutes(api, engine) {
  api.get('/lanes', (req, res) => res.json(engine.session().lanes));
  api.get('/lanes/limits', (req, res) => res.json(LANE_LIMITS));
  api.get('/lanes/:id', (req, res) => res.json(findLane(engine.session(), req.params.id)));
  api.put('/lanes/:id/destinations', route(async (req, res) => {
    const destinations = parse(z.array(LaneDestination), req.body, 'Destinations');
    let inverse;
    const session = await engine.mutate(current => {
      const lane = findLane(current, req.params.id);
      if (!destinations.length) throw new ApiError('NO_DESTINATION', 409, 'Conserver au moins une destination.');
      if (lane.kind !== 'output' || destinations.length !== 1 || destinations[0].kind !== 'physical')
        throw new ApiError('VALIDATION', 400, 'Le routage disponible ici est une paire physique pour Master ou Cue.');
      inverse = lane.destinations;
      const firstChannel = destinations[0].firstChannel;
      return { session: setOutputChannels(current, lane.outputId, firstChannel),
        code: outputChannelsCode(lane.outputId, firstChannel) };
    });
    res.json({ lane: findLane(session, req.params.id), inverse });
  }));
}
