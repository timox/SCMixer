import { evaluateTransfer } from './transfer-response.mjs';

// Contributions fréquentielles théoriques publiées par le moteur.
const floorDb = -120;
const tau = 2 * Math.PI;
const db = (magnitude) => (magnitude > 0 ? Math.max(floorDb, 20 * Math.log10(magnitude)) : floorDb);
const add = (a, b) => [a[0] + b[0], a[1] + b[1]];
const multiply = (a, b) => [a[0] * b[0] - a[1] * b[1], a[1] * b[0] + a[0] * b[1]];
const scale = (a, k) => [a[0] * k, a[1] * k];
const magnitude = (a) => Math.hypot(a[0], a[1]);
const square = (a) => multiply(a, a);

// Évalue le numérateur et le dénominateur en z⁻¹, puis effectue la division complexe.
function at(coefficients, phase) {
  const [b0, b1, b2, a0, a1, a2] = coefficients;
  const [c, s, c2, s2] = phase;
  const nr = b0 + b1 * c + b2 * c2,
    ni = b1 * s + b2 * s2;
  const dr = a0 + a1 * c + a2 * c2,
    di = a1 * s + a2 * s2;
  const norm = dr * dr + di * di;
  return [(nr * dr + ni * di) / norm, (ni * dr - nr * di) / norm];
}

function pass(high, hz, q, rate) {
  const w = (tau * hz) / rate,
    c = Math.cos(w),
    alpha = Math.sin(w) / (2 * q);
  const b = (high ? 1 + c : 1 - c) / 2;
  return [b, (high ? -2 : 2) * b, b, 1 + alpha, -2 * c, 1 - alpha];
}

function peak(hz, rq, gain, rate) {
  const w = (tau * hz) / rate,
    b1 = -2 * Math.cos(w);
  const a = 10 ** (gain / 40),
    alpha = (Math.sin(w) * rq) / 2;
  return [1 + alpha * a, b1, 1 - alpha * a, 1 + alpha / a, b1, 1 - alpha / a];
}

function shelf(high, hz, rs, gain, rate) {
  const w = (tau * hz) / rate,
    c = Math.cos(w),
    a = 10 ** (gain / 40);
  const alpha = (Math.sin(w) / 2) * Math.sqrt(Math.max(0, (a + 1 / a) * (rs - 1) + 2));
  const k = 2 * Math.sqrt(a) * alpha,
    s = high ? -1 : 1;
  return [
    a * (a + 1 - s * (a - 1) * c + k),
    s * 2 * a * (a - 1 - s * (a + 1) * c),
    a * (a + 1 - s * (a - 1) * c - k),
    a + 1 + s * (a - 1) * c + k,
    -s * 2 * (a - 1 + s * (a + 1) * c),
    a + 1 + s * (a - 1) * c - k,
  ];
}

function phaseAt(hz, rate) {
  const w = (-tau * hz) / rate,
    c = Math.cos(w),
    s = Math.sin(w);
  return [c, s, c * c - s * s, 2 * c * s];
}

function spectrum(rate, points, sample) {
  if (!(rate > 0 && points >= 2)) return [];
  return Array.from({ length: points }, (_, i) => {
    const hz = 20 * 1000 ** (i / (points - 1));
    return Object.assign({ hz }, sample(hz, phaseAt(hz, rate)));
  });
}

function filterModel(stage) {
  const r = stage.response;
  if (!r || (r.minHzControl && !Number.isFinite(stage[r.minHzControl]))) return null;
  if (r.kind === 'moog') return r;
  if (r.kind !== 'biquad' || ![1, 2].includes(r.sections)) return null;
  if (r.fixedQ !== undefined && (!(r.fixedQ > 0) || !Number.isFinite(r.fixedQ) || r.qTransform)) return null;
  return !r.qTransform || r.qTransform === 'sqrt' ? r : null;
}

function cutoffHz(stage) {
  const r = filterModel(stage);
  if (!r) return NaN;
  const low = stage.minHz ?? 20;
  const hz = low * ((stage.maxHz ?? 20000) / low) ** (stage.freq ?? 0);
  return r.minHzControl ? Math.max(hz, stage[r.minHzControl]) : hz;
}

function filterSample(stage, high, rate) {
  if (!stage.enabled || stage.inserted === false) return () => 0;
  const r = filterModel(stage);
  if (!r) return () => NaN;
  const cutoff = cutoffHz(stage),
    mul = stage.mul ?? 1;
  if (r.kind === 'moog') {
    return (hz) => {
      const z4 = square(square([1, hz / cutoff]));
      return db(mul / magnitude(add(z4, [stage.gain ?? 0, 0])));
    };
  }
  const q = r.fixedQ ?? stage.q ?? 1;
  const coefficients = pass(high, cutoff, r.qTransform === 'sqrt' ? Math.sqrt(q) : q, rate);
  return (_, phase) => db(magnitude(at(coefficients, phase)) ** r.sections * mul);
}

