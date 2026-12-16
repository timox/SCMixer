import { EventEmitter } from 'node:events';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { spawn as defaultSpawn } from 'node:child_process';
import { ApiError } from '../contract/errors.js';
import { SAMPLE_FORMAT_BYTES } from './recorder.js';
import { RENDER_LIMITS } from '../contract/render-limits.js';

const CHANNELS = 2;
const HEADER_BYTES = 44;
const failed = /FAILURE IN SERVER|exception in GraphDef|NRT synthesis failed|ERROR:|UGen .*not (installed|defined)/i;
const ACTIVE = new Set(['preparing', 'rendering']);

const pad = (n) => String(n).padStart(2, '0');
const fwd = (p) => p.replaceAll('\\', '/');

/** AAAA-MM-JJ_HH-MM-SS_rendu-master.wav, en heure locale. */
export function renderFileName(date) {
  return (
    `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}_` +
    `${pad(date.getHours())}-${pad(date.getMinutes())}-${pad(date.getSeconds())}_rendu-master.wav`
  );
}

/** Code sclang qui écrit la partition du rendu (engine/sc/master-render.scd). */
export function masterRenderCode(scDir, score, durationSeconds, tailSeconds) {
  const script = JSON.stringify(fwd(path.join(scDir, 'master-render.scd')));
  const duration = durationSeconds == null ? 'nil' : String(durationSeconds);
  return `${script}.load.value(${JSON.stringify(fwd(score))}, ${duration}, ${tailSeconds})`;
}

/** Décode "ok|secondes|bus|premierBusPrivé|tampons|fils|mémoire|nœuds|bloc|fréquence". */
export function parseRenderReply(text) {
  const parts = String(text).split('|');
  const numbers = parts.slice(1).map(Number);
  if (parts[0] !== 'ok' || numbers.length !== 9 || numbers.some((n) => !Number.isFinite(n)))
    throw new ApiError('SC_COMMAND_FAILED', 502, `Réponse inattendue de sclang (rendu) : ${text}`);
  const [seconds, buses, firstPrivateBus, buffers, wires, memory, nodes, blockSize, sampleRate] = numbers;
  return { seconds, buses, firstPrivateBus, buffers, wires, memory, nodes, blockSize, sampleRate };
}

/** Arguments de scsynth -N : bus et tampons identiques au direct, 2 sorties (Master), entrées muettes. */
export function nrtArguments(plan, score, output, sampleFormat) {
  return [
    '-i',
    String(plan.firstPrivateBus - CHANNELS),
    '-o',
    String(CHANNELS),
    '-a',
    String(plan.buses),
    '-b',
    String(plan.buffers),
    '-w',
    String(plan.wires),
    '-m',
    String(plan.memory),
    '-n',
    String(plan.nodes),
    '-z',
    String(plan.blockSize),
    '-D',
    '0',
    '-N',
    score,
    '_',
    output,
    String(plan.sampleRate),
    'WAV',
    sampleFormat,
  ];
}

/**
 * Rendu hors ligne du Master : la partition est écrite par sclang (copie du graphe joué), puis calculée par
 * scsynth -N vers un fichier WAV du dossier des enregistrements. Un seul rendu à la fois ; pendant le calcul,
 * l'API refuse toute modification (`active()`). État publié par GET /api/render et l'événement renderChanged.
 */
export class MasterRenderer extends EventEmitter {
  #build;
  #dir;
  #executable;
  #spawn;
  #clock;
  #tickMs;
  #state = 'idle';
  #file = null;
  #sampleFormat = null;
  #seconds = null;
  #renderedSeconds = 0;
  #error = null;
  #job = null;

  constructor({ build, dir, executable, spawn = defaultSpawn, clock = () => new Date(), tickMs = 250 }) {
    super();
    this.#build = build;
    this.#dir = dir;
    this.#executable = executable;
    this.#spawn = spawn;
    this.#clock = clock;
    this.#tickMs = tickMs;
  }

