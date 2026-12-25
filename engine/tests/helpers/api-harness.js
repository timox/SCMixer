import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EngineProcess } from '../../src/runtime/engine-process.js';
import { ProcessRegistry } from '../../src/runtime/process-registry.js';
import { SessionStore } from '../../src/session/session-store.js';
import { PresetStore } from '../../src/session/preset-store.js';
import { ProcessingVariantStore } from '../../src/session/processing-variant-store.js';
import { createServer } from '../../src/api/server.js';
import { GithubSettings } from '../../src/session/github-settings.js';

/** Horloge TimoxVasio simulée : aucun appel réseau. */
export const fakeInfo = {
  apiUrl: 'http://127.0.0.1:52525',
  apiVersion: '2.0',
  hostPid: 4242,
  launchedByEngine: false,
  physicalDriverId: 'drv',
  state: 'running',
};
export const fakeTimoxVasio = (clock = { sampleRate: 48000, bufferFrames: 2048 }) => ({
  apiUrl: fakeInfo.apiUrl,
  prepare: async () => ({ audioClock: { ...clock }, info: { ...fakeInfo } }),
});

class FakeListener extends EventEmitter {
  async start() {
    return 45678;
  }
  stop() {}
}

/** Réponses de sc/recording.scd pour le faux sclang. */
function recordingReply(code) {
  if (code.includes('~mxLaneRecordStart')) return 'recording|48000';
  if (code.includes('~mxLaneRecordStop')) return 'stopped';
  if (code.includes('~mxLaneRecordCloseAll')) return 'closed|1';
  if (code.includes('~mxRecStart')) return 'recording|48000';
  if (code.includes('~mxRecPause')) return 'paused';
  if (code.includes('~mxRecResume')) return 'recording';
  if (code.includes('~mxAnaStart')) return 'running';
  if (code.includes('~mxAnaStop')) return 'stopped';
  if (code.includes('~mxRecStop')) return 'stopped';
  return undefined;
}

class FakeLang extends EventEmitter {
  laneRecordReply(code) {
    const step = /~mxLaneRecord(Start|Stop)\.\("[^"]*", "[^"]*", "([^"]+)"/.exec(code);
    if (step?.[1] === 'Start') this.laneRecords.add(step[2]);
    if (step?.[1] === 'Stop') this.laneRecords.delete(step[2]);
    if (code.includes('~mxLaneRecordCloseAll')) this.laneRecords.clear();
    if (code.includes('~mxLaneRecordActive')) return ['active', ...this.laneRecords].join('|');
    return undefined;
  }

  constructor(listener, opts) {
    super();
    this.listener = listener;
    this.opts = opts;
    this.calls = [];
    // Enregistreurs de couloir ouverts, comme ~mxLaneRecordActive les rendrait.
    this.laneRecords = new Set();
    this.process = { pid: 7001, spawnfile: 'sclang.exe', spawnargs: ['sclang.exe', '-u', '57131'] };
  }
  async executeFile(file) {
    this.bootScript = fs.readFileSync(file, 'utf8');
  }
  async interpret(text) {
    const load = /^"(.+\.scd)"\.load$/.exec(text);
    const code = load ? fs.readFileSync(load[1], 'utf8') : text;
    this.calls.push(code);
    if (code.includes('~mxBootState')) return 1;
    if (code.includes('s.pid')) return [7002, 57130, 'C:\\SC\\scsynth.exe'];
    if (code.includes('~mxModels')) return [this.opts.companderD ?? true, this.opts.faustRMS ?? false];
    const m = /~mxAck\.\((\d+), "ok"/.exec(code);
    if (m) {
      const error = this.opts.reject?.(code);
      setImmediate(() =>
        this.listener.emit('message', {
          address: '/mx/ack',
          args: error
            ? [Number(m[1]), 'error', error]
            : [
                Number(m[1]),
                'ok',
                this.opts.reply?.(code) ??
                  this.laneRecordReply(code) ??
                  recordingReply(code) ??
                  (code.includes('g_queryTree') ? '[0,0,0]' : code.includes('~mxProcessingModelSnapshot') ? '[]' : ''),
              ],
        }),
      );
    }
    return undefined;
  }
  async quit() {}
  commands() {
    return this.calls.filter((c) => c.includes('~mxAck.('));
  }
}

