import { z } from 'zod';
import { createHash } from 'node:crypto';
import catalog from './faust-dsp.json' with { type: 'json' };
import { microSilenceEffect, microSilenceId } from './micro-silences.js';

// Generated, reviewed SC-DSP snapshot. This is native Faust, not a variant formula.
const userParameters = (effect) => effect.descriptor.parameters.filter((p) => p.role !== 'transport');
export const nativeFaustEffect = (id) => catalog.effects.find((effect) => effect.id === id) ?? microSilenceEffect(id);
export function nativeFaustValues(effect, profile) {
  if (profile !== undefined && !Object.hasOwn(effect.profiles, profile)) return null;
  return profile === undefined
    ? Object.fromEntries(userParameters(effect).map((p) => [p.id, p.default]))
    : { ...effect.profiles[profile].parameters };
}
export const nativeFaustFields = (effect) =>
  userParameters(effect).map((p) => ({
    ...p,
    key: p.id,
    label: p.id,
    type: 'number',
  }));
// A modulation targets an existing native Faust slider, not transport or an audio port.
const positiveFloat = z
  .number()
  .positive()
  .refine((value) => Number.isFinite(Math.fround(value)) && Math.fround(value) > 0);
const lfoTarget = z.strictObject({
  source: z.literal('lfo'),
  parameter: z.string().min(1),
  rateHz: positiveFloat,
});
// Milliseconds are compiled in seconds. Refuse values not representable as a positive Faust float.
const timeMs = z
  .number()
  .positive()
  .refine((value) => Number.isFinite(Math.fround(value / 1000)) && Math.fround(value / 1000) > 0);
const envelopeTarget = z.strictObject({
  source: z.literal('envelope'),
  parameter: z.string().min(1),
  attackMs: timeMs,
  releaseMs: timeMs,
});
export const NativeFaustModulations = z
  .array(
    z.discriminatedUnion('source', [
      lfoTarget.extend({ depth: z.number() }),
      envelopeTarget.extend({ depth: z.number() }),
    ]),
  )
  .min(1);
const modulationPlan = z.array(z.discriminatedUnion('source', [lfoTarget, envelopeTarget])).min(1);

// Current descriptors have a unique flat address for each parameter. The Faust modulation selector
// is the leaf label (the full JSON address does not select the slider).
function depthField(effect, target) {
  if (effect.descriptor.timing === 'microSilences') return null;
  const match = target.address.match(/^\/([^/]+)\/([^/]+)$/);
  if (!match || match[2] !== target.id || !/^[A-Za-z][A-Za-z0-9_]*$/.test(target.id)) return null;
  const id = 'modDepth_' + target.id;
  if (effect.descriptor.parameters.some((p) => p.id === id)) return null;
  const span = Math.fround(target.max - target.min);
  return {
    id,
    address: '/' + match[1] + '/' + id,
    min: -span,
    max: span,
    default: 0,
    step: target.step,
    unit: target.unit,
    scale: 'linear',
  };
}

export function nativeFaustModulation(effect, selections) {
  if (selections === undefined) return { plan: undefined, fields: [], args: {} };
  const targets = userParameters(effect);
  const known = new Map(targets.map((target, i) => [target.id, { target, i }]));
  const seen = new Set();
  const entries = [];
  for (const { source, parameter, rateHz, attackMs, releaseMs, depth } of selections) {
    const plan = source === 'lfo' ? { source, parameter, rateHz } : { source, parameter, attackMs, releaseMs };
    const found = known.get(parameter);
    if (!found || seen.has(parameter)) return null;
    seen.add(parameter);
    const field = depthField(effect, found.target);
    if (!field || (depth !== undefined && (depth < field.min || depth > field.max))) return null;
    entries.push({ ...found, plan, depth, field });
  }
  entries.sort((a, b) => a.i - b.i);
  return {
    plan: entries.map(({ plan }) => plan),
    descriptors: entries.map(({ field }) => field),
    fields: entries.map(({ target, field }) => ({
      ...field,
      key: field.id,
      label: 'Profondeur · ' + target.id,
      type: 'number',
      group: 'modulation',
    })),
    args: Object.fromEntries(
      entries.filter(({ depth }) => depth !== undefined).map(({ field, depth }) => [field.id, depth]),
    ),
  };
}

