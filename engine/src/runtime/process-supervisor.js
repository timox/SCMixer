import { ApiError } from '../contract/errors.js';

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const busy = (message) => new ApiError('ENGINE_BUSY', 409, message);

/**
 * Cycle de vie des processus sclang et scsynth lancés par le moteur : inscription au registre
 * (`<dataDir>/processes.json`), reprise des orphelins d'un service précédent, surveillance de scsynth
 * et arrêt vérifié par l'identité du processus (PID et ligne de commande).
 */
export class ProcessSupervisor {
  #registry;
  #isAlive;
  #kill;

  constructor({ registry, isAlive, kill }) {
    this.#registry = registry;
    this.#isAlive = isAlive;
    this.#kill = kill;
  }

  get registry() {
    return this.#registry;
  }

  isAlive(pid) {
    return this.#isAlive(pid);
  }

  foreignScsynth() {
    return this.#registry.foreignScsynth();
  }

  /** Arrête les processus inscrits par un service disparu ; refuse si leur propriétaire vit encore. */
  async recoverOrphans() {
    const names = { sclang: 'sclang.exe', scsynth: 'scsynth.exe' };
    for (const entry of this.#registry.entries()) {
      if (!Object.hasOwn(names, entry.role)) continue;
      const live = (await this.#registry.listProcesses(names[entry.role])).find((p) => p.pid === entry.pid);
      if (live) {
        const command = live.command.replace(/^"([^"]+\.exe)"(?= |$)/i, '$1');
        if (
          !entry.ownerPid ||
          this.#isAlive(entry.ownerPid) ||
          (live.command !== entry.command && command !== entry.command)
        ) {
          throw busy(`Processus ${entry.role} PID ${entry.pid} déjà actif (service ${entry.ownerPid ?? 'inconnu'}).`);
        }
        this.#kill(entry.pid);
        const deadline = Date.now() + 3500;
        while (this.#isAlive(entry.pid)) {
          if (Date.now() >= deadline) throw busy(`PID ${entry.pid} toujours actif après arrêt.`);
          await sleep(50);
        }
      }
      this.#registry.remove(entry.pid);
    }
  }

  /** Ajoute `entry` à la liste du démarrage `procs` et au registre, avec le PID du service comme propriétaire. */
  register(procs, entry) {
    procs.push(entry);
    this.#registry.add({ ...entry, ownerPid: process.pid });
  }

  /** Retire les processus du registre une fois leur arrêt confirmé. */
  forget(procs) {
    for (const p of procs) this.#registry.remove(p.pid);
  }

  /**
   * Appelle `onDead` dès que `pid` disparaît tant que `active()` est vrai ; renvoie le minuteur
   * (à passer à `clearInterval`), ou null si la surveillance est désactivée (`intervalMs` nul).
   */
  watch(pid, intervalMs, active, onDead) {
    if (!intervalMs) return null;
    // V13 : surveillance périodique légitime. scsynth est lancé par sclang, pas par Node : il n'est pas
    // notre processus enfant et aucun événement de fin n'est disponible (seul sclang a son 'exit').
    const timer = setInterval(() => {
      if (active() && !this.#isAlive(pid)) onDead();
    }, intervalMs);
    timer.unref();
    return timer;
  }

  /** Attend la fin de scsynth (après s.quit), puis le termine si son identité est confirmée. */
  async terminate(entry) {
    const gone = async (ms) => {
      const deadline = Date.now() + ms;
      while (this.#isAlive(entry.pid)) {
        if (Date.now() >= deadline) return false;
        await sleep(100);
      }
      return true;
    };
    if (await gone(3500)) return;
    const live = (await this.#registry.listProcesses()).find((p) => p.pid === entry.pid);
    if (!live || live.command !== entry.command) {
      throw new Error(`L'identité du PID ${entry.pid} a changé ; arrêt refusé`);
    }
    this.#kill(entry.pid);
    if (!(await gone(3500))) throw new Error(`PID ${entry.pid} toujours actif après terminaison`);
  }
}
