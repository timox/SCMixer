import { nativeFaustEffect, nativeFaustModulation } from '../contract/faust-dsp.js';
import { variantArgs } from '../contract/variant-controls.js';
import { isDeepStrictEqual } from 'node:util';
import { sourceControls, outputControls, bandCompressorControls } from '../contract/controls.js';
import { outputSynthDefEntry } from '../contract/synthdef-catalog.js';
import { buildVariant } from './variant-code.js';
import { toScEvent } from './commands.js';
import { dryTapId, sourceInputParts, sourceRootOrder } from './lane-plan.js';
import { HOST_EQUALIZER, rootLane } from '../contract/lanes.js';
import { inputGroups } from '../session/source-inputs.js';

const stages = new Set(['smoothing', 'inputCompressor', 'eq', 'hp', 'lp', 'pitch', 'bandCompressor']);
const OUTPUT_COMPRESSORS = {
  Compander: 'mx_output_compander',
  CompanderD: 'mx_output_companderD',
  FaustRMS: 'mx_output_faustRMS',
};
const numeric = (controls) =>
  Object.fromEntries(
    Object.entries(controls)
      .filter(([, v]) => typeof v === 'number' || typeof v === 'boolean')
      .map(([k, v]) => [k, Number(v)]),
  );
// Contrôles lus à la création du UGen (PitchShift, Limiter) : un changement impose de reconstruire.
const CREATION_ARGS = new Set(['windowSize', 'limiterDurMs']);

export function wetDryGains(wetPct) {
  const wet = wetPct / 100;
  return { leftGain: wet, rightGain: 1 - wet };
}

function bandLane(lanes, band) {
  const lane = lanes.find((l) => l.id === band.laneId);
  if (!lane) throw Error('Couloir de bande inconnu : ' + band.laneId);
  return lane;
}
function activeCuts(lanes, steps) {
  return steps.flatMap((step) =>
    step.type === 'splitter' && !step.bypass
      ? [
          ...(['copy', 'pairs'].includes(step.mode) ? [] : step.bands.slice(1).map((b) => b.fromHz)),
          ...step.bands.flatMap((b) => activeCuts(lanes, bandLane(lanes, b).steps)),
        ]
      : [],
  );
}

// Each split needs its band buses and an intermediate upper bus for every cut after the first; a copy
// (parallel) split needs only one bus per branch.
export function laneBandBusCount(lanes, steps) {
  return steps.reduce(
    (count, step) =>
      count +
      (step.type === 'splitter' && !step.bypass
        ? (['copy', 'pairs'].includes(step.mode) ? step.bands.length : 2 * step.bands.length - 2) +
          step.bands.reduce((n, b) => n + laneBandBusCount(lanes, bandLane(lanes, b).steps), 0)
        : Number(step.type === 'selector')),
    0,
  );
}

