import { z } from 'zod';
import { scDspSheets } from './sc-dsp.js';
import { nativeFaustSheets, nativeFaustSheet } from './faust-dsp.js';
import { filePlayerSheet } from './file-player.js';
import { controlKey } from './variant-controls.js';
import {
  HOST_EQUALIZER,
  HOST_SIDECHAIN,
  BeatCue,
  wetPct,
  defaultWetPct,
  BeatBpm,
  LaneTone,
  defaultLaneTone,
  LaneClip,
  defaultLaneClip,
  LaneFile,
  defaultLaneFile,
  LaneRecord,
  defaultLaneRecord,
} from './lanes.js';
import {
  SourceProcessing,
  Output,
  EqBench,
  CROSSOVER_CASCADES,
  EQ_EXTRA_BANDS,
  defaultSourceProcessing,
  defaultOutput,
  defaultEqBench,
} from './schemas.js';
import { SYNTHDEF_CATALOG, LAG_FUNCTION, argument, synthDefFunctions } from './synthdef-catalog.js';
import { fixedStageImplementations, INTERNAL_SYNTH_DEFS, SOURCE_BUS_FUNCTIONS } from './processing-functions.js';
import { SOURCE_SNIPPETS, OUTPUT_SNIPPETS, VST_SNIPPETS, LANE_SNIPPETS, modelSnippet } from './dsp-source.js';
import { sourceControls, outputControls } from './controls.js';
import { catalogCalls } from './dsp-calls.js';

/**
 * Catalogue des paramètres publié par GET /api/parameters.
 *
 * Plages, options et défauts sont lus dans les schémas zod (SourceProcessing, Output) et dans les
 * fonctions de défaut : rien n'est recopié ici. Seuls les libellés et les unités, qui ne sont pas
 * dans les schémas, sont tenus dans les tables ci-dessous. Chaque champ du contrat doit y figurer :
 * l'absence d'entrée fait échouer la construction du catalogue.
 */

/** Table : [libellé] ou [libellé, unité]. Une unité en Hz donne une échelle logarithmique. */
/** Présence d'un étage facultatif de source dans scsynth (couloir vide). */
const PRESENT = [
  'Insérer dans la chaîne',
  undefined,
  'Ajoute ou retire cet étage du graphe audio. Retiré, il n’a aucun nœud dans scsynth ; ses réglages restent mémorisés. Une source neuve n’a que l’entrée et le mix.',
];

const COMP = {
  thresholdDb: [
    'Seuil',
    'dB',
    'Niveau d’entrée où change la pente de compression. Le moteur le convertit en amplitude pour Compander.',
  ],
  slopeBelow: [
    'Pente sous le seuil',
    undefined,
    'Pente appliquée sous le seuil : 1 conserve le niveau ; une valeur plus élevée réduit davantage les signaux faibles.',
  ],
  slopeAbove: [
    'Pente au-dessus du seuil',
    undefined,
    'Pente appliquée au-dessus du seuil : 0.25 correspond à une compression 4:1 ; 1 ne compresse pas.',
  ],
  attackMs: [
    'Attaque',
    'ms',
    'Temps de réaction à une hausse de niveau ; utilisé comme clampTime par Compander. CompanderD ajoute aussi ce délai au chemin audio.',
  ],
  releaseMs: ['Relâchement', 'ms', 'Temps de retour au gain normal ; utilisé comme relaxTime par Compander.'],
  mul: ['Gain de sortie', undefined, 'Multiplicateur appliqué par le SynthDef du compresseur à son signal traité.'],
  add: ['Décalage', undefined, 'Valeur ajoutée à la sortie du compresseur.'],
  bypass: [
    'Contournement',
    undefined,
    'Activé : transmet le signal sans compression ; désactivé : applique le modèle sélectionné.',
  ],
  controlLag: [
    'Lissage',
    's',
    'Durée d’interpolation des changements de paramètres continus ; zéro les applique sans lissage.',
  ],
};

const EQ = {
  bypass: [
    'Contourner l’égaliseur',
    undefined,
    'Transmet l’entrée de l’égaliseur avec les réglages de bandes mémorisés. Le passe-haut et le passe-bas conservent chacun leur propre état.',
  ],
  low: ['Grave'],
  mid: ['Médium'],
  high: ['Aigu'],
  lowMute: ['Coupure grave', undefined, 'Supprime la bande grave lorsque l’isolation EQ est active.'],
  midMute: ['Coupure médium', undefined, 'Supprime la bande médium lorsque l’isolation EQ est active.'],
  highMute: ['Coupure aiguë', undefined, 'Supprime la bande aiguë lorsque l’isolation EQ est active.'],
  lowSolo: ['Solo grave', undefined, 'N’écoute que cette bande (et les autres bandes mises en solo).'],
  midSolo: ['Solo médium', undefined, 'N’écoute que cette bande (et les autres bandes mises en solo).'],
  highSolo: ['Solo aigu', undefined, 'N’écoute que cette bande (et les autres bandes mises en solo).'],
  lowMidFreq: ['Croisement grave / médium', 'Hz'],
  midHighFreq: ['Croisement médium / aigu', 'Hz'],
  rangeDb: ['Plage', 'dB'],
  lowFreq: ['Fréquence grave', 'Hz'],
  lowRs: ['Pente grave'],
  lowMul: ['Gain grave'],
  lowAdd: ['Décalage grave'],
  midFreq: ['Fréquence médium', 'Hz'],
  midRq: ['Largeur médium'],
  midMul: ['Gain médium'],
  midAdd: ['Décalage médium'],
  highFreq: ['Fréquence aigu', 'Hz'],
  highRs: ['Pente aigu'],
  highMul: ['Gain aigu'],
  highAdd: ['Décalage aigu'],
  controlLag: ['Lissage', 's'],
};
for (const band of EQ_EXTRA_BANDS) {
  Object.assign(EQ, {
    [band + 'Enabled']: ['Point actif'],
    [band + 'Name']: [
      'Nom du point',
      undefined,
      'Libellé conservé dans la session et les presets. Sans effet sur le signal.',
    ],
    [band + 'Notch']: ['Coupe-bande', undefined, 'Atténue la fréquence centrale (formule de BBandStop).'],
    [band + 'BandPass']: [
      'Passe-bande',
      undefined,
      'Conserve le centre à 0 dB et atténue les fréquences extérieures sur toute la chaîne.',
    ],
    [band + 'HighPass']: ['Passe-haut', undefined, 'Coupe sous la fréquence du point (formule de BHiPass).'],
    [band + 'LowPass']: ['Passe-bas', undefined, 'Coupe au-dessus de la fréquence du point (formule de BLowPass).'],
    [band + 'LowShelf']: ['Plateau grave', undefined, 'Monte ou baisse tout le grave sous la fréquence du point.'],
    [band + 'HighShelf']: [
      'Plateau aigu',
      undefined,
      'Monte ou baisse tout l’aigu au-dessus de la fréquence du point.',
    ],
    [band + 'Steep']: [
      'Pente 24 dB/oct',
      undefined,
      'Passe-haut et passe-bas : deux cellules en série (24 dB/oct) au lieu d’une (12 dB/oct).',
    ],
    [band + 'Freq']: ['Fréquence', 'Hz'],
    [band + 'Bandwidth']: ['Largeur', 'oct.', 'Cloche, coupe-bande et passe-bande : largeur de la bande en octaves.'],
    [band + 'Q']: [
      'Q',
      undefined,
      'Passe-haut et passe-bas : résonance à la coupure (0.71 sans bosse). Plateaux : pente S (1 = la plus raide sans dépassement).',
    ],
    [band + 'Gain']: ['Gain', 'dB', 'Cloche et plateaux : hauteur du point en dB.'],
  });
}

