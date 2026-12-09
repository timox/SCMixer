import { spawn } from 'node:child_process';
import { EventEmitter } from 'node:events';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';

const monitorScript = fileURLToPath(new URL('./vst-host-handle.ps1', import.meta.url));

function windowsObserver({ scsynthPid, hostExecutable }, failed) {
  if (!Number.isSafeInteger(scsynthPid) || scsynthPid <= 0 || !path.isAbsolute(hostExecutable)) {
    throw new Error('PID scsynth ou chemin de l’auxiliaire VST invalide.');
  }
  const exe = path.join(process.env.SystemRoot || 'C:\\Windows', 'System32/WindowsPowerShell/v1.0/powershell.exe');
  const child = spawn(
    exe,
    [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      monitorScript,
      '-ServerPid',
      String(scsynthPid),
      '-HostExecutable',
      path.normalize(hostExecutable),
    ],
    { windowsHide: true },
  );
  const ready = Promise.withResolvers(),
    requests = new Map(),
    closed = Promise.withResolvers();
  let nextId = 0,
    ended = false,
    deliberate = false,
    stderr = '';
  child.stderr.setEncoding('utf8');
  child.stderr.on('data', (data) => {
    stderr = (stderr + data).slice(-2000);
  });
  function end(reason) {
    if (ended) return;
    ended = true;
    const error = new Error(reason);
    ready.reject(error);
    for (const waiter of requests.values()) waiter.reject(error);
    requests.clear();
    if (!deliberate) failed(reason);
  }
  child.once('error', (error) => end(error.message));
  child.stdin.on('error', (error) => end(error.message));
  child.once('close', () => {
    end(stderr.trim() || 'Observateur VST arrêté.');
    closed.resolve();
  });
  createInterface({ input: child.stdout }).on('line', (line) => {
    let reply;
    try {
      reply = JSON.parse(line);
    } catch {
      end('Réponse de l’observateur VST illisible.');
      child.stdin.end();
      return;
    }
    if (reply.event === 'ready') {
      ready.resolve();
      return;
    }
    if (reply.event) {
      end(reply.reason || 'Le processus isolé du plug-in est arrêté.');
      return;
    }
    const waiter = requests.get(reply.id);
    if (!waiter) return;
    requests.delete(reply.id);
    if (reply.ok) {
      if (waiter.command !== 'claim') deliberate = true;
      waiter.resolve(reply.pid);
    } else waiter.reject(new Error(reply.reason));
  });
  return {
    ready: ready.promise,
    command(command) {
      if (ended) return Promise.reject(new Error('Observateur VST arrêté.'));
      const id = ++nextId,
        waiter = Promise.withResolvers();
      requests.set(id, { ...waiter, command });
      child.stdin.write(JSON.stringify({ id, command }) + '\n');
      return waiter.promise;
    },
    async release() {
      deliberate = true;
      child.stdin.end();
      await closed.promise;
    },
  };
}

/** L'identité correspond à une seule ouverture dans le scsynth détenu par SCMixer. */
export class VstHostSupervisor extends EventEmitter {
  #entries = new Map();
  #queue = Promise.resolve();
  #stopped = false;
  constructor({ observer = windowsObserver } = {}) {
    super();
    this.observer = observer;
  }

  #state(entry, status, reason) {
    entry.status = status;
    const state = { instanceId: entry.instanceId, status, pid: entry.pid ?? null, ...(reason ? { reason } : {}) };
    this.emit('state', state);
    return state;
  }

  open({ instanceId, scsynthPid, hostExecutable, open }) {
    if (this.#stopped || this.#entries.has(instanceId)) return Promise.reject(new Error('Instance indisponible.'));
    const entry = { instanceId, status: 'opening' };
    this.#entries.set(instanceId, entry);
    const task = this.#queue.then(async () => {
      if (entry.status !== 'opening' || this.#stopped) throw new Error('Ouverture annulée.');
      try {
        entry.watcher = this.observer({ scsynthPid, hostExecutable }, (reason) => {
          if (this.#entries.get(instanceId) === entry && !['failed', 'closed', 'ejected'].includes(entry.status)) {
            this.#state(entry, 'failed', reason);
          }
        });
        await entry.watcher.ready;
        if (entry.status !== 'opening') throw new Error('Ouverture annulée.');
        await open();
        if (entry.status !== 'opening') throw new Error('Ouverture interrompue.');
        entry.pid = await entry.watcher.command('claim');
        if (entry.status !== 'opening') throw new Error('Ouverture interrompue.');
        return this.#state(entry, 'active');
      } catch (error) {
        if (entry.status === 'opening') this.#state(entry, 'failed', error.message);
        // Le callback SC annule son candidat en cas d'échec. Ne jamais tuer un auxiliaire ambigu.
        await entry.watcher?.release();
        throw error;
      }
    });
    this.#queue = task.catch(() => {});
    return task;
  }

  async eject(instanceId) {
    const entry = this.#entries.get(instanceId);
    if (!entry?.watcher) throw new Error('Aucun auxiliaire identifié pour cette instance.');
    if (entry.status === 'ejected') return { instanceId, status: 'ejected', pid: entry.pid };
    await entry.watcher.ready;
    entry.pid = await entry.watcher.command('eject');
    return this.#state(entry, 'ejected');
  }

  async close(instanceId) {
    const entry = this.#entries.get(instanceId);
    if (!entry) return;
    entry.status = 'closed';
    this.#entries.delete(instanceId);
    await entry.watcher?.release();
  }

  async dispose() {
    this.#stopped = true;
    await Promise.all([...this.#entries.keys()].map((id) => this.close(id)));
  }
}
