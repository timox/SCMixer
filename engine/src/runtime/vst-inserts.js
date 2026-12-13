import { randomInt } from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import os from 'node:os';
import { ApiError } from '../contract/errors.js';

const invalid = (message) => new ApiError('VALIDATION', 400, message);

let nextGeneration = randomInt(1, 0x40000000);
// « VST3_LAYOUT : largeur demandée 4, entrées [2], sorties [2] » (vst-host.scd) → disposition.
export function parseVstLayout(message) {
  const m = /largeur demand\S+ (\d+), entr\S+ \[([\d, ]*)\], sorties \[([\d, ]*)\]/.exec(message);
  if (!m) return null;
  const list = (text) =>
    text
      .split(',')
      .map((v) => v.trim())
      .filter(Boolean)
      .map(Number)
      .filter(Number.isInteger);
  return { width: Number(m[1]), inputs: list(m[2]), outputs: list(m[3]) };
}
// L'effet traite les canaux first..first+n-1 de la source (n = son bus principal, entrées = sorties).
export function vstLayoutFits(layout, width, first = 1) {
  const n = layout.inputs[0];
  return Number.isInteger(n) && n > 0 && layout.outputs[0] === n && first - 1 + n <= width;
}
export function vstLayoutProblem(name, layout, width) {
  const io = (list) => (list.length ? list.join(' + ') : 'aucune');
  return `${name} : entrées ${io(layout.inputs)}, sorties ${io(layout.outputs)} canaux ; cette source en a ${width}. Choisissez des canaux de la source dans sa largeur, ou un autre effet.`;
}

export class VstInserts {
  constructor({ supervisor, scsynthPid, hostExecutable, run, changed, log, catalog }) {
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
    this.catalog = catalog;
    this.closed = false;
    this.supervisor.on('state', ({ instanceId: key, status, reason }) => {
      if (status !== 'failed') return;
      const [instanceId, generation] = key.split('/');
      this.crashed(instanceId, Number(generation), reason);
    });
  }

  list(sourceId) {
    return [...this.records.values()].filter((item) => item.sourceId === sourceId).map((item) => ({ ...item }));
  }

  publish(record, status, reason = null) {
    if (this.closed || this.records.get(record.instanceId) !== record) return;
    if (record.status === status && record.reason === reason) return;
    Object.assign(record, { status, reason });
    this.log(
      `VST3 ${record.name} · ${record.sourceId} · ${record.instanceId} : ${status}${reason ? ' — ' + reason : ''}`,
    );
    this.changed(record.sourceId);
  }

  get(sourceId, instanceId) {
    const record = this.records.get(instanceId);
    if (!record || record.sourceId !== sourceId) throw new ApiError('NOT_FOUND', 404, 'Instance VST3 inconnue.');
    return record;
  }

  unavailable(sourceId, step, error) {
    if (this.records.has(step.id)) return;
    const record = {
      sourceId,
      instanceId: step.id,
      pluginPath: step.plugin.path,
      name: step.plugin.name,
      classId: step.plugin.classId,
      generation: nextGeneration++,
      beforeStage: 'mix',
      directConfirmed: true,
      bypass: step.bypass,
    };
    this.records.set(step.id, record);
    this.publish(record, error.code === 'NOT_FOUND' ? 'missing' : 'failed', error.message);
  }

  /** Refus avant toute ouverture quand la disposition de l'effet est connue et ne convient pas. */
  async checkLayout(pluginPath, width, first = 1) {
    const effect = await this.catalog.describe(pluginPath);
    const layout = this.catalog.layoutOf?.(effect.path);
    if (layout && !vstLayoutFits(layout, width, first))
      throw new ApiError('VST3_LAYOUT', 409, vstLayoutProblem(effect.name, layout, width));
  }

