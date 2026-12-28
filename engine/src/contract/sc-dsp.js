// Reviewed, offline SC-DSP snapshot. Session files still pass through the variant grammar.
import { processorById } from '../sc/simple-processors.js';
import { formulaFunctions } from '../sc/formula-functions.js';
import catalog from './sc-dsp.json' with { type: 'json' };
import { defaultSourceProcessing, ProcessingVariantSnapshot } from './schemas.js';
import { variantDefName } from './variant-identity.js';
import { HostGainMax } from './variant-controls.js';
import { argument } from './synthdef-catalog.js';
import { catalogCalls } from './dsp-calls.js';

function variant(effect) {
  // Reuse the channel-preserving ~mxPassDef envelope. The variant replaces the whole
  // expression, including the filter. No native LPF runs in series with the effect.
  const id = 'variant-' + effect.uuid;
  const formula = processorById(effect.id)?.formula ?? effect.expression.replace(/\binput\b/g, 'dry');
  const controls = effect.parameters.map(({ name, min, max, default: value }) => ({ name, min, max, default: value }));
  return ProcessingVariantSnapshot.parse({
    id,
    scope: 'source',
    stage: 'lp',
    model: 'LPF',
    native: false,
    name: 'SC-DSP - ' + effect.name,
    note: [
      effect.description,
      'SC-DSP ' + catalog.version,
      effect.id,
      effect.author,
      effect.license,
      effect.source,
    ].join(' · '),
    settings: { ...defaultSourceProcessing().lp, model: 'LPF', inserted: true, enabled: true },
    formula,
    controls,
    def: variantDefName(id, 'source', formula, controls),
  });
}

const entries = catalog.effects.map(variant);
const volumeId = 'variant-' + catalog.effects.find((effect) => effect.id === 'scmixer.volume').uuid;
export const supportsHostGainMax = (id) => id === volumeId;
export function laneEffects() {
  return entries.map(({ id, stage, name, scope }) => ({ id, stage, name, scope }));
}

export function effectCategory(id) {
  return id && catalog.effects.find((effect) => 'variant-' + effect.uuid === id)?.category;
}

export function laneEffect(id, deliveryTarget) {
  const match = entries.find(
    (entry, i) => entry.id === id && (deliveryTarget !== 'vst3' || catalog.effects[i].vst3 === true),
  );
  return match && structuredClone(match);
}

// Le modèle hôte fixe la plage de l'unique gain existant. Les anciennes sélections
// gardent la même définition ; une nouvelle plage change son empreinte uniquement.
export function hostLaneEffect(id, gainMax) {
  const match = laneEffect(id, 'vst3');
  if (gainMax === undefined) return match;
  if (!match || !supportsHostGainMax(id) || !HostGainMax.safeParse(gainMax).success) return undefined;
  match.controls[0].max = gainMax;
  match.def = variantDefName(match.id, match.scope, match.formula, match.controls);
  return match;
}

const fn = (name, ...parameters) => ({ name, parameters });
const fixed = (name, impact) => argument(name, 'fixed', impact);
const input = (name) => argument(name, 'signal', 'Signal entrant du couloir, traité canal par canal.');
const derived = (name, key, impact) => argument(name, 'derived', impact, [key]);
const unity = fixed('mul', 'Gain unitaire par défaut.');
const zero = fixed('add', 'Aucun décalage en sortie par défaut.');
const adverb = fixed('adverb', 'Aucun adverbe de diffusion explicite.');