// Compilateur des étapes d'un couloir en opérations sur des bus numérotés (0 : bus du couloir).
// `portable` : programme complet pour l'exécutable portable (experiments/qt-faust/portable), étages fixes compris ;
// les étapes contournées y restent, marquées `bypass`, pour être réactivées dans le portable.
function compiler(session, portable = false, laneKind = 'source') {
  const lanes = session.lanes;
  const circuit = lanes.some((l) => l.kind === 'entry');
  const sums = new Map(lanes.flatMap((l) => l.steps.filter((s) => s.type === 'sum').map((s) => [s.splitterId, s.id])));
  let busCount = 0;
  const memories = new Map();
  function withTaps(chain, entry) {
    const taps = new Map();
    for (const step of chain.filter((s) => s.type === 'selector')) {
      const source = step.pointB === 'entry' ? entry : step.pointB;
      if (source && !chain.slice(0, chain.indexOf(step)).some((s) => s.id === source))
        throw Error('Le point B doit précéder le sélecteur au même niveau.');
      const bus = ++busCount;
      memories.set(step.id, bus);
      if (!taps.has(source)) taps.set(source, []);
      taps
        .get(source)
        .push({ type: 'tap', left: bus, ...(!portable && step.wetPct !== undefined && { id: dryTapId(step) }) });
    }
    return [...(taps.get(null) ?? []), ...chain.flatMap((s) => [s, ...(taps.get(s.id) ?? [])])];
  }
  function compile(chain, bus, ops) {
    for (const step of chain) {
      if (portable && step.type === 'vst3')
        throw Error('VST3 « ' + step.plugin.name + ' » non disponible dans le portable.');
      const insertedEq =
        portable &&
        (laneKind === 'host' || circuit) &&
        step.scope === HOST_EQUALIZER.scope &&
        step.stage === HOST_EQUALIZER.stage;
      if (!insertedEq && portable && step.type === 'processing' && !step.custom && portableFixed(step, bus, ops))
        continue;
      const skipped = step.bypass && step.type !== 'selector';
      if ((skipped && !portable) || step.type === 'sum' || step.type === 'vst3') continue;
      // Portable : un répartiteur contourné disparaît comme dans scsynth ; seuls les traitements gardent
      // leur état contourné, réactivable dans le portable.
      if (skipped && !['processing', 'faust'].includes(step.type)) continue;
      const before = ops.length;
      if (insertedEq) portableFixed(step, bus, ops, true);
      else compileStep(step, bus, ops);
      // Étape insérée : son état actif / contourné est une commande de l'exécuteur dans le portable.
      for (const op of ops.slice(before)) {
        if (portable && (!insertedEq || circuit) && ['processing', 'faust'].includes(step.type)) op.inserted = true;
        if (skipped) op.bypass = true;
      }
    }
  }
  // Étages fixes de source et de sortie (portable) : mêmes règles de présence et d'ordre que lane-plan.js.
  function portableFixed(step, bus, ops, output = laneKind === 'output') {
    const values = step.settings;
    const range = step.channels ? { mxFirst: step.channels.first - 1, mxCount: step.channels.width } : {};
    if (output) {
      if (step.stage === 'compressor' || step.stage === 'limiter') {
        if (values.inserted !== true) return true;
        const definition =
          step.variant?.def ?? (step.stage === 'limiter' ? 'mx_output_limiter' : OUTPUT_COMPRESSORS[values.model]);
        if (!definition) throw Error('Modèle de compresseur inconnu : ' + values.model);
        // MixetteFaustRMS est un plugin serveur : FaustCollision ne traduit que les UGens du cœur.
        if (definition === OUTPUT_COMPRESSORS.FaustRMS)
          throw Error('Compresseur FaustRMS non disponible dans le portable.');
        const args = { ...numeric(outputControls(step.stage, values)), ...variantArgs(step.variant) };
        ops.push({ kind: step.stage, id: step.id, bus, definition, args });
        return true;
      }
      const args = numeric(outputControls(step.stage, values));
      // Étage fixe contourné dans SCMixer (filtres, égaliseur, écrêteur) : absent du portable,
      // donc de sa maquette ; seul le Mix de sortie reste toujours présent.
      if (!step.custom && !outputStageActive(step.stage, args)) return true;
      ops.push({
        kind: 'output' + step.stage[0].toUpperCase() + step.stage.slice(1),
        id: step.id,
        bus,
        definition: 'mx_output_' + step.stage,
        args,
      });
      return true;
    }
    if (step.stage === 'mix') {
      ops.push({ kind: 'mix', id: step.id, bus, args: numeric(sourceControls('mix', values)) });
      return true;
    }
    if (!stages.has(step.stage)) return false;
    compileStep(step, bus, ops);
    if (Object.keys(range).length === 0) Object.assign(ops.at(-1).args, { mxFirst: 0, mxCount: 256 });
    return true;
  }
  return {
    compile,
    withTaps,
    buses: () => busCount,
    portableFixed,
  };
  function compileStep(step, bus, ops) {
    {
      const range = step.channels ? { mxFirst: step.channels.first - 1, mxCount: step.channels.width } : {};
      if (step.type === 'faust') {
        if (!portable || (laneKind !== 'host' && !circuit))
          throw Error('DSP Faust natif réservé aux chaînes portables.');
        const { plan, args, fields } = nativeFaustModulation(
          nativeFaustEffect(step.effect, step.composition),
          step.modulation,
        );
        ops.push({
          kind: 'faust',
          id: step.id,
          bus,
          args: { ...step.values, ...args },
          modulationFields: fields,
          faust: {
            id: step.effect,
            sourceSha256: step.sourceSha256,
            ...(step.composition && { composition: step.composition }),
            ...(plan && { modulation: plan }),
          },
        });
      } else if (step.type === 'tap') {
        ops.push({
          kind: 'laneTap',
          bus,
          left: step.left,
          ...(step.id && { id: step.id }),
          ...(step.args && { args: step.args }),
        });
      } else if (step.type === 'selector') {
        if (step.wetPct !== undefined) {
          // Le bus courant contient le signal traité. Le prélèvement mémorise le direct avant les effets.
          ops.push({
            kind: 'laneSum',
            id: step.id,
            bus,
            left: bus,
            right: memories.get(step.id),
            ...(portable
              ? { inserted: true, bypass: step.bypass, args: { wetPct: step.wetPct } }
              : { args: wetDryGains(step.bypass ? 100 : step.wetPct) }),
          });
          return;
        }
        ops.push({
          kind: 'laneSelect',
          id: step.id,
          bus,
          left: memories.get(step.id),
          args: { selectedB: Number(!step.bypass && !!step.selectedB) },
        });
      } else if (step.type === 'splitter') {
        const bands = step.bands.map((b) => bandLane(lanes, b));
        const pairs = step.mode === 'pairs';
        const copy = pairs || step.mode === 'copy';
        const cuts = copy ? [] : step.bands.slice(1).map((b) => b.fromHz);
        const nested = bands.map((b) => activeCuts(lanes, b.steps));
        const buses = bands.map(() => ++busCount);
        if (copy)
          // Une branche reçoit soit le signal complet, soit sa paire sur 1–2.
          buses.forEach((left, i) =>
            ops.push({
              kind: 'laneTap',
              ...(i === 0 && { id: step.id }),
              bus,
              left,
              ...(pairs && { args: { pairIndex: i + 1 } }),
            }),
          );
        let upper = bus;
        cuts.forEach((hz, i) => {
          const next = i === cuts.length - 1 ? buses[i + 1] : ++busCount;
          ops.push({ kind: 'laneSplit', id: step.id, bus: upper, low: buses[i], high: next, hz });
          upper = next;
        });
        bands.forEach((band, i) => {
          const remaining = cuts.slice(i + 1).concat(nested.flatMap((values, j) => (i === j ? [] : values)));
          remaining.forEach((hz) => ops.push({ kind: 'lanePhase', bus: buses[i], hz }));
          compile(withTaps(band.steps, null), buses[i], ops);
          ops.push({ kind: 'laneMeter', bus: buses[i], meter: band.id });
        });
        const sumId = sums.get(step.id);
        // Solo, sourdine et niveau des couloirs de bande : gains du sommateur. Chaque nœud de somme porte
        // un identifiant pour que ces gains se règlent en place, sans reconstruire le couloir.
        const solos = bands.some((b) => b.solo);
        const gain = (b) => (!b.mute && (!solos || !!b.solo) ? 10 ** ((b.levelDb ?? 0) / 20) : 0);
        for (let i = 1; i < bands.length; i++)
          ops.push({
            kind: 'laneSum',
            id: step.id + '#sum' + i,
            ...(!pairs && sumId && i === bands.length - 1 && { sumId }),
            bus,
            left: i === 1 ? buses[0] : bus,
            right: buses[i],
            args: { leftGain: i === 1 ? gain(bands[0]) : 1, rightGain: gain(bands[i]) },
            ...(i === 1 && { bands: bands.map((b, j) => [b.id, buses[j]]) }),
          });
        if (pairs)
          ops.push({
            kind: 'laneTap',
            ...(sumId && { sumId }),
            bus,
            left: bus,
            args: { pairIndex: 1, pairGain: step.pairGain === 'average' ? 1 / bands.length : 1 },
          });
      } else if (step.type === 'processing' && step.stage === 'laneTone') {
        const { frequency, replace, fade, emitting } = step.settings;
        ops.push({
          kind: 'laneTone',
          id: step.id,
          bus,
          args: { frequency, replace: Number(replace), fade: Number(fade), emitting: Number(emitting) },
        });
      } else if (step.type === 'processing' && step.stage === 'laneFile') {
        // Sans fichier choisi, l'étape laisse passer le signal : aucun nœud.
        const { path, playing, loop, replace, levelDb } = step.settings;
        if (path || portable)
          ops.push({
            kind: 'laneFile',
            id: step.id,
            bus,
            ...(!portable && { path }),
            args: {
              playing: Number(playing),
              loop: Number(loop),
              replace: Number(replace),
              level: 10 ** (levelDb / 20),
            },
          });
      } else if (step.type === 'processing' && step.stage === 'laneRecord') {
        // Enregistreur : nœud en attente tant qu'aucun enregistrement n'est démarré ; il ne modifie pas le signal.
        ops.push({ kind: 'laneRecord', id: step.id, bus });
      } else if (step.type === 'processing' && step.stage === 'laneClip') {
        const { thresholdDb, soft, startPct = 0, oversample } = step.settings;
        ops.push({
          kind: oversample ? 'laneClip2x' : 'laneClip',
          id: step.id,
          bus,
          args: { thresholdDb, soft: Number(soft), startPct, ...range },
        });
      } else if (step.type === 'processing' && (stages.has(step.stage) || step.scope === 'output')) {
        const { stage, settings } = step;
        let kind = stage === 'bandCompressor' ? 'dyn' : stage;
        if (stage === 'hp' || stage === 'lp') kind += settings.model;
        let definition = step.scope === 'output' ? outputSynthDefEntry(stage, step.model)?.def : undefined;
        if (step.scope === 'output' && !definition) throw Error('Modèle de sortie inconnu.');
        if (step.variantId) {
          const variant = step.variant;
          if (!variant?.def || variant.id !== step.variantId)
            throw Error('Définition de variante absente ou incohérente : ' + step.variantId);
          definition = variant.def;
        }
        const controls =
          step.scope === 'output'
            ? outputControls(stage, settings)
            : stage === 'bandCompressor'
              ? bandCompressorControls(settings)
              : sourceControls(stage, settings);
        const args = Object.fromEntries(
          Object.entries(controls).filter(([, v]) => typeof v === 'number' || typeof v === 'boolean'),
        );
        Object.assign(args, variantArgs(step.variant), range);
        ops.push({ kind, id: step.id, bus, args, ...(definition && { definition }) });
      } else throw Error('Étape non prise en charge dans le couloir : ' + (step.stage ?? step.type));
    }
  }
}

