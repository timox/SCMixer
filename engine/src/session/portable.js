import { isDeepStrictEqual as same } from 'node:util';
import { STAGE_LABELS } from '../contract/descriptors.js';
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

const usedSteps = (lane) => lane.steps.filter((step) => !step.bypass || step.custom || step.variant);

function stepLabel(step, kind) {
  return (
    step.variant?.name || STAGE_LABELS[kind]?.[step.stage] || STAGE_LABELS.source[step.stage] || step.stage || step.type
  );
}

// Only numeric controls cross the Actions boundary. Never ship a formula, path or source name.
export function portableModel({ content }) {
  const { sources, lanes, outputChannels, outputDestinations } = content;
  const reference = storedSession(fourStereoSession(emptySession()));
  const problems = [];
  const sourceStages = usedSteps(reference.lanes[0]);
  const outputStages = usedSteps(reference.lanes[4]);
  if (!outputDestinations)
    problems.push('Enregistrez la session avec « Enregistrer comme modèle » pour conserver les sorties.');
  const pairSplits = new Map(
    lanes
      .filter((lane) => lane.kind === 'source')
      .flatMap((lane) => {
        const split = lane.steps.find((step) => step.type === 'splitter' && step.mode === 'pairs');
        return split ? [[lane.sourceId, split]] : [];
      }),
  );
  const pairBranches = new Map();
  if (sources.length !== 4 && !pairSplits.size)
    problems.push(
      `Mixer attend quatre sources distinctes, chacune avec une paire stéréo. Sources dans ce modèle : ${sources.length}.`,
    );

  for (const [index, source] of sources.entries()) {
    const name = source.name || 'Source ' + (index + 1);
    const split = pairSplits.get(source.id);
    if (split) {
      const pairs = split.bands.map(({ laneId }, i) => {
        const input = source.inputs[i];
        const channels = input ? `${input.first}–${input.first + 1}` : `paire ${i + 1}`;
        pairBranches.set(laneId, channels);
        return channels;
      });
      problems.push(
        `« ${name} » · ${pairs.length} tranches stéréo (${pairs.join(', ')}) séparées puis sommées. Le générateur Mixer actuel attend des sources séparées.`,
      );
    } else if (source.inputs.length !== 1 || source.inputs[0].width !== 2 || source.inputs[0].feed) {
      problems.push(
        `« ${name} » doit avoir une seule paire d’entrée stéréo physique (groupes d’entrée dans le modèle : ${source.inputs.length}).`,
      );
    }
  }
  for (const lane of lanes) {
    const channels = pairBranches.get(lane.id);
    const name = channels ? `Paire ${channels}` : lane.name || lane.id;
    if (lane.kind === 'bus') problems.push(`Couloir de transit « ${name} » non disponible dans Mixer.`);
    const base = lane.kind === 'source' || channels ? sourceStages : lane.kind === 'output' ? outputStages : [];
    const split = pairSplits.get(lane.sourceId);
    for (const step of lane.steps) {
      if (split && (step.id === split.id || (step.type === 'sum' && step.splitterId === split.id))) continue;
      if (step.type !== 'processing') {
        const label = step.type === 'vst3' ? 'VST3 « ' + step.plugin.name + ' »' : 'Routage en plusieurs branches';
        problems.push(`« ${name} » · ${label} non disponible dans Mixer.`);
      } else if (
        (!step.bypass || step.custom || step.variant) &&
        !base.some((ref) => ref.stage === step.stage && ref.model === step.model && !!ref.variant === !!step.variant)
      ) {
        problems.push(`« ${name} » · ${stepLabel(step, lane.kind)} non disponible dans Mixer.`);
      }
    }
  }
  if (lanes.length !== 6 && !problems.length)
    problems.push(
      `Mixer attend les quatre couloirs d’entrée, Master et Cue. Couloirs dans ce modèle : ${lanes.length}.`,
    );
  requireModel(!problems.length, problems.join('\n'));

  const first = [],
    strips = [],
    constants = [];
  for (let i = 0; i < 6; i++) {
    const source = sources[i],
      output = ['master', 'cue'][i - 4];
    const lane = lanes.find((l) =>
      source ? l.kind === 'source' && l.sourceId === source.id : l.kind === 'output' && l.outputId === output,
    );
    const name = source ? 'Platine ' + (i + 1) : output;
    const label = source ? source.name || name : output === 'master' ? 'Master' : 'Cue';
    const check = (ok, why) => requireModel(ok, label + ' · ' + why);
    check(lane && !lane.sidechainSourceId, 'Couloir absent ou sidechain.');
    check(!lane.solo, 'Solo non pris en charge. Retirez le solo avant de sauvegarder le modèle.');
    const expected = reference.lanes[i];
    const steps = usedSteps(lane),
      base = usedSteps(expected);
    check(
      steps.length === base.length,
      'Chaîne Mixer attendue · ' +
        base.map((step) => stepLabel(step, lane.kind)).join(' → ') +
        '. Chaîne enregistrée · ' +
        steps.map((step) => stepLabel(step, lane.kind)).join(' → ') +
        '.',
    );
    const values = [];
    for (const [j, step] of steps.entries()) {
      check(
        !step.channels || (step.channels.first === 1 && step.channels.width === 2),
        'Le traitement ' + step.stage + ' doit couvrir toute la paire stéréo.',
      );
      const ref = base[j];
      check(
        step.stage === ref.stage &&
          step.model === ref.model &&
          !!step.variant === !!ref.variant &&
          (step.bypass === ref.bypass || (j === 2 && source)),
        'Ordre ou contournement incompatible · ' +
          stepLabel(step, lane.kind) +
          '. Attendu à cet endroit · ' +
          stepLabel(ref, lane.kind) +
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
        const exposed = j === 1 ? ['bassDb', 'bodyDb', 'presenceDb', 'airDb'] : ['centerHz', 'filterQ'];
        for (const c of v.controls) {
          if (exposed.includes(c.name)) continue;
          check(params[c.name] === c.default, 'Constante incompatible · ' + step.stage + ' · ' + c.name);
          fixed[c.name] = params[c.name];
        }
        values[j] = params;
      }
      const settings = { ...ref.settings };
      const keys =
        step.stage === 'mix'
          ? source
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
    if (source) {
      first.push(source.inputs[0].first);
      const cue = lane.destinations.find((d) => d.laneId === 'lane-cue');
      check(
        cue && same(lane.destinations, [expected.destinations[0], { ...expected.destinations[1], mute: cue.mute }]),
        'Master et Cue à 0 dB requis.',
      );
      const eq = values[1],
        vcf = values[2];
      strips.push([
        level(steps[0].settings.gain),
        eq.airDb,
        eq.presenceDb,
        eq.bodyDb,
        eq.bassDb,
        vcf.centerHz,
        vcf.filterQ,
        +!steps[2].bypass,
        level(mix.volume),
        +(!!lane.mute || mix.mute),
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
      [first.slice(0, 4), first.slice(4)].every((a) => new Set(a.flatMap((n) => [n, n + 1])).size === 2 * a.length),
    'Paires ASIO superposées ou hors plage 1–256.',
  );
  return { first, strips, constants };
}
