import { createHash } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import { ApiError } from '../contract/errors.js';
import { nativeFaustEffect } from '../contract/faust-dsp.js';
import { portableGraph } from '../session/portable-graph.js';
import { wetDryGains } from './lane-splitters.js';
import { buildVariant } from './variant-code.js';

function reject(message) {
  throw new ApiError('VALIDATION', 400, message);
}
function symbol(name) {
  if (!/^[A-Za-z][A-Za-z0-9_]*$/.test(name)) reject('Nom de contrôle invalide.');
  return '\\' + name;
}
function number(value) {
  if (!Number.isFinite(value)) reject('Réglage audio invalide.');
  return String(value);
}
const array = (items) => '[' + items.join(',') + ']';

// SynthDesc builds a function whose arguments must start with a lowercase letter.
const faustControl = (key) => 'mxP_' + key;
function definition(d) {
  if (d.variant) return [symbol(d.name), '{' + buildVariant(d.variant, d.width) + '}'];
  if (d.faust) {
    const { id, sourceSha256, modulation = [] } = d.faust;
    const effect = nativeFaustEffect(id, d.faust.composition);
    if (!effect || effect.descriptor.sourceSha256 !== sourceSha256)
      reject('Version du traitement Faust incompatible · ' + id);
    const unit = symbol('MxF' + sourceSha256.slice(0, 24));
    const name = symbol('mx_f_' + createHash('sha256').update(JSON.stringify(d.faust)).digest('hex').slice(0, 24));
    const controls = effect.descriptor.parameters.map((p) => {
      const key = symbol(p.id);
      const mod = modulation.find((m) => m.parameter === p.id);
      let value = symbol(faustControl(p.id)) + '.kr(' + number(p.default) + ')';
      if (mod) {
        const source =
          mod.source === 'lfo'
            ? 'SinOsc.kr(' + number(mod.rateHz) + ')'
            : 'Amplitude.kr(In.ar(keyBus,1),' + number(mod.attackMs / 1000) + ',' + number(mod.releaseMs / 1000) + ')';
        value =
          '(' +
          value +
          ' + (' +
          symbol(faustControl('modDepth_' + p.id)) +
          '.kr(0) * ' +
          source +
          ')).clip(' +
          number(p.min) +
          ',' +
          number(p.max) +
          ')';
      }
      return key + ', ' + value;
    });
    return [
      name,
      '{ ~mxAuditionFaust.(' +
        name +
        ',' +
        unit +
        ',' +
        JSON.stringify(id) +
        ',{ |keyBus| IdentityDictionary.newFrom(' +
        array(controls) +
        ') }) }',
    ];
  }
  const name = symbol(d.name);
  if (d.name === 'mx_output_eq') return [name, '{ ~mxOutputDef.(\\mx_output_eq,\\eq) }'];
  if (d.name === 'mx_inputCompressor_' + d.width)
    return [name, '~mxSourceFactoriesFor.(' + d.width + ',[\\inputCompressor]).first[1]'];
  reject('Traitement indisponible en écoute · ' + d.name);
}

// Resolve links from the unmodified source values, even across parallel branches.
function linkedArgs(op, steps) {
  const values = { ...op.args };
  for (const link of op.parameterLinks ?? []) {
    const source = steps.get(link.sourceStep);
    const src = source.controls.find((c) => c.control === link.sourceControl);
    const dst = op.controls.find((c) => c.control === link.targetControl);
    const amount = (source.args[src.control] - src.min) / (src.max - src.min);
    values[dst.control] = Math.max(
      dst.min,
      Math.min(dst.max, values[dst.control] + link.depth * Math.max(0, Math.min(1, amount))),
    );
  }
  return op.family === 'wetDry' ? wetDryGains(values.wetPct) : values;
}

