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
const onlyBus = z.enum(['master', 'cue']).nullable();
export const windowsAudioChoice = z.union([
  z.strictObject({ driver: driverName.nullable(), only: onlyBus }),
  z.strictObject({
    backend: z.literal('wasapi'),
    input: z.string().min(1),
    output: z.string().min(1),
    mode: z.enum(['shared', 'exclusive']),
    only: onlyBus,
  }),
]);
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
      ? windowsAudioChoice.parse(JSON.parse(fs.readFileSync(this.file, 'utf8')))
      : { driver: null, only: null };
  }
  cancel() {
    this.pending?.abort();
  }
  async run(action, name) {
    if (this.pending)
      throw unavailable('Une sonde audio Windows est encore active. Fermez le panneau ou arrêtez la sonde.');
    const pending = new AbortController();
    this.pending = pending;
    this.emit('probe');
    // Le signal cible uniquement le processus enfant scmixer-asio de cette commande.
    let expired = false;
    const backend = action === 'wasapi-list' ? 'WASAPI' : 'ASIO';
    const timer =
      action === 'panel'
        ? null
        : setTimeout(() => {
            expired = true;
            pending.abort();
          }, this.inspectionMs);
    try {
      return await this.execute(action, name, pending.signal);
    } catch (error) {
      if (expired)
        throw unavailable(
          backend +
            ' · ' +
            (name || 'inventaire') +
            ' sans réponse après ' +
            this.inspectionMs / 1000 +
            ' s. Sonde arrêtée. Réessayez ou choisissez un autre pilote.',
        );
      if (pending.signal.aborted) throw unavailable('Sonde audio Windows annulée.');
      if (error instanceof ApiError) throw error;
      throw unavailable('Sonde ' + backend + ' · ' + error.message);
    } finally {
      clearTimeout(timer);
      this.pending = null;
      this.emit('probe');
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
  async listWasapi() {
    return this.run('wasapi-list');
  }
  async inspectWasapi(choice) {
    if (choice.mode !== 'shared')
      throw invalid('WASAPI exclusif indisponible avec le scsynth fourni. Choisissez explicitement le mode partagé.');
    const endpoints = await this.listWasapi();
    const input = endpoints.inputs?.find((item) => item.id === choice.input);
    const output = endpoints.outputs?.find((item) => item.id === choice.output);
    if (!input || !output) throw invalid('WASAPI · Entrée ou sortie indisponible. Relisez les périphériques.');
    if (!input.interface || input.interface !== output.interface)
      throw invalid('WASAPI · L’entrée et la sortie doivent appartenir à la même interface.');
    for (const [endpoint, available] of [
      [input, endpoints.inputs],
      [output, endpoints.outputs],
    ]) {
      if (
        !driverName.safeParse(endpoint.name).success ||
        available.filter((other) => other.name.includes(endpoint.name)).length !== 1
      )
        throw invalid('WASAPI · Nom de périphérique ambigu ou incompatible avec scsynth : ' + endpoint.name);
    }
    if (
      !Number.isInteger(input.channels) ||
      input.channels < 1 ||
      !Number.isInteger(output.channels) ||
      output.channels < 2 ||
      !Number.isInteger(output.sampleRate) ||
      output.sampleRate < 8000 ||
      output.sampleRate > 384000
    )
      throw invalid('WASAPI · Format ou canaux de l’interface incompatibles.');
    if (input.sampleRate !== output.sampleRate)
      throw invalid('WASAPI · Réglez les formats partagés d’entrée et de sortie à la même fréquence dans Windows.');
    return {
      inputs: input.channels,
      outputs: output.channels,
      sampleRate: output.sampleRate,
      bufferFrames: 0,
      inputName: 'Windows WASAPI : ' + input.name,
      outputName: 'Windows WASAPI : ' + output.name,
    };
  }
  async select(choice) {
    if (!windowsAudioChoice.safeParse(choice).success) throw invalid('Choix audio Windows invalide.');
    const info =
      choice.backend === 'wasapi'
        ? await this.inspectWasapi(choice)
        : choice.driver
          ? await this.inspect(choice.driver)
          : null;
    if ((info !== null && info.outputs < 4) !== Boolean(choice.only))
      throw invalid(
        'Avec une seule paire, sélectionnez Master seul ou Cue seul. Sinon utilisez le routage de la session.',
      );
    writeJsonAtomic(this.file, choice);
    this.choice = choice;
    this.info = info;
  }
  get backend() {
    return this.choice.backend ?? 'asio';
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
              (this.choice.driver ?? this.info.inputName) +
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
              ' incompatible avec les sorties du pilote. Vérifiez le routage.',
          );
      }
  }
  async prepare() {
    const { driver, only } = this.choice;
    this.info = this.backend === 'wasapi' ? await this.inspectWasapi(this.choice) : await this.inspect(driver);
    if (this.info.outputs < 4 !== Boolean(only))
      throw invalid('La capacité du pilote a changé. Reconfigurez les sorties.');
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