function sourceChain(lane, session, withTaps) {
  const input = lane.steps.find((s) => !s.custom && s.stage === 'input');
  const chain = withTaps(lane.steps, input.id);
  if (input.inputFold) {
    const count = session.sources.find((s) => s.id === lane.sourceId).inputs.length;
    chain.splice(chain.indexOf(input) + 1, 0, {
      type: 'tap',
      id: input.id,
      left: 0,
      args: { pairIndex: -1, pairGain: input.inputFold === 'average' ? 1 / count : 1 },
    });
  }
  return sourceRootOrder(lane, chain);
}

function plan(lane, session) {
  const { compile, withTaps, buses } = compiler(session);
  const blocks = [];
  const source = lane.kind === 'source';
  const root = source ? sourceChain(lane, session, withTaps) : withTaps(lane.steps, null).map((step) => ({ step }));
  root.forEach(({ step, before, key }, i) => {
    if (key || !(['splitter', 'tap', 'selector'].includes(step.type) || (step.custom && step.type === 'processing')))
      return;
    if (step.bypass && step.type !== 'selector') return;
    if (source && (!before || before === 'input'))
      throw Error('L’étape doit être située entre la prise et le mixage de source.');
    const anchors = source
      ? [before]
      : root
          .slice(i + 1)
          .map((entry) => entry.step)
          .filter((s) => s.type === 'processing' && !s.custom)
          .map((s) => (s.stage === 'bandCompressor' ? 'dyn' : s.stage));
    const ops = [];
    compile([step], 0, ops);
    blocks.push({ anchors, ops });
  });
  if (lane.kind === 'bus') blocks.push({ anchors: [], ops: [{ kind: 'laneMeter', bus: 0, meter: lane.id }] });
  return { blocks, busCount: buses() };
}

