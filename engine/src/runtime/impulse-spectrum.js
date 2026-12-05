// Réponse impulsionnelle stéréo, échantillons float32 produits par scsynth -N.
export const impulseFrames = 16384;
const amplitude = 0.1;
export const warmupFrames = 4096;

// Une excitation commune puis, pour une sortie, une excitation en opposition de phase.
export function excitation(output, sampleRate) {
  const count = (warmupFrames + impulseFrames) * (output ? 2 : 1);
  const bytes = Buffer.alloc(44 + count * 8);
  bytes.write('RIFF'); bytes.writeUInt32LE(bytes.length - 8, 4);
  bytes.write('WAVEfmt ', 8); bytes.writeUInt32LE(16, 16);
  bytes.writeUInt16LE(3, 20); bytes.writeUInt16LE(2, 22);
  bytes.writeUInt32LE(sampleRate, 24); bytes.writeUInt32LE(sampleRate * 8, 28);
  bytes.writeUInt16LE(8, 32); bytes.writeUInt16LE(32, 34);
  bytes.write('data', 36); bytes.writeUInt32LE(count * 8, 40);
  for (const [frame, sign] of [[warmupFrames, 1], ...(output ? [[2 * warmupFrames + impulseFrames, -1]] : [])]) {
    bytes.writeFloatLE(amplitude, 44 + frame * 8);
    bytes.writeFloatLE(sign * amplitude, 48 + frame * 8);
  }
  return bytes;
}

function transform(real) {
  const n = real.length, imag = new Float64Array(n);
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1;
    while (j & bit) { j ^= bit; bit >>= 1; }
    j ^= bit;
    if (i < j) [real[i], real[j]] = [real[j], real[i]];
  }
  for (let size = 2; size <= n; size *= 2) {
    for (let k = 0; k < size / 2; k++) {
      const angle = -2 * Math.PI * k / size, c = Math.cos(angle), s = Math.sin(angle);
      for (let a = k; a < n; a += size) {
        const b = a + size / 2, x = c * real[b] - s * imag[b], y = s * real[b] + c * imag[b];
        real[b] = real[a] - x; imag[b] = imag[a] - y;
        real[a] += x; imag[a] += y;
      }
    }
  }
  return real.map((r, k) => Math.hypot(r, imag[k]) / amplitude);
}

function spectrum(bytes, rate, output) {
  if (bytes.toString('ascii', 8, 12) !== 'WAVE') throw Error('Rendu WAV invalide.');
  let data, format;
  for (let p = 12; p + 8 <= bytes.length;) {
    const name = bytes.toString('ascii', p, p + 4), size = bytes.readUInt32LE(p + 4);
    if (name === 'fmt ') format = bytes.subarray(p + 8, p + 8 + size);
    if (name === 'data') data = bytes.subarray(p + 8, p + 8 + size);
    p += 8 + size + size % 2;
  }
  if (!format || format.readUInt16LE(0) !== 3 || format.readUInt16LE(2) !== 2 ||
      format.readUInt32LE(4) !== rate || format.readUInt16LE(14) !== 32 ||
      !data || data.length < (warmupFrames + impulseFrames) * (output ? 16 : 8))
    throw Error('Format ou durée inattendue du rendu SuperCollider.');
  function channel(start, project) {
    const sample = i => project(data.readFloatLE(i * 8), data.readFloatLE(i * 8 + 4));
    const baseline = sample(start - 1);
    return transform(Float64Array.from({length:impulseFrames}, (_, k) => sample(start + k) - baseline));
  }
  if (output) return [channel(warmupFrames, (l,r) => (l+r)/2),
    channel(warmupFrames * 2 + impulseFrames, (l,r) => (l-r)/2)];
  const left = channel(warmupFrames, l => l), right = channel(warmupFrames, (_, r) => r);
  return [left.map((l,k) => Math.hypot(l,right[k]))];
}

export function responsePoints(wave, sampleRate, output, count) {
  const spectra = spectrum(wave, sampleRate, output), upper = Math.min(20000, sampleRate / 2);
  function decibels(bins, hz) {
    const k = hz * impulseFrames / sampleRate, half = 2 ** (1 / 48);
    const lo = Math.ceil(k / half), hi = Math.min(impulseFrames / 2, Math.floor(k * half));
    let magnitude = 0;
    if (hi < lo) {
      const i = Math.floor(k);
      magnitude = bins[i] + (bins[i + 1] - bins[i]) * (k - i);
    } else {
      for (let i = lo; i <= hi; i++) magnitude += bins[i] ** 2;
      magnitude = Math.sqrt(magnitude / (hi - lo + 1));
    }
    return magnitude > 0 ? 20 * Math.log10(magnitude) : null;
  }
  return Array.from({length:count}, (_, index) => {
    const hz = 20 * (upper / 20) ** (index / (count - 1));
    return {hz,mid:decibels(spectra[0],hz), ...(output && {side:decibels(spectra[1],hz)})};
  });
}

export function measuredMarks(points, channel = 'mid') {
  const marks = [], extrema = [];
  for (let i = 1; i < points.length; i++) {
    const a = points[i-1], b = points[i], c = points[i+1];
    const x = a[channel], y = b[channel];
    if (!Number.isFinite(x) || !Number.isFinite(y)) continue;
    if ((x < -3) !== (y < -3)) {
      const hz = a.hz * (b.hz / a.hz) ** ((-3 - x) / (y - x));
      marks.push({kind:'cutoff',hz,db:-3,channel});
    }
    const z = c?.[channel];
    if (!Number.isFinite(z)) continue;
    const peak = y > 1 && x < y && z < y, dip = y < -1 && x > y && z > y;
    if (peak || dip) extrema.push({kind:peak ? 'peak' : 'dip',hz:b.hz,db:y,index:i,channel});
  }
  for (const {index,...mark} of extrema) {
    // Une ondulation numérique sur un plateau de gain ne constitue pas un repère.
    const distinct = p => Number.isFinite(p[channel]) &&
      (mark.kind === 'peak' ? mark.db - p[channel] : p[channel] - mark.db) > 1;
    if (points.slice(0,index).some(distinct) && points.slice(index+1).some(distinct)) marks.push(mark);
  }
  return marks;
}
