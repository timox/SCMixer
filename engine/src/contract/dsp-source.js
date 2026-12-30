import { readFileSync } from 'node:fs';

const sourceFile = 'sc/source-defs.scd';
const outputFile = 'sc/graph.scd';
const vstFile = 'sc/vst-host.scd';
const matrixFile = 'sc/lane-matrix.scd';
const laneFile = 'sc/lane-splitters.scd';
const auditionFile = 'sc/circuit-audition.scd';
const beatFile = 'sc/beat.scd';
const spectrumFile = 'sc/lane-spectrum.scd';
const marker = /^\s*\/\/ dsp:(begin|end) ([A-Za-z][A-Za-z0-9_]*(?:\{width\})?)\s*$/;

export function readDspRegions(contents, file, locations) {
  const regions = new Map();
  let open = null;
  const newline = contents.includes('\r\n') ? '\r\n' : '\n';
  for (const [index, line] of contents.split(/\r?\n/).entries()) {
    const match = marker.exec(line);
    if (!match) {
      if (/^\s*\/\/ dsp:/.test(line)) throw new Error(`${file}:${index + 1} : marqueur DSP invalide.`);
      open?.lines.push(line);
      continue;
    }

    const [, action, id] = match;
    const location = `${file}:${index + 1}`;
    if (action === 'begin') {
      if (open) throw new Error(`${location} : extrait DSP ${open.id} encore ouvert.`);
      if (regions.has(id)) throw new Error(`${location} : extrait DSP dupliqué (${id}).`);
      open = { id, lines: [], location, from: index + 2 };
      continue;
    }
    if (open?.id !== id) throw new Error(`${location} : fin d’extrait DSP inattendue (${id}).`);
    const code = open.lines.join(newline).trim();
    if (!code) throw new Error(`${open.location} : extrait DSP vide (${id}).`);
    regions.set(id, code);
    if (locations) {
      // La plage doit suivre le texte après trim(), y compris entre deux extraits.
      const from = open.from + open.lines.findIndex((line) => line.trim());
      locations.set(id, { file, from, to: from + code.split(newline).length - 1 });
    }
    open = null;
  }
  if (open) throw new Error(`${open.location} : extrait DSP sans fin (${open.id}).`);
  return regions;
}

const graphRanges = new Map();

function registerGraphRanges(contents, file) {
  let open;
  for (const [index, line] of contents.split(/\r?\n/).entries()) {
    const marker = /^\s*\/\/ graph:(begin|end) (\w+)\s*$/.exec(line);
    if (!marker) continue;
    const [, action, id] = marker;
    if (action === 'begin' && !open && !graphRanges.has(id)) {
      open = { id, from: index + 2 };
    } else if (action === 'end' && open?.id === id && index >= open.from) {
      graphRanges.set(id, { file, from: open.from, to: index });
      open = undefined;
    } else throw new Error(`${file}:${index + 1} : délimitation de provenance DSP invalide (${id}).`);
  }
  if (open) throw new Error(`${file} : région de provenance DSP sans fin (${open.id}).`);
}

export const graphSourceRange = (id) => graphRanges.get(id) ?? null;

const locations = new Map();
const files = new Map(
  [sourceFile, outputFile, vstFile, laneFile, matrixFile, spectrumFile, beatFile, auditionFile].map((file) => {
    const contents = readFileSync(new URL(`../../${file}`, import.meta.url), 'utf8');
    registerGraphRanges(contents, file);
    return [file, readDspRegions(contents, file, locations)];
  }),
);

function sc(source, ...ids) {
  if (
    ids.some((id) =>
      files
        .get(locations.get(id)?.file ?? source)
        ?.get(id)
        ?.includes('~mxChannelRoute.('),
    )
  ) {
    ids.unshift('mxChannelRoute');
  }
  const blocks = ids.map((id) => {
    const code = files.get(locations.get(id)?.file ?? source)?.get(id);
    if (!code) throw new Error(`Extrait DSP introuvable dans ${source} : ${id}.`);
    return code;
  });
  return { source, code: blocks.join('\n\n'), sourceRanges: ids.map((id) => locations.get(id)) };
}

export const SOURCE_SNIPPETS = {
  input: sc(sourceFile, 'mx_in_{width}', 'mx_inputGain_{width}'),
  inputGain: sc(sourceFile, 'mx_inputGain_{width}'),
  inputCompressor: sc(sourceFile, 'mxLinkedControl', 'mxCompanderGain', 'mxBandCompress', 'mx_inputCompressor_{width}'),
  smoothing: sc(sourceFile, 'mxSmoothWave', 'mx_smoothing_{width}'),
  eq: sc(sourceFile, 'mxLR4Bands', 'mxEqPointCoefs', 'mxEqChain', 'mx_eq_{width}'),
  pitch: sc(sourceFile, 'mx_pitch_{width}'),
  mix: sc(sourceFile, 'mx_mix_{width}'),
  bandCompressor: sc(sourceFile, 'mxLR4Bands', 'mxCompanderGain', 'mxBandCompress', 'mx_dyn_{width}'),
  crossover: sc(sourceFile, 'mxLR4Bands', 'mx_dyn_{width}'),
};

export const VST_SNIPPETS = Object.fromEntries([...files.get(vstFile).keys()].map((name) => [name, sc(vstFile, name)]));
export const LANE_SNIPPETS = {
  mx_audition_key: sc(auditionFile, 'mxLinkedControl', 'mx_audition_key'),
  ...Object.fromEntries(
    [laneFile, matrixFile, spectrumFile, beatFile].flatMap((file) =>
      [...files.get(file).keys()].map((name) => [name, sc(file, name)]),
    ),
  ),
  'mx_laneClip_{width}': sc(laneFile, 'mxLaneClip'),
  'mx_laneFile_{width}': sc(laneFile, 'mxLaneFile'),
  'mx_laneClip2x_{width}': sc(laneFile, 'mxLaneClip'),
  mx_beatClick: sc(beatFile, 'beatManual', 'beatClock', 'mx_beatClick'),
  mx_output_writer: sc(outputFile, 'mx_output_writer'),
  mx_output_reader: sc(outputFile, 'mx_output_reader'),
};

const outputBase = sc(outputFile, 'mxOutputDef');
export const OUTPUT_SNIPPETS = {
  mix: outputBase,
  eq: sc(sourceFile, 'mxLR4Bands', 'mxEqPointCoefs', 'mxEqChain'),
  infraHpf: outputBase,
  sideHpf: outputBase,
  clipper: sc(outputFile, 'mxMeasuredGain', 'mxOutputDef'),
};

export function modelSnippet(catalog, model) {
  return sc(catalog.snippet.file, ...catalog.snippet.shared, model.def);
}

export function modelDefinition(catalog, model) {
  return sc(catalog.snippet.file, model.def).code;
}