const CASCADE_LABELS = {
  lowLp: 'passe-bas grave',
  midHp: 'passe-haut médium',
  midLp: 'passe-bas médium',
  highHp: 'passe-haut aigu',
};

const CROSSOVER = {
  lowMidFreq: ['Fréquence grave / médium', 'Hz'],
  midHighFreq: ['Fréquence médium / aigu', 'Hz'],
  controlLag: ['Lissage', 's'],
};
for (const cascade of CROSSOVER_CASCADES) {
  for (const n of [1, 2]) {
    CROSSOVER[`${cascade}${n}Mul`] = [`Gain ${CASCADE_LABELS[cascade]}, cellule ${n}`];
    CROSSOVER[`${cascade}${n}Add`] = [`Décalage ${CASCADE_LABELS[cascade]}, cellule ${n}`];
  }
}

const SOURCE_META = {
  mix: {
    volume: ['Volume'],
    cue: ['Envoi Cue'],
    mute: ['Coupure'],
    balance: [
      'Balance',
      undefined,
      '0 = gauche, 0.5 = centre, 1 = droite. En mono, le signal se déplace. En stéréo, la balance atténue le canal opposé sans déplacer son contenu.',
    ],
    panLevel: ['Niveau de panoramique'],
    balanceLevel: ['Niveau de balance'],
    useSplay: [
      'Spatialiser avec Splay',
      undefined,
      'Désactivé : somme des voies gauches et droites des paires, entrées mono au centre. Activé : répartition des canaux dans l’ordre des entrées.',
    ],
    spread: ['Écartement'],
    splayLevel: ['Niveau de répartition'],
    center: ['Centre de répartition'],
    levelComp: ['Compensation de niveau'],
    controlLag: ['Lissage', 's'],
  },
  input: {
    gain: ["Gain d'entrée"],
    dcBlock: [
      'Filtre anti-DC · 5 Hz',
      undefined,
      'Supprime la composante continue avant le vumètre, après le gain d’entrée.',
    ],
    mul: ["Multiplicateur d'entrée"],
    add: ["Décalage d'entrée"],
    controlLag: ['Lissage', 's'],
  },
  inputCompressor: { inserted: PRESENT, ...COMP },
  smoothing: {
    inserted: PRESENT,
    enabled: ['Activé'],
    amount: ['Intensité', undefined, 'Mélange entre le signal et le lissage polynomial de Savitzky–Golay.'],
    controlLag: ['Lissage des réglages', 's'],
  },
  eq: { inserted: PRESENT, ...EQ },
  hp: {
    inserted: [
      'Insérer dans la chaîne',
      undefined,
      'Ajoute ou retire ce filtre du graphe audio. Les réglages restent mémorisés lorsqu’il est retiré.',
    ],
    enabled: ['Activé', undefined, 'Active le filtre lorsqu’il est inséré ; désactivé, le signal reste sec.'],
    model: [
      'Modèle',
      undefined,
      'Choisit explicitement le SynthDef SuperCollider utilisé. Le modèle ne change pas lors de l’insertion.',
    ],
    freq: [
      'Fréquence',
      undefined,
      'Position de coupure normalisée, convertie exponentiellement entre la fréquence minimale et maximale.',
    ],
    minHz: ['Fréquence minimale', 'Hz', 'Borne basse de la conversion exponentielle de Fréquence.'],
    maxHz: ['Fréquence maximale', 'Hz', 'Borne haute de la conversion exponentielle de Fréquence.'],
    q: [
      'Facteur de qualité',
      undefined,
      'Contrôle la résonance autour de la coupure ; le moteur transmet son inverse comme rq aux filtres concernés.',
    ],
    mul: ['Gain', undefined, 'Multiplicateur appliqué à la sortie du filtre.'],
    add: ['Décalage', undefined, 'Valeur ajoutée à la sortie du filtre.'],
    floorHz: ['Plancher', 'Hz', 'Fréquence minimale effective de RHPF, même si la fréquence calculée est plus basse.'],
    controlLag: [
      'Lissage',
      's',
      'Durée de l’interpolation des changements de paramètres ; zéro applique le réglage sans lissage.',
    ],
  },
  lp: {
    inserted: [
      'Insérer dans la chaîne',
      undefined,
      'Ajoute ou retire ce filtre du graphe audio. Les réglages restent mémorisés lorsqu’il est retiré.',
    ],
    enabled: ['Activé', undefined, 'Active le filtre lorsqu’il est inséré ; désactivé, le signal reste sec.'],
    model: [
      'Modèle',
      undefined,
      'Choisit explicitement le SynthDef SuperCollider utilisé. Le modèle ne change pas lors de l’insertion.',
    ],
    freq: [
      'Fréquence',
      undefined,
      'Position de coupure normalisée, convertie exponentiellement entre la fréquence minimale et maximale.',
    ],
    minHz: ['Fréquence minimale', 'Hz', 'Borne basse de la conversion exponentielle de Fréquence.'],
    maxHz: ['Fréquence maximale', 'Hz', 'Borne haute de la conversion exponentielle de Fréquence.'],
    q: ['Facteur de qualité', undefined, 'Contrôle la résonance des modèles BLowPass, RLPF et BLowPass4.'],
    gain: ['Résonance', undefined, 'Contrôle la résonance propre à MoogFF ; ignoré pour les autres modèles.'],
    mul: ['Gain', undefined, 'Multiplicateur appliqué à la sortie du filtre.'],
    add: ['Décalage', undefined, 'Valeur ajoutée à la sortie du filtre.'],
    controlLag: [
      'Lissage',
      's',
      'Durée de l’interpolation des changements de paramètres ; zéro applique le réglage sans lissage.',
    ],
  },
  pitch: {
    inserted: PRESENT,
    semitones: ['Transposition', 'demi-tons'],
    blend: ['Mélange'],
    level: ['Niveau'],
    windowSize: ['Taille de fenêtre', 's'],
    pitchDispersion: ['Dispersion de hauteur'],
    timeDispersion: ['Dispersion temporelle', 's'],
    mul: ['Gain'],
    add: ['Décalage'],
    controlLag: ['Lissage', 's'],
  },
  bandCompressor: {
    inserted: PRESENT,
    low: COMP,
    mid: COMP,
    high: COMP,
    crossover: CROSSOVER,
  },
};

