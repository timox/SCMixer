import { createHash } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { STAGE_LABELS } from '../contract/descriptors.js';
import { ApiError } from '../contract/errors.js';
import { processingActive, projectTopology } from '../contract/signal-topology.js';
import { describeSources } from '../session/source-inputs.js';
import { responseSettings, measuredResponse, previewCode } from './measured-response.js';
import { beginStageSpectrum } from './stage-spectrum.js';
import { readTopologyPorts } from './topology-ports.js';
import { topologyMove } from './topology-move.js';

const SC_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', 'sc');
const fwd = (p) => p.replaceAll('\\', '/');
const busy = (message) => new ApiError('ENGINE_BUSY', 409, message);

const SIGNAL_STAGE_KINDS = new Map(
  Object.entries({ input: 'input', writer: 'output', vst: 'vst', vstReturn: 'selector' }),
);

const SIGNAL_STAGE_LABELS = {
  ...STAGE_LABELS.source,
  ...STAGE_LABELS.output,
  input: 'Entrée matérielle',
  inputGain: 'Gain et mesure d’entrée',
  dyn: STAGE_LABELS.source.bandCompressor,
  mix: 'Mix vers Master et Cue',
  base: 'Traitements de sortie',
  writer: 'Sortie matérielle',
  vst: 'Plugin VST3',
  vstReturn: 'Direct / effet',
  laneSplit: 'Répartiteur LR4',
  lanePhase: 'Alignement de phase LR4',
  laneSum: 'Somme des bandes',
};

/**
 * Mesures du moteur : réponse impulsionnelle (rendu hors ligne, cache par cible), topologie du signal, spectre
 * par étage et graphe du signal. Extrait d'EngineProcess (audit de pérennité, recommandation 3) ; `host` fournit
 * l'état du moteur et la sérialisation des commandes.
 */
export class Measurements {
  #host;
  #render;
  #sequence = 0;
  #cache = new Map();
  #revisions = new Map();

  constructor(host, renderImpulse) {
    this.#host = host;
    this.#render = renderImpulse;
  }