export function modulatedNativeFaust(effect, selections, auxWidth = 1) {
  // The missing width denotes the existing mono-key ABI, not a runtime fallback.
  if (auxWidth !== 1 && auxWidth !== 2) return null;
  if (selections === undefined) return auxWidth === 1 ? effect : null;
  if (!modulationPlan.safeParse(selections).success) return null;
  const modulation = nativeFaustModulation(effect, selections);
  if (!modulation) return null;
  const modifiers = modulation.plan.map(({ parameter, source, rateHz, attackMs, releaseMs }, i) => {
    const target = userParameters(effect).find((p) => p.id === parameter);
    const { id, min, max, step } = modulation.fields[i];
    const depth = `hslider("${id}", 0, ${min}, ${max}, ${step})`;
    const sum =
      source === 'lfo'
        ? `(_ + ${depth} * os.osc(${rateHz}))`
        : `(_, (an.amp_follower_ar(${attackMs / 1000},${releaseMs / 1000}) * ${depth}) : +)`;
    return `"${parameter}" : (${sum} : min(${target.max}) : max(${target.min}))`;
  });
  const external = modulation.plan.filter(({ source }) => source === 'envelope').length;
  // Spectral adapters currently accept at most one external control input; do not
  // silently change their FFT processing to fit the new host contract.
  if (auxWidth === 2 && (!external || effect.descriptor.spectral)) return null;
  const inputs = effect.descriptor.spectral ? 0 : effect.descriptor.inputs;
  // Reuse Low End's linked peak detector once, before the existing envelope
  // fan-out. Both aux channels reach Faust; the main signal is untouched.
  const linkedKey = auxWidth === 2 ? `(par(i,${inputs},_), (abs,abs : max)) : ` : '';
  const route = external
    ? `route(${inputs + 1},${inputs + external},${[
        ...Array.from({ length: external }, (_, i) => `(${inputs + 1},${i + 1})`),
        ...Array.from({ length: inputs }, (_, i) => `(${i + 1},${external + i + 1})`),
      ].join(',')}) : `
    : '';
  const root = effect.descriptor.parameters[0].address.split('/')[1];
  const source = `declare name "${root}";\nimport("stdfaust.lib");\noriginal = environment {\n${effect.source}\n};\nprocess = ${linkedKey}${route}[${modifiers.join(', ')} -> original.process];\n`;
  return {
    ...effect,
    source,
    descriptor: {
      ...effect.descriptor,
      inputs: effect.descriptor.inputs + (external ? auxWidth : 0),
      sourceSha256: createHash('sha256').update(source).digest('hex'),
      parameters: [...effect.descriptor.parameters, ...modulation.descriptors],
    },
  };
}

// The dictionary lists the optional generated functions as such; they are not base sliders.
function sliderFunction(p, purpose) {
  return {
    name: 'hslider',
    parameters: [
      { name: 'label', access: 'direct', impact: purpose + ' : ' + p.address, controls: [p.id] },
      ...['default', 'min', 'max', 'step'].map((key) => ({
        name: key,
        access: 'fixed',
        impact: String(p[key]),
        controls: [],
      })),
    ],
  };
}

// Descriptions of the reviewed original SC-VST revision, not audio constraints added by SCMixer.
const acidDetails = {
  'scvst.acid16': { dispersion: 'Dispersion de hauteur et de temps des quatre têtes de lecture.' },
  'scvst.acid19': { flou: 'Rayon du lissage spectral arrondi au bin entier.' },
  'scvst.acid20': { pulses: 'Nombre de pas arrondi pour le déclenchement de la redistribution.' },
  'scvst.acid21': { facteur: 'Rapport après modulation borné entre 0,35 et 3.' },
  'scvst.acid22': { cycles: 'Nombre de cycles arrondi pour le déplacement du peigne.' },
  'scvst.acid23': { etendue: 'Variation du rayon de lissage, ajouté au minimum puis arrondi au bin entier.' },
  'scvst.acid24': { seuil: 'Magnitude minimale pour retenir un maximum spectral local.' },
  'scvst.acid01': {
    base: 'La fréquence calculée est bornée à 60–12 000 Hz.',
    octaves: 'Le balayage calculé est borné à 60–12 000 Hz.',
  },
  'scvst.acid03': {},
  'scvst.acid04': { pulses: 'Nombre de pulsations arrondi à un entier dans le DSP.' },
  'scvst.acid05': {
    temps: 'Nombre arrondi à un entier avant calcul du délai.',
    balayage: 'Nombre arrondi à un entier ; fréquence calculée bornée à 12 000 Hz.',
    base: 'La fréquence calculée est bornée à 12 000 Hz.',
  },
  'scvst.acid11': {
    base: 'La fréquence calculée est bornée à 11 000 Hz.',
    balayage: 'Le balayage calculé est borné à 11 000 Hz.',
    pulses: 'Nombre de pulsations arrondi à un entier dans le DSP.',
  },
  'scvst.acid13': { pulses: 'Nombre de pulsations arrondi à un entier dans le DSP.' },
  'scvst.acid14': { pulses: 'Nombre de pulsations arrondi à un entier dans le DSP.' },
  'scvst.acid17': {
    bits: 'Nombre de bits arrondi à un entier avant quantification.',
    cycles: 'Nombre de cycles arrondi à un entier dans le DSP.',
    horloge: 'Cadence calculée bornée à 19 000 Hz.',
    profondeur: 'Cadence calculée bornée à 19 000 Hz.',
  },
  'scvst.acid18': { cycles: 'Nombre de cycles arrondi à un entier dans le DSP.' },
};

