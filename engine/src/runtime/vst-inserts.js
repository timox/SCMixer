import { randomInt } from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import { ApiError } from '../contract/errors.js';

const invalid = (message) => new ApiError('VALIDATION', 400, message);

export async function resolveVstModule(pluginPath, directory) {
  if (!path.isAbsolute(pluginPath) || /^[/\\]{2}/.test(pluginPath) || /[\x00-\x1f]/.test(pluginPath)
      || path.extname(pluginPath).toLowerCase() !== '.vst3') {
    throw invalid('Choisir un fichier ou un bundle .vst3 local.');
  }
  let root, module;
  try {
    [root, module] = await Promise.all([fs.realpath(directory), fs.realpath(pluginPath)]);
  } catch {
    throw new ApiError('NOT_FOUND', 404, 'Module VST3 ou dossier VST3 introuvable.');
  }
  const rel = path.relative(root, module);
  if (!rel || rel === '..' || rel.startsWith('..' + path.sep) || path.isAbsolute(rel)
      || path.extname(module).toLowerCase() !== '.vst3') {
    throw invalid('Le module doit se trouver dans le dossier VST3 autorisé.');
  }
  return module;
}

let nextGeneration = randomInt(1, 0x40000000);
export class VstInserts {
  constructor({ supervisor, scsynthPid, hostExecutable, run, changed, log, directory }) {
    this.records = new Map();
    this.recoveries = new Map();
    this.openCommands = new WeakSet();
    this.opening = new WeakSet();
    this.supervisor = supervisor;
    this.scsynthPid = scsynthPid;
    this.hostExecutable = hostExecutable;
    this.run = run;
    this.changed = changed;
    this.log = log;
    this.directory = directory;
    this.closed = false;
    this.supervisor.on('state', ({ instanceId: key, status, reason }) => {
      if (status !== 'failed') return;
      const [instanceId, generation] = key.split('/');
      this.crashed(instanceId, Number(generation), reason);
    });
  }

  list(sourceId) {
    return [...this.records.values()].filter(item => item.sourceId === sourceId).map(item => ({ ...item }));
  }

  publish(record, status, reason = null) {
    if (this.closed || this.records.get(record.instanceId) !== record) return;
    if (record.status === status && record.reason === reason) return;
    Object.assign(record, { status, reason });
    this.log(`VST3 ${record.name} · ${record.sourceId} · ${record.instanceId} : ${status}${reason ? ' — ' + reason : ''}`);
    this.changed();
  }

  get(sourceId, instanceId) {
    const record = this.records.get(instanceId);
    if (!record || record.sourceId !== sourceId) throw new ApiError('NOT_FOUND', 404, 'Instance VST3 inconnue.');
    return record;
  }

  async open(sourceId, instanceId, pluginPath) {
    const resolved = await resolveVstModule(pluginPath, this.directory);
    if (this.closed) throw new ApiError('ENGINE_NOT_RUNNING', 409, 'Session moteur terminée.');
    const previous = this.records.get(instanceId);
    if (previous) {
      if (previous.sourceId !== sourceId || previous.pluginPath !== resolved) {
        throw new ApiError('ENGINE_BUSY', 409, 'Cet identifiant désigne déjà une autre instance.');
      }
      return { created: false, record: { ...previous } };
    }
    const generation = nextGeneration++;
    const record = { sourceId, instanceId, pluginPath: resolved, name: path.basename(resolved, path.extname(resolved)),
      beforeStage: 'mix', generation, status: null, reason: null, directConfirmed: false };
    this.records.set(instanceId, record);
    this.opening.add(record);
    this.publish(record, 'opening');
    try {
      await this.attach(record);
      if (this.closed || !['opening', 'unresponsive'].includes(record.status)) throw new Error('Ouverture interrompue.');
      if (record.status === 'opening') this.publish(record, 'active');
      return { created: true, record: { ...record } };
    } catch (error) {
      if (['opening', 'unresponsive'].includes(record.status)) {
        this.publish(record, 'failed', error.message);
        this.recoverInBackground(record);
      }
      throw new ApiError('SC_COMMAND_FAILED', 502, `Ouverture VST3 : ${error.message}`);
    } finally {
      this.opening.delete(record);
    }
  }

