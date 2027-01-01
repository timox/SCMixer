import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { ApiError } from '../contract/errors.js';
import { LaneDestination, rootLane, routingIssue } from '../contract/lanes.js';

export const BusCreate = z.strictObject({
  name: z.string().trim().min(1),
  width: z.number().int().positive(),
  destinations: z.array(LaneDestination),
});

export function newBus(data) {
  return { id: randomUUID(), kind: 'bus', steps: [], revision: 1, ...data };
}

export function validateDestinations(session, lane, rows) {
  const root = rootLane(session.lanes, lane) ?? lane;
  const width = root.kind === 'source' ? session.sources.find((s) => s.id === root.sourceId).width : (root.width ?? 2);
  const issue = routingIssue(session.lanes, lane, rows, width);
  if (issue) throw new ApiError(issue[0], issue[0] === 'VALIDATION' ? 400 : 409, issue[1]);
}

export function assertRemovableBus(session, lane, revision) {
  if (lane.kind !== 'bus') throw new ApiError('VALIDATION', 400, 'Seul un bus peut être supprimé ici.');
  if (revision !== undefined && lane.revision !== revision)
    throw new ApiError('LANE_CHANGED', 409, 'Le couloir a changé.');
  if (session.lanes.some((l) => l.destinations.some((d) => d.laneId === lane.id)))
    throw new ApiError('BUS_IN_USE', 409, 'Ce bus reçoit encore des envois.');
}

export function replaceDestinations(session, lane, destinations) {
  if (lane.kind === 'band') throw new ApiError('NO_DESTINATION', 409, 'Une bande sort uniquement par son sommateur.');
  validateDestinations(session, lane, destinations);
  lane.destinations = destinations;
}
