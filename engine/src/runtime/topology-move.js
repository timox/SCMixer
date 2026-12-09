import { ApiError } from '../contract/errors.js';
import { moveTargets, reorderLane } from '../session/session-lanes.js';

export function topologyMove(session, snapshot, { revision, block, target }) {
  if (snapshot.status !== 'running' || snapshot.revision !== revision)
    throw new ApiError('LANE_CHANGED', 409, 'La topologie a changé pendant le déplacement.');
  const node = snapshot.nodes.find((n) => n.id === block);
  const link = node?.hints?.settingsLink;
  const lane = link?.scope === 'source' && session.lanes.find((l) => l.sourceId === link.target);
  const step = lane && lane.steps.find((s) => !s.custom && s.stage === link.stage);
  const allowed = step ? moveTargets(lane, step) : [];
  const observed = new Map();
  for (const n of snapshot.nodes) {
    const ref = n.hints?.settingsLink;
    if (!lane || ref?.scope !== 'source' || ref.target !== lane.sourceId || n.hints.alignKey === 'inputGain') continue;
    const slot = lane.steps.find((s) => !s.custom && s.stage === ref.stage);
    if (slot) observed.set(slot.id, n);
  }
  const previous = step && lane.steps[lane.steps.indexOf(step) - 1];
  const asTarget = (n) => ({ kind: 'after', anchor: n.id, label: 'Après ' + n.hints.label });
  const targets =
    previous && observed.has(previous.id)
      ? allowed.filter((id) => id !== previous.id && observed.has(id)).map((id) => asTarget(observed.get(id)))
      : [];
  if (!target)
    return targets.length
      ? { targets }
      : { targets, reason: 'Aucun déplacement réversible pour ce bloc dans la topologie confirmée.' };
  if (!targets.some((t) => t.kind === target.kind && t.anchor === target.anchor))
    throw new ApiError('VALIDATION', 400, 'Cible de déplacement indisponible.');
  const anchor = allowed.find((id) => observed.get(id)?.id === target.anchor);
  const next = reorderLane(session, lane, step, anchor);
  const order = next.lanes
    .find((l) => l.id === lane.id)
    .steps.flatMap((s) => (observed.has(s.id) ? [observed.get(s.id).id] : []));
  return {
    session: next,
    order,
    inverse: { block, target: asTarget(observed.get(previous.id)) },
    consequences: [
      {
        code: 'PROCESSING_ORDER',
        severity: 'info',
        text: 'L’ordre de traitement change immédiatement et sera enregistré dans la session.',
      },
    ],
  };
}
