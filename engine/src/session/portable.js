import { mixerStepLabel, mixerSteps } from './mixer-circuit.js';
import { inputChannels } from './source-inputs.js';
import { graphCatalog, portableGraph } from './portable-graph.js';
import { ApiError } from '../contract/errors.js';
import { fourStereoSession } from './dj-four.js';
import { emptySession } from './session-model.js';
import { storedSession } from './session-lanes.js';

/*
 * Revue d'un modèle pour l'exécutable portable : le graphe complet (portable-graph.js) et l'aperçu des tranches
 * présenté par l'étape 1 de la maquette. Une tranche par couloir de source, dans l'ordre du modèle.
 */
const chain = (steps, kind) =>
  mixerSteps(steps).map((step) => ({
    label: mixerStepLabel(step, kind),
    bypass: step.bypass,
    portableTag: step.type === 'vst3' ? null : (step.stage ?? step.type),
  }));

function preview(session) {
  const lanes = session.lanes ?? [];
  return {
    columns: lanes
      .filter((lane) => ['source', 'host', 'entry'].includes(lane.kind))
      .map((lane) => {
        if (lane.kind === 'host' || lane.kind === 'entry')
          return { name: lane.name, steps: chain(lane.steps, 'source') };
        const source = session.sources.find((s) => s.id === lane.sourceId);
        return {
          name: lane.name || source?.name || lane.id,
          first: (source && inputChannels(source)[0]) ?? 1,
          steps: chain(lane.steps, 'source'),
        };
      }),
    buses: lanes
      .filter((lane) => lane.kind === 'bus')
      .map((lane) => ({ name: lane.name || lane.id, steps: chain(lane.steps, 'bus') })),
    outputs: lanes
      .filter((lane) => lane.kind === 'output' || lane.kind === 'exit')
      .map((lane) => ({ name: lane.name, steps: chain(lane.steps, 'output') })),
  };
}

export function portableReview(session) {
  const view = preview(session);
  const problems = [];
  if (!session.deliveryTarget) {
    if (!session.outputDestinations) problems.push('Enregistrez comme modèle pour conserver les sorties.');
    if (!['master', 'cue'].every((id) => session.lanes.some((l) => l.outputId === id)))
      problems.push('Les sorties Master et Cue sont requises.');
  }
  const graph = portableGraph(session);
  problems.push(...(graph.problems ?? []));
  if (problems.length) return { ...view, problems };
  return { ...view, portable: graph };
}

/** Graphe portable et familles de briques d'un modèle ; refuse le modèle avec la liste de ses diagnostics. */
export function portableModel({ content }) {
  const review = portableReview(content);
  if (review.problems) throw new ApiError('VALIDATION', 400, review.problems.join('\n'));
  return { graph: review.portable, bricks: graphCatalog(review.portable) };
}

/** Export du modèle de départ à quatre platines, compilé quand le workflow ne reçoit aucun modèle. */
export function defaultPortableExport() {
  const session = storedSession(fourStereoSession(emptySession()));
  const { graph } = portableModel({ content: { ...session, outputDestinations: session.outputDestinations ?? {} } });
  return { format: 'scmixer.mixer.v3', modelName: '4 platines', graph, layout: {} };
}
