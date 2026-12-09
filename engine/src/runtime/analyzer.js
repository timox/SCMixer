import { EventEmitter } from 'node:events';
import { ANALYZER_BANDS_HZ, ANALYZER_RATE_HZ } from '../contract/analyzer.js';
import { ANALYZER_STOP_CODE, analyzerStartCode } from '../sc/commands.js';
import { ApiError, codes } from '../contract/errors.js';

export class Analyzer extends EventEmitter {
  #run;
  #running = false;
  #jobs = Promise.resolve();
  constructor({ run }) {
    super();
    this.#run = run;
  }
  state() {
    return { state: this.#running ? 'running' : 'stopped', bandsHz: [...ANALYZER_BANDS_HZ], rateHz: ANALYZER_RATE_HZ };
  }
  #set(running) {
    this.#running = running;
    const state = this.state();
    this.emit('changed', state);
    return state;
  }
  start() {
    return this.#queue(true);
  }
  stop() {
    return this.#queue(false);
  }
  #queue(start) {
    const job = this.#jobs.then(async () => {
      if (this.#running === start)
        throw new ApiError('ANALYZER_STATE', codes.ANALYZER_STATE, `Analyseur déjà ${start ? 'actif' : 'arrêté'}.`);
      const reply = await this.#run(start ? analyzerStartCode(ANALYZER_BANDS_HZ) : ANALYZER_STOP_CODE);
      if (reply !== (start ? 'running' : 'stopped')) {
        if (String(reply).startsWith('refused|'))
          throw new ApiError('ANALYZER_STATE', codes.ANALYZER_STATE, `Commande d’analyseur refusée : ${reply}`);
        throw new ApiError(
          'SC_COMMAND_FAILED',
          codes.SC_COMMAND_FAILED,
          `Réponse inattendue de l'analyseur : ${reply}`,
        );
      }
      return this.#set(start);
    });
    this.#jobs = job.catch(() => {});
    return job;
  }
  engineStopped() {
    if (this.#running) this.#set(false);
  }
}