  async attach(record) {
    const { sourceId, instanceId, generation, pluginPath } = record;
    const args = [sourceId, instanceId, pluginPath.replaceAll('\\', '/')].map(value => JSON.stringify(value)).join(',');
    await this.supervisor.open({
      instanceId: `${instanceId}/${generation}`, scsynthPid: this.scsynthPid, hostExecutable: this.hostExecutable,
      open: async () => {
        if (this.closed || !['opening', 'unresponsive'].includes(record.status)) throw new Error('Ouverture interrompue.');
        this.openCommands.add(record);
        const reply = await this.run(`~mxVstOpen.(${args})`);
        if (reply !== 'active') throw new Error('Insertion non confirmée par scsynth.');
      },
    });
  }

  crashed(instanceId, generation, reason) {
    const record = this.records.get(instanceId);
    if (!record || record.generation !== generation || ['ejected', 'failed'].includes(record.status)) return;
    this.publish(record, 'failed', reason || 'Le processus isolé du plug-in s’est arrêté.');
    this.recoverInBackground(record);
  }

  restoreDirect(record) {
    if (record.directConfirmed) return Promise.resolve();
    if (this.recoveries.has(record)) return this.recoveries.get(record);
    const { sourceId, instanceId } = record;
    const done = Promise.resolve().then(async () => {
      const reply = await this.run(`~mxVstRemove.(${JSON.stringify(sourceId)},${JSON.stringify(instanceId)})`);
      if (reply !== 'direct') throw new ApiError('SC_COMMAND_FAILED', 502, 'Chemin direct non confirmé par scsynth.');
      if (this.closed || this.records.get(instanceId) !== record) return;
      record.directConfirmed = true;
      this.log(`VST3 ${record.name} · ${sourceId} · ${instanceId} : chemin direct confirmé par scsynth.`);
      this.changed();
    }).finally(() => this.recoveries.delete(record));
    this.recoveries.set(record, done);
    return done;
  }

  recoverInBackground(record) {
    if (!this.openCommands.has(record) || this.closed) return;
    this.restoreDirect(record).catch(error => {
      if (!this.closed) this.log(`Chemin direct VST3 non confirmé pour ${record.instanceId} : ${error.message}`);
    });
  }

  async eject(sourceId, instanceId, generation) {
    const record = this.get(sourceId, instanceId);
    if (record.generation !== generation) throw new ApiError('ENGINE_BUSY', 409, 'Génération VST3 périmée.');
    if (record.status === 'ejected') return { ...record };
    try {
      await this.supervisor.eject(`${instanceId}/${generation}`);
    } catch (error) {
      this.log(`Éjection VST3 refusée pour ${instanceId} : ${error.message}`);
      throw new ApiError('SC_COMMAND_FAILED', 502, `Éjection VST3 : ${error.message}`);
    }
    this.publish(record, 'ejected', 'Éjection du processus confirmée.');
    this.recoverInBackground(record);
    return { ...record };
  }

  async remove(sourceId, instanceId) {
    const record = this.get(sourceId, instanceId);
    if (this.openCommands.has(record)) {
      await this.restoreDirect(record);
      const reply = await this.run(`~mxVstForget.(${JSON.stringify(sourceId)},${JSON.stringify(instanceId)})`);
      if (reply !== 'forgotten') throw new ApiError('SC_COMMAND_FAILED', 502, 'Retrait de la fiche VST3 non confirmé par sclang.');
    }
    await this.supervisor.close(`${instanceId}/${record.generation}`);
    this.records.delete(instanceId);
    this.log(`Insert VST3 retiré : ${record.name} · ${sourceId} · ${instanceId}`);
    this.changed();
  }

  async dispose() {
    this.closed = true;
    try {
      await Promise.all([...this.records.values()].map(async record => {
        if (record.status === 'ejected' || record.directConfirmed) return;
        try {
          await this.supervisor.eject(`${record.instanceId}/${record.generation}`);
        } catch (error) {
          this.log(`Arrêt de l’auxiliaire VST3 non confirmé pour ${record.instanceId} : ${error.message}`);
        }
      }));
    } finally {
      await this.supervisor.dispose();
      this.records.clear();
    }
  }

  markServerResponse(stale) {
    const candidates = [...this.records.values()].filter(({ status }) => ['opening', 'active', 'unresponsive'].includes(status));
    for (const record of candidates) {
      if (stale && record.status !== 'unresponsive') {
        this.publish(record, 'unresponsive', 'Le serveur audio ne répond plus. La cause du blocage reste inconnue.');
      } else if (!stale && record.status === 'unresponsive') {
        this.publish(record, this.opening.has(record) ? 'opening' : 'active');
      }
    }
    return candidates.length > 0;
  }
}