const OUTPUT_HPF = {
  enabled: ['Activé'],
  mul: ['Gain'],
  add: ['Décalage'],
  controlLag: ['Lissage', 's'],
};

const OUTPUT_META = {
  mix: { volume: ['Volume'], controlLag: ['Lissage', 's'] },
  eq: EQ,
  infraHpf: { ...OUTPUT_HPF, hz: ['Fréquence', 'Hz'] },
  sideHpf: {
    ...OUTPUT_HPF,
    enabled: [
      'Activé',
      undefined,
      'Filtre la composante latérale de la sortie. Il peut remettre du signal dans le canal opposé même quand la balance d’une source est à fond.',
    ],
    hz: ['Fréquence', 'Hz'],
  },
  clipper: {
    enabled: ['Activé'],
    lo: ['Seuil bas'],
    hi: ['Seuil haut'],
    controlLag: ['Lissage', 's'],
  },
  limiter: {
    inserted: [
      'Insérer dans la chaîne',
      undefined,
      'Ajoute ou retire le SynthDef Limiter après le compresseur. Les réglages restent mémorisés lorsqu’il est retiré.',
    ],
    enabled: ['Activé', undefined, 'Active la limitation lorsqu’elle est insérée ; désactivé, le signal reste sec.'],
    ceilingDb: ['Plafond', 'dB', 'Niveau maximal en sortie du limiteur.'],
    durMs: [
      'Anticipation',
      'ms',
      'Durée de regard en avant du Limiter ; fixe le délai du nœud et sa latence. Une modification recrée le nœud.',
    ],
    controlLag: [
      'Lissage',
      's',
      'Durée d’interpolation des changements de paramètres ; zéro applique le réglage sans lissage.',
    ],
  },
  compressor: {
    inserted: [
      'Insérer dans la chaîne',
      undefined,
      'Ajoute ou retire le modèle choisi du graphe, avant le limiteur. Les réglages restent mémorisés lorsqu’il est retiré.',
    ],
    model: ['Modèle'],
    ...COMP,
  },
};

/** Banc EQ : la méthode et les trois bandes, à plat (corps de requête : { method, parameters: { low, mid, high } }). */
const EQ_BENCH_META = {
  method: ['Méthode'],
  low: ['Grave'],
  mid: ['Médium'],
  high: ['Aigu'],
};

/** Conditions d'usage (openapi.yaml : « seulement », « sans effet pour », « largeurs 3 et plus »). */
const SOURCE_APPLIES = {
  'mix.panLevel': { width: { min: 1, max: 1 } },
  'mix.balanceLevel': { width: { min: 2 } },
  'mix.useSplay': { width: { min: 2 } },
  'mix.spread': { width: { min: 2 }, enabledBy: 'useSplay' },
  'mix.splayLevel': { width: { min: 2 }, enabledBy: 'useSplay' },
  'mix.center': { width: { min: 2 }, enabledBy: 'useSplay' },
  'mix.levelComp': { width: { min: 2 }, enabledBy: 'useSplay' },
};

/** Libellés des étages (et des bandes du compresseur multibande). */
export const STAGE_LABELS = {
  source: {
    input: 'Entrée',
    inputCompressor: 'Compresseur d\x27entrée',
    eq: 'Égaliseur',
    smoothing: 'Lissage de l’onde',
    hp: 'Passe-haut',
    lp: 'Passe-bas',
    pitch: 'Transposition',
    bandCompressor: 'Compresseur multibande',
    mix: 'Mix',
  },
  band: { low: 'Bande grave', mid: 'Bande médium', high: 'Bande aiguë', crossover: 'Répartition' },
  output: {
    infraHpf: 'Passe-haut infra',
    sideHpf: 'Passe-haut latéral',
    eq: 'Égaliseur',
    mix: 'Volume',
    clipper: 'Écrêteur',
    limiter: 'Limiteur',
    compressor: 'Compresseur',
  },
};

