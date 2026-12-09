import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { graphStages } from '../contract/descriptors.js';
import { graphSourceRange } from '../contract/dsp-source.js';
import { ApiError } from '../contract/errors.js';

const exporter = fileURLToPath(new URL('../../sc/synthdef-graph.scd', import.meta.url));
const scPath = (filename) => JSON.stringify(filename.replaceAll('\\', '/'));

const calculationRates = { audio: 'ar', control: 'kr', scalar: 'ir', demand: 'dr' };
function constant(value) {
  const number = Number(value);
  return Number.isFinite(number) ? number : value;
}

// A large multichannel definition exceeds an OSC datagram. Only the completion status crosses OSC.
export async function readSynthDefGraph(name, query, variant) {
  if (!/^[A-Za-z_][A-Za-z0-9_]{0,127}$/.test(name)) {
    throw new ApiError('VALIDATION', 400, 'Nom de SynthDef invalide.');
  }
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-ugens-'));
  const filename = path.join(dir, 'nodes.jsonl');
  try {
    const status = await query(`${scPath(exporter)}.load.value(${JSON.stringify(name)}, ${scPath(filename)})`);
    if (status === 'missing') throw new ApiError('NOT_FOUND', 404, 'Définition compilée indisponible.');
    if (status !== 'ok') throw new ApiError('SC_COMMAND_FAILED', 502, 'Lecture des UGens non confirmée.');
    const rows = (await fs.readFile(filename, 'utf8'))
      .trimEnd()
      .split(/\r?\n/)
      .map((row) => JSON.parse(row));
    const controls = rows.shift().map(([name, index, rate, values, node, output]) => ({
      name,
      index,
      rate,
      node: node >= 0 ? node : null,
      output: output >= 0 ? output : null,
      setting: null,
      default: values.length === 1 ? constant(values[0]) : values.map(constant),
    }));
    const nodes = rows.map(([index, className, operator, rate, outputs, inputs, stage, region]) => ({
      id: index,
      index,
      stage: stage || null,
      sourceRange: graphSourceRange(region),
      className,
      operator: operator || null,
      name: operator ? `${className} (${operator})` : className,
      rate,
      calculationRate: calculationRates[rate],
      outputs,
      inputs: inputs.map(([argument, source]) => ({
        argument: argument || null,
        ...(Array.isArray(source) ? { node: source[0], output: source[1] } : { value: constant(source) }),
      })),
    }));
    const stages = graphStages(name, controls, nodes, variant);
    return { synthDef: name, nodes, controls, stages };
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
}
