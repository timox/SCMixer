// The editor supplies circuit data only. Resolve every DSP using the local trusted catalogue.
import { readFileSync } from 'node:fs';
import { CircuitContent } from '../src/session/circuit-model.js';
import { portableModel } from '../src/session/portable.js';
import { filePlayerDefinition, filePreparationDefinition } from '../src/contract/file-player.js';

const content = CircuitContent.parse(JSON.parse(readFileSync(0, 'utf8')));
if (content.deliveryTarget !== 'vst3') throw Error('Choisissez un circuit VST3.');
const { graph } = portableModel({ content });
if (process.argv.includes('--sidechain') && !graph.host.sidechain) {
  process.stderr.write(
    'Aucun bus auxiliaire. Ajoutez un compresseur à sidechain externe ou une enveloppe auxiliaire.\n',
  );
  process.exit(1);
}
// Host readers live outside the graph. They never alter its lanes, controls or exported definitions.
const readers = [filePreparationDefinition(), filePlayerDefinition(graph.host.input.width, 'source')].map((d) => ({
  name: d.id,
  width: d.descriptor.outputs,
  faust: { id: d.id, sourceSha256: d.descriptor.sourceSha256 },
}));
process.stdout.write(JSON.stringify({ graph, readers }));