const directDetails = {
  'scvst.direct.compression-anticipee': {
    summary:
      'Détecteur sur l’entrée directe, signal traité retardé ; ratio fixe 4:1 au-dessus du seuil, relâchement fixe 120 ms.',
    attaqueMs:
      'Le même réglage 1–40 ms fixe l’attaque et le retard du signal traité (lookahead) ; le retard maximal réservé est 40 ms.',
    seuilDb: 'Pente 1 sous le seuil et 0,25 au-dessus. Ce compresseur ne promet pas un plafond de crête.',
  },
  'scvst.direct.compression-par-ratio': {
    summary: 'Compresseur sans plafond de crête explicite ; attaque fixe 10 ms, relâchement fixe 150 ms.',
    ratio: 'Pente au-dessus du seuil = 1/ratio ; à 1, pente unitaire.',
  },
  'scvst.direct.coupe-bande': {
    summary: 'Filtre coupe-bande BRF, sans commande de gain de sortie.',
    largeur:
      'Largeur de bande rejetée relative à la fréquence centrale (réciproque de Q), de 0,05 à 0,6 ; ce n’est pas une largeur en Hz.',
  },
  'scvst.direct.derive-continue': {
    summary:
      'Décalage puis saturation tanh avant suppression de la composante continue (LeakDC) ; tanh ne constitue pas un plafond de la sortie du filtre.',
    drive: 'Multiplicateur avant tanh, non un gain de sortie.',
    decalage: 'Décalage ajouté avant la saturation ; la composante continue est ensuite supprimée.',
  },
  'scvst.direct.filtre-suiveur': {
    summary:
      'Passe-bas piloté par l’enveloppe du signal ; attaque fixe 10 ms, relâchement fixe 180 ms. Seule l’enveloppe de commande est bornée, pas l’audio.',
    excursionHz:
      'Coupure = base + excursion × enveloppe bornée à 0–1. À enveloppe maximale, coupure = base + excursion (au plus 8 500 Hz).',
  },
  'scvst.direct.limiteur-de-cretes': {
    summary:
      'Limiteur explicite de la source, uniquement si ce DSP est inséré. Fenêtre fixe de 10 ms ; le lookahead ajoute 20 ms de latence aux fréquences 44,1/48/96 kHz.',
    plafondDb: 'Plafond choisi de −18 à −0,5 dBFS, converti en amplitude pour le limiteur.',
  },
  'scvst.direct.modulation-en-anneau': {
    summary: 'Multiplication par un sinus et mélange linéaire direct/traité ; pas d’amplification indépendante.',
    melange: '0 = direct ; 1 = multiplication intégrale par la porteuse (facteur −1 à 1).',
  },
  'scvst.direct.panoramique-mobile': {
    summary:
      'Dans cet effet, les deux canaux sont moyennés en mono avant le panoramique à puissance constante. Des signaux en opposition de phase s’annulent.',
    largeur:
      'Amplitude du déplacement du panoramique, de 0 (centre) à 1 (course complète). Ne règle pas la largeur stéréo d’entrée.',
  },
  'scvst.direct.peigne-resonnant': {
    summary:
      'Somme fixe : signal direct × 0,7 + résonance CombL × 0,2. Pas de normalisation du mélange ni plafond de sortie.',
    noteHz: 'Période du retard = 1/fréquence ; réservation maximale 20 ms.',
    decroissance: 'Temps de décroissance de la résonance, pas un réglage de niveau du mélange.',
  },
  'scvst.direct.quantification': {
    summary: 'Arrondi des amplitudes sur un pas de quantification ; pas d’écrêtage à ±1.',
    niveaux: 'Pas = 1 / round(niveaux), le dénominateur est arrondi à l’entier le plus proche ; de 1/4 à 1/256.',
  },
  'scvst.direct.reduction-cadence': {
    summary: 'Maintien du dernier échantillon jusqu’à la prochaine impulsion de l’horloge, sans plafond d’amplitude.',
    cadenceHz: 'Fréquence de l’horloge de maintien, pas la fréquence d’échantillonnage de l’hôte.',
  },
  'scvst.direct.transposeur': {
    summary: 'PitchShift avec fenêtre fixe 100 ms et mélange linéaire direct/traité.',
    demiTons: 'Rapport de transposition 0,5–2 (−12 à +12 demi-tons).',
  },
  'scvst.direct.tremolo': {
    summary: 'Modulation du niveau par un sinus lent ; le facteur reste entre 1 − profondeur et 1.',
    profondeur:
      'À 0, gain unitaire. À 1, modulation de 0 à 1. Le facteur ne permet pas une amplification ; ce n’est pas un plafond de crête.',
  },
  'scvst.direct.saturation-compensee': {
    summary: 'Saturation tanh avec compensation fixe en fonction du drive, non réglable indépendamment.',
    drive: 'Le signal saturé est divisé par la racine carrée du drive ; à 8, crête maximale 0,353553 (−9,03 dBFS).',
  },
  'scvst.direct.chaine-dub': {
    summary: 'Saturation compensée avant délai et filtre ; il ne s’agit pas d’un plafond de sortie de la chaîne.',
    drive: 'Le signal saturé est divisé par la racine carrée du drive avant le délai et le filtre.',
  },
  'scvst.direct.clip-apres-calcul': {
    summary: 'Atténuation par diviseur borné, pas un écrêtage du signal.',
    commande:
      'Diviseur = commande × 3, borné à 1–4. Zones plates : 0–1/3 et 4/3–2 ; gain final 1/4 (−12,04 dB) au maximum de commande.',
  },
  'scvst.direct.filtre-et-niveau': {
    summary: 'Gain du filtre limité par le domaine du réglage à 0–1, pas de plafond de crête.',
    gain: 'Gain linéaire 0–1 : aucune amplification par ce réglage.',
  },
  'scvst.direct.echo-court': {
    summary: 'Mélange traité limité à 60 % dans la source originale.',
    melange: 'Au maximum, 40 % du signal direct reste dans le mélange.',
  },
  'scvst.direct.chaine-voix': {
    summary: 'Compression à ratio fixe et mélange de réverbération limité.',
    seuilDb: 'Au-dessus du seuil, pente fixe de 0,35 (ratio ≈ 2,86:1), non réglable indépendamment.',
    espace: 'Mélange de réverbération limité à 2–35 % dans la source originale.',
  },
};