/**
 * Champ qui active ou contourne un étage : active vaut la valeur du champ pour laquelle l'étage agit.
 * Les étages absents de la table agissent toujours.
 */
const STATE_FIELDS = [
  { field: 'enabled', active: true },
  { field: 'bypass', active: false },
];

export function stageActivation(settings) {
  return STATE_FIELDS.find(({ field }) => Object.hasOwn(settings, field));
}

/** Champs rangés dans « Avancé » : réglages de structure, lissage, décalage continu et gains de cellule. */
const ADVANCED_KEYS = new Set([
  'add',
  'controlLag',
  'minHz',
  'maxHz',
  'windowSize',
  'pitchDispersion',
  'timeDispersion',
]);
const ADVANCED_PATHS = new Set(['pitch.mul']);
const isAdvanced = (key) => {
  const name = key.split('.').at(-1);
  return (
    ADVANCED_KEYS.has(name) ||
    ADVANCED_PATHS.has(key) ||
    /^(low|mid|high)(Mul|Add)$/.test(name) ||
    /^(lowLp|midHp|midLp|highHp)[12](Mul|Add)$/.test(name)
  );
};

/**
 * Conversion de la valeur du contrat vers la grandeur jouée par le moteur (sc/source-defs.scd, sc/graph.scd) :
 * linexp : freq 0..1 -> minField..maxField (exponentiel) ; bipolar : v 0..1 -> (v * 2 - 1) * rangeField.
 */
const FREQ_DISPLAY = { kind: 'linexp', minField: 'minHz', maxField: 'maxHz', unit: 'Hz' };
const EQ_DISPLAY = { kind: 'bipolar', rangeField: 'rangeDb', unit: 'dB' };
const DISPLAY = {
  'hp.freq': FREQ_DISPLAY,
  'lp.freq': FREQ_DISPLAY,
  'eq.low': EQ_DISPLAY,
  'eq.mid': EQ_DISPLAY,
  'eq.high': EQ_DISPLAY,
  // Gain d'entrée : amplitude multipliée au signal (sc/source-defs.scd, sig * gain), lue en décibels.
  'input.gain': { kind: 'db', unit: 'dB' },
  'mix.volume': { kind: 'db', unit: 'dB' },
  // Transposition (sc/source-defs.scd, XFade2.ar(sig, shifted, blend, level)) : level multiplie l'amplitude,
  // blend va de -1 (signal direct seul) à 1 (signal transposé seul), lu en pourcentage de signal transposé.
  'pitch.level': { kind: 'db', unit: 'dB' },
  'pitch.blend': { kind: 'crossfade', unit: '%' },
  'mix.balance': { kind: 'bipolar', range: 100, unit: '%', format: 'balance' },
};

const smoothingSOS = (input, a0, a1, a2) => ({
  name: `SOS.ar (${input})`,
  callNames: ['SOS.ar'],
  parameters: [
    argument('in', 'signal', input),
    ...[a0, a1, a2].map((value, i) =>
      argument(
        `a${i}`,
        'derived',
        `${value}, poids d’un échantillon dans la somme. Valeur inscrite dans le code à partir de la fenêtre et du degré choisis.`,
      ),
    ),
    argument('b1', 'fixed', '0, aucune rétroaction de l’échantillon de sortie précédent.'),
    argument('b2', 'fixed', '0, aucune rétroaction de l’avant-dernier échantillon de sortie.'),
    argument('mul', 'fixed', '1 par défaut, aucun gain supplémentaire.'),
    argument('add', 'fixed', '0 par défaut, aucun décalage supplémentaire.'),
  ],
});

const routing = [
  {
    name: '~mxChannelRoute',
    parameters: [
      argument(
        'mxFirst',
        'derived',
        'Premier canal traité, numéroté à partir de zéro. Dans l’Inspecteur, 3–4 donne 2.',
        ['channels'],
      ),
      argument('mxCount', 'derived', 'Nombre de canaux traités. Tous les canaux correspond à 256.', ['channels']),
    ],
  },
  { name: 'DC.ar', parameters: [argument('in', 'fixed', 'Zéro pour isoler les canaux en dehors de la sélection.')] },
  {
    name: 'Select.ar',
    parameters: [
      argument('which', 'derived', 'Le canal est sélectionné à partir de mxFirst et sur mxCount canaux.', ['channels']),
      argument(
        'array',
        'signal',
        'Avant le traitement, silence ou entrée. Après le traitement, entrée originale ou sortie traitée.',
      ),
    ],
  },
];
function withCalls(entry) {
  const routed = entry.code?.includes('~mxChannelRoute =');
  const functions = routed ? [...entry.functions, ...routing] : entry.functions;
  return {
    ...entry,
    ...(routed && { mapping: { ...entry.mapping, mxFirst: 'channels', mxCount: 'channels' } }),
    functions: functions.map(({ callNames, ...group }) => group),
    calls: catalogCalls(functions),
  };
}

// Les déclarations sont propres à chaque instance. Le modèle public emploie la même clé
// que le générateur de SynthDef et les messages envoyés à scsynth.
const variantControl = withCalls({
  argument: controlKey('{index}'),
  functions: [
    {
      name: 'NamedControl.kr',
      parameters: [
        argument('name', 'derived', '{control} correspond à l’argument {argument} dans la SynthDef.', ['{control}']),
        argument(
          'values',
          'direct',
          'Valeur initiale {default}, plage {min} à {max}. Réglage par instance à fréquence de contrôle, sans lissage ajouté.',
          ['{control}'],
        ),
      ],
    },
  ],
});

