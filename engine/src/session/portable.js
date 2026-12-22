import { isDeepStrictEqual as same } from 'node:util';
import { mixerCircuit, mixerStepLabel as stepLabel, mixerSteps, previewCircuit } from './mixer-circuit.js';
import { ApiError } from '../contract/errors.js';
import { fourStereoSession } from './dj-four.js';
import { emptySession } from './session-model.js';
import { storedSession } from './session-lanes.js';

function requireModel(ok, message) {
  if (!ok) throw new ApiError('VALIDATION', 400, message);
}

function level(v) {
  requireModel(v === 0 || (v > 0.001 && v <= 1), 'Volume hors plage (silence ou plus de −60 dB jusqu’à 0 dB).');
  return v === 0 ? -60 : 20 * Math.log10(v);
}

const reference = storedSession(fourStereoSession(emptySession()));
const sourceBase = mixerSteps(reference.lanes[0].steps);
const outputBase = mixerSteps(reference.lanes[4].steps);

export function portableReview(session) {
  const circuit = mixerCircuit(session);
  const preview = previewCircuit(circuit, session.lanes);
  try {
    return { ...preview, profile: compileCircuit(session, circuit) };
  } catch (error) {
    if (!(error instanceof ApiError)) throw error;
    return { ...preview, problems: error.message.split('\n') };
  }
}

export function portableModel({ content }) {
  return compileCircuit(content, mixerCircuit(content));
}