  active() {
    return ACTIVE.has(this.#state);
  }

  state() {
    return {
      state: this.#state,
      file: this.#file,
      sampleFormat: this.#sampleFormat,
      seconds: this.#seconds,
      renderedSeconds: this.#renderedSeconds,
      progress: this.#seconds ? Math.min(1, this.#renderedSeconds / this.#seconds) : 0,
      error: this.#error,
      limits: RENDER_LIMITS,
    };
  }

  #set(state, fields = {}) {
    this.#state = state;
    if ('file' in fields) this.#file = fields.file;
    if ('seconds' in fields) this.#seconds = fields.seconds;
    if ('renderedSeconds' in fields) this.#renderedSeconds = fields.renderedSeconds;
    if ('error' in fields) this.#error = fields.error;
    this.emit('changed', this.state());
  }

  /** Lance le rendu et répond dès que le calcul a commencé ; la fin arrive par renderChanged. */
  async start({ sampleFormat, tailSeconds, durationSeconds = null }) {
    if (this.active()) throw new ApiError('RENDER_ACTIVE', 409, 'Un rendu hors ligne est déjà en cours.');
    if (!this.#dir) throw new ApiError('RECORDING_OPEN_FAILED', 502, 'Aucun dossier d’enregistrement configuré.');
    const job = { cancelled: false, child: null, timer: null, dir: null };
    this.#job = job;
    this.#sampleFormat = sampleFormat;
    this.#set('preparing', { file: null, seconds: null, renderedSeconds: 0, error: null });
    let plan, score, output, part;
    try {
      job.dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-render-'));
      score = path.join(job.dir, 'master.osc');
      plan = parseRenderReply(await this.#build(score, durationSeconds, tailSeconds));
      if (job.cancelled) throw new ApiError('RENDER_CANCELLED', 409, 'Rendu annulé.');
      await fs.mkdir(this.#dir, { recursive: true });
      output = path.join(this.#dir, renderFileName(this.#clock()));
      part = output + '.part';
    } catch (error) {
      await this.#finish(job, error);
      throw error;
    }
    this.#set('rendering', { file: output, seconds: plan.seconds });
    const child = this.#spawn(this.#executable, nrtArguments(plan, score, part, sampleFormat), {
      windowsHide: true,
    });
    job.child = child;
    let log = '';
    const collect = (chunk) => {
      log = (log + chunk).slice(-8000);
    };
    child.stdout?.on('data', collect);
    child.stderr?.on('data', collect);
    const frameBytes = CHANNELS * SAMPLE_FORMAT_BYTES[sampleFormat];
    job.timer = setInterval(() => {
      fs.stat(part).then(
        (s) => {
          if (job !== this.#job || this.#state !== 'rendering') return;
          const seconds = Math.max(0, (s.size - HEADER_BYTES) / frameBytes / plan.sampleRate);
          // La fin n'est annoncée qu'à la sortie de scsynth.
          this.#set('rendering', { renderedSeconds: Math.min(seconds, plan.seconds * 0.99) });
        },
        () => {},
      );
    }, this.#tickMs);
    child.once('error', (error) => this.#finish(job, error, part));
    child.once('exit', (code) => {
      const error =
        code === 0 && !failed.test(log)
          ? null
          : new Error(`scsynth -N a échoué (code ${code}) : ${log.trim().split('\n').slice(-3).join(' ')}`);
      this.#finish(job, error, part, output);
    });
    return this.state();
  }

  async #finish(job, error, part, output) {
    if (job !== this.#job) return;
    this.#job = null;
    clearInterval(job.timer);
    let failure = error;
    if (!failure && !job.cancelled && part) {
      try {
        await fs.rename(part, output);
      } catch (e) {
        failure = e;
      }
    }
    if (part && (failure || job.cancelled)) await fs.rm(part, { force: true }).catch(() => {});
    if (job.dir) await fs.rm(job.dir, { recursive: true, force: true }).catch(() => {});
    if (job.cancelled) this.#set('cancelled', { file: null, error: null });
    else if (failure) this.#set('failed', { file: null, error: failure.message });
    else this.#set('done', { renderedSeconds: this.#seconds });
  }

  /** Annule le rendu en cours : le fichier partiel est supprimé. */
  cancel() {
    const job = this.#job;
    if (!job) throw new ApiError('RENDER_STATE', 409, "Aucun rendu hors ligne n'est en cours.");
    job.cancelled = true;
    if (job.child) job.child.kill();
    return this.state();
  }

  /** Arrêt du service : le calcul en cours est interrompu. */
  dispose() {
    if (this.#job) this.cancel();
  }
}