const SMOOTHING_IMPLEMENTATION = {
  name: '~mxSmoothWave',
  synthDef: 'mx_smoothing_{width}',
  summary:
    'Savitzky–Golay quadratique. Fenêtre de 5 échantillons, degré 2, retard de 2 échantillons quand le lissage est actif.',
  ...SOURCE_SNIPPETS.smoothing,
  fixed:
    'Onde lissée y[n] = (−3·x[n] + 12·x[n−1] + 17·x[n−2] + 12·x[n−3] − 3·x[n−4]) / 35.\nLes deux appels à SOS utilisent des coefficients donnés par SCMixer et une rétroaction b1 = b2 = 0.',
  controls: {
    enabled: 'Mélange de contournement : désactivé = signal direct sans retard.',
    amount: 'Mélange linéaire : 0 = signal direct retardé de 2 échantillons ; 1 = signal entièrement lissé.',
    controlLag: 'Temps transmis à Lag par ~mxLg pour interpoler amount et enabled, en secondes.',
  },
  functions: [
    ...SOURCE_BUS_FUNCTIONS,
    {
      name: 'Ajustement de Savitzky–Golay',
      parameters: [
        argument('Fenêtre', 'fixed', 'Change la durée locale observée et le retard de centrage.', [], {
          project: 'Fenêtre choisie de 5 échantillons.',
        }),
        argument(
          'Degré',
          'fixed',
          'Change les coefficients du filtre et la courbure que l’ajustement peut suivre.',
          [],
          { project: 'Ajustement quadratique choisi, degré 2.' },
        ),
        argument(
          'Retard',
          'derived',
          '2 échantillons, le centre de la fenêtre de 5 échantillons. Aucune commande directe.',
        ),
      ],
    },
    {
      name: 'Delay2.ar',
      parameters: [
        argument('in', 'signal', 'Signal original.'),
        argument('mul', 'fixed', '1 par défaut, amplitude inchangée.'),
        argument('add', 'fixed', '0 par défaut, aucun décalage.'),
        argument('x1', 'fixed', '0 par défaut, silence au deuxième échantillon avant l’arrivée du signal retardé.'),
        argument('x2', 'fixed', '0 par défaut, silence au premier échantillon avant l’arrivée du signal retardé.'),
      ],
    },
    smoothingSOS('signal original', '-3/35', '12/35', '17/35'),
    smoothingSOS('signal retardé de 2 échantillons', '0', '12/35', '-3/35'),
    LAG_FUNCTION,
  ],
};

function describe(schema, meta, defaultValue, key, applies) {
  if (!meta) throw new Error(`Libellé manquant pour ${key}.`);
  if (defaultValue === undefined) throw new Error(`Défaut manquant pour ${key}.`);
  const json = z.toJSONSchema(schema);
  const [label, unit] = meta;
  const isEnum = Array.isArray(json.enum);
  const type = isEnum ? 'enum' : json.type === 'integer' ? 'integer' : json.type;
  const field = {
    key: key.split('.').at(-1),
    type,
    default: defaultValue,
    label,
    description: meta[2] || (unit ? `${label} (${unit})` : label),
    group: isAdvanced(key) ? 'advanced' : 'main',
  };
  if (type === 'number' || type === 'integer') {
    field.scale = unit === 'Hz' ? 'log' : 'linear';
    if (json.minimum !== undefined) field.min = json.minimum;
    if (json.maximum !== undefined) field.max = json.maximum;
    if (type === 'integer') field.step = 1;
  }
  if (isEnum) field.options = json.enum;
  const [slot, fieldName] = key.split('.');
  const modelCatalog = SYNTHDEF_CATALOG.source[slot] || SYNTHDEF_CATALOG.output[slot];
  if (fieldName === 'model' && modelCatalog) {
    field.optionInfo = modelCatalog.models.map(({ id, def, ugen, implementation, args, mapping, availability }) => ({
      value: id,
      synthDef: def,
      ugen,
      implementation,
      args,
      mapping,
      availability: availability || modelCatalog.availability,
      doc: `https://doc.sccode.org/Classes/${ugen}.html`,
    }));
  }
  if (unit) field.unit = unit;
  if (applies) field.appliesTo = applies;
  const display = DISPLAY[key];
  if (display) field.display = display;
  return field;
}

function stage(schema, meta, defaults, prefix, label, appliesTable = {}, catalog = null) {
  const keys = Object.keys(schema.shape);
  let synthDefs;
  if (catalog) {
    const guiFields = new Set(catalog.models.flatMap(({ gui }) => gui));
    const missing = keys.filter((key) => !guiFields.has(key));
    if (missing.length)
      throw new Error(`${catalog.slot} : contrôles GUI absents du catalogue (${missing.join(', ')}).`);
    synthDefs = catalog.models.map((model) => {
      const unknown = model.gui.filter((key) => !Object.hasOwn(schema.shape, key));
      if (unknown.length) throw new Error(`${model.id} : contrôles GUI absents du schéma (${unknown.join(', ')}).`);
      const unmapped = model.args.filter(
        (arg) => !model.gui.includes(arg) && !model.mapping?.[arg] && !model.actions?.includes(arg),
      );
      if (unmapped.length)
        throw new Error(`${model.id} : arguments DSP sans commande GUI documentée (${unmapped.join(', ')}).`);
      const description = withCalls({
        ...model,
        ...modelSnippet(catalog, model),
        functions: synthDefFunctions(catalog.slot, model),
        availability: model.availability || catalog.availability,
      });
      const links = new Set(
        description.functions.flatMap(({ parameters }) => parameters.flatMap(({ controls }) => controls)),
      );
      const wrongLinks = [
        ...model.gui.filter((key) => !links.has(key)),
        ...[...links].filter(
          (key) => !model.gui.includes(key) && !Object.values(description.mapping ?? {}).includes(key),
        ),
      ];
      if (wrongLinks.length)
        throw new Error(`${model.id} : liens de fiche DSP incohérents (${wrongLinks.join(', ')}).`);
      return description;
    });
  }
  const state = stageActivation(schema.shape);
  return {
    label,
    ...(catalog
      ? {
          slot: catalog.slot,
          position: catalog.position,
          channels: catalog.channels,
          structural: catalog.structural || [],
          variants: true,
          variantControl,
          synthDefs,
        }
      : {}),
    ...(state ? { state } : {}),
    fields: keys.map((key) => {
      const path = `${prefix}.${key}`;
      const models = catalog?.models.filter((model) => model.gui.includes(key));
      const applies =
        models && models.length < catalog.models.length
          ? { ...appliesTable[path], model: models.map(({ id }) => id) }
          : appliesTable[path];
      return describe(schema.shape[key], meta[key], defaults[key], path, applies);
    }),
  };
}

