import { isDeepStrictEqual } from 'node:util';
import { spectrumPointProblem, routedWidth } from '../contract/lanes.js';
import { ApiError } from '../contract/errors.js';
import { laneSplitterCode } from '../sc/lane-splitters.js';
import { variantSessionCode } from '../sc/variant-code.js';
import {
  laneVstOrderCode,
  outputLaneCode,
  sourceLaneCode,
  laneSendCode,
  restoreSessionCode,
  laneSpectrumCode,
  laneProbeEntries,
} from '../sc/commands.js';
import { sameInputRouting } from '../session/source-inputs.js';
import { assertSessionFitsSizing, inputChannelsNeeded } from './server-options.js';
import { vstChains } from './vst-rack.js';

/**
 * Transaction de mutation du moteur : file qui sérialise les mutations et les lectures du graphe, application
 * d'une mutation (session voulue → commandes sclang et inserts VST3) et rétablissement en cas d'échec. Extrait
 * d'EngineProcess (audit de pérennité, recommandation 3) ; `host` fournit l'état du moteur et valide la session
 * en fin de transaction réussie (`commit`).
 */
export class MutationTransaction {
  #host;
  #queue = Promise.resolve();

  constructor(host) {
    this.#host = host;
  }

  /** Exécute `fn` après les mutations et lectures en attente ; un échec ne bloque pas la file. */
  serialize(fn) {
    const job = this.#queue.then(fn);
    this.#queue = job.catch(() => {});
    return job;
  }

