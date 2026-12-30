import { isDeepStrictEqual } from 'node:util';
import { rootLane, routedWidth } from '../contract/lanes.js';
import { ApiError } from '../contract/errors.js';
import { vstSteps } from '../sc/lane-plan.js';
import { VstInserts } from './vst-inserts.js';

function pluginRoute(session, root, inserting, first) {
  const width = routedWidth(session, root);
  const source = root.kind === 'source' && session.sources.find((s) => s.id === root.sourceId);
  return {
    width,
    reduced: width < source?.width,
    requirePair:
      inserting &&
      width > 2 &&
      (first === undefined || (source?.inputs?.every((p) => p.width === 2) && first % 2 === 0)),
  };
}

// Une chaîne VST3 par couloir ; `lane` est le couloir qui porte le programme (celui du répartiteur pour une bande).
export function vstChains(session) {
  return session.lanes.map((lane) => ({
    lane: rootLane(session.lanes, lane),
    steps: lane.steps,
    sourceId: lane.kind === 'band' ? lane.id : (lane.sourceId ?? lane.outputId ?? lane.id),
    writer: lane.kind === 'source' ? 'mix' : 'writer',
  }));
}

/**
 * Inserts VST3 du moteur : rack d'hôtes VST3 (VstInserts) par contexte de démarrage, ouverture, rétablissement,
 * programmes enregistrés dans la session, commandes et retrait. Extrait d'EngineProcess (audit de pérennité,
 * recommandation 3) ; `host` fournit l'état du moteur, la sérialisation et l'enregistrement de la session.
 */
export class VstRack {
  #host;

  constructor(host) {
    this.#host = host;
  }

  available() {
    return this.#host.running() && Boolean(this.#host.ctx()?.vstExtension);
  }
  inserts(sourceId) {
    const records = this.#host.ctx()?.vst?.list(sourceId) ?? [];
    const steps = vstChains(this.#host.session()).find((l) => l.sourceId === sourceId)?.steps ?? [];
    if (this.#host.running() && !this.#host.ctx()?.vstExtension) {
      return steps
        .filter((s) => s.type === 'vst3')
        .map((s) => ({
          instanceId: s.id,
          sourceId,
          pluginPath: s.plugin.path,
          classId: s.plugin.classId,
          name: s.plugin.name,
          beforeStage: 'mix',
          bypass: s.bypass,
          generation: null,
          status: 'failed',
          reason: 'Extension VST3 indisponible.',
          directConfirmed: true,
        }));
    }
    const positions = new Map(steps.map((step, i) => [step.id, i]));
    for (const record of records) {
      const i = positions.get(record.instanceId);
      if (i === undefined) continue;
      record.bypass = steps[i].bypass;
      record.firstChannel = steps[i].firstChannel ?? 1;
      record.beforeStep = steps[i + 1]?.id;
      record.beforeStage = steps.slice(i + 1).find((s) => s.type === 'processing')?.stage ?? record.beforeStage;
    }
    return records.sort(
      (a, b) => (positions.get(a.instanceId) ?? Infinity) - (positions.get(b.instanceId) ?? Infinity),
    );
  }

  #anchor(lane, step, rack, saved = true) {
    const live = new Set(
      rack
        .list(lane.sourceId)
        .filter((r) => ['active', 'unresponsive'].includes(r.status))
        .map((r) => r.instanceId),
    );
    const steps = vstSteps(lane.steps);
    const anchor = steps
      .slice(steps.indexOf(step) + (saved ? 1 : 0))
      .find(
        (s) =>
          (s.type === 'processing' && s.settings.inserted !== false && (!s.custom || !s.bypass)) ||
          (s.type === 'splitter' && !s.bypass) ||
          s.type === 'selector' ||
          s.type === 'tap' ||
          (s.type === 'vst3' && live.has(s.id)),
      );
    if (anchor?.custom) return anchor.id;
    return anchor?.stage ?? anchor?.id ?? lane.writer ?? 'mix';
  }