/** Serveur d'API sur port 0 avec faux sclang ; ne démarre jamais SuperCollider. */
export async function startHarness({ running = true, lang = {}, engineOptions = {} } = {}) {
  const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'mx-api-'));
  const recordingsDir = path.join(dataDir, 'Enregistrements');
  const store = new SessionStore(dataDir);
  const listener = new FakeListener();
  const langs = [];
  const engine = new EngineProcess({
    impulseRenderer: async () => {
      throw Error('Rendu SuperCollider absent de ce banc simulé.');
    },
    verifyPorts: async () => {},
    store,
    dataDir,
    registry: new ProcessRegistry({ dataDir, listProcesses: async () => [] }),
    listenerFactory: () => listener,
    langFactory: async ({ onOutput }) => {
      const l = new FakeLang(listener, lang);
      l.output = onOutput;
      langs.push(l);
      return l;
    },
    resolveScsynth: async () => ({
      launcher: { processId: 7002, parentProcessId: 7001, commandLine: 'cmd.exe /c scsynth' },
      server: { processId: 7003, parentProcessId: 7002, commandLine: 'scsynth.exe -u 57130', serverPort: 57130 },
    }),
    isAlive: () => false,
    killProcess: () => {},
    watchIntervalMs: 0,
    timoxVasio: fakeTimoxVasio(),
    recordingsDir,
    // 256 entrées ouvertes : une source ajoutée ne redémarre pas le moteur (cas couvert par api-sources).
    fixedInputChannels: 256,
    ...engineOptions,
  });
  const presets = new PresetStore(dataDir);
  const variants = new ProcessingVariantStore(dataDir);
  if (running) await engine.start();
  const api = createServer({
    engine,
    presets,
    variants,
    github: new GithubSettings(dataDir),
    scDir: engineOptions.scDir,
  });
  const httpServer = await new Promise((resolve) => {
    const s = api.app.listen(0, '127.0.0.1', () => resolve(s));
  });
  const wss = api.attachWebSocket(httpServer);
  const port = httpServer.address().port;
  const base = `http://127.0.0.1:${port}`;
  const call = async (method, url, body) => {
    const res = await fetch(base + url, {
      method,
      headers: body === undefined ? {} : { 'content-type': 'application/json' },
      body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
    });
    const text = await res.text();
    return { status: res.status, body: text ? JSON.parse(text) : undefined };
  };
  // Source dont les étages fixes sont présents dans scsynth, comme avant le couloir vide (filtres exceptés).
  async function sourceWithStages(body) {
    const created = await call('POST', '/api/sources', body);
    if (created.status >= 300) return created;
    const id = created.body.id ?? created.body.source?.id;
    for (const stage of ['smoothing', 'inputCompressor', 'eq', 'pitch', 'bandCompressor']) {
      const lane = (await call('GET', '/api/lanes')).body.find((l) => l.kind === 'source' && l.sourceId === id);
      const step = lane.steps.find((s) => s.stage === stage && !s.custom);
      const r = await call('PATCH', `/api/lanes/${lane.id}/steps/${step.id}`, {
        revision: lane.revision,
        settings: { inserted: true },
      });
      if (r.status !== 200) throw new Error(`insertion de ${stage} : ${r.status} ${JSON.stringify(r.body)}`);
    }
    return created;
  }
  return {
    sourceWithStages,
    engine,
    lang,
    store,
    presets,
    variants,
    api,
    base,
    port,
    call,
    langs,
    wss,
    recordingsDir,
    async close() {
      for (const c of wss.clients) c.terminate();
      wss.close();
      await new Promise((r) => httpServer.close(r));
      if (engine.state().status === 'running') await engine.stop();
    },
  };
}
