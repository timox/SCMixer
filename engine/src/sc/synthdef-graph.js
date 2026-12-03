import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { ApiError } from '../contract/errors.js';

const exporter = fileURLToPath(new URL('../../sc/synthdef-graph.scd', import.meta.url));
const scPath = (filename) => JSON.stringify(filename.replaceAll('\\', '/'));

// A large multichannel definition exceeds an OSC datagram. Only the completion status crosses OSC.
export async function readSynthDefGraph(name, query) {
  if (!/^[A-Za-z_][A-Za-z0-9_]{0,127}$/.test(name)) {
    throw new ApiError('VALIDATION', 400, 'Nom de SynthDef invalide.');
  }
  const dir = await fs.mkdtemp(path.join(os.tmpdir(), 'scmixer-ugens-'));
  const filename = path.join(dir, 'nodes.jsonl');
  try {
    const status = await query(`${scPath(exporter)}.load.value(${JSON.stringify(name)}, ${scPath(filename)})`);
    if (status === 'missing') throw new ApiError('NOT_FOUND', 404, 'Définition compilée indisponible.');
    if (status !== 'ok') throw new ApiError('SC_COMMAND_FAILED', 502, 'Lecture des UGens non confirmée.');
    const rows = (await fs.readFile(filename, 'utf8')).trimEnd();
    const nodes = rows ? rows.split(/\r?\n/).map((row, id) => {
      const [ugen, rate, inputs] = JSON.parse(row);
      return { id, name: ugen, rate, inputs: inputs.map((input) => {
        if (Array.isArray(input)) return { node: input[0], output: input[1] };
        const number = Number(input);
        return { value: Number.isFinite(number) ? number : input };
      }) };
    }) : [];
    return { synthDef: name, nodes };
  } finally {
    await fs.rm(dir, { recursive: true, force: true });
  }
}