  open(sourceId, instanceId, pluginPath, beforeStep, firstChannel) {
    return this.#host.serialize(async () => {
      this.#host.assertMutable();
      const source = this.#host.session().sources.find(({ id }) => id === sourceId);
      if (!source) throw new ApiError('NOT_FOUND', 404, 'Source inconnue.');
      if (!this.available()) throw new ApiError('MODEL_UNAVAILABLE', 409, 'Extension VST3 indisponible sur ce moteur.');
      const ctx = this.#host.ctx();
      const rack = await this.#ensure(ctx);
      const lane = this.#host.session().lanes.find((l) => l.sourceId === sourceId);
      const saved = lane.steps.find((s) => s.id === instanceId && s.type === 'vst3');
      const position = saved
        ? lane.steps.indexOf(saved)
        : lane.steps.findIndex((s) => (beforeStep ? s.id === beforeStep : s.stage === 'mix'));
      if (position < 0) throw new ApiError('NOT_FOUND', 404, 'Étape de destination VST3 inconnue.');
      if (!saved && lane.steps[position].stage === 'input')
        throw new ApiError('VALIDATION', 400, 'Le signal de la source est disponible après son entrée.');
      const first = saved?.firstChannel ?? firstChannel ?? 1;
      const width = routedWidth(this.#host.session(), lane);
      if (first > width)
        throw new ApiError('VALIDATION', 400, `Canal ${first} absent : le routage fournit ${width} canaux.`);
      if (!saved) await rack.checkLayout?.(pluginPath, width, first);
      const missing = saved && rack.list(sourceId).find((r) => r.instanceId === instanceId && r.status === 'missing');
      if (missing) await rack.remove(sourceId, instanceId);
      let opened;
      try {
        opened = await rack.open(
          sourceId,
          instanceId,
          pluginPath,
          missing ? saved : undefined,
          this.#anchor(lane, lane.steps[position], rack, Boolean(saved)),
          Boolean(missing),
          first,
          pluginRoute(this.#host.session(), lane, !saved, firstChannel),
        );
        if (opened.created) {
          const record = opened.record;
          const program = await rack.saveProgram(sourceId, instanceId, record.generation);
          const next = this.#host.sessionCopy(),
            steps = next.lanes.find((l) => l.id === lane.id).steps;
          const index = steps.findIndex((s) => s.id === instanceId);
          const step = {
            id: instanceId,
            type: 'vst3',
            ...(first !== 1 && { firstChannel: first }),
            bypass: record.bypass,
            plugin: { classId: record.classId, path: record.pluginPath, name: record.name, ...program },
          };
          steps.splice(position, index < 0 ? 0 : 1, step);
          this.#persist(next, ctx);
        }
        return { ...opened, record: this.inserts(sourceId).find((r) => r.instanceId === instanceId) };
      } catch (error) {
        if (opened?.created || (missing && rack.list(sourceId).some((r) => r.instanceId === instanceId)))
          await rack.remove(sourceId, instanceId);
        if (missing) rack.unavailable(sourceId, saved, new ApiError('NOT_FOUND', 404, missing.reason));
        throw error;
      }
    });
  }

