import fs from 'node:fs';
import path from 'node:path';

/** Nombre de lignes conservées par le journal du moteur (GET /api/engine/log). */
export const JOURNAL_CAPACITY = 5000;

/**
 * Journal du moteur, lu par GET /api/engine/log et diffusé ligne par ligne via `onLine` : une entrée par ligne
 * de sortie de sclang (et de scsynth, dont sclang relaie la sortie), plus les repères du service
 * (démarrage, arrêt, échec). Les JOURNAL_CAPACITY dernières lignes sont conservées pour la durée du service.
 * Chaque démarrage ouvre en plus un bloc horodaté dans `logFile` (`<dataDir>/logs/sclang.log`).
 */
export class EngineJournal {
  #lines = [];
  #seq = 0;
  #logFile;
  #onLine;

  constructor({ logFile = null, onLine = () => {} } = {}) {
    this.#logFile = logFile;
    this.#onLine = onLine;
  }

  append(stream, text) {
    for (const raw of String(text).split(/\r?\n/)) {
      if (raw === '') continue;
      this.#seq += 1;
      const line = { seq: this.#seq, time: new Date().toISOString(), stream, text: raw };
      this.#lines.push(line);
      if (this.#lines.length > JOURNAL_CAPACITY) this.#lines.shift();
      this.#onLine(line);
    }
  }

  /** Lignes de numéro strictement supérieur à `after` (toutes si 0), dans l'ordre. */
  read(after = 0) {
    return { lines: this.#lines.filter((l) => l.seq > after).map((l) => ({ ...l })), lastSeq: this.#seq };
  }

  /** Ouvre un nouveau bloc horodaté du fichier et renvoie l'écriveur de sortie sclang (fichier et journal). */
  openRun() {
    let failure;
    const write = (text) => {
      if (!this.#logFile) return;
      try {
        fs.appendFileSync(this.#logFile, text);
      } catch (error) {
        const cause = error.code || error.message;
        if (failure !== cause)
          this.append(
            'stderr',
            'Journal disque indisponible · ' + error.message + ' · consultation en mémoire uniquement',
          );
        failure = cause;
        return;
      }
      if (failure) this.append('service', 'Journal disque · reprise de l’écriture');
      failure = null;
    };
    if (this.#logFile) {
      try {
        fs.mkdirSync(path.dirname(this.#logFile), { recursive: true });
      } catch {
        /* La tentative d’écriture signalera le fichier inaccessible. */
      }
    }
    write(`\n===== ${new Date().toISOString()} démarrage du moteur =====\n`);
    const line = (text) => String(text).replace(/\n?$/, '\n');
    return (stream, text) => {
      write(stream === 'stdout' ? line(text) : `[${stream}] ${line(text)}`);
      this.append(stream, text);
    };
  }
}