// The same ordered lanes, bus IDs and channel maps drive the editor and export.
export function auditionPlan(content) {
  if (content.deliveryTarget !== 'vst3' || !content.lanes.some((l) => l.kind === 'entry'))
    reject('Choisissez un circuit VST3.');
  const graph = portableGraph(content);
  if (graph.problems) reject(graph.problems.join('\n'));
  const defs = graph.defs.map(definition);
  const steps = new Map(graph.lanes.flatMap((l) => l.ops.map((op) => [op.id, op])));
  const buses = new Map();
  const widths = [];
  for (const lane of graph.lanes) {
    buses.set(lane.id, widths.length);
    for (let i = 0; i <= lane.busCount; i++) widths.push(lane.width);
  }
  const nodes = [],
    settings = [];
  const add = (name, io, args, bypass = false) => {
    nodes.push(array([name, array(io)]));
    settings.push([Object.entries(args).flatMap(([k, v]) => [symbol(k), number(v)]), !bypass]);
  };
  const factories = new Map(defs);
  for (const id of graph.order) {
    const lane = graph.lanes.find((l) => l.id === id);
    const base = buses.get(id);
    for (const op of lane.ops) {
      // The audition key player already gates the detector via ~mxAuditionKey.
      if (op.kind === 'laneMeter' || op.kind === 'sidechain') continue;
      let name = defs[op.def]?.[0];
      if (!name) {
        if (!['laneTap', 'laneSum', 'laneSelect'].includes(op.kind)) reject('Opération inconnue · ' + op.kind);
        name = symbol('mx_' + op.kind + '_' + lane.width);
        factories.set(name, '~mxLaneFactories.(' + lane.width + ').detect { |e| e[0] == ' + symbol(op.kind) + ' }[1]');
      }
      const bus = base + op.bus;
      const io =
        op.kind === 'inputCompressor' || op.kind === 'faust'
          ? ['\\bus', bus, '\\keyBus', -1]
          : name === '\\mx_output_eq'
            ? ['\\in', bus, '\\out', bus]
            : ['\\bus', bus];
      for (const field of ['left', 'right']) if (op[field] !== undefined) io.push(symbol(field), base + op[field]);
      const args = linkedArgs(op, steps);
      add(
        name,
        io,
        graph.defs[op.def]?.faust
          ? Object.fromEntries(Object.entries(args).map(([k, v]) => [faustControl(k), v]))
          : args,
        op.bypass,
      );
    }
    for (const send of lane.destinations) {
      for (const { from, to } of send.channelMap) {
        const gain = lane.mute || send.mute ? 0 : 10 ** (send.levelDb / 20);
        nodes.push(array(['\\mx_lane_send', array(['\\in', base, from - 1, '\\out', buses.get(send.lane), to - 1])]));
        settings.push([['\\level', number(gain)], true]);
      }
    }
  }
  return {
    structure: {
      widths,
      nodes,
      factories: [...factories].map(array),
      entry: buses.get(graph.host.input.lane),
      exit: buses.get(graph.host.output.lane),
      aux: !!graph.host.sidechain,
    },
    settings,
  };
}

const controls = ([args, enabled]) => array([array(args), enabled]);
export function startCode(plan, { host, key, channels }) {
  const { widths, nodes, factories, entry, exit, aux } = plan.structure;
  if (key && !aux) reject('Ce circuit ne possède pas de bus auxiliaire.');
  return (
    '~mxAuditionStart.(' +
    [
      array(widths),
      array(nodes),
      array(factories),
      entry,
      exit,
      array(plan.settings.map(controls)),
      JSON.stringify(host),
      JSON.stringify(key),
      channels,
    ].join(',') +
    ')'
  );
}
export function changeCode(previous, next) {
  if (!isDeepStrictEqual(previous.structure, next.structure))
    reject('Routage ou traitements modifiés. Relancez l’écoute.');
  const changes = [];
  next.settings.forEach((value, i) => {
    if (!isDeepStrictEqual(previous.settings[i], value)) changes.push(array([i, controls(value)]));
  });
  return changes.length ? '~mxAuditionSet.(' + array(changes) + ')' : '';
}