// Les réglages portent les noms de l’effet. Les arguments gardent les noms SuperCollider
// pour que la fiche puisse relier une entrée de l’aide locale au réglage correspondant.
function effectFunctions(effect) {
  function direct(name, key) {
    const parameter = effect.parameters.find((p) => p.name === key);
    return argument(name, 'direct', parameter.help, [key]);
  }
  function scale(method, key, min, max, low, high, curve) {
    return fn(
      'UGen.' + method,
      direct('this', key),
      fixed('inMin', 'Borne basse en entrée : ' + min),
      fixed('inMax', 'Borne haute en entrée : ' + max),
      fixed('outMin', 'Valeur à la borne basse : ' + low),
      fixed('outMax', 'Valeur à la borne haute : ' + high),
      ...(curve === undefined ? [] : [fixed('curve', 'Courbure de la compensation : ' + curve)]),
      fixed('clip', 'Par défaut, minmax borne les deux extrémités de la plage.'),
    );
  }
  switch (effect.id) {
    case 'gfx.lpf':
    case 'gfx.hpf':
    case 'gfx.rlpf':
    case 'gfx.rhpf': {
      const filter = effect.id.slice(4).toUpperCase();
      return [
        fn(
          filter + '.ar',
          input('in'),
          direct('freq', 'hz'),
          ...(filter.startsWith('R') ? [direct('rq', 'resQ')] : []),
          derived('mul', 'levelDb', 'Gain de sortie en amplitude calculé par dbamp à partir du niveau en dB.'),
          zero,
        ),
        fn('AbstractFunction.dbamp', direct('this', 'levelDb')),
      ];
    }
    case 'gfx.soft':
    case 'gfx.tanh':
      return [
        fn(
          effect.id === 'gfx.soft' ? 'AbstractFunction.softclip' : 'AbstractFunction.tanh',
          argument('this', 'derived', 'Le signal est multiplié par drive puis décalé de bias avant saturation.', [
            'drive',
            'bias',
          ]),
        ),
        scale('lincurve', 'drive', 1, 99, 1, 0.01, -5),
      ];
    case 'sleet.dc':
      return [fn('LeakDC.ar', input('in'), direct('coef', 'coef'), unity, zero)];
    case 'sleet.ring':
      return [
        fn(
          'AbstractFunction.ring1',
          input('this'),
          derived('function', 'ringf', 'L’oscillateur module le signal et conserve le son direct.'),
          adverb,
        ),
        fn(
          'SinOsc.ar',
          derived('freq', 'ringf', 'Fréquence en Hz calculée par linexp.'),
          fixed('phase', 'Phase initiale nulle par défaut.'),
          unity,
          zero,
        ),
        scale('linexp', 'ringf', 0, 1, 0.001, 5000),
      ];
    case 'sleet.bitcrush':
      return [
        fn(
          'AbstractFunction.round',
          input('this'),
          derived(
            'function',
            'crush',
            'Pas de quantification obtenu par élévation de 0.5 à la puissance du nombre de bits moins un.',
          ),
          adverb,
        ),
        fn(
          'SimpleNumber.pow',
          fixed('this', 'Base 0.5.'),
          derived('aNumber', 'crush', 'Nombre de bits issu de linlin, diminué de un.'),
          adverb,
        ),
        scale('linlin', 'crush', 0, 1, 16, 2),
      ];
    case 'sleet.shaper':
      return [
        fn(
          'LeakDC.ar',
          derived(
            'in',
            'shape',
            'Signal saturé selon le coefficient 2 × shape / (1 − shape). Le filtre retire la composante continue.',
          ),
          fixed('coef', 'Coefficient par défaut de LeakDC au débit audio (0.995).'),
          unity,
          zero,
        ),
        fn(
          'AbstractFunction.abs',
          argument('this', 'signal', 'Valeur absolue du signal entrant utilisée au dénominateur de la saturation.'),
        ),
      ];
    default:
      throw new Error('Fiche SC-DSP manquante pour ' + effect.id);
  }
}

export const scDspSheets = Object.fromEntries(
  entries.map((entry, i) => {
    const effect = catalog.effects[i];
    const functions = effect.id.startsWith('scmixer.') ? formulaFunctions(entry) : effectFunctions(effect);
    const calls = catalogCalls(functions);
    return [
      entry.def,
      {
        id: effect.id,
        variantId: entry.id,
        name: effect.name,
        synthDef: entry.def,
        def: entry.def,
        summary: entry.note,
        label: entry.name,
        category: effect.category,
        ...(effect.vst3 === true && { vst3: true }),
        ...(supportsHostGainMax(entry.id) && { hostGainMax: true }),
        parameters: effect.parameters,
        functions,
        calls,
        code: entry.formula,
      },
    ];
  }),
);
