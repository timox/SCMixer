import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

// One SCMixer-owned Faust source, shared by source and insert definitions.
// This internal definition is deliberately absent from the VST3 effect catalogue.
export function filePlayerDefinition(width, kind = 'player') {
  if (!['player', 'source'].includes(kind)) throw Error('Définition de lecteur FAUST inconnue.');
  if (!Number.isInteger(width) || width < 1 || width > 16) throw Error('Largeur du lecteur FAUST invalide.');
  const source =
    readFileSync(new URL('../../faust/file-player.lib', import.meta.url), 'utf8').replaceAll('\r\n', '\n') +
    `\nprocess = ${kind === 'source' ? 'fileSignal' : 'player'}(${width});\n`;
  const parameter = (id, value, min, max, step) => ({ id, default: value, min, max, step });
  return {
    id: `scmixer.file-${kind}.${width}`,
    source,
    descriptor: {
      inputs: kind === 'source' ? 0 : width,
      ...(kind === 'source' && { purpose: 'fileSource' }),
      outputs: width,
      sourceSha256: createHash('sha256').update(source, 'utf8').digest('hex'),
      compilerOptions: ['-double'],
      resources: [{ id: 'file', type: 'soundfile' }],
      observations: [
        { id: 'position', min: 0, max: 1000000000000 },
        { id: 'active', min: 0, max: 1 },
        { id: 'ended', min: 0, max: 1 },
        ...(kind === 'source'
          ? [
              { id: 'paddingFrames', min: 0, max: 1000000000000 },
              { id: 'cycle', min: 0, max: 1000000000000 },
              { id: 'gridTempo', min: 20, max: 999 },
              { id: 'gridPhase', min: 0, max: 1 },
            ]
          : []),
      ],
      parameters: [
        parameter('ready', 0, 0, 1, 1),
        parameter('playing', 0, 0, 1, 1),
        parameter('loop', 0, 0, 1, 1),
        ...(kind === 'player' ? [parameter('replace', 1, 0, 1, 1), parameter('level', 1, 0, 1000000, 0.0001)] : []),
        parameter('seek', 0, 0, 1000000000000, 0.000001),
        parameter('seekSerial', 0, 0, 16777216, 1),
        ...(kind === 'source'
          ? [
              parameter('gridBpm', 120, 20, 999, 0.001),
              parameter('gridOffset', 0, -1000000000000, 1000000000000, 0.000001),
              parameter('gridFrozen', 0, 0, 1, 1),
            ]
          : []),
      ],
    },
  };
}

export function portableFilePlayer(id) {
  if (id === 'scmixer.file-preparation') return filePreparationDefinition();
  const match = /^scmixer\.file-(player|source)\.([1-9]|1[0-6])$/.exec(id);
  return match ? filePlayerDefinition(Number(match[2]), match[1]) : undefined;
}

// Channel preparation is audio DSP too: the decoder only rearranges samples.
// This stateless scalar sum/gain is reused for every channel group outside RT.
export function filePreparationDefinition() {
  const source = 'process = + : *(hslider("gain", 1, 0, 1, 0.000001));\n';
  return {
    id: 'scmixer.file-preparation',
    source,
    descriptor: {
      inputs: 2,
      outputs: 1,
      purpose: 'filePreparation',
      sourceSha256: createHash('sha256').update(source, 'utf8').digest('hex'),
      parameters: [{ id: 'gain', default: 1, min: 0, max: 1, step: 0.000001 }],
    },
  };
}