  /**
   * Applique une mutation : `fn` reçoit une copie de la session et rend la session voulue (et du code sclang
   * éventuel). Le code des plans de couloir est envoyé en une commande ; en cas d'échec, l'état précédent est
   * rétabli (commandes inverses, inserts VST3) avant de relancer l'erreur.
   */
  async apply(fn) {
    this.#host.assertMutable();
    const ctx = this.#host.ctx();
    const meterIds = new Map(this.#host.meterIds());
    let next = this.#host.nextMeterId();
    const meterIdFor = (sourceId) => {
      if (!meterIds.has(sourceId)) meterIds.set(sourceId, next++);
      return meterIds.get(sourceId);
    };
    const {
      session: requested,
      unchanged,
      code,
      replaceAllSources,
      rollbackCode,
      strictVst,
    } = fn(structuredClone(this.#host.session()), { meterIdFor });
    if (unchanged || (!code && !replaceAllSources && isDeepStrictEqual(requested, this.#host.session())))
      return structuredClone(this.#host.session());
    // Le modèle de session a déjà matérialisé sa mutation. Ne pas recalculer une seconde fois.
    const session = requested;
    // Vérifier avant toute commande audio : une instance ouverte peut être réutilisée.
    if (ctx.vst && !replaceAllSources)
      for (const chain of vstChains(session)) {
        const width = routedWidth(session, chain.lane);
        for (const record of ctx.vst.list(chain.sourceId)) {
          const step = chain.steps.find((s) => s.id === record.instanceId);
          if (!step || record.status !== 'active') continue;
          const n =
            record.pluginWidth ??
            routedWidth(
              this.#host.session(),
              this.#host.session().lanes.find((l) => l.id === chain.lane.id),
            );
          if ((step.firstChannel ?? 1) - 1 + n > width)
            throw new ApiError(
              'VST3_LAYOUT',
              409,
              `${record.name} : ${n} canaux à partir du canal ${step.firstChannel ?? 1}, le nouveau routage en fournit ${width}. Modifiez les canaux du VST3 avant de changer le routage.`,
            );
        }
      }
    const installedLanes = new Set();
    const processingCode = [
      code,
      sourceLaneCode(session, this.#host.session(), replaceAllSources),
      outputLaneCode(session, this.#host.session(), replaceAllSources),
      variantSessionCode(session, this.#host.session(), replaceAllSources),
      laneVstOrderCode(session, this.#host.session()),
      laneSendCode(session, this.#host.session(), replaceAllSources),
      laneSplitterCode(session, this.#host.session(), replaceAllSources, undefined, installedLanes),
    ]
      .filter(Boolean)
      .join('; ');
    // Les nœuds d'analyse suivent la fin des couloirs : reconstruits dans la même commande que la mutation.
    const previousPoints = new Set(ctx.laneSpectrum);
    const spectrumPoints = new Set(
      [...previousPoints].filter((point) => !spectrumPointProblem(session.lanes, point, session.sources)),
    );
    const spectrumCode = processingCode && ctx.laneSpectrum?.size ? laneSpectrumCode(session, spectrumPoints) : '';
    // Les options de scsynth sont figées au boot : une mutation au-delà du dimensionnement est refusée.
    assertSessionFitsSizing(session, this.#host.sizing());
    // Les entrées de scsynth sont fixées au boot : refuser sans toucher à la session ni au signal.
    this.#host.validateAudio?.(session);
    const inputs = inputChannelsNeeded(session);
    const capacity = this.#host.inputCapacity?.();
    if (Number.isInteger(capacity) && inputs > capacity)
      throw new ApiError(
        'ENGINE_RESTART_REQUIRED',
        409,
        'Arrêtez le moteur avant de modifier le nombre de canaux ouverts.',
      );
    const routing = (s) => s.sources.map(({ id, name, inputs }) => ({ id, name, inputs }));
    const portsChanged =
      !isDeepStrictEqual(routing(session), routing(this.#host.session())) ||
      (session.sources.length > 0 &&
        ['master', 'cue'].some((id) => session.outputChannels[id] !== this.#host.session().outputChannels[id]));

    let dispatched = false;
    let acknowledged = false;
    const removedVstSources = new Set(replaceAllSources ? session.sources.map((s) => s.id) : []);
    try {
      if (ctx.vst) {
        const nextChains = new Map(vstChains(session).map((chain) => [chain.sourceId, chain]));
        for (const chain of vstChains(this.#host.session())) {
          const next = nextChains.get(chain.sourceId);
          const rebuilt =
            replaceAllSources || !next || next.lane?.id !== chain.lane?.id || installedLanes.has(chain.lane.id);
          for (const record of ctx.vst.list(chain.sourceId)) {
            const index = next?.steps.findIndex((s) => s.id === record.instanceId) ?? -1;
            const oldIndex = chain.steps.findIndex((s) => s.id === record.instanceId);
            if (
              rebuilt ||
              index < 0 ||
              (strictVst === record.instanceId && chain.steps[oldIndex + 1]?.id !== next.steps[index + 1]?.id)
            ) {
              await ctx.vst.remove(chain.sourceId, record.instanceId);
              removedVstSources.add(chain.sourceId);
            }
          }
        }
        for (const before of this.#host.session().sources) {
          const after = session.sources.find((source) => source.id === before.id);
          if (replaceAllSources || !after || !sameInputRouting(before, after)) {
            removedVstSources.add(before.id);
            for (const insert of ctx.vst.list(before.id)) await ctx.vst.remove(before.id, insert.instanceId);
          }
        }
      }
      if (processingCode) {
        dispatched = true;
        const reply = await ctx.queue.run(spectrumCode ? `${processingCode}; ${spectrumCode}` : processingCode, {
          result: Boolean(spectrumCode),
        });
        acknowledged = true;
        if (spectrumCode) this.#host.acceptLaneSpectrum(ctx, spectrumPoints, reply);
      }
      if (this.#host.ctx() !== ctx) throw this.#host.notRunning('arrêt pendant la commande');
      await this.#host.restoreVst(ctx, session, strictVst);
      if (ctx.beat) {
        const { point, mode } = ctx.beat;
        if (replaceAllSources || spectrumPointProblem(session.lanes, point, session.sources)) {
          await ctx.queue.run('~mxBeatStop.()');
          this.#host.beatOff(ctx);
        } else if (processingCode && ['audio', 'publish'].includes(mode)) {
          const [entry] = laneProbeEntries(session, [point]);
          await ctx.queue.run('~mxBeatRefresh.(' + entry + ')');
        }
      }
      this.#host.save(session);
    } catch (error) {
      if (this.#host.ctx() !== ctx) throw this.#host.notRunning('arrêt pendant la commande');
      try {
        if (dispatched && !(acknowledged || error.acknowledged)) throw error;
        if (ctx.vst) {
          if (strictVst) {
            const chain = vstChains(session).find((c) => c.steps.some((s) => s.id === strictVst));
            if (chain && ctx.vst.list(chain.sourceId).some((r) => r.instanceId === strictVst))
              await ctx.vst.remove(chain.sourceId, strictVst);
          }
          for (const id of removedVstSources)
            for (const insert of ctx.vst.list(id)) await ctx.vst.remove(id, insert.instanceId);
        }
        if (dispatched && this.#host.ctx() === ctx) {
          const restore = [
            rollbackCode,
            restoreSessionCode(this.#host.session(), session, this.#host.meterIds(), ctx.viz, replaceAllSources),
            variantSessionCode(this.#host.session(), session, replaceAllSources),
            laneVstOrderCode(this.#host.session(), session),
            laneSendCode(this.#host.session(), session, replaceAllSources),
            laneSplitterCode(this.#host.session(), session, replaceAllSources),
          ]
            .filter(Boolean)
            .join('; ');
          if (restore) await ctx.queue.run(`${restore}; ~mxSync.(~mxServer)`);
          if (restore && previousPoints.size)
            this.#host.acceptLaneSpectrum(
              ctx,
              previousPoints,
              await ctx.queue.run(laneSpectrumCode(this.#host.session(), previousPoints), { result: true }),
            );
        }
        await this.#host.restoreVst(ctx, this.#host.session());
        if (ctx.beat && dispatched) {
          await ctx.queue.run('~mxBeatStop.()');
          this.#host.beatOff(ctx);
        }
      } catch (restoreError) {
        if (this.#host.ctx() === ctx) {
          const message = `Rétablissement audio non confirmé : ${restoreError.message}`;
          this.#host.failInternal(new Error(message));
          throw new ApiError('SC_COMMAND_FAILED', 502, message);
        }
      }
      if (this.#host.ctx() !== ctx) throw this.#host.notRunning('arrêt pendant le rétablissement');
      throw error;
    }
    if (this.#host.ctx() !== ctx) throw this.#host.notRunning('arrêt pendant la commande');
    this.#host.commit(session, { ctx, meterIds, nextMeterId: next, portsChanged });
    return structuredClone(session);
  }
}