function buildCatalog() {
  const src = SourceProcessing.shape;
  const srcDefaults = defaultSourceProcessing();
  const out = Output.shape;
  const outDefaults = defaultOutput();
  const bandNames = ['low', 'mid', 'high', 'crossover'];
  return {
    source: {
      mix: stage(src.mix, SOURCE_META.mix, srcDefaults.mix, 'mix', STAGE_LABELS.source.mix, SOURCE_APPLIES),
      input: stage(src.input, SOURCE_META.input, srcDefaults.input, 'input', STAGE_LABELS.source.input),
      inputCompressor: {
        vst3Effect: {
          variantId: HOST_SIDECHAIN.stage,
          name: STAGE_LABELS.source.inputCompressor + ' · sidechain externe',
          sidechainWidth: HOST_SIDECHAIN.width,
        },
        laneFields: [{ key: 'sidechainSourceId', label: 'Source de commande avant fader' }],
        ...stage(
          src.inputCompressor,
          SOURCE_META.inputCompressor,
          srcDefaults.inputCompressor,
          'inputCompressor',
          STAGE_LABELS.source.inputCompressor,
        ),
      },
      smoothing: {
        ...stage(
          src.smoothing.unwrap(),
          SOURCE_META.smoothing,
          srcDefaults.smoothing,
          'smoothing',
          STAGE_LABELS.source.smoothing,
        ),
        implementation: withCalls(SMOOTHING_IMPLEMENTATION),
      },
      eq: {
        ...stage(src.eq, SOURCE_META.eq, srcDefaults.eq, 'eq', STAGE_LABELS.source.eq),
        extraBands: EQ_EXTRA_BANDS,
      },
      hp: stage(
        src.hp,
        SOURCE_META.hp,
        srcDefaults.hp,
        'hp',
        STAGE_LABELS.source.hp,
        SOURCE_APPLIES,
        SYNTHDEF_CATALOG.source.hp,
      ),
      lp: stage(
        src.lp,
        SOURCE_META.lp,
        srcDefaults.lp,
        'lp',
        STAGE_LABELS.source.lp,
        SOURCE_APPLIES,
        SYNTHDEF_CATALOG.source.lp,
      ),
      pitch: stage(src.pitch, SOURCE_META.pitch, srcDefaults.pitch, 'pitch', STAGE_LABELS.source.pitch),
      // Bandes et répartition, plus la présence de l'étage (champ `inserted` de l'étage lui-même).
      bandCompressor: Object.fromEntries([
        ['label', STAGE_LABELS.source.bandCompressor],
        [
          'fields',
          [
            describe(
              src.bandCompressor.shape.inserted,
              SOURCE_META.bandCompressor.inserted,
              srcDefaults.bandCompressor.inserted,
              'bandCompressor.inserted',
            ),
          ],
        ],
        ...bandNames.map((band) => [
          band,
          stage(
            src.bandCompressor.shape[band],
            SOURCE_META.bandCompressor[band],
            srcDefaults.bandCompressor[band],
            `bandCompressor.${band}`,
            STAGE_LABELS.band[band],
          ),
        ]),
      ]),
    },
    output: Object.fromEntries(
      Object.keys(out).map((name) => [
        name,
        stage(
          out[name],
          OUTPUT_META[name],
          outDefaults[name],
          name,
          STAGE_LABELS.output[name],
          {},
          SYNTHDEF_CATALOG.output[name] || null,
        ),
      ]),
    ),
    bench: {
      eq: {
        label: 'Banc EQ',
        fields: [
          describe(EqBench.shape.method, EQ_BENCH_META.method, defaultEqBench().method, 'bench.eq.method'),
          ...Object.keys(EqBench.shape.parameters.shape).map((key) =>
            describe(
              EqBench.shape.parameters.shape[key],
              EQ_BENCH_META[key],
              defaultEqBench().parameters[key],
              `bench.eq.${key}`,
            ),
          ),
        ],
      },
    },
  };
}