  async open(sourceId, instanceId, pluginPath, saved, anchor, replaceMissing = false, firstChannel = 1) {
    const revision = this.catalog.policySignal;
    const effect = await this.catalog.describe(pluginPath);
    const sameClass = saved?.plugin.classId === effect.cid;
    if (saved && !sameClass && !replaceMissing)
      throw new ApiError('NOT_FOUND', 404, 'La classe VST3 enregistrée est absente de ce module.');
    const resolved = effect.path;
    if (this.closed) throw new ApiError('ENGINE_NOT_RUNNING', 409, 'Session moteur terminée.');
    const previous = this.records.get(instanceId);
    if (previous) {
      if (previous.sourceId !== sourceId || previous.pluginPath !== resolved) {
        throw new ApiError('ENGINE_BUSY', 409, 'Cet identifiant désigne déjà une autre instance.');
      }
      return { created: false, record: { ...previous } };
    }
    const generation = nextGeneration++;
    const record = {
      sourceId,
      instanceId,
      pluginPath: resolved,
      name: effect.name,
      classId: effect.cid,
      bypass: saved?.bypass ?? false,
      beforeStage: 'mix',
      generation,
      status: null,
      reason: null,
      directConfirmed: false,
      firstChannel,
      pluginWidth: this.catalog.layoutOf?.(resolved)?.inputs[0],
    };
    this.records.set(instanceId, record);
    this.opening.add(record);
    this.publish(record, 'opening');
    try {
      try {
        await this.attach(record, revision, sameClass ? saved.plugin : undefined, anchor);
      } catch (error) {
        // Effet plus étroit que la source : disposition apprise, puis réouverture sur les canaux choisis.
        const layout = error.message.includes('VST3_LAYOUT') ? parseVstLayout(error.message) : null;
        if (!layout || record.pluginWidth !== undefined) throw error;
        const { width, ...io } = layout;
        this.catalog.learnLayout?.(resolved, io);
        if (!vstLayoutFits(io, width, firstChannel) || record.status !== 'opening') throw error;
        record.pluginWidth = io.inputs[0];
        record.generation = nextGeneration++;
        await this.attach(record, revision, sameClass ? saved.plugin : undefined, anchor);
      }
      if (this.closed || !['opening', 'unresponsive'].includes(record.status))
        throw new Error('Ouverture interrompue.');
      if (record.status === 'opening') this.publish(record, 'active');
      return { created: true, record: { ...record } };
    } catch (error) {
      if (['opening', 'unresponsive'].includes(record.status)) {
        this.publish(record, 'failed', error.message);
        this.recoverInBackground(record);
      }
      if (error.message.includes('VST3_LAYOUT')) {
        const layout = parseVstLayout(error.message);
        if (!layout) throw new ApiError('VST3_LAYOUT', 409, error.message);
        const { width, ...io } = layout;
        this.catalog.learnLayout?.(resolved, io);
        throw new ApiError('VST3_LAYOUT', 409, vstLayoutProblem(effect.name, io, width));
      }
      throw new ApiError('SC_COMMAND_FAILED', 502, `Ouverture VST3 : ${error.message}`);
    } finally {
      this.opening.delete(record);
    }
  }

  async attach(record, revision, program, anchor) {
    const { sourceId, instanceId, generation, pluginPath } = record;
    const args = [sourceId, instanceId, pluginPath.replaceAll('\\', '/')]
      .map((value) => JSON.stringify(value))
      .join(',');
    await this.supervisor.open({
      instanceId: `${instanceId}/${generation}`,
      scsynthPid: this.scsynthPid,
      hostExecutable: this.hostExecutable,
      open: async () => {
        if (this.closed || !['opening', 'unresponsive'].includes(record.status))
          throw new Error('Ouverture interrompue.');
        if (revision.aborted) await this.catalog.resolve(pluginPath);
        this.openCommands.add(record);
        const run = (file) =>
          this.run(
            `~mxVstOpen.(${args},${file ? JSON.stringify(file) : 'nil'},${record.bypass},${anchor ? JSON.stringify(anchor) : 'nil'},${(record.firstChannel ?? 1) - 1},${record.pluginWidth ?? 'nil'})`,
          );
        const reply =
          program?.state === undefined
            ? await run()
            : await this.programFile(async (file) => {
                await fs.writeFile(file, Buffer.from(program.state, 'base64'));
                if (program.parameters)
                  await fs.writeFile(file + '.params', program.parameters.map((value) => value + '\n').join(''));
                return run(file);
              });
        if (reply !== 'active') throw new Error('Insertion non confirmée par scsynth.');
      },
    });
  }

  async programFile(action) {
    const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-state-'));
    try {
      return await action(path.join(dir, 'state.vstpreset').replaceAll('\\', '/'));
    } finally {
      await fs.rm(dir, { recursive: true, force: true });
    }
  }

