import { parseSpectrumPoint } from '../contract/lanes.js';

const FLOOR_DB = -120;
const OUTPUTS = [
  ['master', 'left'],
  ['master', 'right'],
  ['cue', 'left'],
  ['cue', 'right'],
];

/** Amplitude linéaire vers dBFS ; 0, -Infinity, NaN et valeurs non finies donnent le plancher. */
export function toDb(value) {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) return FLOOR_DB;
  return Math.max(FLOOR_DB, 20 * Math.log10(n));
}

function channelLevels(peaks, rms) {
  return peaks.map((peak, i) => ({ peakDb: toDb(peak), rmsDb: toDb(rms[i]) }));
}

function maxOf(values) {
  let max = 0;
  for (const v of values) {
    const n = Number(v);
    if (Number.isFinite(n) && n > max) max = n;
  }
  return max;
}

/**
 * Convertit les messages OSC de mesure de sclang en événements de l'API.
 * `handle` renvoie null pour tout message non reconnu ou invalide (jamais d'exception).
 */
export class MeterRelay {
  #resolveSourceId;
  #resolveInputs;

  constructor(resolveSourceId, resolveInputs) {
    this.#resolveSourceId = resolveSourceId;
    this.#resolveInputs = resolveInputs;
  }

  handle(message) {
    try {
      const { address, args } = message ?? {};
      if (!Array.isArray(args)) return null;
      if (address === '/mx/source-meter') return this.#source(args);
      if (address === '/mx/output-meter') return this.#output(args);
      if (address === '/mx/gain-reduction') {
        const [owner, stage, band, gain] = args;
        if (
          typeof owner !== 'string' ||
          typeof stage !== 'string' ||
          !stage ||
          !Number.isInteger(band) ||
          band < -1 ||
          band > 2 ||
          !Number.isFinite(gain) ||
          gain < 0
        )
          return null;
        return { type: 'laneGainReduction', data: { owner, stage, band, reductionDb: Math.max(0, -toDb(gain)) } };
      }
      if (address === '/mx/lane-meter') {
        const [target, channel, ...samples] = args;
        if (
          typeof target !== 'string' ||
          !target ||
          !Number.isInteger(channel) ||
          channel < -1 ||
          !samples.length ||
          samples.length % 2 ||
          !samples.every((n) => Number.isFinite(n) && n >= 0)
        )
          return null;
        const { peaks, rms } = this.#pairs(args);
        const data = { target, channel, peakDb: toDb(maxOf(peaks)), rmsDb: toDb(maxOf(rms)) };
        if (channel === -1) data.channels = channelLevels(peaks, rms);
        return { type: 'laneMeter', data };
      }
      if (address === '/mx/output-clip') {
        const [, id, left, , right] = args;
        if (
          args.length !== 6 ||
          (id !== 0 && id !== 1) ||
          !Number.isFinite(left) ||
          !Number.isFinite(right) ||
          Math.max(left, right) <= 0
        )
          return null;
        return { type: 'outputClip', data: { output: id === 0 ? 'master' : 'cue' } };
      }
      if (address === '/mx/runtime') return this.#runtime(args);
      if (address === '/mx/spectrum') return this.#spectrum(args);
      if (address === '/mx/lane-spectrum') return this.#laneSpectrum(args);
      // Points de spectre reposés par sclang (ouverture ou retrait d'un insert VST3) : ceux qui n'ont pas de nœud.
      if (address === '/mx/lane-spectrum-placement')
        return args.every((a) => typeof a === 'string')
          ? { type: 'laneSpectrumPlacement', data: { unplaced: args } }
          : null;
      return null;
    } catch {
      return null;
    }
  }

  /** args : [nodeId, meterId, peak1, rms1, peak2, rms2, …] */
  #pairs(args) {
    const peaks = [];
    const rms = [];
    for (let i = 2; i + 1 < args.length; i += 2) {
      peaks.push(args[i]);
      rms.push(args[i + 1]);
    }
    return { peaks, rms };
  }

  #source(args) {
    const { peaks, rms } = this.#pairs(args);
    if (peaks.length === 0) return null;
    const sourceId = this.#resolveSourceId(args[1]);
    if (!sourceId) return null;
    const data = { sourceId, peakDb: toDb(maxOf(peaks)), rmsDb: toDb(maxOf(rms)), channels: channelLevels(peaks, rms) };
    const inputs = this.#resolveInputs?.(sourceId);
    if (inputs && inputs.reduce((n, input) => n + input.width, 0) === peaks.length) {
      let end = 0;
      data.inputs = inputs.map(({ id, width }) => {
        const start = end;
        end += width;
        return { inputId: id, peakDb: toDb(maxOf(peaks.slice(start, end))), rmsDb: toDb(maxOf(rms.slice(start, end))) };
      });
    }
    return { type: 'sourceMeter', data };
  }

  #output(args) {
    const { peaks, rms } = this.#pairs(args);
    const target = OUTPUTS[args[1]];
    if (!target || peaks.length === 0) return null;
    const [output, channel] = target;
    return { type: 'outputMeter', data: { output, channel, peakDb: toDb(maxOf(peaks)), rmsDb: toDb(maxOf(rms)) } };
  }

  #runtime(args) {
    if (args.length < 12) return null;
    const num = (v) => Number(v);
    const [cpuAvg, cpuPeak, synths, ugens, groups, req, actual, blockSize, hw, latencyMs, fail, replyAge] = args;
    return {
      type: 'engineRuntimeChanged',
      data: {
        cpuAvg: num(cpuAvg),
        cpuPeak: num(cpuPeak),
        synths: num(synths),
        ugens: num(ugens),
        groups: num(groups),
        sampleRateRequested: num(req),
        sampleRateActual: num(actual),
        blockSize: num(blockSize),
        hardwareBufferFrames: num(hw),
        latencyMs: num(latencyMs),
        lastFail: fail === '' || fail == null ? null : String(fail),
        // Secondes depuis la dernière réponse /status.reply de scsynth, converties en ms.
        scsynthReplyAgeMs: Math.round(num(replyAge) * 1000),
      },
    };
  }

  /** args : [point, 31 amplitudes] ; sclang a déjà converti le nœud d'analyse en point (« couloir[@étape] »). */
  #laneSpectrum(args) {
    const [point, ...values] = args;
    if (typeof point !== 'string' || !point || ![31, 33].includes(values.length) || !values.every(Number.isFinite))
      return null;
    const data = { ...parseSpectrumPoint(point), point, bands: values.slice(0, 31).map(toDb) };
    if (values.length === 33) {
      const [peak, power] = values.slice(31);
      data.peakDb = toDb(peak);
      if (power >= 0) data.momentaryLufs = power > 0 ? -0.691 + 10 * Math.log10(power) : null;
    }
    return { type: 'laneSpectrum', data };
  }

  #spectrum(args) {
    if (args.length !== 126) return null;
    const series = Array.from({ length: 4 }, (_, j) => args.slice(2 + j * 31, 33 + j * 31).map(toDb));
    return { type: 'masterSpectrum', data: { left: series[0], right: series[1], mid: series[2], side: series[3] } };
  }
}