const CATALOG = buildCatalog();
const eqUi = { page: 'eq', graph: 'eqResponse' };
const dynamicsUi = { page: 'dynamics', graph: 'compressorCurve' };
const filterUi = { page: 'filters', graph: 'filterResponse' };
const presentations = {
  source: {
    mix: {
      indicator: 'stereo',
      mixControls: true,
      strip: { key: 'mix', title: 'Balance et Cue', order: 2, fields: ['balance', 'cue'] },
    },
    input: { strip: { key: 'input', title: 'Gain et transposition', order: 0, fields: ['gain'] } },
    pitch: { strip: { key: 'input', title: 'Gain et transposition', order: 0, fields: ['semitones'] } },
    eq: { ...eqUi, strip: { key: 'eq', title: 'Égaliseur', order: 1, fields: ['low', 'mid', 'high'] } },
    hp: { ...filterUi, filter: 'highpass' },
    lp: { ...filterUi, filter: 'lowpass' },
    inputCompressor: dynamicsUi,
    bandCompressor: { page: 'multiband', graph: 'crossoverResponse' },
  },
  output: {
    mix: { mixControls: true },
    eq: eqUi,
    compressor: dynamicsUi,
    infraHpf: { page: 'highpass', graph: 'highPassResponse' },
    sideHpf: { page: 'highpass', graph: 'highPassResponse', signal: 'side', context: 'sur le signal latéral (S)' },
    clipper: { page: 'limiter', graph: 'clipperCurve' },
    limiter: { page: 'limiter', graph: 'limiterCurve' },
  },
};
for (const [scope, overrides] of Object.entries(presentations)) {
  for (const [name, descriptor] of Object.entries(CATALOG[scope])) {
    descriptor.ui = { page: 'compact', ...overrides[name] };
  }
}
CATALOG.internalSynthDefs = Object.fromEntries(
  Object.entries(INTERNAL_SYNTH_DEFS).map(([name, functions]) => [
    name,
    {
      label: name === 'mx_laneBeat_{width}' ? 'Détection de tempo' : name === 'mx_beatClick' ? 'Métronome Cue' : name,
      fields: [],
      implementation: withCalls({
        name,
        synthDef: name,
        functions,
        ...(name === 'mx_inputGain_{width}' ? SOURCE_SNIPPETS.inputGain : (LANE_SNIPPETS[name] ?? VST_SNIPPETS[name])),
      }),
    },
  ]),
);
CATALOG.internalSynthDefs['mx_laneBeat_{width}'].fields = [
  describe(
    z.number().int().min(0).max(20000),
    ['Filtre de détection', 'Hz', '0 pour le signal complet ou 20 à 20 000 Hz pour filtrer la copie analysée.'],
    0,
    'lowHz',
  ),
];
CATALOG.internalSynthDefs.mx_beatClick.fields = [
  describe(BeatBpm, ['Tempo', 'BPM', 'Tempo de l’horloge locale en mode métronome seul.'], 120, 'bpm'),
  describe(BeatCue.shape.level, ['Niveau', 'dB', 'Niveau du clic sur Cue.'], -24, 'level'),
  describe(BeatCue.shape.accent, ['Accent', 'dB', 'Ajout au premier temps, sans dépasser 0 dB.'], 0, 'accent'),
  describe(BeatCue.shape.meter, ['Mesure', undefined, 'Nombre de temps entre accents.'], 4, 'meter'),
];
CATALOG.internalSynthDefs.mx_audition_key.label = 'Sidechain';
CATALOG.internalSynthDefs.mx_audition_key.fields = [
  describe(
    z.boolean(),
    [
      'Actif',
      undefined,
      'Transmet les deux canaux auxiliaires aux détecteurs du VST3. En position Contourné, ils reçoivent du silence. Le traitement de l’entrée principale continue. Le séquenceur règle le niveau d’envoi.',
    ],
    true,
    'active',
  ),
];
CATALOG.internalSynthDefs['mx_laneSum_{width}'].fields = [
  {
    ...describe(
      wetPct,
      ['Wet/Dry', '%', 'Part du signal traité en amplitude. Le complément provient du point Dry en amont.'],
      defaultWetPct,
      'wetPct',
    ),
    step: 1,
  },
];
CATALOG.internalSynthDefs['mx_laneTap_{width}'].fields = [
  describe(
    z.enum(['all', 'separate', 'sum']),
    [
      'Routage des paires',
      undefined,
      'Depuis Entrée, garder les canaux indépendants, séparer les paires ou sommer chaque côté.',
    ],
    'all',
    'pairRouting.mode',
  ),
  describe(
    z.enum(['unity', 'average']),
    [
      'Gain de sommation',
      undefined,
      'Choix obligatoire pour sommer. Unité ou division par le nombre de paires. Le gain de la copie simple vaut 1.',
    ],
    'unity',
    'pairRouting.gain',
  ),
];
Object.assign(
  CATALOG.internalSynthDefs['mx_laneTone_{width}'],
  stage(
    LaneTone,
    {
      frequency: ['Fréquence', 'Hz', 'Sinusoïde de test à −30 dBFS sur chaque canal.'],
      replace: [
        'Remplacer le son',
        undefined,
        'Décoché pour mélanger la sinusoïde au signal entrant. Hors émission, le son passe sans modification.',
      ],
      fade: [
        'Fondu automatique · 10 ms',
        undefined,
        'Lisse le début et la fin de l’émission et le passage entre mélange et remplacement. Décoché pour une commutation immédiate.',
      ],
      emitting: [
        'Émettre le signal',
        undefined,
        'Passer l’étape à Actif, puis déclencher ici. Émission continue jusqu’à l’arrêt manuel ou au contournement. À l’ouverture et au redémarrage, l’émission est arrêtée.',
      ],
    },
    defaultLaneTone(),
    'laneTone',
    'Signal de test · −30 dBFS',
  ),
);
Object.assign(
  CATALOG.internalSynthDefs['mx_laneFile_{width}'],
  stage(
    LaneFile,
    {
      path: [
        'Fichier',
        undefined,
        'Chemin complet d’un fichier WAV, AIFF ou FLAC sur cette machine. Lu en continu depuis le disque ; le MP3 n’est pas pris en charge.',
      ],
      playing: [
        'Lecture',
        undefined,
        'Lance ou met en pause la lecture. À l’ouverture et au redémarrage du moteur, la lecture est arrêtée.',
      ],
      loop: ['Boucle', undefined, 'Reprend au début à la fin du fichier.'],
      replace: [
        'Remplacer le son',
        undefined,
        'Décoché pour ajouter le fichier au signal du couloir. Coché pour le remplacer pendant la lecture.',
      ],
      levelDb: ['Niveau', 'dB', 'Niveau du fichier avant mélange, de −60 à +12 dB.'],
    },
    defaultLaneFile(),
    'laneFile',
    'Lecteur de fichier',
  ),
);
Object.assign(
  CATALOG.internalSynthDefs['mx_laneRecord_{width}'],
  stage(
    LaneRecord,
    {
      sampleFormat: [
        'Précision',
        undefined,
        'Précision des échantillons du prochain fichier WAV : entiers 16 ou 24 bits, ou flottants 32 bits. Un enregistrement en cours garde la précision de son démarrage.',
      ],
    },
    defaultLaneRecord(),
    'laneRecord',
    'Enregistreur de fichier',
  ),
);
for (const name of ['mx_laneClip_{width}', 'mx_laneClip2x_{width}']) {
  Object.assign(
    CATALOG.internalSynthDefs[name],
    stage(
      LaneClip,
      {
        thresholdDb: ['Seuil', 'dBFS', 'Plafond symétrique de la courbe par canal.'],
        soft: ['Doux (tanh)', undefined, 'Décoché pour un écrêtage franc.'],
        startPct: [
          'Début de saturation (doux)',
          '%',
          'Pourcentage du plafond en amplitude. En mode doux, la courbe reste linéaire jusque-là. 0 % reprend le tanh historique, 100 % donne un écrêtage franc. Sans effet en mode franc.',
        ],
        oversample: [
          'Suréchantillonnage ×2',
          undefined,
          'Réduit le repliement. Ajoute 7 échantillons de retard sans compensation.',
        ],
      },
      defaultLaneClip(),
      'laneClip',
      'Écrêteur',
    ),
  );
}
CATALOG.sections = [
  { label: 'Source', scope: 'source', path: ['source'] },
  { label: 'Multibande', scope: 'source', path: ['source', 'bandCompressor'] },
  { label: 'Master et Cue', scope: 'output', path: ['output'] },
  { label: 'Bancs de mesure', scope: 'bench', path: ['bench'] },
  { label: 'Moteur', scope: 'synthdef', path: ['internalSynthDefs'] },
];
CATALOG.output.eq.extraBands = EQ_EXTRA_BANDS;
CATALOG.output.eq.vst3Effect = {
  variantId: HOST_EQUALIZER.id,
  name: 'Égaliseur paramétrique',
  width: HOST_EQUALIZER.width,
};
const fixedStages = fixedStageImplementations(EQ_EXTRA_BANDS, CROSSOVER_CASCADES);
for (const [scope, entries] of Object.entries(fixedStages)) {
  for (const [name, implementation] of Object.entries(entries)) {
    const snippet = (scope === 'source' ? SOURCE_SNIPPETS : OUTPUT_SNIPPETS)[name];
    const documented = withCalls({ ...implementation, ...snippet });
    if (name === 'bandCompressor') {
      for (const band of ['low', 'mid', 'high']) CATALOG.source.bandCompressor[band].implementation = documented;
    } else if (name === 'crossover') {
      CATALOG.source.bandCompressor.crossover.implementation = documented;
    } else {
      CATALOG[scope][name].implementation = documented;
    }
  }
}

