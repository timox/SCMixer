import { execFile } from 'node:child_process';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { z } from 'zod';
import { ApiError } from '../contract/errors.js';
import { MAX_CHANNELS } from '../contract/schemas.js';
import { writeJsonAtomic } from '../session/atomic-file.js';

// Le nom est transmis à sclang puis à la ligne de commande Windows de scsynth.
const driverName = z
  .string()
  .min(1)
  .refine((name) => !/[%"\\\r\n]/.test(name) && !name.includes('__MX_') && name.toLowerCase() !== 'timoxvasio');
const preference = z.strictObject({ driver: driverName.nullable(), only: z.enum(['master', 'cue']).nullable() });
const invalid = (message) => new ApiError('VALIDATION', 400, message);
const unavailable = (message) => new ApiError('SC_COMMAND_FAILED', 502, message);
async function probe(action, name, signal) {
  const file =
    process.env.SCMIXER_ASIO_PROBE || fileURLToPath(new URL('../../../desktop/scmixer-asio.exe', import.meta.url));
  const { stdout } = await promisify(execFile)(file, [action, ...(name ? [name] : [])], { windowsHide: true, signal });
  const result = JSON.parse(stdout);
  if (result.error) throw unavailable(name + ' · ' + result.error);
  return result;
}

export class WindowsAudio extends EventEmitter {
  constructor(dir, run = probe, inspectionMs = 10_000) {
    super();
    this.file = path.join(dir, 'audio.json');
    this.execute = run;
    this.inspectionMs = inspectionMs;
    this.choice = fs.existsSync(this.file)
      ? preference.parse(JSON.parse(fs.readFileSync(this.file, 'utf8')))
      : { driver: null, only: null };
  }
  cancel() {
    this.pending?.abort();
  }
  async run(action, name) {
    if (this.pending) throw unavailable('Une sonde ASIO est encore active. Fermez le panneau ou arrêtez la sonde.');
    const pending = new AbortController();
    this.pending = pending;
    this.emit('probe');
    let timer;
    // Un pilote bloqué ne retient pas la transition du moteur. Seul l'utilisateur
    // peut arrêter son processus. Une réponse tardive ne valide jamais le choix.
    const task = Promise.resolve()
      .then(() => this.execute(action, name, pending.signal))
      .finally(() => {
        this.pending = null;
        this.emit('probe');
      });
    try {
      if (action === 'panel') return await task;
      const limit = new Promise((_, reject) => {
        timer = setTimeout(
          () =>
            reject(
              unavailable(
                'ASIO · ' +
                  (name || 'inventaire') +
                  ' sans réponse après ' +
                  this.inspectionMs / 1000 +
                  ' s. Vous pouvez arrêter la sonde et réessayer.',
              ),
            ),
          this.inspectionMs,
        );
      });
      return await Promise.race([task, limit]);
    } catch (error) {
      if (pending.signal.aborted) throw unavailable('Sonde ASIO annulée.');
      if (error instanceof ApiError) throw error;
      throw unavailable('Sonde ASIO · ' + error.message);
    } finally {
      clearTimeout(timer);
    }
  }
  async list() {
    return (await this.run('list')).drivers.filter((n) => driverName.safeParse(n).success);
  }
  async inspect(name, panel = false) {
    if (!driverName.safeParse(name).success || !(await this.list()).includes(name))
      throw invalid('Pilote ASIO non disponible : ' + name);
    const info = await this.run(panel ? 'panel' : 'inspect', name);
    const { inputs, outputs, sampleRate, bufferFrames } = info;
    if (
      ![inputs, outputs, sampleRate, bufferFrames].every(Number.isInteger) ||
      inputs < 0 ||
      outputs < 2 ||
      sampleRate < 8000 ||
      sampleRate > 384000 ||
      bufferFrames <= 0
    )
      throw unavailable(name + ' · capacités ASIO incompatibles : ' + JSON.stringify(info));
    return info;
  }
  async select(choice) {
    if (!preference.safeParse(choice).success) throw invalid('Choix ASIO invalide.');
    const info = choice.driver ? await this.inspect(choice.driver) : null;
    if ((info !== null && info.outputs < 4) !== Boolean(choice.only))
      throw invalid(
        'Avec une seule paire, sélectionnez Master seul ou Cue seul. Sinon utilisez le routage de la session.',
      );
    writeJsonAtomic(this.file, choice);
    this.choice = choice;
    this.info = info;
  }
  get backend() {
    return 'asio';
  }
  get apiUrl() {
    return '';
  }
  get outputChannels() {
    return this.info ? Math.min(8, this.info.outputs - (this.info.outputs % 2)) : undefined;
  }
  get inputs() {
    return this.info ? Math.min(MAX_CHANNELS, this.info.inputs) : null;
  }
  cachedInputDevice() {
    return { inputChannelCount: this.inputs, pairAlignment: 'any', applicationByChannel: {} };
  }
  validate(session) {
    if (!this.info) return;
    for (const source of session.sources)
      for (const input of source.inputs ?? [])
        if (input.first + input.width - 1 > this.inputs)
          throw invalid(
            source.name +
              ' · entrée ' +
              (input.first + input.width - 1) +
              ' indisponible sur ' +
              this.choice.driver +
              ' (' +
              this.inputs +
              ' entrées).',
          );
    for (const lane of session.lanes.filter((l) => l.kind === 'output'))
      for (const [index, d] of lane.destinations.entries()) {
        if (this.choice.only && index === 0) continue;
        if (this.choice.only || d.firstChannel + 1 > this.outputChannels)
          throw invalid(
            lane.outputId +
              ' · destination ' +
              d.firstChannel +
              '–' +
              (d.firstChannel + 1) +
              ' incompatible avec les sorties ASIO. Vérifiez le routage.',
          );
      }
  }
  async prepare() {
    const { driver, only } = this.choice;
    this.info = await this.inspect(driver);
    if (this.info.outputs < 4 !== Boolean(only))
      throw invalid('La capacité du pilote a changé. Reconfigurez les sorties ASIO.');
    const { sampleRate, bufferFrames } = this.info;
    return {
      audioClock: { sampleRate, bufferFrames },
      info: {
        apiUrl: '',
        apiVersion: null,
        hostPid: null,
        launchedByEngine: false,
        physicalDriverId: null,
        state: null,
      },
    };
  }
}