function filterResponse(hp, lp, rate, points) {
  const high = filterSample(hp, true, rate),
    low = filterSample(lp, false, rate);
  return spectrum(rate, points, (hz, phase) => {
    const row = {},
      h = high(hz, phase),
      l = low(hz, phase);
    if (Number.isFinite(h)) row.hpDb = h;
    if (Number.isFinite(l)) row.lpDb = l;
    if (Number.isFinite(h) && Number.isFinite(l)) row.db = Math.max(floorDb, h + l);
    return row;
  });
}

function lr4(lowMid, midHigh, rate) {
  const sections = [
    pass(false, lowMid, Math.SQRT1_2, rate),
    pass(true, lowMid, Math.SQRT1_2, rate),
    pass(false, midHigh, Math.SQRT1_2, rate),
    pass(true, midHigh, Math.SQRT1_2, rate),
  ];
  return (phase) => {
    const [l1, h1, l2, h2] = sections.map((section) => square(at(section, phase)));
    return [multiply(l1, add(l2, h2)), multiply(h1, l2), multiply(h1, h2)];
  };
}

function crossoverResponse(stage, rate, points) {
  const bands = lr4(stage.lowMidFreq ?? 0, stage.midHighFreq ?? 0, rate);
  const gain = (key) => (stage[key + '1Mul'] ?? 1) * (stage[key + '2Mul'] ?? 1);
  const gains = [gain('lowLp'), gain('midHp') * gain('midLp'), gain('highHp')];
  return spectrum(rate, points, (_, phase) => {
    const [l, m, h] = bands(phase).map((value, i) => scale(value, gains[i]));
    return {
      low: db(magnitude(l)),
      mid: db(magnitude(m)),
      high: db(magnitude(h)),
      sum: db(magnitude(add(add(l, m), h))),
    };
  });
}

function eqBandDb(eq, key) {
  return ((eq[key] ?? 0) * 2 - 1) * (eq.rangeDb ?? 12);
}

// Mêmes formules que ~mxEqPointCoefs (sc/source-defs.scd) : une section, ou deux pour un passe-haut ou
// un passe-bas raide (Q réparti par racine carrée). Renvoie la liste des sections en série.
function extraFilter(eq, band, rate) {
  const hz = Math.min(eq[band + 'Freq'] ?? 0, rate * 0.45);
  const w = (tau * hz) / rate,
    sine = Math.sin(w);
  const rq = 2 * Math.sinh(((Math.LN2 / 2) * (eq[band + 'Bandwidth'] ?? 0) * w) / sine);
  const q = Math.max(0.01, eq[band + 'Q'] ?? Math.SQRT1_2),
    gain = eq[band + 'Gain'] ?? 0;
  if (eq[band + 'HighPass'] || eq[band + 'LowPass']) {
    const steep = !!eq[band + 'Steep'];
    const section = pass(!!eq[band + 'HighPass'], hz, steep ? Math.sqrt(q) : q, rate);
    return steep ? [section, section] : [section];
  }
  if (eq[band + 'LowShelf'] || eq[band + 'HighShelf']) {
    // Même borne que ~mxEqPointCoefs : radicande ≥ 0,04, pôles toujours à l'intérieur du cercle unité.
    const a = 10 ** (gain / 40);
    return [shelf(!!eq[band + 'HighShelf'], hz, Math.max(1 / q, 1 - 1.96 / (a + 1 / a)), gain, rate)];
  }
  if (!eq[band + 'BandPass'] && !eq[band + 'Notch']) return [peak(hz, rq, gain, rate)];
  const alpha = (sine * rq) / 2,
    b1 = -2 * Math.cos(w);
  return [eq[band + 'BandPass'] ? [alpha, 0, -alpha, 1 + alpha, b1, 1 - alpha] : [1, b1, 1, 1 + alpha, b1, 1 - alpha]];
}