  async #ensure(ctx) {
    ctx.vst ??= new VstInserts({
      catalog: this.#host.catalog(),
      run: (code) => ctx.queue.run(code, { result: true }),
      log: (message) => this.#host.journal('service', message),
      changed: (target) => {
        this.#host.invalidate(target);
        this.#host.emit('vstState');
      },
    });
    if (this.#host.ctx() !== ctx) {
      await ctx.vst.dispose();
      throw this.#host.notRunning('ouverture VST3 interrompue');
    }
    return ctx.vst;
  }

  #persist(next, ctx) {
    if (this.#host.ctx() !== ctx) throw this.#host.notRunning('sauvegarde VST3 interrompue');
    this.#host.persist(next);
  }

  /** Rouvre les inserts VST3 de `session` absents du rack ; `strictId` doit s'ouvrir sous peine d'erreur. */
  async restore(ctx, session, strictId) {
    for (const lane of vstChains(session)) {
      for (const step of lane.steps.filter((s) => s.type === 'vst3').reverse()) {
        if (!ctx.vstExtension) {
          if (step.id === strictId) throw new ApiError('MODEL_UNAVAILABLE', 409, 'Extension VST3 indisponible.');
          continue;
        }
        const rack = await this.#ensure(ctx);
        if (rack.list(lane.sourceId).some((r) => r.instanceId === step.id)) continue;
        try {
          const { record } = await rack.open(
            lane.sourceId,
            step.id,
            step.plugin.path,
            step,
            this.#anchor(lane, step, rack),
            false,
            step.firstChannel ?? 1,
            pluginRoute(
              session,
              lane.lane,
              step.id === strictId && !this.#host.session().lanes.some((l) => l.steps.some((s) => s.id === step.id)),
              step.firstChannel,
            ),
          );
          if (step.id === strictId)
            Object.assign(step.plugin, await rack.saveProgram(lane.sourceId, step.id, record.generation));
        } catch (error) {
          if (step.id === strictId) {
            if (rack.list(lane.sourceId).some((r) => r.instanceId === step.id))
              await rack.remove(lane.sourceId, step.id);
            throw error;
          }
          this.#host.journal(
            'service',
            `Insert VST3 « ${step.plugin.name} » (couloir ${lane.sourceId}, étape ${step.id}) non ouvert : ${error.message}`,
          );
          rack.unavailable(lane.sourceId, step, error);
        }
      }
    }
  }

  /** Enregistre dans la session les programmes VST3 modifiés (tous, ou la seule instance `onlyId`). */
  async savePrograms(onlyId) {
    const ctx = this.#host.ctx(),
      rack = ctx?.vst;
    if (!rack) return;
    const updates = new Map();
    for (const lane of vstChains(this.#host.session())) {
      for (const instance of rack
        .list(lane.sourceId)
        .filter((r) => r.status === 'active' && (!onlyId || r.instanceId === onlyId))) {
        const step = lane.steps.find((s) => s.type === 'vst3' && s.id === instance.instanceId);
        if (!step) continue;
        const program = await rack.saveProgram(lane.sourceId, instance.instanceId, instance.generation);
        if (step.plugin.state !== program.state || !isDeepStrictEqual(step.plugin.parameters, program.parameters))
          updates.set(step.id, program);
      }
    }
    if (updates.size) {
      const next = this.#host.sessionCopy();
      for (const lane of vstChains(next))
        for (const step of lane.steps)
          if (step.type === 'vst3' && updates.has(step.id)) Object.assign(step.plugin, updates.get(step.id));
      this.#persist(next, ctx);
    }
  }

  presetSession() {
    return this.#host.serialize(async () => {
      await this.savePrograms();
      return this.#host.sessionCopy();
    });
  }

  controls(source, instance, generation, index, value) {
    if (index === undefined) return this.#rack().controls(source, instance, generation);
    return this.#host.serialize(async () => {
      const result = await this.#rack().controls(source, instance, generation, index, value);
      await this.savePrograms(instance);
      return result;
    });
  }

  editor(source, instance, generation, visible) {
    return this.#host.serialize(async () => {
      await this.#rack().editor(source, instance, generation, visible);
      if (!visible) await this.savePrograms(instance);
    });
  }

  #rack() {
    this.#host.assertMutable();
    if (!this.#host.ctx().vst) throw new ApiError('NOT_FOUND', 404, 'Instance VST3 inconnue.');
    return this.#host.ctx().vst;
  }

  remove(sourceId, instanceId) {
    return this.#host.serialize(async () => {
      const next = this.#host.sessionCopy(),
        lane = next.lanes.find((l) => l.sourceId === sourceId);
      const index = lane?.steps.findIndex((s) => s.type === 'vst3' && s.id === instanceId) ?? -1;
      const ctx = this.#host.ctx();
      this.#host.assertMutable();
      if (ctx.vst || index < 0) await this.#rack().remove(sourceId, instanceId);
      if (index >= 0) {
        lane.steps.splice(index, 1);
        try {
          this.#persist(next, ctx);
        } catch (error) {
          if (ctx === this.#host.ctx()) await this.restore(ctx, this.#host.session());
          throw error;
        }
      }
    });
  }
}