/**
 * Programme complet d'un couloir (source, bus ou sortie) pour l'exécutable portable : opérations dans l'ordre
 * d'exécution sur le bus 0 du couloir et ses bus internes. Les VST3 sont refusés ; le lecteur fichier utilise sa définition FAUST native.
 */
export function portableLaneProgram(lane, session) {
  const { compile, withTaps, buses, portableFixed } = compiler(session, true, lane.kind);
  const ops = [];
  if (lane.kind === 'source') {
    let input;
    for (const { step, key, before } of sourceChain(lane, session, withTaps)) {
      if (key === 'input') input = sourceInputParts(sourceControls('input', step.settings));
      if (key === 'input' || key === 'inputGain') {
        ops.push({ kind: key, id: step.id + (key === 'inputGain' ? '/gain' : ''), bus: 0, args: numeric(input[key]) });
      } else if (key) {
        if (!portableFixed(step, 0, ops)) throw Error('Étape fixe non prise en charge : ' + key);
      } else {
        if (!before || before === 'input')
          throw Error('L’étape doit être située entre la prise et le mixage de source.');
        compile([step], 0, ops);
      }
    }
  } else compile(withTaps(lane.steps, null), 0, ops);
  // Côtés des voies au Mix : mêmes rôles que mixSides (commands.js), une paire déclarée gauche/droite, une
  // entrée mono au centre ; le portable ne les déduit pas de la parité des canaux.
  if (lane.kind === 'entry' && session.deliveryTarget === 'standalone')
    ops.unshift({ kind: 'input', id: lane.id + '#input', bus: 0, args: { mul: 1, add: 0 } });
  const source =
    (lane.kind === 'source' || lane.kind === 'entry') && session.sources.find((s) => s.id === lane.sourceId);
  if (source?.file)
    ops.unshift({
      kind: 'laneFile',
      id: source.id + '#file',
      bus: 0,
      args: { playing: 0, loop: Number(source.file.loop), replace: 1, level: 1 },
    });
  const mix = ops.find((op) => op.kind === 'mix');
  if (source && mix)
    inputGroups(source)
      .flatMap((group) => (group.length === 2 ? [-1, 1] : [0]))
      .forEach((side, i) => (mix.args['pairSide' + i] = side));
  return { ops, busCount: buses() };
}

