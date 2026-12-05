import { ApiError } from '../../contract/errors.js';
import { z } from 'zod';
import { LaneDestination, LANE_LIMITS } from '../../contract/lanes.js';
import { parse, setOutputChannels } from '../../session/session-model.js';
import { outputChannelsCode } from '../../sc/commands.js';
import { synchronizeLanes } from '../../session/session-lanes.js';
import { route } from '../async-route.js';

function findLane(session, id) {
  const lane = session.lanes.find(entry => entry.id === id);
  if (!lane) throw new ApiError('NOT_FOUND', 404, 'Couloir inconnu : ' + id);
  return lane;
}

function moveTargets(lane, step) {
  if (lane.kind !== 'source' || step.type !== 'processing' || !['smoothing','inputCompressor'].includes(step.stage)) return [];
  return lane.steps.filter(s => s !== step && s.type === 'processing' && s.stage !== 'mix').map(s => s.id);
}

function laneView(lane) {
  return {...lane, moveTargets:Object.fromEntries(lane.steps.map(step => [step.id, moveTargets(lane, step)]))};
}

export function registerLaneRoutes(api, engine) {
  api.get('/lanes', (req, res) => res.json(engine.session().lanes.map(laneView)));
  api.get('/lanes/limits', (req, res) => res.json(LANE_LIMITS));
  api.get('/lanes/:id', (req, res) => res.json(laneView(findLane(engine.session(), req.params.id))));
  api.patch('/lanes/:id/steps/:stepId', route(async (req, res) => {
    const { after, revision } = parse(z.strictObject({after:z.string().min(1), revision:z.number().int().positive().optional()}), req.body, 'Déplacement');
    let inverse;
    const session = await engine.mutate(current => {
      const lane = findLane(current, req.params.id);
      const step = lane.steps.find(s => s.id === req.params.stepId);
      const anchor = lane.steps.find(s => s.id === after);
      if (!step || !anchor) throw new ApiError('NOT_FOUND', 404, 'Étape inconnue dans ce couloir.');
      if (revision !== undefined && lane.revision !== revision)
        throw new ApiError('LANE_CHANGED', 409, 'Le couloir a changé. Reprendre le déplacement dans son nouvel ordre.');
      if (!moveTargets(lane, step).includes(after))
        throw new ApiError('VALIDATION', 400, 'Déplacement incompatible avec le chemin du signal.');
      inverse = {after:lane.steps[lane.steps.indexOf(step) - 1].id};
      const next = structuredClone(current);
      const steps = findLane(next, lane.id).steps;
      steps.splice(steps.findIndex(s => s.id === step.id), 1);
      steps.splice(steps.findIndex(s => s.id === after) + 1, 0, step);
      return {session:synchronizeLanes(next, current)};
    });
    res.json({lane:laneView(findLane(session, req.params.id)), inverse});
  }));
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
    res.json({ lane: laneView(findLane(session, req.params.id)), inverse });
  }));
}
