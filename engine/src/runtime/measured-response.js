import { isDeepStrictEqual } from 'node:util';
import { ApiError } from '../contract/errors.js';
import { sourceControls, outputControls } from '../contract/controls.js';
import { sourceStageOrder, OUTPUT_GRAPH_ORDER } from '../contract/chains.js';
import { STAGE_LABELS } from '../contract/descriptors.js';
import { defaultSourceProcessing, defaultOutput } from '../contract/schemas.js';
import { synthDefEntry } from '../contract/synthdef-catalog.js';
import { setSourceStage, setSourceBand, setOutputStage } from '../session/session-model.js';
import { toScEvent } from '../sc/commands.js';
import { laneBandBusCount } from '../sc/lane-splitters.js';
import { measuredMarks, responsePoints } from './impulse-spectrum.js';

export function previewSession(session, target, output, overrides) {
  let snapshot = session;
  try {
    for (const [stage, patch] of Object.entries(overrides)) {
      if (!output && stage === 'bandCompressor') {
        for (const [band, fields] of Object.entries(patch))
          snapshot = setSourceBand(snapshot, target, band, fields, true);
      } else {
        snapshot = output
          ? setOutputStage(snapshot, target, stage, patch, true)
          : setSourceStage(snapshot, target, stage, patch, true);
      }
    }
  } catch (error) {
    throw new ApiError('VALIDATION', 422, error.message);
  }
  return snapshot;
}

