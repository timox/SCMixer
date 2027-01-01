import { registerLaneRoutes } from './routes/lanes.js';
import { registerVstRoutes } from './routes/vst.js';
import express from 'express';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { WebSocket, WebSocketServer } from 'ws';
import { parse as parseYaml } from 'yaml';
import { composeFaust, faustPrimitives, isCompositionId } from '../contract/faust-composition.js';
import { ApiError } from '../contract/errors.js';
import { registerEngineRoutes, statePayload } from './routes/engine.js';
import { registerResponseRoutes } from './routes/measured-response.js';
import { registerSourceRoutes } from './routes/sources.js';
import { registerOutputRoutes } from './routes/outputs.js';
import { registerParameterRoutes } from './routes/parameters.js';
import { registerPresetRoutes } from './routes/presets.js';
import { CircuitSupervisor } from '../session/circuit-supervisor.js';
import { circuitSchemas } from './openapi-circuits.js';
import { registerSwagger } from './swagger.js';
import { nativeFaustEffect } from '../contract/faust-dsp.js';
import { nativeComponentDefinition } from '../session/circuit-object.js';
import { registerProcessingVariantRoutes } from './routes/processing-variants.js';
import { registerBenchRoutes } from './routes/benches.js';
import { registerRecordingRoutes } from './routes/recording.js';
import { registerAnalyzerRoutes } from './routes/analyzer.js';
import { encodeVizFrame } from '../contract/viz.js';
import { buildParameterCatalog } from '../contract/descriptors.js';

const OPENAPI = parseYaml(fs.readFileSync(fileURLToPath(new URL('../../openapi.yaml', import.meta.url)), 'utf8'));
Object.assign(OPENAPI.components.schemas, circuitSchemas());
const DOMAIN_SCHEMAS = parseYaml(
  fs.readFileSync(fileURLToPath(new URL('../contract/circuit-domain.yaml', import.meta.url)), 'utf8'),
);
Object.assign(OPENAPI.components.schemas, DOMAIN_SCHEMAS);
const notFound = (req) => new ApiError('NOT_FOUND', 404, `Route inconnue : ${req.method} ${req.path}.`);

/**
 * Serveur HTTP + WebSocket du moteur. `engine` est l'unique point d'accès à la session ;
 * Les bibliothèques de presets et de variantes sont indépendantes de la session.
 */