// The portable profile carries DSP settings without embedding executable formulas or file paths.
function compileCircuit({ lanes, outputChannels, outputDestinations }, circuit) {
  const problems = [...circuit.problems];
  if (!outputDestinations) problems.push('Enregistrez comme modèle pour conserver les sorties.');
  const destinations = ['master', 'cue'].map((output) => lanes.find((l) => l.outputId === output));
  if (destinations.some((lane) => !lane)) problems.push('Les sorties Master et Cue sont requises.');
  function checkStages(steps, base, label, kind) {
    for (const step of mixerSteps(steps))
      if (
        step.type !== 'processing' ||
        !base.some((ref) => ref.stage === step.stage && ref.model === step.model && !!ref.variant === !!step.variant)
      ) {
        const name = step.type === 'vst3' ? 'VST3 « ' + step.plugin.name + ' »' : stepLabel(step, kind);
        problems.push(`« ${label} » · ${name} non disponible dans le moteur portable.`);
      }
  }
  for (const { lane, input, group, steps } of circuit.columns)
    checkStages(steps, sourceBase, group ? `Paire ${input.first}–${input.first + 1}` : lane.name, 'source');
  for (const group of circuit.common) {
    checkStages(group.before, sourceBase.slice(0, 1), group.owner.name + ' · avant séparation', 'source');
    checkStages(group.after, sourceBase.slice(-1), group.owner.name + ' · après la somme', 'source');
  }
  for (const lane of destinations.filter(Boolean)) checkStages(lane.steps, outputBase, lane.name, 'output');
  requireModel(!problems.length, problems.join('\n'));

  const first = [],
    strips = [],
    constants = [],
    stripScales = [],
    program = [];
  const paths = [
    ...circuit.columns.map((column) => ({ column, lane: column.lane })),
    ...destinations.map((lane, index) => ({ lane, output: ['master', 'cue'][index] })),
  ];
  for (const [i, { column, lane, output }] of paths.entries()) {
    const { owner = lane, group, input } = column || {};
    const name = column ? 'Platine ' + (i + 1) : output;
    const label = group ? `Paire ${input.first}–${input.first + 1}` : lane.name || name;
    const check = (ok, why) => requireModel(ok, label + ' · ' + why);
    check(!owner.sidechainSourceId, 'Commande externe non disponible dans le moteur portable.');
    check(!lane.solo && !owner.solo, 'Solo non pris en charge. Retirez le solo avant de sauvegarder le modèle.');
    const expected = reference.lanes[column ? 0 : output === 'master' ? 4 : 5];
    const steps = mixerSteps(group ? [...group.before, ...column.steps, ...group.after] : lane.steps);
    const base = column ? sourceBase : outputBase;
    if (column) {
      check(
        steps[0]?.stage === 'input' && steps.at(-1)?.stage === 'mix',
        'La chaîne doit partir de l’entrée et arriver au bloc Mix.',
      );
    } else {
      check(steps.length === base.length, 'Égaliseur et volume de sortie attendus.');
    }
    const values = [];
    const effects = [];
    const liveEffects = new Set();
    for (const [j, step] of steps.entries()) {
      check(
        !step.channels || (step.channels.first === 1 && step.channels.width === 2),
        'Le traitement ' + step.stage + ' doit couvrir toute la paire stéréo.',
      );
      const ref =
        column && step.variant
          ? base.find((candidate) => candidate.variant?.formula === step.variant.formula)
          : column
            ? j === 0
              ? base[0]
              : j === steps.length - 1
                ? base.at(-1)
                : null
            : base[j];
      check(
        ref &&
          step.stage === ref.stage &&
          step.model === ref.model &&
          !!step.variant === !!ref.variant &&
          (step.bypass === ref.bypass || !!(column && step.variant)),
        'Ordre ou contournement incompatible · ' +
          stepLabel(step, lane.kind) +
          '. Attendu à cet endroit · ' +
          (ref ? stepLabel(ref, lane.kind) : 'Traitement de la bibliothèque portable') +
          '.',
      );
      const fixed = {};
      if (ref.variant) {
        const v = step.variant;
        check(
          v.formula === ref.variant.formula && same(v.controls, ref.variant.controls),
          'Formule DJ différente du catalogue.',
        );
        const params = Object.fromEntries(v.controls.map((c) => [c.name, v.values?.[c.name] ?? c.default]));
        const isEq = ref.variant.name.endsWith('DJ EQ 4');
        const kind = isEq ? 0 : 1;
        const exposed = isEq ? ['airDb', 'presenceDb', 'bodyDb', 'bassDb'] : ['centerHz', 'filterQ'];
        for (const c of v.controls) {
          if (exposed.includes(c.name)) continue;
          check(params[c.name] === c.default, 'Constante incompatible · ' + step.stage + ' · ' + c.name);
          fixed[c.name] = params[c.name];
        }
        const live = !liveEffects.has(kind) && (!isEq || !step.bypass);
        if (live) {
          liveEffects.add(kind);
          values[kind] = { params, bypass: step.bypass };
        } else {
          for (const key of exposed) fixed[key] = params[key];
        }
        effects.push([kind, Number(live), Number(!step.bypass), ...exposed.map((key) => params[key])]);
      }
      const settings = { ...ref.settings };
      const keys =
        step.stage === 'mix'
          ? column
            ? ['volume', 'mute']
            : ['volume']
          : step.stage === 'input'
            ? ['gain']
            : step.stage === 'eq'
              ? ['low', 'mid', 'high']
              : [];
      for (const key of keys) settings[key] = step.settings[key];
      for (const [key, value] of Object.entries(settings)) {
        if (keys.includes(key)) continue;
        check(same(value, step.settings[key]), 'Constante incompatible · ' + step.stage + ' · ' + key);
        if (!['bypass', 'inserted'].includes(key)) fixed[key] = value;
      }
      check(same(settings, step.settings), 'Réglage incompatible · ' + step.stage);
      if (Object.keys(fixed).length)
        constants.push({ strip: name, stage: step.variant?.name ?? step.stage, settings: fixed });
    }
    const mix = steps.at(-1).settings;
    if (column) {
      first.push(input.first);
      const cue = owner.destinations.find((d) => d.laneId === 'lane-cue');
      check(
        cue && same(owner.destinations, [expected.destinations[0], { ...expected.destinations[1], mute: cue.mute }]),
        'Master et Cue à 0 dB requis.',
      );
      const branchDb = group ? (lane.levelDb ?? 0) : 0;
      const scale = group ? group.gain * 10 ** (branchDb / 20) : 1;
      stripScales.push(scale);
      if (group)
        constants.push({
          strip: name,
          stage: 'Somme stéréo',
          settings: {
            pairGain: group.gain,
            branchLevelDb: branchDb,
            commandesCommunes: 'Valeurs initiales reprises sur chaque tranche. Réglages indépendants dans le portable.',
          },
        });
      const eq = values[0]?.params ?? { airDb: 0, presenceDb: 0, bodyDb: 0, bassDb: 0 };
      const vcf = values[1]?.params ?? { centerHz: 1000, filterQ: 0.707 };
      program.push(effects);
      strips.push([
        level(steps[0].settings.gain),
        eq.airDb,
        eq.presenceDb,
        eq.bodyDb,
        eq.bassDb,
        vcf.centerHz,
        vcf.filterQ,
        +(!!values[1] && !values[1].bypass),
        level(mix.volume),
        +(!!lane.mute || !!owner.mute || mix.mute),
        +!cue.mute,
      ]);
    } else {
      const ch = outputChannels[output],
        eq = steps[0].settings;
      check(
        outputDestinations[output] === null &&
          same(lane.destinations, [{ kind: 'physical', firstChannel: ch, width: 2 }]),
        'Une sortie physique stéréo est requise.',
      );
      first.push(ch);
      strips.push([
        0,
        (eq.high - 0.5) * 24,
        (eq.mid - 0.5) * 24,
        0,
        (eq.low - 0.5) * 24,
        1000,
        0.707,
        0,
        level(mix.volume),
        +!!lane.mute,
        0,
      ]);
    }
  }
  requireModel(
    first.every((n) => Number.isInteger(n) && n >= 1 && n <= 255) &&
      [first.slice(0, -2), first.slice(-2)].every((a) => new Set(a.flatMap((n) => [n, n + 1])).size === 2 * a.length),
    'Paires ASIO superposées ou hors plage 1–256.',
  );
  return { first, strips, constants, program, ...(stripScales.some((scale) => scale !== 1) && { stripScales }) };
}