export function responseSettings(session, target, output, overrides = {}) {
  const original = output ? session.outputs[target] : session.sources.find((s) => s.id === target);
  if (!original) throw new ApiError('NOT_FOUND', 404, 'Cible inconnue : ' + target);
  const snapshot = previewSession(session, target, output, overrides);
  const preview = {};
  const settings = output ? snapshot.outputs[target] : snapshot.sources.find((s) => s.id === target).processing;
  const changed = new Set(Object.keys(overrides));
  for (const stage of changed) {
    const value = settings[stage];
    if (['bandCompressor', 'compressor', 'limiter', 'inputCompressor', 'clipper'].includes(stage)) continue;
    const slot = stage;
    const changes = (preview[slot] ??= {});
    const fields = output ? outputControls(stage, value) : sourceControls(stage, value);
    for (const [name, val] of Object.entries(fields))
      if (typeof val === 'number' || typeof val === 'boolean') changes[name] = val;
    if (!output && stage === 'input')
      preview.inputGain = { gain: value.gain, dcBlock: value.dcBlock ?? false, controlLag: value.controlLag };
    if (!output && ['hp', 'lp'].includes(stage)) {
      changes.enabled = value.enabled;
      changes.present = Number(value.inserted);
      const variant = original.variants?.[stage];
      if (!variant || variant.model !== value.model)
        changes.definition = synthDefEntry(stage, value.model).def.replace('{width}', original.width);
    }
    if (!output && stage === 'eq') changes.definition = 'mx_eq_' + original.width;
  }
  const defaults = output ? defaultOutput() : defaultSourceProcessing();
  const excluded = [];
  function describe(stage, value, id, scope, baseline, variant, bypassed = false) {
    const off = bypassed || value.inserted === false || value.enabled === false || value.bypass === true;
    if (stage === 'laneFile') {
      const playing = !off && value.playing && !!value.path;
      if (playing) excluded.push({ stage: id, reason: 'filePlayer' });
      return {
        stage: id,
        label: 'Lecteur de fichier',
        neutral: !playing,
        summary: playing ? value.path.split(/[\\/]/).at(-1) : '',
      };
    }
    if (stage === 'laneRecord') return { stage: id, label: 'Enregistreur de fichier', neutral: true, summary: '' };
    if (stage === 'laneTone') {
      const emitting = !off && value.emitting;
      if (emitting) excluded.push({ stage: id, reason: 'testSignal' });
      return {
        stage: id,
        label: 'Signal de test',
        neutral: !emitting,
        summary: emitting ? value.frequency + ' Hz' : '',
      };
    }
    const active =
      !off &&
      (stage === 'bandCompressor'
        ? ['low', 'mid', 'high'].some((b) => !value[b].bypass)
        : stage === 'pitch'
          ? value.blend > -1
          : ['compressor', 'limiter', 'clipper', 'inputCompressor'].includes(stage));
    if (active) excluded.push({ stage: id, reason: stage === 'pitch' ? 'timeVarying' : 'nonLinear' });
    const neutral = off || (!variant && isDeepStrictEqual(value, baseline));
    let summary = '';
    if (!neutral && value.hz !== undefined) summary = value.hz + ' Hz';
    else if (!neutral && ['hp', 'lp'].includes(stage)) {
      const mapped = value.minHz * (value.maxHz / value.minHz) ** value.freq;
      const floor = synthDefEntry(stage, value.model)?.response?.minHzControl;
      const hz = floor ? Math.max(mapped, value[floor]) : mapped;
      summary = (variant?.name || value.model) + ' · ' + Math.round(hz) + ' Hz';
    }
    return {
      stage: id,
      label: STAGE_LABELS[scope][stage] ?? (stage === 'laneClip' ? 'Écrêteur' : stage),
      summary,
      neutral,
    };
  }
  const native = (stage) =>
    describe(stage, settings[stage], stage, output ? 'output' : 'source', defaults[stage], original.variants?.[stage]);
  const lane = snapshot.lanes?.find((l) => (output ? l.outputId : l.sourceId) === target);
  const sourceDefaults = output ? defaultSourceProcessing() : defaults;
  function describeSteps(steps, band = false, bypassed = false) {
    return steps.flatMap((s) => {
      if (s.type === 'splitter')
        return s.bands.flatMap((b) =>
          describeSteps(snapshot.lanes.find((l) => l.id === b.laneId)?.steps ?? [], true, bypassed || s.bypass),
        );
      if (s.type !== 'processing') return [];
      return band || s.custom
        ? [describe(s.stage, s.settings, s.id, 'source', sourceDefaults[s.stage], s.variantId, bypassed || s.bypass)]
        : [native(s.stage)];
    });
  }
  const stages = lane
    ? describeSteps(lane.steps)
    : (output ? OUTPUT_GRAPH_ORDER : sourceStageOrder(snapshot, target)).map(native);
  const width = output ? 2 : original.width;
  return {
    preview,
    stages,
    excluded,
    width,
    requiredAudioBuses: 6 + width * (1 + laneBandBusCount(snapshot.lanes ?? [], lane?.steps ?? [])),
  };
}

export function previewCode(preview) {
  const parts = [];
  for (const [stage, { definition, ...values }] of Object.entries(preview)) {
    if (definition && !/^mx_[A-Za-z0-9_]+$/.test(definition)) throw Error('Nom de SynthDef invalide.');
    const event = toScEvent(values);
    parts.push(
      stage + ': ' + (definition ? event + '.put(\\definition, ' + JSON.stringify(definition) + '.asSymbol)' : event),
    );
  }
  return '(' + parts.join(', ') + ')';
}

export function measuredResponse(wave, { target, revision, sampleRate, output, points: count, stages, excluded }) {
  const points = responsePoints(wave, sampleRate, output, count);
  const neutral = points.every(
    (p) => p.mid !== null && Math.abs(p.mid) <= 0.1 && (!output || (p.side !== null && Math.abs(p.side) <= 0.1)),
  );
  const marks = measuredMarks(points);
  if (output) marks.push(...measuredMarks(points, 'side'));
  const contributors = stages.filter((s) => !s.neutral && !excluded.some((e) => e.stage === s.stage));
  if (contributors.length === 1) {
    for (const mark of marks) mark.stage = contributors[0].stage;
  }
  return { target, revision, sampleRate, method: 'impulse', points, marks, stages, excluded, neutral };
}