function nativeFaustNotes(effect) {
  if (effect.descriptor.timing === 'microSilences')
    return {
      summary:
        'Nombre de positions déterminé à la conception. Coupures franches sur les deux canaux, sans anticipation ni fondu. Le compteur commence à zéro ; les positions sont prises modulo le cycle, les fenêtres superposées forment leur union. Durée et positions arrondies à l’échantillon le plus proche. Pas de modulation automatique des instants.',
      cycleMs: 'Période répétée en millisecondes ; au moins un échantillon.',
      y: 'Durée commune des silences en millisecondes ; 0 ne coupe rien.',
    };

  if (
    effect.provenance?.repository !== 'timox/SC-VST' ||
    effect.provenance.commit !== 'bc1a4dfa30bc1822dfb346172d1579d138941b46'
  )
    return {};
  if (Object.hasOwn(acidDetails, effect.id)) {
    return {
      summary:
        'Saturation tanh finale suivie du niveau, crête maximale nominale 0,8 (−1,94 dBFS). Pour une amplification après cet effet, ajouter explicitement Volume seul avec son gain maximal choisi à la conception.',
      niveau: 'Gain final lissé après tanh, maximum nominal 0,8 (−1,94 dBFS).',
      bpm: 'Tempo local 60–220 BPM ; tempo sélectionné, y compris celui de l’hôte, borné à 40–300 BPM.',
      sync: 'Synchronisation à partir de 0,5 si le tempo hôte est positif.',
      ...acidDetails[effect.id],
    };
  }
  return directDetails[effect.id] ?? {};
}