// La sélection appartient à l’étape du couloir, en dehors des réglages natifs de la source.
for (const stage of [
  ...Object.values(CATALOG.source),
  ...Object.values(CATALOG.source.bandCompressor),
  ...Object.values(CATALOG.internalSynthDefs),
]) {
  const models = stage.synthDefs ?? [stage.implementation];
  if (models.some((model) => model?.mapping?.mxFirst === 'channels')) {
    stage.laneFields = [...(stage.laneFields ?? []), { key: 'channels', label: 'Canaux traités' }];
  }
}

/** Relie uniquement les contrôles réellement compilés aux champs du contrat. */
export function graphStages(name, controls, nodes, variant) {
  const pattern = name.replace(/_([1-9]\d*)$/, '_{width}');
  const stages = [];
  const { bandCompressor, ...source } = CATALOG.source;
  function collect(scope, entries, prefix = '') {
    for (const [group, entry] of Object.entries(entries)) {
      const models = entry.synthDefs ?? [entry.implementation];
      if (group === 'input' && scope === 'source' && pattern === 'mx_inputGain_{width}')
        models.push(CATALOG.internalSynthDefs[pattern].implementation);
      const copy =
        variant && variant.scope === scope && variant.stage === group && [name, pattern].includes(variant.def);
      const model = copy
        ? models.find((item) => item?.id === variant.model)
        : models.find((item) => item && [name, pattern].includes(item.def ?? item.synthDef));
      if (!model) continue;
      const stage = prefix + group;
      const fields = Object.fromEntries(entry.fields.map(({ key }) => [key, key]));
      const names = scope === 'source' ? sourceControls(group, fields) : outputControls(group, fields);
      if (model.mapping?.mxFirst === 'channels') names.mxFirst = names.mxCount = 'channels';
      for (const control of controls) {
        if (Object.hasOwn(names, control.name)) control.setting = { scope, stage, field: names[control.name] };
      }
      stages.push({
        scope,
        stage,
        sourceRanges: copy ? [] : (model.sourceRanges ?? []),
        nodeIndices: [],
        nodeRange: null,
      });
    }
  }
  collect('source', source);
  collect('source', bandCompressor, 'bandCompressor.');
  collect('output', CATALOG.output);
  for (const stage of stages) {
    const members = stages.length === 1 ? nodes : nodes.filter((node) => node.stage === stage.stage);
    stage.nodeIndices = members.map((node) => node.index);
    if (!members.length) continue;
    const constructionRanges = [...new Set(members.map((node) => node.sourceRange).filter(Boolean))];
    if (constructionRanges.length) stage.sourceRanges = constructionRanges;
    const { index: from } = members[0],
      { index: to } = members.at(-1);
    if (to - from + 1 === members.length) stage.nodeRange = { from, to };
    if (stages.length === 1) {
      for (const node of members) node.stage = stage.stage;
    }
  }
  return stages;
}

/** Copie du catalogue : la route et les tests ne peuvent pas le modifier. */
export function buildParameterCatalog(models, compositions = []) {
  const catalog = structuredClone(CATALOG);
  catalog.source.lp.scDsp = structuredClone({
    ...scDspSheets,
    ...nativeFaustSheets,
    ...Object.fromEntries(compositions.map((effect) => [effect.id, nativeFaustSheet(effect)])),
    fileLink: filePlayerSheet,
  });
  if (models) {
    const available = new Set(
      Object.entries(models)
        .filter(([, loaded]) => loaded === true)
        .map(([id]) => id),
    );
    const compressor = catalog.output.compressor;
    const model = compressor.fields.find((field) => field.key === 'model');
    model.options = model.options.filter((id) => available.has(id));
    model.optionInfo = model.optionInfo.filter(({ value }) => available.has(value));
    compressor.synthDefs = compressor.synthDefs.filter(({ id }) => available.has(id));
  }
  return catalog;
}