/** « Revenir au début » d'un lecteur de fichier : nouveau nœud à la même place, tampon relu depuis le début. */
export function laneFileRestartCode(session, lane, step) {
  const root = rootLane(session.lanes, lane);
  if (!root) throw Error('Couloir racine introuvable.');
  const { playing, loop, replace, levelDb } = step.settings;
  const args = { playing: Number(playing), loop: Number(loop), replace: Number(replace), level: 10 ** (levelDb / 20) };
  return (
    '~mxLaneFileRestart.(' +
    [root.kind, root.sourceId ?? root.outputId ?? root.id, step.id].map(sc).join(', ') +
    ', ' +
    toScEvent(args) +
    ')'
  );
}

/** Démarre l'enregistreur d'une étape : fichier WAV ouvert par scsynth, puis nœud DiskOut lancé et vérifié. */
export function laneRecordStartCode(session, lane, step, path, sampleFormat) {
  return '~mxLaneRecordStart.(' + [...recordOwner(session, lane), step.id, path, sampleFormat].map(sc).join(', ') + ')';
}

/** Arrête l'enregistreur d'une étape : nœud suspendu, puis fichier fermé (en-tête WAV finalisé). */
export function laneRecordStopCode(session, lane, step) {
  return '~mxLaneRecordStop.(' + [...recordOwner(session, lane), step.id].map(sc).join(', ') + ')';
}

function recordOwner(session, lane) {
  const root = rootLane(session.lanes, lane);
  if (!root) throw Error('Couloir racine introuvable.');
  return [root.kind, root.sourceId ?? root.outputId ?? root.id];
}

function sc(value) {
  if (Array.isArray(value)) return '[' + value.map(sc).join(',') + ']';
  if (typeof value === 'string') return JSON.stringify(value);
  if (typeof value === 'number' && Number.isFinite(value)) return String(value);
  if (value && typeof value === 'object')
    return (
      '(' +
      Object.entries(value)
        .map(([key, v]) => key + ': ' + (key === 'args' ? toScEvent(v) : sc(v)))
        .join(',') +
      ')'
    );
  throw Error('Valeur de couloir non représentable dans SuperCollider.');
}

/**
 * Programmes de couloir (répartiteurs, sélecteurs, étapes insérées). Les couloirs de bande sont compilés dans
 * le programme du couloir qui porte leur répartiteur. `only` limite le calcul à un couloir.
 */
