import { windowsAudioChoice } from '../../runtime/asio.js';
import { serviceIdentity } from '../../runtime/service-identity.js';
import { readSynthDefGraph } from '../../sc/synthdef-graph.js';
import { route } from '../async-route.js';
import { z } from 'zod';
import { ApiError } from '../../contract/errors.js';
import { assertModelsAvailable } from '../../contract/models.js';
import { outputGraph, sourceGraph } from '../../contract/chains.js';
import { parse, resetAllProcessing } from '../../session/session-model.js';
import { describeSources } from '../../session/source-inputs.js';
import { sourcePayload } from './sources.js';

/** Charge utile de GET /api/state et de l'événement stateChanged. */
export function statePayload(engine, session = engine.session()) {
  const device = engine.cachedInputDevice();
  return {
    engine: engine.state(),
    inputDevice: { inputChannelCount: device.inputChannelCount, pairAlignment: device.pairAlignment },
    sources: describeSources(session.sources, device).map((source) => sourcePayload(engine, source, session)),
    outputs: session.outputs,
    outputChannels: session.outputChannels,
    outputDestinations: { master: null, cue: null, ...session.outputDestinations },
    recording: engine.recorder.state(),
    analyzer: engine.analyzer.state(),
  };
}

async function startResponse(engine, action, res) {
  let onState;
  const waiting = new Promise((resolve) => {
    onState = (state) => {
      if (state.status === 'waitingTimox') resolve(state);
    };
    engine.on('state', onState);
  });
  try {
    const state = await Promise.race([action(), waiting]);
    res.status(state.status === 'waitingTimox' ? 202 : 200).json(state);
  } finally {
    engine.off('state', onState);
  }
}

