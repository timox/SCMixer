import catalog from '../contract/sc-dsp.json' with { type: 'json' };

// Chaque corps est une constante locale. Le texte complet est conservé dans la session
// et la fiche pour identifier précisément le calcul, y compris dans le portable.
const processors = new Map();
function define(id, body, describe) {
  const fields = catalog.effects.find((e) => e.id === id).parameters;
  const formula = '(' + body + ').value(dry, ' + fields.map((f) => f.name).join(', ') + ')';
  const spec = { id, body, fields, formula, describe };
  processors.set(formula, spec);
}
export function processorById(id) {
  return [...processors.values()].find((p) => p.id === id);
}
export function processorFor(key) {
  return processors.get(key);
}

define(
  'scmixer.maximizer',
  `{ |signal, boostDb, thresholdDb, peakMs, slowMs, ceilingDb|
  var x = signal * boostDb.dbamp;
  var peak = x.asArray.collect({ |c| c.abs }).reduce({ |a,b| a.max(b) });
  var fast = LagUD.ar(peak, 0, peakMs * 0.001);
  var slow = LagUD.ar(peak, slowMs * 0.001, slowMs * 0.001);
  var detector = peak.max(fast).max(slow).max(thresholdDb.dbamp);
  x * (ceilingDb.dbamp / detector)
}`,
  (call) => {
    for (const key of ['boostDb', 'thresholdDb', 'ceilingDb']) call('dbamp', [[key]]);
    call('LagUD.ar', [['peak'], ['0'], ['peakMs', ' * 0.001']]);
    call('LagUD.ar', [['peak'], ['slowMs', ' * 0.001'], ['slowMs', ' * 0.001']]);
    call('max', [['peak'], ['fast.max(slow).max(thresholdDb.dbamp)']]);
    call('abs', [['c']]);
    call('asArray', [['x']]);
  },
);

// Pôles du prototype analogique, puis transformation de fréquence. En bande,
// chaque paire donne deux sections dont les rayons sont réciproques.
// SOS attend les coefficients de rétroaction avec le signe déjà inversé.
define(
  'scmixer.digitalFilter',
  `{ |signal, hz, quality, rippleDb, inertiaMs, shape, design|
  var y = signal, lag = inertiaMs * 0.001;
  var f = LagUD.kr(hz, lag, lag);
  var k = ((f / SampleRate.ir()).min(0.499) * pi).tan;
  var mode = shape.round(1), model = design.round(1);
  var band = Select.kr(mode, [0,1,1,0]), invert = mode > 1;
  var size = Select.kr(model,[2,4,8,4,8]), n = size / (1 + band);
  var single = model < 1, cheb = model > 2;
  var ie = 1 / ((rippleDb.dbamp.squared - 1).sqrt);
  var beta = (ie + (ie.squared + 1).sqrt).log / n;
  var re = Select.kr(cheb,[1,beta.sinh]), im = Select.kr(cheb,[1,beta.cosh]);
  4.do { |i|
    var index = Select.kr(band,[i,i.div(2)]).min((n * 0.5) - 0.5);
    var angle = ((index + 0.5) * pi) / n;
    var a = angle.sin * re, b = angle.cos * im;
    var mag = a.squared + b.squared, scale = Select.kr(invert,[1,mag]);
    var u = a / (2 * quality * scale), v = b / (2 * quality * scale);
    var t = u.squared - v.squared - 1, h = 2 * u * v;
    var radius = (t.squared + h.squared).sqrt;
    var real = u + ((radius + t).max(0) * 0.5).sqrt;
    var imag = v + ((radius - t).max(0) * 0.5).sqrt;
    var norm = real.squared + imag.squared;
    var factor = if(i.odd,{1 / norm},{1});
    var damping = Select.kr(band,[a / scale, real * factor]);
    var pole = Select.kr(band,[mag / scale.squared,norm * factor.squared]);
    var d = k * Select.kr(single,[2 * damping,1 / quality]);
    var e = k.squared * Select.kr(single,[pole,1]);
    var mid = (k / quality) * Select.kr(single,[mag.sqrt,1]);
    var high = invert, center = Select.kr(mode,[0,mid,0,0]);
    var low = Select.kr(mode,[e,0,k.squared,0]);
    var on = size > (2 * i), g = on / (1 + d + e);
    y = SOS.ar(y, ((high + center + low) * g) + (1 - on),
      2 * (low - high) * g, (high - center + low) * g,
      2 * (1 - e) * g, (d - 1 - e) * g);
  };
  y * Select.kr(cheb,[1,rippleDb.neg.dbamp])
}`,
  (call) => {
    for (const op of ['sqrt', 'squared', 'log', 'sinh', 'cosh', 'tan', 'sin', 'cos', 'neg'])
      call(op, [
        [
          {
            sqrt: 'mag',
            squared: 'a',
            log: 'ie + (ie.squared + 1).sqrt',
            sinh: 'beta',
            cosh: 'beta',
            tan: 'angle de précompensation',
            sin: 'angle',
            cos: 'angle',
            neg: 'rippleDb',
          }[op],
        ],
      ]);
    call('round', [['design'], ['1']]);
    call('round', [['shape'], ['1']]);
    call('max', [['radius + t'], ['0']]);
    call('min', [['f / SampleRate.ir()'], ['0.499']]);
    call('LagUD.kr', [['hz'], ['inertiaMs', ' * 0.001'], ['inertiaMs', ' * 0.001']]);
    call('SampleRate.ir', []);
    call('Select.kr', [['design', '.round(1)'], ['[2,4,8,4,8]']]);
    call('Select.kr', [['shape', '.round(1)'], ['[0,1,1,0]']]);
    call('dbamp', [['rippleDb', '.neg']]);
    const pole = ['pôles (', 'hz', ', ', 'quality', ', ', 'rippleDb', ', ', 'design', ', ', 'shape', ')'];
    call('SOS.ar', [['y'], pole, pole, pole, pole, pole]);
  },
);