function eqResponse(eq, rate, points) {
  const names = ['low', 'mid', 'high'];
  const filters = [
    shelf(false, eq.lowFreq ?? 0, eq.lowRs ?? 1, eqBandDb(eq, 'low'), rate),
    peak(eq.midFreq ?? 0, eq.midRq ?? 1, eqBandDb(eq, 'mid'), rate),
    shelf(true, eq.highFreq ?? 0, eq.highRs ?? 1, eqBandDb(eq, 'high'), rate),
  ];
  const solo = names.some((key) => eq[key + 'Solo']);
  const isolated = solo || names.some((key) => eq[key + 'Mute']);
  const split = isolated ? lr4(eq.lowMidFreq ?? 250, eq.midHighFreq ?? 4000, rate) : null;
  const extras = [];
  for (let i = 1; eq['band' + i + 'Enabled'] !== undefined; ++i) {
    const key = 'band' + i;
    if (eq[key + 'Enabled']) extras.push([key, extraFilter(eq, key, rate)]);
  }
  return spectrum(rate, points, (_, phase) => {
    const branches = split ? split(phase) : null,
      row = {};
    let total = isolated ? [0, 0] : [1, 0];
    names.forEach((key, i) => {
      let value = scale(at(filters[i], phase), eq[key + 'Mul'] ?? 1);
      if (branches) value = eq[key + 'Mute'] || (solo && !eq[key + 'Solo']) ? [0, 0] : multiply(value, branches[i]);
      row[key] = db(magnitude(value));
      total = isolated ? add(total, value) : multiply(total, value);
    });
    for (const [key, sections] of extras) {
      const value = sections.map((section) => at(section, phase)).reduce(multiply);
      row[key] = db(magnitude(value));
      total = multiply(total, value);
    }
    row.db = eq.bypass || eq.inserted === false ? 0 : db(magnitude(total));
    return row;
  });
}

function highPassResponse(stage, rate, points) {
  const filter = pass(true, stage.hz ?? 0, Math.SQRT1_2, rate);
  return spectrum(rate, points, (_, phase) => ({
    db: stage.enabled ? db(magnitude(at(filter, phase)) * (stage.mul ?? 1)) : 0,
  }));
}

export function filterPair(stages, processing, variants, rate, count) {
  const pair = {};
  for (const [key, descriptor] of Object.entries(stages)) {
    const slot = descriptor.ui?.filter;
    if (!slot) continue;
    const value = processing[key];
    const model = descriptor.synthDefs?.find((entry) => entry.id === value?.model);
    pair[slot] = Object.assign({}, value, {
      response: variants?.[key] ? null : model?.response,
    });
  }
  return filterResponse(pair.highpass ?? {}, pair.lowpass ?? {}, rate, count);
}

function chainResponse(stages, processing, variants, source, rate, count) {
  const filters = source ? filterPair(stages, processing, variants, rate, count) : [];
  const rows = spectrum(rate, count, () => ({}));
  for (let i = 0; i < rows.length; i++) {
    if (source) Object.assign(rows[i], filters[i]);
    else rows[i].db = 0;
  }
  function accumulate(samples, field, target) {
    for (let i = 0; i < rows.length; i++) {
      if (Number.isFinite(rows[i][target])) rows[i][target] = Math.max(floorDb, rows[i][target] + samples[i][field]);
    }
  }
  const items = Object.entries(stages).filter(([key]) => processing[key]);
  function apply(kind, side) {
    for (const [key, descriptor] of items) {
      if (descriptor.ui?.graph !== kind || (descriptor.ui.signal === 'side') !== side) continue;
      // Étage absent de scsynth (couloir vide) : aucune contribution à la réponse.
      if (processing[key]?.inserted === false) continue;
      const target = side ? 'sideDb' : 'db';
      if (variants?.[key]) {
        for (const row of rows) delete row[target];
        continue;
      }
      const crossover = kind === 'crossoverResponse';
      const value = crossover ? processing[key].crossover : processing[key];
      accumulate(evaluate(kind, [value, rate, count]), crossover ? 'sum' : 'db', target);
    }
  }
  apply('eqResponse', false);
  if (source) apply('crossoverResponse', false);
  else {
    apply('highPassResponse', false);
    for (const row of rows) if (Number.isFinite(row.db)) row.sideDb = row.db;
    apply('highPassResponse', true);
  }
  return rows;
}

export function evaluate(kind, args) {
  switch (kind) {
    case 'chainResponse':
      return chainResponse(...args);
    case 'filterResponse':
      return filterResponse(...args);
    case 'eqResponse':
      return eqResponse(...args);
    case 'crossoverResponse':
      return crossoverResponse(...args);
    case 'highPassResponse':
      return highPassResponse(...args);
    case 'compressorCurve':
    case 'clipperCurve':
    case 'limiterCurve':
      return evaluateTransfer(kind, args);
    case 'cutoffHz':
      return cutoffHz(...args);
    case 'eqBandDb':
      return eqBandDb(...args);
    case 'stageDb':
      return filterSample(args[0], args[1], args[3])(args[2], phaseAt(args[2], args[3]));
    default:
      throw new Error('Famille de courbe inconnue : ' + kind);
  }
}