export const nativeFaustSheets = Object.fromEntries(
  [...catalog.effects, microSilenceEffect(microSilenceId(3))].map((effect) => {
    const notes = nativeFaustNotes(effect);
    return [
      effect.id,
      {
        id: effect.id,
        variantId: effect.id,
        name: effect.name,
        label: effect.name,
        def: effect.id,
        category: effect.category,
        vst3: true,
        engine: 'faust',
        inputs: effect.descriptor.inputs,
        outputs: effect.descriptor.outputs,
        profiles: Object.keys(effect.profiles),
        lfoTargets: userParameters(effect).flatMap((p) => {
          const depth = depthField(effect, p);
          return depth
            ? [{ parameter: p.id, depthControl: depth.id, min: depth.min, max: depth.max, unit: depth.unit ?? '' }]
            : [];
        }),
        summary:
          effect.descriptor.timing === 'microSilences'
            ? 'DSP Faust natif · ' + effect.sourcePath + ' · ' + notes.summary
            : (effect.descriptor.spectral
                ? 'Analyse FFTW, Faust natif et synthèse PFFFT · FFT de 1 024 points, pas de 512. Adaptation de bloc de 64 échantillons. '
                : 'DSP Faust natif · ') +
              (effect.descriptor.spectral === 'Eclats' ? 'Graine de référence 7213. ' : '') +
              effect.sourcePath +
              ' · LFO ou enveloppe auxiliaire uniquement si la modulation est configurée.' +
              (effect.descriptor.spectral
                ? ' Enveloppe auxiliaire stéréo non qualifiée pour cet adaptateur spectral.'
                : ' Nouveaux circuits VST3 : détection liée max(|G|, |D|) avant le suiveur (source Low End) ; modèles historiques : clé mono inchangée.') +
              (notes.summary ? ' ' + notes.summary : ''),
        parameters: userParameters(effect).map((p) => ({
          name: p.id,
          min: p.min,
          max: p.max,
          default: p.default,
          unit: p.unit,
          scale: p.scale,
          help: [p.address, notes[p.id]].filter(Boolean).join(' · '),
        })),
        functions: userParameters(effect).flatMap((p) => {
          const base = sliderFunction(p, 'Commande Faust');
          const field = depthField(effect, p);
          if (!field) return [base];
          const optional = 'Si modulation configurée pour ' + p.id + ' : ';
          const lfo = 'Si LFO choisi pour ' + p.id + ' : ';
          const envelope = 'Si enveloppe auxiliaire choisie pour ' + p.id + ' : ';
          return [
            base,
            sliderFunction(field, optional + 'profondeur signée'),
            {
              name: 'os.osc',
              parameters: [
                {
                  name: 'freq',
                  access: 'fixed',
                  impact: lfo + 'fréquence en Hz choisie à la conception ; sinus bipolaire.',
                  controls: [],
                },
              ],
            },
            {
              name: 'an.amp_follower_ar',
              parameters: [
                {
                  name: 'att',
                  access: 'fixed',
                  impact: envelope + 'attaque choisie en ms, convertie en secondes.',
                  controls: [],
                },
                {
                  name: 'rel',
                  access: 'fixed',
                  impact: envelope + 'relâchement choisi en ms, converti en secondes.',
                  controls: [],
                },
              ],
            },
            ...[
              ['min', p.max],
              ['max', p.min],
            ].map(([name, bound]) => ({
              name,
              parameters: [
                {
                  name: 'x',
                  access: 'direct',
                  impact:
                    optional +
                    'valeur de base + profondeur × modulation (sinus bipolaire ou enveloppe auxiliaire unipolaire).',
                  controls: [p.id, field.id],
                },
                { name: 'y', access: 'fixed', impact: String(bound), controls: [] },
              ],
            })),
          ];
        }),
        calls:
          effect.descriptor.timing === 'microSilences'
            ? [
                { name: 'hslider', arguments: ['label', 'default', 'min', 'max', 'step'], doc: null },
                ...effect.descriptor.primitives.map((primitive) => ({
                  name: primitive.symbol,
                  arguments: primitive.inputs,
                  doc: null,
                })),
              ]
            : [
                { name: 'hslider', arguments: ['label', 'default', 'min', 'max', 'step'], doc: null },
                { name: 'os.osc', arguments: ['freq'], doc: null },
                { name: 'an.amp_follower_ar', arguments: ['att', 'rel'], doc: null },
                ...(!effect.descriptor.spectral ? [{ name: 'abs', arguments: ['x'], doc: null }] : []),
                { name: 'min', arguments: ['x', 'y'], doc: null },
                { name: 'max', arguments: ['x', 'y'], doc: null },
              ],
        code: effect.source,
      },
    ];
  }),
);