export function registerEngineRoutes(api, engine) {
  api.delete(
    '/engine/audio/probe',
    route(async (req, res) => res.json(await engine.audio('cancel'))),
  );
  api.get(
    '/engine/audio',
    route(async (req, res) => res.json(await engine.audio('list'))),
  );
  api.post(
    '/engine/audio',
    route(async (req, res) => {
      if (req.body?.action === 'wasapi-list') {
        parse(z.strictObject({ action: z.literal('wasapi-list') }), req.body, 'Inventaire WASAPI');
        return res.json(await engine.audio('wasapi-list'));
      }
      const { action, driver } = parse(
        z.strictObject({ action: z.enum(['panel', 'inspect']), driver: z.string().min(1) }),
        req.body,
        'Inspection ASIO',
      );
      res.json(await engine.audio(action, driver));
    }),
  );
  api.put(
    '/engine/audio',
    route(async (req, res) => {
      const choice = parse(windowsAudioChoice, req.body, 'Pilote audio Windows');
      res.json(await engine.audio('select', choice.driver, choice.only, choice));
    }),
  );
  api.get(
    '/routing',
    route(async (req, res) => res.json(await engine.routing())),
  );
  api.get(
    '/state',
    route(async (req, res) => {
      await engine.inputDevice();
      res.json(statePayload(engine));
    }),
  );
  api.get(
    '/processing/overview',
    route(async (req, res) => {
      const { session, status, definitions } = await engine.processingSnapshot({
        overview: true,
        includeOutputs: true,
      });
      const targets = ['master', 'cue'].map((id) => ({
        scope: 'output',
        id,
        label: id === 'master' ? 'Master' : 'Cue',
        firstChannel: session.outputChannels[id],
        width: 2,
        stages: outputGraph(session.outputs[id], id, definitions),
      }));
      for (const source of describeSources(session.sources, engine.cachedInputDevice())) {
        targets.push({
          scope: 'source',
          id: source.id,
          label: source.displayName,
          displayName: source.displayName,
          inputs: source.inputs,
          firstChannel: source.firstChannel,
          width: source.width,
          stages: sourceGraph(source, definitions, session),
        });
      }
      res.json({ engineStatus: status, targets });
    }),
  );
  api.get(
    '/synthdefs/:name/graph',
    route(async (req, res) => {
      const name = req.params.name;
      let variant;
      if (/^mx_(?:output_)?variant_/.test(name)) {
        const session = engine.session();
        variant = [...session.sources, ...Object.values(session.outputs)].flatMap((target) =>
          Object.values(target.variants ?? {}).filter((copy) => copy.def.replace('{width}', target.width) === name),
        )[0];
      }
      res.json(await readSynthDefGraph(name, (code) => engine.diagnostic(code), variant));
    }),
  );
  api.post(
    '/signal-topology/spectrum',
    route(async (req, res) => {
      const address = z.number().int().nonnegative().max(2147483647);
      const selection = z.strictObject({
        revision: z.string().regex(/^[0-9a-f]{64}$/),
        id: z.string().min(1),
        nodeId: address,
        input: address,
        output: address,
      });
      res.json(await engine.stageSpectrum(parse(selection, req.body, 'Sonde spectrale')));
    }),
  );
  api.get(
    '/signal-topology',
    route(async (req, res) => res.json(await engine.signalTopology())),
  );
  const moveSelection = z.strictObject({ revision: z.string().regex(/^[0-9a-f]{64}$/), block: z.string().min(1) });
  const moveRequest = moveSelection.extend({
    target: z.strictObject({ kind: z.string(), anchor: z.string().min(1), label: z.string() }),
  });
  for (const operation of ['targets', 'preview', 'apply']) {
    api.post(
      '/signal-topology/moves/' + operation,
      route(async (req, res) => {
        const request = parse(operation === 'targets' ? moveSelection : moveRequest, req.body, 'Déplacement du graphe');
        res.json(await engine.moveTopology(operation, request));
      }),
    );
  }
  api.get(
    '/signal-graph',
    route(async (req, res) => res.json(await engine.signalGraph())),
  );
  api.get(
    '/engine',
    route((req, res) =>
      res.set('X-SCMixer-Service', serviceIdentity).set('X-SCMixer-Pid', String(process.pid)).json(engine.state()),
    ),
  );
  api.post(
    '/engine/start',
    route((req, res) => startResponse(engine, () => engine.start(), res)),
  );
  api.post(
    '/engine/stop',
    route(async (req, res) => res.json(await engine.stop())),
  );
  api.post(
    '/engine/restart',
    route((req, res) => startResponse(engine, () => engine.restart(), res)),
  );
  api.get(
    '/engine/log',
    route((req, res) => {
      const { after = '0' } = req.query;
      if (typeof after !== 'string' || !/^(0|[1-9][0-9]*)$/.test(after)) {
        throw new ApiError('VALIDATION', 400, 'Paramètre after invalide : entier positif ou nul attendu.');
      }
      res.json(engine.log(Number(after)));
    }),
  );
  api.post(
    '/processing/panic',
    route(async (req, res) => {
      const { enabled } = parse(z.object({ enabled: z.boolean() }).strict(), req.body, 'Panic');
      await engine.setPanic(enabled);
      res.json(statePayload(engine));
    }),
  );
  api.post(
    '/processing/reset',
    route(async (req, res) => {
      const session = await engine.mutate((current) => {
        const next = resetAllProcessing(current);
        assertModelsAvailable(next, engine.state().models);
        return { session: next };
      });
      res.json(statePayload(engine, session));
    }),
  );
  api.get(
    '/engine/runtime',
    route((req, res) => res.json(engine.runtime())),
  );
  api.get(
    '/engine/node-tree',
    route(async (req, res) => {
      const { controls } = req.query;
      if (controls !== undefined && controls !== 'true' && controls !== 'false') {
        throw new ApiError('VALIDATION', 400, 'Paramètre controls invalide : true ou false attendu.');
      }
      res.json(await engine.nodeTree({ controls: controls === 'true' }));
    }),
  );
}