  /** Arrêt du moteur : abandonne les rendus en cours et libère le serveur de rendu. */
  dispose() {
    for (const job of this.#cache.values()) job.controller.abort();
    this.#cache.clear();
    this.#render.dispose?.().catch(() => {});
  }

  /** Invalide la réponse mesurée d'une cible (source ou sortie) et prévient les fenêtres. */
  invalidate(target) {
    const revision = ++this.#sequence;
    if (
      Object.hasOwn(this.#host.session().outputs, target) ||
      this.#host.session().sources.some((s) => s.id === target)
    )
      this.#revisions.set(target, revision);
    else this.#revisions.delete(target);
    for (const key of [target, target + '/preview']) {
      this.#cache.get(key)?.controller.abort();
      this.#cache.delete(key);
    }
    this.#host.emit('response.changed', { target, revision });
  }

  /** Préchauffe le rendu hors ligne aux largeurs de la session. */
  async warm() {
    if (!this.#render.warm) return;
    const sizes = [
      ...Object.keys(this.#host.session().outputs).map((id) => responseSettings(this.#host.session(), id, true)),
      ...this.#host.session().sources.map((s) => responseSettings(this.#host.session(), s.id, false)),
    ];
    await this.#render.warm({
      width: Math.max(2, ...sizes.map((s) => s.width)),
      requiredAudioBuses: Math.max(0, ...sizes.map((s) => s.requiredAudioBuses)),
      sampleRate: this.#host.audioClock().sampleRate,
      blockSize: this.#host.serverOptions().blockSize,
      executable: process.platform === 'win32' ? path.join(this.#host.scDir(), 'scsynth.exe') : 'scsynth',
    });
  }

  async response(target, output, points, overrides = null) {
    const settings = responseSettings(this.#host.session(), target, output, overrides ?? {});
    const ctx = this.#host.ctx();
    if (!ctx || !this.#host.running()) throw this.#host.notRunning('mesure impulsionnelle');
    const revision = this.#revisions.get(target) ?? 0;
    const sampleRate = Math.round(this.#host.audioClock()?.sampleRate || this.#host.runtime()?.sampleRateActual || 0);
    if (!(sampleRate > 0)) throw busy('Fréquence de session indisponible.');
    if (!output && this.#host.vstInserts(target).some((insert) => !insert.directConfirmed))
      throw busy('La réponse avec un insert VST3 actif ne peut pas être reproduite hors ligne.');
    const key = target + (overrides ? '/preview' : '');
    const fingerprint = JSON.stringify([revision, sampleRate, settings.preview]);
    let job = this.#cache.get(key);
    if (job?.fingerprint !== fingerprint) {
      job?.controller.abort();
      const controller = new AbortController();
      const prepare = (file, duration) =>
        this.#host.serialize(() => {
          if (ctx !== this.#host.ctx() || revision !== (this.#revisions.get(target) ?? 0))
            throw busy('La cible a changé.');
          const script = JSON.stringify(fwd(path.join(SC_DIR, 'response-score.scd')));
          return this.#host.diagnostic(
            script +
              '.load.value(' +
              [JSON.stringify(target), output, previewCode(settings.preview), JSON.stringify(fwd(file)), duration].join(
                ', ',
              ) +
              ')',
          );
        });
      const executable = process.platform === 'win32' ? path.join(this.#host.scDir(), 'scsynth.exe') : 'scsynth';
      job = {
        fingerprint,
        controller,
        render: this.#render({
          output,
          width: settings.width,
          requiredAudioBuses: settings.requiredAudioBuses,
          sampleRate,
          blockSize: this.#host.sizingOptions().blockSize,
          prepare,
          executable,
          signal: controller.signal,
        }),
      };
      this.#cache.set(key, job);
    }
    let wave;
    try {
      wave = await job.render;
    } catch (error) {
      if (this.#cache.get(key) === job) this.#cache.delete(key);
      if (job.controller.signal.aborted) throw busy('Mesure remplacée ou moteur arrêté.');
      if (error instanceof ApiError) throw error;
      throw new ApiError('SC_COMMAND_FAILED', 502, error.message);
    }
    if (job.controller.signal.aborted || this.#host.ctx() !== ctx) throw busy('Mesure remplacée ou moteur arrêté.');
    if (job.result?.points.length !== points)
      job.result = measuredResponse(wave, { target, revision, sampleRate, output, points, ...settings });
    return job.result;
  }

  #spectrumMeasurement = null;
  async topology() {
    // Temporary measurement taps must not enter the topology returned to other windows.
    if (this.#spectrumMeasurement) await this.#spectrumMeasurement.catch(() => {});
    return this.#host.serialize(() => this.#readSignalTopology());
  }

  async move(operation, request) {
    if (this.#spectrumMeasurement) await this.#spectrumMeasurement.catch(() => {});
    return this.#host.serialize(async () => {
      const snapshot = await this.#readSignalTopology();
      const plan = topologyMove(this.#host.session(), snapshot, request);
      if (operation === 'targets') return plan;
      const { session, ...preview } = plan;
      if (operation === 'preview') return preview;
      await this.#host.applyMutation(() => ({ session }));
      return { topology: await this.#readSignalTopology(), inverse: plan.inverse };
    });
  }

  async spectrum({ revision, id, nodeId, input, output }) {
    if (this.#spectrumMeasurement) throw busy('Une acquisition spectrale est en cours.');
    const ctx = this.#host.ctx();
    const job = this.#host
      .serialize(async () => {
        const snapshot = await this.#readSignalTopology();
        const node = snapshot.nodes.find((n) => n.id === id && n.nodeId === nodeId);
        if (!node || snapshot.status !== 'running' || snapshot.revision !== revision || this.#host.ctx() !== ctx)
          throw busy('Le graphe a changé. Actualiser le relevé.');
        const contains = (ports, bus) => ports.some((p) => bus >= p.first && bus < p.first + p.width);
        if (!contains(node.reads, input) || !contains(node.writes, output))
          throw new ApiError('VALIDATION', 400, 'Choisir un canal lu et un canal écrit par cet étage.');
        return beginStageSpectrum((code) => this.#host.diagnostic(code), nodeId, input, output);
      })
      .then((capture) => capture.finish());
    this.#spectrumMeasurement = job;
    try {
      const frame = await job;
      if (ctx !== this.#host.ctx() || !this.#host.running())
        throw this.#host.notRunning('arrêt pendant la mesure spectrale');
      return frame;
    } finally {
      this.#spectrumMeasurement = null;
    }
  }

  async #readSignalTopology() {
    const empty = (status) => ({
      status,
      revision: null,
      capturedAt: null,
      groups: [],
      nodes: [],
      buses: [],
      edges: [],
      orphans: [],
    });
    const ctx = this.#host.ctx();
    if (!ctx || !this.#host.running()) return empty('unavailable');
    const query = (code) => ctx.queue.run(code, { result: true });
    const before = await this.#host.nodeTree();
    const { definitions, controls, identities } = await readTopologyPorts(before, query, this.#host.session());
    if (ctx !== this.#host.ctx() || !this.#host.running()) return empty('unavailable');
    const after = await this.#host.nodeTree();
    if (ctx !== this.#host.ctx() || !this.#host.running()) return empty('unavailable');
    if (JSON.stringify(before) !== JSON.stringify(after)) return empty('stale');
    const sources = describeSources(this.#host.session().sources, this.#host.inputDevice());
    const hints = new Map();
    const observed = new Map(after.nodes.map((node) => [node.nodeId, node.synthDef]));
    const returns = new Map(
      identities
        .filter(([, , , stage]) => stage === 'vstReturn')
        .map(([node, , , , instance]) => [instance, controls.get(node)?.bypass]),
    );
    for (const [node, scope, target, stage, instance] of identities) {
      const source = sources.find((s) => s.id === target);
      const name = source?.displayName ?? target;
      const id = [scope, target, stage, instance].map(encodeURIComponent).join('/');
      const label = stage ? (SIGNAL_STAGE_LABELS[stage] ?? stage) : name;
      const kind = stage ? (SIGNAL_STAGE_KINDS.get(stage) ?? 'synth') : 'group';
      const hint = { label, kind };
      if (source && (!stage || stage === 'input')) {
        hint.inputs = source.inputs.map((input) => ({ ...input, label: name + ' · ' + input.displayName }));
        if (stage) hint.label += ' · ' + source.inputs.map((input) => input.displayName).join(' · ');
      }
      if (stage) {
        const insert = instance && ctx.vst?.list(target).find((i) => i.instanceId === instance);
        const active = processingActive(stage, observed.get(node), controls.get(node), insert, returns.get(instance));
        if (active !== undefined) hint.processingActive = active;
        Object.assign(hint, { alignKey: stage, alignLabel: label });
        const sheets =
          stage === 'inputGain'
            ? ['input']
            : stage === 'dyn'
              ? ['bandCompressor']
              : stage === 'base'
                ? ['eq', 'infraHpf', 'sideHpf', 'clipper', 'mix']
                : ['writer', 'vst', 'vstReturn'].includes(stage)
                  ? []
                  : [stage];
        hint.sheets = sheets.map((key) => ({ scope, target, stage: key }));
        if (hint.sheets.length) hint.settingsLink = hint.sheets[0];
        if (instance && (stage === 'vst' || stage === 'vstReturn'))
          hint.settingsLink = { scope: 'insert', target, stage, instanceId: instance };
        if (scope === 'source' && stage === 'inputGain') hint.instrumented = { event: 'sourceMeter', target };
        if (scope === 'output' && stage === 'writer') hint.instrumented = { event: 'outputMeter', target };
      }
      hints.set(node, { id, hints: hint });
    }
    for (const node of after.nodes) node.controls = controls.get(node.nodeId);
    const model = projectTopology(after, definitions, hints, this.#host.sizingOptions().numOutputBusChannels);
    const revisions = this.#host.session().lanes.map((lane) => [lane.id, lane.revision]);
    const revision = createHash('sha256')
      .update(JSON.stringify([model, revisions]))
      .digest('hex');
    return { status: 'running', moveSupported: true, revision, capturedAt: new Date().toISOString(), ...model };
  }

  graph() {
    return this.#host.serialize(async () => {
      const unavailable = { status: 'unavailable', groups: [], connections: [] };
      const ctx = this.#host.ctx();
      if (!this.#host.running()) return unavailable;
      const groups = [];
      const connections = [];
      const sends = [];
      const targets = [
        ...describeSources(this.#host.session().sources, this.#host.inputDevice()).map(
          ({ id, displayName, inputs }) => ({
            id,
            label: displayName,
            inputs,
            output: false,
          }),
        ),
        { id: 'master', label: 'Master', output: true },
        { id: 'cue', label: 'Cue', output: true },
      ];
      for (const { id, label, output, inputs } of targets) {
        let payload;
        try {
          payload = await ctx.queue.run(`~mxSignalLane.(${JSON.stringify(id)}, ${output})`, { result: true });
        } catch (error) {
          this.#host.journal('service', `Graphe du signal non confirmé : ${error.message}`);
          return unavailable;
        }
        if (ctx !== this.#host.ctx() || !this.#host.running()) return unavailable;
        const [groupId, bus, width, sum, channel, rows] = JSON.parse(payload);
        const lanes = [];
        const routing = output
          ? `sorties ${channel}–${channel + width - 1}`
          : 'entrées ' +
            inputs.map((i) => (i.width === 1 ? i.first : i.first + '–' + (i.first + i.width - 1))).join(', ');
        const privateLane = {
          id: String(bus),
          label: `Bus privé ${bus}–${bus + width - 1} · ${routing}`,
          width,
          nodes: [],
        };
        if (output) lanes.push({ id: String(sum), label: `Somme ${label} · bus ${sum}–${sum + 1}`, width, nodes: [] });
        lanes.push(privateLane);
        const writers = new Map();
        const inserts = this.#host.vstInserts(id);
        for (const [nodeId, stage, synthDef, inputBus, outputBuses, instanceId, dryBus] of rows) {
          const insert = instanceId && inserts.find((item) => item.instanceId === instanceId);
          let lane = output && stage === 'base' ? lanes[0] : privateLane;
          if (stage === 'vst') {
            lane = {
              id: String(outputBuses[0]),
              label: `Retour VST3 · bus ${outputBuses[0]} · ${insert?.name ?? synthDef}`,
              width,
              nodes: [],
            };
            lanes.push(lane);
          }
          const to = String(nodeId);
          const label =
            stage === 'vstReturn'
              ? `Direct / effet · ${insert?.name ?? synthDef}`
              : (insert?.name ?? SIGNAL_STAGE_LABELS[stage] ?? stage);
          lane.nodes.push({ id: to, stage, label, kind: stage === 'vst' ? 'vst3' : 'native', synthDef });
          for (const read of new Set([inputBus, dryBus])) {
            if (!Number.isInteger(read) || read < 0) continue;
            if (output && stage === 'base') {
              for (const { from, buses } of sends) {
                if (buses.includes(read)) connections.push({ from, to, busId: String(read) });
              }
            } else if (writers.has(read)) {
              connections.push({ from: writers.get(read), to, busId: String(read) });
            }
          }
          for (const written of outputBuses) writers.set(written, to);
          if (!output && stage === 'mix') sends.push({ from: to, buses: outputBuses });
        }
        groups.push({ id, label, groupId, lanes });
      }
      return { status: 'running', groups, connections };
    });
  }
}
