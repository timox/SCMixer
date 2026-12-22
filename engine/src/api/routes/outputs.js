import { stageResponse } from './curve-response.js';
import { route } from '../async-route.js';
import { ApiError } from '../../contract/errors.js';
import { assertModelsAvailable } from '../../contract/models.js';
import { OUTPUT_STAGES } from '../../contract/schemas.js';
import {
  setOutputStage,
  copyMasterToCue,
  resetOutputStage,
  resetOutput,
  setOutputChannels,
  setOutputDestination,
} from '../../session/session-model.js';
import { outputChannelsCode } from '../../sc/commands.js';
import { outputGraph } from '../../contract/chains.js';

function checkOutput(name) {
  if (name !== 'master' && name !== 'cue') throw new ApiError('NOT_FOUND', 404, `Sortie inconnue : ${name}.`);
  return name;
}

function checkStage(list, stage, what) {
  if (!list.includes(stage)) throw new ApiError('NOT_FOUND', 404, `${what} inconnu : ${stage}.`);
}

export function registerOutputRoutes(api, engine) {
  api.put(
    '/outputs/:output/channels',
    route(async (req, res) => {
      const output = checkOutput(req.params.output);
      const state = engine.state();
      const direct = ['asio', 'wasapi'].includes(state.audioBackend);
      if (direct && (state.audioSelection.only || req.body?.firstChannel >= state.audioSelection.outputs))
        throw new ApiError(
          'VALIDATION',
          400,
          'Paire de sortie indisponible. Vérifiez le pilote et le choix Master/Cue.',
        );
      const apply = direct ? 'configureSources' : 'mutate';
      const session = await engine[apply]((current) => {
        const next = setOutputChannels(current, output, req.body?.firstChannel);
        return { session: next, code: outputChannelsCode(output, next.outputChannels[output]) };
      });
      res.json({ firstChannel: session.outputChannels[output] });
    }),
  );
  // Routes littérales avant la route à paramètres `:output/:stage`.
  api.get(
    '/outputs/physical',
    route(async (req, res) => {
      res.json(await engine.physicalOutputs());
    }),
  );
  api.put(
    '/outputs/:output/destination',
    route(async (req, res) => {
      const output = checkOutput(req.params.output);
      const session = await engine.configureSources((current) => ({
        session: setOutputDestination(current, output, req.body?.endpointId),
      }));
      res.json({ endpointId: session.outputDestinations[output] });
    }),
  );
  api.post(
    '/outputs/cue/copy-master',
    route(async (req, res) => {
      const session = await engine.mutate((current) => {
        const next = copyMasterToCue(current);
        assertModelsAvailable({ cue: next.outputs.cue }, engine.state().models);
        // Les nœuds de la sortie sont réglés par le plan de couloir (outputLaneCode, à l'application).
        return { session: next };
      });
      res.json(session.outputs.cue);
    }),
  );

  api.post(
    '/outputs/:output/reset',
    route(async (req, res) => {
      const output = checkOutput(req.params.output);
      const session = await engine.mutate((current) => {
        const next = resetOutput(current, output);
        assertModelsAvailable({ [output]: next.outputs[output] }, engine.state().models);
        return { session: next };
      });
      res.json(session.outputs[output]);
    }),
  );

  api.post(
    '/outputs/:output/:stage/reset',
    route(async (req, res) => {
      const { output, stage } = req.params;
      checkOutput(output);
      checkStage(OUTPUT_STAGES, stage, 'Étage de sortie');
      const session = await engine.mutate((current) => {
        const next = resetOutputStage(current, output, stage);
        if (stage === 'compressor') assertModelsAvailable({ [output]: next.outputs[output] }, engine.state().models);
        return { session: next };
      });
      res.json(session.outputs[output]);
    }),
  );

  const editStage = route(async (req, res) => {
    const { output, stage } = req.params;
    checkOutput(output);
    checkStage(OUTPUT_STAGES, stage, 'Étage de sortie');
    const session = await engine.mutate((current) => {
      const next = setOutputStage(current, output, stage, req.body, req.method === 'PATCH');
      if (stage === 'compressor') assertModelsAvailable({ [output]: next.outputs[output] }, engine.state().models);
      return { session: next };
    });
    res.json(session.outputs[output]);
  });
  api.route('/outputs/:output/:stage').put(editStage).patch(editStage);

  api.get(
    '/outputs/:output/processing-graph/response',
    route((req, res) => {
      const output = engine.session().outputs[checkOutput(req.params.output)];
      res.json(stageResponse(req.query, 'output', output, output.variants, engine));
    }),
  );

  api.get(
    '/outputs/:output/processing-graph',
    route(async (req, res) => {
      const id = checkOutput(req.params.output);
      const { session, definitions } = await engine.processingSnapshot({ includeOutputs: true });
      res.json(outputGraph(session.outputs[id], id, definitions));
    }),
  );
}
