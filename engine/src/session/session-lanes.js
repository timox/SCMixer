import { isDeepStrictEqual } from 'node:util';
import { SOURCE_GRAPH_ORDER, OUTPUT_GRAPH_ORDER } from '../contract/chains.js';

function processingStep(owner, laneId, stage, scope, previous) {
  const settings = scope === 'source' ? owner.processing[stage] : owner[stage];
  const variant = owner.variants?.[stage];
  const bypass = settings.inserted === false || settings.enabled === false || settings.bypass === true
    || (stage === 'bandCompressor' && ['low','mid','high'].every(b => settings[b].bypass))
    || (stage === 'pitch' && settings.blend === -1 && settings.level === 1);
  return {id:previous?.id ?? `step-${laneId}-${stage}`, type:'processing', stage,
    model:variant?.model ?? settings.model ?? (stage === 'limiter' ? 'Limiter' : stage),
    ...(variant && {variantId:variant.id}), bypass, settings:structuredClone(settings)};
}

function processingSteps(owner, laneId, scope, saved) {
  const order = scope === 'source' ? SOURCE_GRAPH_ORDER : OUTPUT_GRAPH_ORDER;
  if (!saved) return order.map(stage => processingStep(owner,laneId,stage,scope));
  // Respect the stored order and all steps outside the fixed chain. Only the first
  // occurrence of each legacy stage is addressed by the old API.
  const remaining = new Set(order);
  return [...saved.steps.map(step => step.type === 'processing' && remaining.delete(step.stage)
    ? processingStep(owner,laneId,step.stage,scope,step) : structuredClone(step)),
    ...[...remaining].map(stage => processingStep(owner,laneId,stage,scope))];
}

function cueSend(laneId, gain) {
  return {kind:'lane',laneId,levelDb:gain > 0 ? 20 * Math.log10(gain) : 0,mute:gain === 0};
}

function versionLane(lane, previous, saved) {
  if (!previous) return {...lane,revision:saved?.revision ?? 1};
  const {revision,...content} = previous;
  return {...lane,revision:isDeepStrictEqual(content,lane) ? revision : Math.max(revision+1,saved?.revision ?? 1)};
}

/** Project the fixed controls into their persisted lane slots; the previous confirmed state owns revisions. */
export function synchronizeLanes(session, previous = session) {
  const saved = session.lanes ?? [];
  const originals = previous.lanes ?? [];
  const find = (rows, key, value) => rows.find(lane => lane[key] === value);
  const outputId = id => find(saved,'outputId',id)?.id ?? 'lane-' + id;
  const outputs = ['master','cue'].map(output => {
    const old = find(saved,'outputId',output), id = outputId(output);
    const lane = {id,kind:'output',outputId:output,name:old?.name ?? (output === 'master' ? 'Master' : 'Cue'),
      steps:processingSteps(session.outputs[output],id,'output',old),
      destinations:[{kind:'physical',firstChannel:session.outputChannels[output],width:2}]};
    return versionLane(lane, find(originals,'outputId',output),old);
  });
  const sources = session.sources.map(source => {
    const old = find(saved,'sourceId',source.id), id = old?.id ?? 'lane-' + source.id;
    const gain = source.processing.mix.cue;
    const cue = cueSend(outputId('cue'),gain);
    const original = previous.sources.find(s => s.id === source.id);
    let destinations = old?.destinations ?? [{kind:'lane',laneId:outputId('master'),levelDb:0,mute:false},cue];
    if (original && gain !== original.processing.mix.cue) {
      destinations = destinations.filter(d => d.kind !== 'lane' || d.laneId !== cue.laneId);
      destinations = [...destinations,cue];
    }
    const lane = {id,kind:'source',sourceId:source.id,name:source.name || source.id,
      steps:processingSteps(source,id,'source',old),destinations:structuredClone(destinations)};
    return versionLane(lane,find(originals,'sourceId',source.id),old);
  });
  const buses = saved.filter(l => l.kind === 'bus').map(({revision,...lane}) =>
    versionLane(lane,originals.find(l => l.id === lane.id),{revision}));
  return {...session,lanes:[...sources,...buses,...outputs]};
}