  async saveProgram(source, id, generation) {
    this.active(source, id, generation);
    return this.programFile(async (file) => {
      const args = [source, id, file].map((v) => JSON.stringify(v)).join(',');
      if ((await this.run(`~mxVstSave.(${args})`)) !== 'ok')
        throw new ApiError('SC_COMMAND_FAILED', 502, 'Enregistrement de l’état VST3 non confirmé.');
      this.active(source, id, generation);
      const state = (await fs.readFile(file)).toString('base64');
      const values = (await fs.readFile(file + '.params', 'utf8')).trim();
      const parameters = values ? values.split(/\r?\n/).map(Number) : [];
      if (parameters.some((value) => !Number.isFinite(value) || value < 0 || value > 1))
        throw new ApiError('SC_COMMAND_FAILED', 502, 'Paramètres normalisés VST3 invalides.');
      return { state, parameters };
    });
  }

  active(source, id, generation) {
    const record = this.get(source, id);
    if (this.closed || record.generation !== generation || record.status !== 'active')
      throw new ApiError('ENGINE_BUSY', 409, 'Cette instance VST3 n’est plus active.');
    return record;
  }

  async controls(source, id, generation, index, value) {
    this.active(source, id, generation);
    const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'mx-vst-controls-'));
    const filename = path.join(dir, 'parameters.json');
    try {
      this.active(source, id, generation);
      const args = [source, id, filename.replaceAll('\\', '/')].map((arg) => JSON.stringify(arg));
      if (index !== undefined) args.push(index, value);
      const result = await this.run(`~mxVstControls.(${args.join(',')})`);
      this.active(source, id, generation);
      if (result === 'index') throw invalid('Paramètre VST3 inconnu.');
      if (result !== 'ok') throw new ApiError('SC_COMMAND_FAILED', 502, 'Lecture des paramètres non confirmée.');
      const [hasEditor, rows] = JSON.parse(await fs.readFile(filename, 'utf8'));
      const decode = (bytes) => Buffer.from(bytes).toString('utf8');
      return {
        generation,
        hasEditor,
        parameters: rows.map(([name, unit, value, display], index) => ({
          index,
          name: decode(name),
          unit: decode(unit),
          value,
          display: decode(display),
        })),
      };
    } finally {
      await fs.rm(dir, { recursive: true, force: true });
    }
  }

  async editor(source, id, generation, visible) {
    this.active(source, id, generation);
    const reply = await this.run(`~mxVstEditor.(${JSON.stringify(source)},${JSON.stringify(id)},${visible})`);
    this.active(source, id, generation);
    if (reply !== 'ok') throw new ApiError('MODEL_UNAVAILABLE', 409, 'Cet effet ne fournit pas d’éditeur natif.');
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
    const done = Promise.resolve()
      .then(async () => {
        const reply = await this.run(`~mxVstRemove.(${JSON.stringify(sourceId)},${JSON.stringify(instanceId)})`);
        if (reply !== 'direct') throw new ApiError('SC_COMMAND_FAILED', 502, 'Chemin direct non confirmé par scsynth.');
        if (this.closed || this.records.get(instanceId) !== record) return;
        record.directConfirmed = true;
        this.log(`VST3 ${record.name} · ${sourceId} · ${instanceId} : chemin direct confirmé par scsynth.`);
        this.changed(record.sourceId);
      })
      .finally(() => this.recoveries.delete(record));
    this.recoveries.set(record, done);
    return done;
  }

  recoverInBackground(record) {
    if (!this.openCommands.has(record) || this.closed) return;
    this.restoreDirect(record).catch((error) => {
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
      if (reply !== 'forgotten')
        throw new ApiError('SC_COMMAND_FAILED', 502, 'Retrait de la fiche VST3 non confirmé par sclang.');
    }
    await this.supervisor.close(`${instanceId}/${record.generation}`);
    this.records.delete(instanceId);
    this.log(`Insert VST3 retiré : ${record.name} · ${sourceId} · ${instanceId}`);
    this.changed(record.sourceId);
  }

  async dispose() {
    this.closed = true;
    try {
      await Promise.all(
        [...this.records.values()].map(async (record) => {
          if (record.status === 'ejected' || record.directConfirmed) return;
          try {
            await this.supervisor.eject(`${record.instanceId}/${record.generation}`);
          } catch (error) {
            this.log(`Arrêt de l’auxiliaire VST3 non confirmé pour ${record.instanceId} : ${error.message}`);
          }
        }),
      );
    } finally {
      await this.supervisor.dispose();
      this.records.clear();
    }
  }

  markServerResponse(stale) {
    const candidates = [...this.records.values()].filter(({ status }) =>
      ['opening', 'active', 'unresponsive'].includes(status),
    );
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