export function laneSplitterCode(session, previous, force = false, only, installed) {
  const commands = [];
  const before = new Map((previous?.lanes ?? []).map((lane) => [lane.id, lane]));
  const after = new Map(session.lanes.map((lane) => [lane.id, lane]));
  const changedRoots = new Set();
  if (!force && previous) {
    for (const id of new Set([...before.keys(), ...after.keys()])) {
      const old = before.get(id),
        lane = after.get(id);
      if (old && lane && old.revision === lane.revision) continue;
      if (old) changedRoots.add(rootLane(previous.lanes, old)?.id);
      if (lane) changedRoots.add(rootLane(session.lanes, lane)?.id);
    }
  }
  for (const lane of session.lanes ?? []) {
    if (lane.kind === 'band' || (only && lane.id !== only)) continue;
    const prior = before.get(lane.id);
    const source = lane.kind === 'source' && session.sources.find((s) => s.id === lane.sourceId);
    const priorSource = lane.kind === 'source' && previous?.sources.find((s) => s.id === lane.sourceId);
    const sameRouting =
      lane.kind !== 'source' ||
      (isDeepStrictEqual(source?.inputs, priorSource?.inputs) &&
        source?.width === priorSource?.width &&
        source?.file?.path === priorSource?.file?.path);
    if (!force && prior && sameRouting && !changedRoots.has(lane.id)) continue;
    const current = plan(lane, session);
    const old = prior && plan(prior, previous);
    if (!current.blocks.length && !old?.blocks.length) continue;
    // Une source reconstruite (entrées, largeur, fichier lu) perd son programme : il est réinstallé.
    if (!force && old && sameRouting) {
      if (isDeepStrictEqual(current, old)) continue;
      // Structure identique, seuls des réglages changent : réglage des nœuds en place, sans reconstruire
      // le programme du couloir (le choix A/B a sa commande confirmée).
      const choices = [];
      const settings = [];
      const owner = [lane.kind, lane.sourceId ?? lane.outputId ?? lane.id];
      const anchored = new Set();
      for (const [i, block] of current.blocks.entries())
        for (const [j, op] of block.ops.entries()) {
          const previousOp = old.blocks[i]?.ops[j];
          const anchor = op.id !== undefined && !anchored.has(op.id);
          if (op.id !== undefined) anchored.add(op.id);
          if (!previousOp || previousOp.id !== op.id || previousOp.kind !== op.kind) continue;
          if (op.kind === 'laneSelect' && previousOp.args.selectedB !== op.args.selectedB) {
            previousOp.args.selectedB = op.args.selectedB;
            choices.push('~mxLaneChoice.(' + [...owner, op.id, op.args.selectedB].map(sc).join(', ') + ')');
          } else if (anchor && op.args && !isDeepStrictEqual(previousOp.args, op.args)) {
            const changed = Object.fromEntries(
              Object.entries(op.args).filter(([key, value]) => previousOp.args?.[key] !== value),
            );
            if (previousOp.args?.mxCount && !op.args.mxCount) Object.assign(changed, { mxFirst: 0, mxCount: 256 });
            // Arguments lus à la création du UGen : le nœud doit être recréé.
            if (Object.keys(changed).some((key) => CREATION_ARGS.has(key))) continue;
            previousOp.args = op.args;
            settings.push('~mxLaneSet.(' + [...owner, op.id].map(sc).join(', ') + ', ' + toScEvent(changed) + ')');
          }
        }
      if ((choices.length || settings.length) && isDeepStrictEqual(current, old)) {
        commands.push(...choices, ...settings);
        continue;
      }
    }
    const width = lane.width ?? session.sources.find((s) => s.id === lane.sourceId)?.width ?? 2;
    const used = new Set(current.blocks.flatMap((block) => block.ops.map((op) => op.definition)));
    const definitions = new Map();
    function collect(steps) {
      for (const step of steps) {
        if (step.variant && used.has(step.variant.def)) definitions.set(step.variant.def, step.variant);
        if (step.type === 'splitter') for (const b of step.bands) collect(bandLane(session.lanes, b).steps);
      }
    }
    collect(lane.steps);
    const factories = [...definitions.values()].map(
      (variant) => `[${sc(variant.def.replace('{width}', width))}, { ${buildVariant(variant, width)} }]`,
    );
    installed?.add(lane.id);
    commands.push(
      '~mxLaneInstall.(' +
        [lane.kind, lane.sourceId ?? lane.outputId ?? lane.id, current].map(sc).join(', ') +
        (factories.length ? ', [' + factories.join(', ') + ']' : '') +
        ')',
    );
  }
  return commands.join('; ');
}

// Étage fixe de sortie actif : son interrupteur <étage>Enabled ; l'égaliseur (trois bandes DJ et bandes
// paramétriques) tant qu'il n'est pas contourné.
export function outputStageActive(stage, args) {
  if (stage === 'mix') return true;
  if (stage === 'eq') return args.eqBypass !== 1;
  const enabled = args[stage + 'Enabled'];
  return enabled === undefined || enabled === 1;
}