export function createServer({ engine, presets, variants, github, scDir }) {
  const app = express();
  app.disable('x-powered-by');
  const api = express.Router();
  // The compressed import can expand well beyond the default 100 KiB JSON body limit.
  const readLayout = express.json({ limit: '2mb' });
  const readJson = express.json();
  api.use((req, res, next) => {
    const read = req.method === 'PUT' && /^\/models\/[^/]+\/layout\/?$/i.test(req.path) ? readLayout : readJson;
    read(req, res, next);
  });
  api.use((req, res, next) => {
    if (
      !['GET', 'HEAD', 'OPTIONS'].includes(req.method) &&
      engine.masterRenderLane &&
      !/^\/(github|models\/[^/]+\/(layout|export|build|executable))\/?$/.test(req.path) &&
      !(
        req.method === 'POST' &&
        /^\/(processing\/panic|lanes\/[^/]+\/(render|steps\/[^/]+\/record)\/stop|recording\/stop)\/?$/.test(req.path)
      )
    )
      return next(new ApiError('RECORDING_STATE', 409, 'Réglages verrouillés pendant le rendu Master.'));
    next();
  });
  registerEngineRoutes(api, engine);
  const circuits = new CircuitSupervisor(presets, (change) => engine.emit('lanes.changed', change));
  const circuitChanged = registerPresetRoutes(api, engine, presets, github, circuits, variants);
  registerLaneRoutes(api, engine, variants, circuits, circuitChanged);
  registerResponseRoutes(api, engine);
  registerSourceRoutes(api, engine);
  registerVstRoutes(api, engine);
  registerOutputRoutes(api, engine);
  registerParameterRoutes(api, engine, scDir, variants);
  registerProcessingVariantRoutes(api, engine, variants);
  registerBenchRoutes(api, engine);
  registerRecordingRoutes(api, engine);
  registerAnalyzerRoutes(api, engine);
  api.get('/components/primitives', (_req, res) => res.json(faustPrimitives));
  api.get('/components/compositions', (_req, res) => {
    const presentations = presets.componentPresentations();
    res.json(variants.compositions().map((effect) => nativeComponentDefinition(effect, presentations)));
  });
  api.post('/components/compositions', (req, res) => {
    const effect = composeFaust(req.body);
    const created = variants.publishComposition(effect);
    if (created) engine.emit('parameterModelsChanged', engine.state().models);
    res.status(created ? 201 : 200).json(nativeComponentDefinition(effect, presets.componentPresentations()));
  });
  api.get('/components/:id', (req, res, next) => {
    const effect = isCompositionId(req.params.id)
      ? variants.composition(req.params.id)
      : nativeFaustEffect(req.params.id);
    if (!effect) return next(new ApiError('NOT_FOUND', 404, 'Définition Faust inconnue : ' + req.params.id));
    res.json(nativeComponentDefinition(effect, presets.componentPresentations()));
  });
  api.get('/circuit-model', (_req, res) =>
    res.json({
      root: '#/components/schemas/Circuit',
      components: { schemas: OPENAPI.components.schemas },
    }),
  );
  api.get('/openapi.json', (req, res) => res.json(OPENAPI));
  app.use('/api', api);
  registerSwagger(app);

  app.use((req, res, next) => next(notFound(req)));
  // Express reconnaît un gestionnaire d'erreurs à ses quatre paramètres.
  app.use((err, req, res, _next) => {
    let status;
    let body;
    if (err instanceof ApiError) {
      status = err.status;
      body = { code: err.code, message: err.message };
    } else if (err?.type === 'entity.parse.failed' || err?.type === 'entity.too.large') {
      status = 400;
      body = { code: 'VALIDATION', message: 'Corps de requête JSON invalide.' };
    } else {
      console.error('Erreur interne :', err);
      status = 500;
      body = { code: 'INTERNAL', message: 'Erreur interne du moteur ; consulter le journal du service.' };
    }
    res.status(status).json({ error: body });
  });

  /** Routes enregistrées sous /api : [{ method, path }] (chemins complets, paramètres `:nom`). */
  const routes = () =>
    api.stack
      .filter((l) => l.route)
      .flatMap((l) =>
        Object.keys(l.route.methods).map((m) => ({ method: m.toUpperCase(), path: `/api${l.route.path}` })),
      );

  function attachWebSocket(httpServer) {
    const wss = new WebSocketServer({ noServer: true });
    const viz = new WebSocketServer({ noServer: true, maxPayload: 1024 });
    const upgrade = (request, socket, head) => {
      const path = request.url?.split('?')[0];
      const target = path === '/api/ws' ? wss : path === '/api/ws/viz' ? viz : null;
      if (!target) {
        socket.end('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
        return;
      }
      // Un navigateur envoie toujours Origin : une page web ouverte sur le poste ne doit lire ni l'état, ni le
      // journal, ni la visualisation. Les clients natifs (interface Qt, outils) n'envoient pas d'Origin.
      const { origin, host } = request.headers;
      const localHost = /^(127\.0\.0\.1|localhost)(:\d+)?$/i.test(host ?? '');
      if (origin && (!localHost || origin !== `http://${host}`)) {
        socket.end('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');
        return;
      }
      target.handleUpgrade(request, socket, head, (ws) => target.emit('connection', ws, request));
    };
    httpServer.on('upgrade', upgrade);
    const onViz = ({ index, tap, phase, args }) => {
      const clients = [...viz.clients].filter(
        (client) => client.readyState === WebSocket.OPEN && client.bufferedAmount === 0,
      );
      if (clients.length === 0) return;
      const frame = encodeVizFrame(index, tap, phase, args.slice(3));
      if (frame) for (const client of clients) client.send(frame, { binary: true });
    };
    viz.on('connection', (ws) => ws.on('error', () => ws.terminate()));
    engine.on('viz', onViz);
    const send = (type, data) => {
      const text = JSON.stringify({ type, data });
      for (const client of wss.clients) if (client.readyState === 1) client.send(text);
    };
    const handlers = {
      'lanes.changed': (data) => send('lanes.changed', data),
      laneRecording: (data) => send('laneRecordingChanged', data),
      'response.changed': (data) => send('response.changed', data),
      'sources.changed': (data) => send('sources.changed', data),
      'outputs.changed': (data) => send('outputs.changed', data),
      auditionStopped: (data) => send('auditionStopped', data),
      modelProbes: (data) => send('modelProbes', data),
      'models.changed': (data) => send('models.changed', data),
      'componentPresentations.changed': (data) => send('componentPresentations.changed', data),
      'presets.changed': (data) => send('presets.changed', data),
      'github.changed': (data) => send('github.changed', data),
      'vstCatalog.changed': (data) => send('vstCatalog.changed', data),
      'routing.changed': (data) => send('routing.changed', data),
      'dspVariants.changed': (data) => send('dspVariants.changed', data),
      session: ({ session }) => send('stateChanged', statePayload(engine, session)),
      vstState: () => send('stateChanged', statePayload(engine)),
      audioDevice: () => send('stateChanged', statePayload(engine)),
      vizState: () => send('stateChanged', statePayload(engine)),
      state: (state) => send('engineStateChanged', state),
      parameterModelsChanged: (models) => {
        if (wss.clients.size) send('parametersChanged', buildParameterCatalog(models, variants.compositions()));
      },
      runtime: (event) => send('engineRuntimeChanged', event.data),
      meter: (event) => send(event.type, event.data),
      log: (line) => send('engineLog', line),
    };
    for (const [name, handler] of Object.entries(handlers)) engine.on(name, handler);
    const onRecording = (state) => send('recordingChanged', state);
    engine.recorder.on('changed', onRecording);
    const onAnalyzer = (state) => send('analyzerChanged', state);
    engine.analyzer.on('changed', onAnalyzer);
    wss.on('connection', (ws, request) => {
      ws.on('error', (e) => {
        console.error('Erreur client WebSocket :', e.message);
        ws.terminate();
      });
      // Identité du client (ApiClient) : ses demandes de détail du tempo tombent avec sa connexion.
      const client = new URL(request?.url ?? '/', 'http://localhost').searchParams.get('client');
      if (client)
        ws.on('close', () => {
          engine.releaseBeatWatch?.(client);
          engine.releaseAudition?.({ client });
        });
      ws.send(JSON.stringify({ type: 'stateChanged', data: statePayload(engine) }));
      // Horloge active : son dernier état est rejoué, sans relance périodique.
      const beat = engine.beatState?.();
      if (beat) ws.send(JSON.stringify({ type: 'laneBeat', data: beat }));
    });
    wss.on('error', (e) => console.error('Erreur serveur WebSocket :', e.message));
    wss.on('close', () => {
      httpServer.off('upgrade', upgrade);
      engine.off('viz', onViz);
      for (const client of viz.clients) client.terminate();
      viz.close();
      for (const [name, handler] of Object.entries(handlers)) engine.off(name, handler);
      engine.recorder.off('changed', onRecording);
      engine.analyzer.off('changed', onAnalyzer);
    });
    return wss;
  }

  return { app, routes, attachWebSocket, presets };
}
