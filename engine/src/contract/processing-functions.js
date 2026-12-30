import {
  argument,
  LAG_FUNCTION,
  GAIN_METER_FUNCTIONS,
  MEASURED_GAIN_FUNCTIONS,
  synthDefFunctions,
  outputSynthDefEntry,
} from './synthdef-catalog.js';

const direct = (name, key, impact, constraint) => argument(name, 'direct', impact, [key], constraint);
const derived = (name, controls, impact, constraint) => argument(name, 'derived', impact, controls, constraint);
const fixed = (name, impact, project) => argument(name, 'fixed', impact, [], { project });
const signal = (name, impact) => argument(name, 'signal', impact);
const fn = (name, ...parameters) => ({ name, parameters });
const group = (name, callNames, ...parameters) => ({ name, callNames, parameters });
const audio = signal('in', 'Signal entrant dans cet étage, fourni par le graphe.');
const sanitize = (impact) =>
  fn(
    'Sanitize.ar',
    signal('in', impact),
    fixed(
      'replace',
      'Remplace les NaN, infinis et nombres dénormalisés.',
      'Zéro, valeur par défaut de SuperCollider. Aucun plafonnement des amplitudes normales.',
    ),
  );
const gain = (key = 'mul') => direct('mul', key, 'Multiplie l’amplitude en sortie de la fonction.');
const offset = (key = 'add') => direct('add', key, 'Ajoute une composante continue à la sortie.');
const enabled = direct('enabled', 'enabled', 'Active le traitement ou laisse passer le signal direct.');
const unity = argument('mul', 'fixed', '1 par défaut, le niveau de la bande est conservé après le filtre.');
const zero = argument('add', 'fixed', '0 par défaut, le filtre n’ajoute pas de décalage.');

const dcBlock = group(
  'Filtre anti-DC',
  ['Sanitize.ar', 'LeakDC.ar', 'SampleDur.ir', 'Select.ar'],
  audio,
  fixed(
    'coef',
    'Retire la composante continue indépendamment sur chaque canal après gain.',
    'Pôle exp(−2π × 5 × SampleDur.ir) pour une coupure de 5 Hz à la fréquence du serveur. Sanitize remplace les échantillons invalides par zéro avant le filtre.',
  ),
  direct('which', 'dcBlock', 'Sélectionne le signal filtré avant mesure. Le chemin direct est conservé par défaut.'),
);
const lr4Phase = fn(
  'BAllPass.ar',
  audio,
  direct(
    'freq',
    'midHighFreq',
    'Aligne la phase du grave sur le raccord médium/aigu pour obtenir une somme plate à gains unitaires.',
  ),
  fixed(
    'rq',
    '√2 correspond à l’inverse du Q Butterworth.',
    'Valeur déduite du raccord Linkwitz–Riley du quatrième ordre.',
  ),
  unity,
  zero,
);

function eqFunctions(extraBands) {
  const bands = [
    ['low', 'BLowShelf.ar', 'rs', 'Rs'],
    ['mid', 'BPeakEQ.ar', 'rq', 'Rq'],
    ['high', 'BHiShelf.ar', 'rs', 'Rs'],
  ];
  return [
    fn(
      'Select.ar',
      direct(
        'which',
        'bypass',
        'Le booléen de session est transmis au contrôle bypass de source ou eqBypass de sortie. Au changement il sélectionne 0 (égalisation) ou 1 (signal direct).',
      ),
      signal(
        'array',
        'Les deux chemins de chaque canal sont la sortie des bandes en série et le signal entrant. SCMixer garde les réglages et réserve le contournement aux bandes de cet égaliseur. Les étages passe-haut et passe-bas conservent chacun leur propre état.',
      ),
    ),
    ...bands.map(([band, name, shape, suffix]) =>
      fn(
        name,
        audio,
        direct('freq', `${band}Freq`, 'Déplace la fréquence centrale ou de transition de la bande.'),
        direct(shape, `${band}${suffix}`, 'Change la pente du plateau ou la largeur de la cloche.'),
        derived('db', [band, 'rangeDb'], 'Gain de la bande en dB, calculé par (2 × valeur − 1) × rangeDb.'),
        gain(`${band}Mul`),
        offset(`${band}Add`),
      ),
    ),
    lr4Phase,
    group(
      'LPF.ar / HPF.ar en mode solo ou coupure',
      ['LPF.ar', 'HPF.ar'],
      audio,
      derived('freq', ['lowMidFreq', 'midHighFreq'], 'Règle les deux frontières du signal réparti entre les bandes.'),
      fixed(
        'Nombre de cellules',
        'Deux filtres identiques par cascade déterminent la pente de séparation.',
        'Deux cellules choisies pour cette répartition.',
      ),
      fixed(
        'Transition solo / coupure',
        'Le Lag de 10 ms adoucit le changement de combinaison des bandes.',
        'Durée choisie dans SCMixer.',
      ),
      ...bands.flatMap(([band]) => [
        direct(`${band}Mute`, `${band}Mute`, 'Coupe cette bande avant la somme, même si son solo est actif.'),
        direct(
          `${band}Solo`,
          `${band}Solo`,
          'Additionne cette bande aux autres solos actifs. Sans solo ni coupure, le signal suit les filtres en série.',
        ),
      ]),
    ),
    ...extraBands.flatMap((band, index) => {
      const shapes = ['Notch', 'BandPass', 'HighPass', 'LowPass', 'LowShelf', 'HighShelf'].map((shape) => band + shape);
      return [
        group(
          `SOS.ar · point ${index + 1}`,
          ['SOS.ar', 'Select.kr'],
          audio,
          derived(
            'a0, a1, a2, b1, b2',
            [`${band}Freq`, `${band}Bandwidth`, `${band}Q`, `${band}Gain`, ...shapes, `${band}Steep`],
            'Coefficients de la première section, calculés à chaque bloc de contrôle par ~mxEqPointCoefs avec les formules de R. Bristow-Johnson, celles de BPeakEQ (cloche), BBandStop (coupe-bande), BHiPass et BLowPass (passe-haut et passe-bas), BLowShelf et BHiShelf (plateaux). Pour la cloche, la largeur en octaves devient rq = 2 sinh(ln(2)/2 × largeur × w/sin(w)). Le passe-bande prend α = sin(w) × rq/2 : ses limites à −3 dB coïncident avec celles du coupe-bande. Le Q règle la résonance des passe-haut et passe-bas et la pente S des plateaux (rs = 1/Q, borné à 1 − 1.96/(A + 1/A) au moins pour que le filtre reste stable aux pentes extrêmes). Select.kr retient le jeu de la forme choisie.',
            {
              project:
                'Fréquence limitée à 45 % de la fréquence d’échantillonnage (marge choisie par rapport à Nyquist). Un SOS.ar unique remplace les filtres en parallèle des trois anciennes bandes : un seul filtre calcule le signal quelle que soit la forme.',
            },
          ),
          derived(
            'Seconde section',
            [`${band}Steep`, `${band}HighPass`, `${band}LowPass`, `${band}Q`],
            'Pente 24 dB/oct d’un passe-haut ou d’un passe-bas : la même section est répétée, avec √Q dans chacune comme BHiPass4 et BLowPass4. Sinon la seconde section laisse passer le signal (a0 = 1).',
          ),
          unity,
          zero,
        ),
        fn(
          `Sélection du point ${index + 1}`,
          direct(
            'Libellé de session',
            `${band}Name`,
            'Nomme ce point dans le graphe et les presets. Ce texte reste dans la session et ne pilote aucun argument de SynthDef.',
          ),
          ...shapes.map((key) =>
            direct(
              key.slice(band.length).replace(/^./, (c) => c.toLowerCase()),
              key,
              'Choisit la forme du point. Une seule forme à la fois ; toutes éteintes, le point est une cloche.',
            ),
          ),
          direct('enabled', `${band}Enabled`, 'Ajoute ou retire l’effet de ce point sur le signal.'),
        ),
      ];
    }),
  ];
}

function sourceMixFunctions() {
  const position = derived(
    'pos',
    ['balance'],
    'Convertit 0 à 1 en −1 à +1 pour déplacer le mono ou atténuer un canal du signal stéréo.',
  );
  return [
    {
      ...fn('Pan2.ar', audio, position, direct('level', 'panLevel', 'Ajuste le niveau de la panoramisation mono.')),
      width: 'mono',
    },
    {
      ...fn(
        'Mix.new',
        signal(
          'array',
          'Par côté, additionne les entrées de la source. À la création du nœud, pairSideN vient du routage : −1 pour la gauche, +1 pour la droite, 0 pour un mono envoyé aux deux côtés. Aucun diviseur.',
        ),
      ),
      width: 'stereoOrMore',
    },
    fn(
      'Choix du mixage',
      direct(
        'useSplay',
        'useSplay',
        'Désactivé : somme stéréo des paires. Activé : spatialisation Splay. La transition suit le lissage de la source.',
      ),
    ),
    {
      ...fn(
        'Splay.ar',
        signal('inArray', 'Canaux de la source à répartir sur deux sorties.'),
        direct('spread', 'spread', 'Resserre ou élargit la distribution des canaux.'),
        direct('level', 'splayLevel', 'Ajuste le niveau de répartition.'),
        direct('center', 'center', 'Déplace le centre de la répartition.'),
        direct(
          'levelComp',
          'levelComp',
          'Modifie la compensation de niveau liée au nombre de canaux. Avec SuperCollider 3.13, SCMixer multiplie level par (1 / nombre de canaux) élevé à cet exposant borné entre 0 et 1, puis passe false à levelComp. SuperCollider 3.14 applique directement cette formule.',
        ),
      ),
      width: 'stereoOrMore',
    },
    {
      ...fn(
        'Balance2.ar',
        signal('left', 'Canal gauche du mixage choisi (somme ou Splay).'),
        signal('right', 'Canal droit du mixage choisi (somme ou Splay).'),
        position,
        direct('level', 'balanceLevel', 'Ajuste le niveau après la balance stéréo.'),
      ),
      width: 'stereoOrMore',
    },
    fn(
      'Niveau et envoi Cue',
      direct('volume', 'volume', 'Change le niveau de la tranche.'),
      direct('mute', 'mute', 'Coupe le signal avant la distribution.'),
      direct('cue', 'cue', 'Dose le signal stéréo envoyé à Cue.'),
    ),
    fn(
      'Select.kr',
      signal(
        'which',
        'cueOverride positif ou nul sélectionne le gain du couloir. La valeur interne −1 conserve la commande Cue de la tranche.',
      ),
      signal('array', 'Gain Cue lissé et gain linéaire de destination.'),
    ),
    sanitize('Protège la commande avant fader contre un signal invalide.'),
    fn(
      'Out.ar',
      signal('bus', 'Bus mono privé de commande attribué à cette source.'),
      signal('channelsArray', 'Signal avant fader et sourdine, maximum absolu des canaux en multicanal.'),
    ),
    sanitize('Isole chaque envoi après son gain pour protéger les autres contributions à Master et Cue.'),
    fn(
      'Out.ar',
      signal('bus', 'Bus privé de la destination Master ou Cue.'),
      signal(
        'channelsArray',
        'Signal stéréo après mixage multiplié par le gain de destination. Le rendu Master ignore le fondu de création de la source et fixe masterSend à 1. En direct, masterSend vaut 1 par défaut. Le routage convertit les dB en amplitude et met le gain à zéro pour un envoi muet.',
      ),
    ),
    fn(
      'SendPeakRMS.kr',
      signal('sig', 'Chaque canal stéréo après le gain et le muet de sa destination Master ou Cue.'),
      fixed('replyRate', 'Cadence des vu-mètres SCMixer.', '10 Hz.'),
      fixed('peakLag', 'Décroissance des crêtes.', '0.25 s.'),
      fixed('cmdName', 'Adresse OSC de ces niveaux.', '/mx/lane-meter'),
      signal('replyID', 'Indice du canal mesuré dans la destination.'),
    ),
    fn(
      'VarLag.kr',
      signal('in', 'Porte commandée par le moteur à la création et au retrait de la source.'),
      fixed(
        'time',
        'Le fondu de 50 ms atténue la rupture à l’ajout ou au retrait.',
        'Durée du fondu choisie dans SCMixer.',
      ),
      fixed('warp', 'La variation du gain suit une droite.', 'Rampe linéaire.'),
      fixed('start', 'Le début du fondu est silencieux.', 'Amplitude initiale égale à zéro.'),
    ),
  ];
}

const compander = synthDefFunctions('compressor', outputSynthDefEntry('compressor', 'Compander'))[0];
const linkedCompression = [
  fn(
    'Compander.ar',
    ...compander.parameters.map((param) =>
      param.name === 'control'
        ? signal(
            'control',
            'Signal direct en mono. En multicanal, maximum des amplitudes absolues des canaux pour appliquer le même gain à chacun.',
          )
        : param,
    ),
  ),
  fn('Select.ar', direct('which', 'bypass', 'Choisit le signal direct ou compressé.')),
];

function crossoverFunctions(cascades) {
  return cascades.map((cascade) => {
    const callee = cascade.endsWith('Hp') ? 'HPF.ar' : 'LPF.ar';
    return group(
      `${callee} × 2 · ${cascade}`,
      [callee],
      audio,
      direct(
        'freq',
        ['lowLp', 'midHp'].includes(cascade) ? 'lowMidFreq' : 'midHighFreq',
        'Déplace la frontière entre deux bandes de compression.',
      ),
      ...[1, 2].flatMap((n) => [gain(`${cascade}${n}Mul`), offset(`${cascade}${n}Add`)]),
    );
  });
}

export const SOURCE_BUS_FUNCTIONS = [
  fn(
    'In.ar',
    signal('bus', 'Bus privé de la source.'),
    signal('numChannels', 'Largeur de la source à la construction.'),
  ),
  fn('ReplaceOut.ar', signal('bus', 'Même bus privé.'), signal('channelsArray', 'Signal traité, un canal par entrée.')),
];

export function fixedStageImplementations(extraBands, cascades) {
  const stage = (synthDef, name, functions) => ({ name, synthDef, functions: [...functions, LAG_FUNCTION] });
  const entry = 'mx_in_{width}';
  const eq = eqFunctions(extraBands);
  return {
    source: {
      input: stage(entry, 'Acquisition source', [
        fn(
          'SoundIn.ar',
          signal(
            'bus',
            'Un indice matériel par canal (inputChannel0, inputChannel1…), en base zéro, dans l’ordre des entrées choisi dans la source. Un recâblage remplace la chaîne avec fondu.',
          ),
          gain(),
          offset(),
        ),
        sanitize('Protège les traitements dès la lecture des entrées audio.'),
        fn(
          'Gain d’entrée',
          direct(
            'gain',
            'gain',
            'Multiplie le signal au nœud de gain, après le lissage et la compression dans l’ordre initial.',
          ),
        ),
        dcBlock,
      ]),
      inputCompressor: stage('mx_inputCompressor_{width}', '~mxBandCompress', [
        ...SOURCE_BUS_FUNCTIONS,
        fn(
          'InFeedback.ar',
          derived(
            'bus',
            ['sidechainSourceId'],
            'Bus privé de la source choisie avant fader. Si elle joue après cette piste, lecture du bloc précédent.',
          ),
          signal('numChannels', 'Un canal de détection lié.'),
        ),
        fn(
          'Select.ar',
          derived(
            'which',
            ['sidechainSourceId'],
            'Bus de commande attribué par le couloir, zéro pour la détection interne.',
          ),
          signal('array', 'Détecteur interne ou signal externe avant fader.'),
        ),
        ...linkedCompression,
        ...GAIN_METER_FUNCTIONS,
      ]),
      eq: stage('mx_eq_{width}', '~mxEqChain', eq),
      pitch: stage('mx_pitch_{width}', 'Transposition', [
        fn(
          'PitchShift.ar',
          audio,
          direct('windowSize', 'windowSize', 'Change la durée des grains. Modifier cette fenêtre recrée le nœud.', {
            project: 'Maximum choisi de 0.2 s.',
            supercollider: 'Taille fixée à la création du PitchShift.',
          }),
          derived('pitchRatio', ['semitones'], 'Décale la hauteur selon 2^(demi-tons / 12).'),
          direct('pitchDispersion', 'pitchDispersion', 'Fait varier le rapport de hauteur d’un grain à l’autre.'),
          direct('timeDispersion', 'timeDispersion', 'Fait varier le retard appliqué aux grains.'),
          gain(),
          offset(),
        ),
        fn(
          'XFade2.ar',
          signal('inA', 'Signal direct.'),
          signal('inB', 'Signal transposé.'),
          direct('pan', 'blend', 'Dose le fondu entre direct (−1) et transposé (+1).'),
          direct('level', 'level', 'Ajuste le niveau après le mélange.'),
        ),
      ]),
      mix: stage('mx_mix_{width}', 'Distribution stéréo et Cue', sourceMixFunctions()),
      bandCompressor: stage('mx_dyn_{width}', '~mxBandCompress', [
        sanitize('Protège les filtres de répartition et les détecteurs même en contournement.'),
        ...linkedCompression,
        ...GAIN_METER_FUNCTIONS,
      ]),
      crossover: stage('mx_dyn_{width}', 'Répartiteur du compresseur multibande', [
        ...crossoverFunctions(cascades),
        group(
          'HPF.ar × 2 · entrée de la branche aiguë',
          ['HPF.ar'],
          audio,
          direct('freq', 'lowMidFreq', 'Le passe-haut du premier raccord alimente aussi la branche aiguë.'),
          unity,
          zero,
        ),
        lr4Phase,
      ]),
    },
    output: {
      eq: stage('mx_output_eq', '~mxEqChain', eq),
      mix: stage('mx_output_mix', 'Volume de sortie', [
        fn('Multiplication du signal', direct('volume', 'volume', 'Change le niveau avant le compresseur final.')),
      ]),
      infraHpf: stage('mx_output_infraHpf', 'Passe-haut de sortie', [
        fn(
          'HPF.ar',
          audio,
          direct('freq', 'hz', 'Déplace la fréquence de coupure des deux canaux.'),
          gain(),
          offset(),
          enabled,
        ),
      ]),
      sideHpf: stage('mx_output_sideHpf', 'Passe-haut latéral', [
        fn(
          'HPF.ar',
          signal('in', 'Composante latérale calculée par (gauche − droite) / 2.'),
          direct('freq', 'hz', 'Déplace la coupure de la composante latérale et peut recentrer les basses.'),
          gain(),
          offset(),
          enabled,
        ),
      ]),
      clipper: stage('mx_output_clipper', 'Écrêtage', [
        fn(
          'Clip.ar',
          audio,
          direct('lo', 'lo', 'Borne la valeur minimale des échantillons.'),
          direct('hi', 'hi', 'Borne leur valeur maximale.'),
          enabled,
        ),
        fn(
          'SendPeakRMS.kr',
          signal('sig', 'Différence appliquée par Clip sur les deux canaux. Une crête non nulle déclenche le voyant.'),
          fixed('replyRate', '10 mesures par seconde.', 'Cadence des vumètres de sortie.'),
          fixed('peakLag', '0 seconde, crête de la fenêtre courante.', 'Le maintien visuel est géré par Qt.'),
          fixed('cmdName', '/mx/output-clip', 'Adresse de télémétrie interne.'),
          argument('replyID', 'derived', 'Identifiant de sortie, 0 pour Master et 1 pour Cue.'),
        ),
        ...MEASURED_GAIN_FUNCTIONS,
      ]),
    },
  };
}

function laneClipFunctions(twice) {
  return [
    ...SOURCE_BUS_FUNCTIONS,
    sanitize('Nettoie chaque canal avant écrêtage.'),
    fn(
      'Clip.ar',
      audio,
      derived('lo', ['thresholdDb'], 'Opposé du seuil converti en amplitude.'),
      derived('hi', ['thresholdDb'], 'Seuil positif en amplitude. En ×2, borne également les rebonds après filtrage.'),
    ),
    fn(
      'Clip.ar',
      audio,
      derived('lo', ['thresholdDb', 'startPct'], 'Opposé du début de saturation en amplitude.'),
      derived('hi', ['thresholdDb', 'startPct'], 'Part linéaire du signal. Seul l’excédent signé est traité par tanh.'),
    ),
    fn(
      'Select.ar',
      direct('which', 'soft', 'Franc par défaut, doux si coché.'),
      derived(
        'array',
        ['thresholdDb', 'soft', 'startPct'],
        'Franc borne les échantillons. En mode doux, A = seuil × startPct / 100 en amplitude et R = seuil − A. Au-delà de A, la valeur absolue devient A + R × tanh((|signal| − A) / R), signe conservé. Si R = 0, écrêtage franc.',
      ),
    ),
    ...(twice
      ? [
          fn(
            'Delay1.ar',
            derived(
              'in',
              ['oversample'],
              'Deux phases à fréquence double. Interpolation puis décimation par deux filtres demi-bande FIR à fenêtre de Hann. Retard total de 7 échantillons, sans compensation des chemins parallèles.',
            ),
          ),
          fn(
            'Mix.new',
            derived(
              'array',
              ['oversample'],
              'Somme des huit prises de la phase intermédiaire, sinc normalisé. Moyenne des deux phases filtrées pour réduire le repliement.',
            ),
          ),
        ]
      : [
          group(
            'Fréquence native',
            [],
            derived('mode', ['oversample'], 'Sans retard ajouté. Cocher ×2 remplace ce nœud par la version filtrée.'),
          ),
        ]),
    fn('Impulse.kr', fixed('freq', 'Cadence des mesures du moteur.', '10 Hz.')),
    fn(
      'Peak.kr',
      signal('in', 'Maximum absolu des canaux et des phases avant la courbe.'),
      signal('trig', 'Impulsion de mesure.'),
    ),
    fn(
      'Select.kr',
      direct('which', 'soft', 'Applique la courbe sélectionnée à la crête.'),
      derived(
        'array',
        ['thresholdDb', 'startPct'],
        'Rapport de crête après et avant la courbe, avant décimation. Au silence le gain vaut 1.',
      ),
    ),
    fn(
      'SendReply.kr',
      signal('trig', 'Impulsion de mesure.'),
      fixed('cmdName', 'Relais de réduction.', '/mx/gain-reduction'),
      signal('values', 'Gain de crête converti en réduction positive en dB par le moteur.'),
      fixed('replyID', 'Réduction globale de cette étape.', '−1.'),
    ),
  ];
}
export const INTERNAL_SYNTH_DEFS = {
  'mx_laneTone_{width}': [
    ...SOURCE_BUS_FUNCTIONS,
    fn(
      'VarLag.kr',
      derived(
        'in',
        ['emitting', 'replace', 'fade'],
        'Fondu facultatif, contourné par défaut. Émission et coupure du signal entrant uniquement en remplacement pendant l’émission.',
      ),
      fixed('time', 'Transition de 10 ms pour limiter les clics.', 'Choix SCMixer.'),
      fixed('warp', 'Interpolation des amplitudes.', 'Linéaire.'),
    ),
    fn(
      'SinOsc.ar',
      direct(
        'freq',
        'frequency',
        'Fréquence en Hz, de 20 à 20 000 dans SCMixer. Rester sous la moitié de la fréquence d’échantillonnage.',
      ),
      fixed('phase', 'Phase initiale nulle.', 'Même phase sur tous les canaux.'),
      fixed('mul', 'Amplitude crête de −30 dBFS avant mélange et traitements en aval.', 'Niveau de test SCMixer.'),
    ),
  ],
  'mx_laneFile_{width}': [
    ...SOURCE_BUS_FUNCTIONS,
    fn(
      'VarLag.kr',
      direct('in', 'playing', 'Lecture ou pause. La pause garde la position dans le fichier.'),
      fixed('time', 'Transition de 10 ms pour limiter les clics.', 'Choix SCMixer.'),
      fixed('warp', 'Interpolation des amplitudes.', 'Linéaire.'),
    ),
    fn(
      'BufRateScale.kr',
      derived(
        'bufnum',
        ['path'],
        'Tampon du fichier choisi : le rapport rendu est fréquence du fichier ÷ fréquence du serveur, appliqué au débit de VDiskIn.',
      ),
    ),
    fn(
      'VDiskIn.ar',
      fixed('numChannels', 'Nombre de canaux du fichier, lu dans son en-tête.', 'Une SynthDef par largeur de fichier.'),
      derived(
        'bufnum',
        ['path'],
        'Tampon de lecture ouvert sur le fichier choisi (Buffer.cueSoundFile, 65 536 trames). Changer de fichier reconstruit le couloir.',
      ),
      derived(
        'rate',
        ['playing'],
        'BufRateScale.kr(bufnum) multiplié par la lecture : rééchantillonnage cubique quand les fréquences diffèrent ; 0 en pause.',
      ),
      direct(
        'loop',
        'loop',
        'Reprend au début du fichier à la fin. Sans boucle, la lecture se tait à la fin du fichier.',
      ),
    ),
    sanitize('Nettoie chaque canal lu avant mélange.'),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus du couloir ou de la bande.'),
      derived(
        'channelsArray',
        ['replace', 'levelDb'],
        'Fichier au niveau choisi (dB convertis en gain), ajouté au signal du couloir, ou à sa place en remplacement pendant la lecture. Un fichier mono alimente tous les canaux ; un fichier plus large que le couloir est replié et atténué en proportion.',
      ),
    ),
  ],
  'mx_laneRecord_{width}': [
    fn(
      'In.ar',
      signal('bus', 'Bus du couloir ou de la bande, à la place de l’étape : signal après les étapes qui la précèdent.'),
      fixed('numChannels', 'Largeur du couloir ou de la bande.', 'Fixée à la compilation.'),
    ),
    fn(
      'DiskOut.ar',
      derived(
        'bufnum',
        ['sampleFormat'],
        'Tampon d’écriture de 65 536 trames ouvert sur un nouveau fichier WAV (Buffer.write, en-tête à la précision choisie) au démarrage, fermé à l’arrêt. Le nœud reste suspendu hors enregistrement.',
      ),
      signal(
        'channelsArray',
        'Copie de chaque canal à ce point du couloir. Rien n’est écrit sur le bus : le signal continue sans modification.',
      ),
    ),
  ],
  'mx_laneClip_{width}': laneClipFunctions(false),
  'mx_laneClip2x_{width}': laneClipFunctions(true),
  'mx_laneTap_{width}': [
    fn(
      'In.ar',
      signal(
        'bus',
        'Signal au point B choisi en amont du sélecteur, ou signal entier du couloir à l’entrée d’un répartiteur parallèle.',
      ),
      fixed('numChannels', 'Largeur du couloir ou de la bande.', 'Fixée à la compilation.'),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus du point B, de la branche ou du couloir après sommation.'),
      signal('channelsArray', 'Copie intégrale ou stéréo sur les deux premières voies, les autres à zéro.'),
    ),
    fn(
      'Select.ar',
      derived(
        'which',
        ['mode'],
        'pairIndex vaut 0 pour copier, −1 pour la somme par côté ou le numéro de paire à partir de 1.',
      ),
      derived(
        'array',
        ['gain'],
        'Paires stéréo dans l’ordre des entrées. Le gain pairGain vaut 1 ou 1/N selon le choix dans Entrée.',
      ),
    ),
    fn(
      'Mix.new',
      signal(
        'array',
        'Somme des canaux gauches ou droits des paires avant les traitements, sans limiteur automatique.',
      ),
    ),
  ],
  'mx_laneSelect_{width}': [
    fn(
      'In.ar',
      signal('bus', 'Lectures du signal courant A et de la copie du point B.'),
      fixed('numChannels', 'Largeur commune des deux signaux.', 'Fixée à la compilation.'),
    ),
    fn(
      'VarLag.kr',
      direct('in', 'selectedB', 'selectedB vaut 0 pour A et 1 pour B, depuis le sélecteur du couloir.'),
      fixed('time', 'Durée de transition Ardoise.', '20 ms selon le design system.'),
      fixed('warp', 'Interpolation des amplitudes.', 'Linéaire.'),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus du couloir ou de la bande.'),
      signal('channelsArray', 'Interpolation de A vers B à gain unitaire pour deux signaux identiques.'),
    ),
  ],
  'mx_laneMeter_{width}': [
    fn(
      'In.ar',
      signal('bus', 'Bus privé après traitement de la bande ou du couloir.'),
      fixed('numChannels', 'Largeur du couloir.', 'Fixée à la compilation.'),
    ),
    fn(
      'SendPeakRMS.kr',
      signal('sig', 'Signal multicanal mesuré sur le bus de bande ou de couloir.'),
      fixed('replyRate', 'Cadence des mètres du moteur.', '10 messages par seconde.'),
      fixed('peakLag', 'Décroissance de la crête.', '0.25 seconde comme les mètres de source.'),
      fixed('cmdName', 'Adresse OSC du relais de couloir.', '/mx/lane-meter'),
      fixed('replyID', 'Le relais associe le nœud à la cible et regroupe les canaux.', '−1 pour un relevé multicanal.'),
    ),
  ],
  'mx_laneSplit_{width}': [
    fn(
      'In.ar',
      signal('bus', 'Bus privé de la branche entrante.'),
      fixed('numChannels', 'Largeur du couloir à la construction.', 'SuperCollider fixe la largeur à la compilation.'),
    ),
    ...['LPF.ar', 'HPF.ar'].map((name) =>
      fn(
        name,
        audio,
        direct(
          'freq',
          'hz',
          'Deux filtres Butterworth en série forment chaque pente LR4. La coupure en Hz provient de la limite commune de deux bandes, strictement entre zéro et Nyquist.',
        ),
        unity,
        zero,
      ),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus privé low ou high alloué par le moteur.'),
      signal('channelsArray', 'Une sortie filtrée par canal.'),
    ),
  ],
  'mx_lanePhase_{width}': [
    fn(
      'In.ar',
      signal('bus', 'Bus privé de la bande.'),
      fixed('numChannels', 'Largeur de la bande.', 'Fixée à la compilation.'),
    ),
    fn(
      'BAllPass.ar',
      audio,
      direct('freq', 'hz', 'Coupure du raccord dans une autre branche. Aligne la phase avant la somme.'),
      fixed('rq', 'Réciproque du Q Butterworth.', '√2, imposé par la reconstruction LR4.'),
      unity,
      zero,
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus privé de la même bande.'),
      signal('channelsArray', 'Signal déphasé à gain unitaire.'),
    ),
  ],
  'mx_laneSum_{width}': [
    fn(
      'Gains des branches ou dosage Wet/Dry',
      derived(
        'leftGain',
        ['levelDb', 'wetPct'],
        'Signal traité × wetPct/100 en Wet/Dry, gain 1 si contourné. Gain linéaire de la première bande : 10^(levelDb/20), 0 si elle est muette ou exclue du solo ; 1 pour une somme intermédiaire.',
      ),
      derived(
        'rightGain',
        ['levelDb', 'wetPct'],
        'Signal direct × (1 − wetPct/100) en Wet/Dry, gain 0 si contourné. Gain linéaire de la bande ajoutée : 10^(levelDb/20), 0 si elle est muette ou exclue du solo. Réglé en place, sans reconstruire le couloir.',
      ),
    ),
    fn(
      'In.ar',
      signal('bus', 'Deux lectures des bus privés left et right des bandes.'),
      fixed('numChannels', 'Largeur du couloir.', 'Fixée à la compilation.'),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus privé du parent.'),
      signal(
        'channelsArray',
        'Somme canal par canal, à gain unitaire. Le moteur ajoute chaque bande à la somme et la retire avec son répartiteur.',
      ),
    ),
  ],
  'mx_inputGain_{width}': [
    ...SOURCE_BUS_FUNCTIONS,
    fn('Gain d’entrée', direct('gain', 'gain', 'Multiplie le signal après le lissage et la compression.')),
    dcBlock,
    fn(
      'SendPeakRMS.kr',
      signal('in', 'Signal après gain.'),
      fixed('replyRate', 'Cadence du vumètre.', '10 Hz.'),
      fixed('peakLag', 'Décroissance des crêtes.', '0.25 s.'),
    ),
    LAG_FUNCTION,
  ],
  'mx_vst3_{width}': [
    fn(
      'In.ar',
      signal('bus', 'Bus privé de la source avant son fader.'),
      derived('numChannels', [], 'Largeur de la source à la construction.'),
    ),
    fn(
      'VSTPlugin.ar',
      signal('input', 'Un signal par canal du bus de la source.'),
      derived(
        'numOut',
        [],
        'Le retour utilise la largeur de la source. Les bus principaux de l’effet doivent accepter cette largeur.',
      ),
      direct(
        'bypass',
        'bypass',
        'Vaut 1 quand l’étape est désactivée : VSTPlugin suspend le plug-in et recopie son entrée.',
      ),
      fixed('params', 'Aucun paramètre du fabricant relié à un contrôle du Synth.', 'Valeur par défaut.'),
      fixed('id', 'Le contrôleur désigne le seul UGen VST du Synth.', 'Valeur par défaut.'),
      fixed('info', 'La classe du module est identifiée à l’ouverture.', 'Valeur par défaut.'),
      fixed('blockSize', 'Le traitement suit la taille de bloc du serveur.', 'Valeur par défaut.'),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus de retour privé de cette instance.'),
      signal('channelsArray', 'Canaux traités par le plug-in.'),
    ),
  ],
  'mx_vst3_return_{width}': [
    fn(
      'In.ar',
      signal('bus', 'Relit le chemin direct et le retour privé du plug-in.'),
      derived('numChannels', [], 'Les deux chemins ont la largeur de la source.'),
    ),
    fn(
      'Select.ar',
      signal('which', 'La commande de contournement du moteur choisit entre le signal traité et le direct.'),
      signal('array', 'Signal traité et signal direct de la même source.'),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus de la source, en amont du Mix.'),
      signal('channelsArray', 'Tous les canaux du chemin sélectionné.'),
    ),
  ],
  'mx_eqdirect_{width}': [
    group(
      'In.ar / ReplaceOut.ar',
      ['In.ar', 'ReplaceOut.ar'],
      audio,
      signal(
        'bus',
        'Le signal est relu et réécrit sur le même bus sans calcul d’égalisation. Cette variante est choisie par le moteur quand l’EQ est neutre.',
      ),
    ),
  ],
  mx_audition_key: [
    fn(
      'In.ar',
      signal('bus', 'Bus privé du fichier sidechain.'),
      fixed('numChannels', 'Bus auxiliaire stéréo.', '2 canaux.'),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus de commande mono réservé au circuit.'),
      derived(
        'channelsArray',
        ['active'],
        'En écoute, Envoyer le sidechain règle connected en direct. Le maximum des valeurs absolues gauche et droite est multiplié par 1 (Actif) ou 0 (Contourné). Dans le VST3, la coupure agit avant les détecteurs sur les deux canaux auxiliaires.',
      ),
    ),
  ],
  'mx_audition_{width}': [
    fn('SoundIn.ar', signal('bus', 'Entrée 1 du moteur dupliquée ou paire 1 et 2.')),
    fn('ReplaceOut.ar', signal('bus', 'Bus privé d’entrée hôte.'), signal('channelsArray', 'Entrée de test stéréo.')),
  ],
  mx_lane_send: [
    sanitize('Isole chaque canal après son gain avant la sommation dans le bus partagé.'),
    fn(
      'SendPeakRMS.kr',
      derived('sig', ['levelDb', 'mute'], 'Canal de la destination après sommation, gain et sourdine.'),
      fixed('replyRate', 'Cadence SCMixer.', '10 Hz.'),
      fixed('peakLag', 'Décroissance des crêtes.', '0.25 s.'),
      fixed('cmdName', 'Adresse OSC de ces niveaux.', '/mx/lane-meter'),
      derived('replyID', ['channelMap'], 'Indice du canal mesuré dans la destination.'),
    ),
    fn(
      'In.ar',
      derived('bus', ['channelMap'], 'Canal de départ choisi dans la matrice, sur le bus privé après les traitements.'),
      fixed('numChannels', 'Une liaison par couple de canaux.', '1 canal.'),
    ),
    fn(
      'Out.ar',
      derived('bus', ['channelMap'], 'Canal de destination choisi dans le couloir.'),
      derived(
        'channelsArray',
        ['levelDb', 'mute'],
        'Signal multiplié par le gain linéaire de cet envoi (10 puissance dB/20), ou zéro en sourdine. Out additionne les liaisons qui rejoignent le même canal.',
      ),
    ),
  ],
  mx_output_reader: [
    fn(
      'In.ar',
      signal('bus', 'Somme des sources alimentees vers Master ou Cue.'),
      fixed('numChannels', 'Largeur de Master et Cue.', '2 canaux.'),
    ),
    fn(
      'ReplaceOut.ar',
      signal('bus', 'Bus prive du couloir de sortie avant le premier traitement.'),
      signal('channelsArray', 'Signal stereo lu sans modification.'),
    ),
  ],
  mx_output_writer: [
    fn(
      'In.ar',
      signal('bus', 'Bus privé après traitements de sortie.'),
      fixed('numChannels', 'Largeur de Master et Cue.', '2 canaux.'),
    ),
    fn(
      'Out.ar',
      derived(
        'channelsArray',
        ['levelDb', 'mute'],
        'Signal après gain de la destination physique principale, nul en sourdine.',
      ),
      derived('bus', ['firstChannel', 'channelMap'], 'Paire matérielle configurée par le routage Master ou Cue.'),
    ),
    fn(
      'SendPeakRMS.kr',
      derived(
        'sig',
        ['levelDb', 'mute'],
        'Crêtes et niveau RMS mesurés séparément sur les deux canaux de sortie et sur chaque canal après gain de la destination physique.',
      ),
      fixed(
        'replyRate',
        'Une cadence plus élevée donne un vumètre plus réactif et augmente les messages.',
        '10 mesures par seconde.',
      ),
      fixed('peakLag', 'Temps de décroissance de la crête.', '0.25 s.'),
    ),
  ],
  'mx_viz_{width}': [
    group(
      'In.ar / Mix',
      ['In.ar', 'Mix.new'],
      signal(
        'bus',
        'Avant effets : un bus matériel par canal dans l’ordre des entrées. Après effets : les canaux du bus privé. La sonde moyenne ces lectures et suit le recâblage de la source.',
      ),
    ),
    group(
      'Phasor.ar / BufWr.ar',
      ['Phasor.ar', 'BufWr.ar'],
      signal('buffer', 'Buffer circulaire alloué par le moteur.'),
      derived('end', [], 'La position reboucle après le nombre de frames du buffer.'),
      fixed('rate', 'Écrit une valeur par échantillon de la source.', 'Pas de 1 frame.'),
    ),
    fn(
      'ReplaceOut.kr',
      signal('phaseBus', 'Bus privé recevant la prochaine position d’écriture pour réordonner la fenêtre.'),
    ),
  ],
  mx_analyzer: [
    group(
      'BPF.ar × 2',
      ['BPF.ar'],
      audio,
      fixed('freq', 'Centre de chacune des bandes mesurées.', '31 fréquences espacées d’un tiers d’octave.'),
      fixed('rq', 'Règle la largeur et le recouvrement des bandes.', 'Inverse de Q choisi de 0.2316.'),
    ),
    group(
      'LPF.ar / SendReply.kr',
      ['LPF.ar', 'SendReply.kr'],
      fixed('freq', 'Lisse la puissance avant de calculer le niveau RMS.', 'Coupure de 8 Hz.'),
      fixed('rate', 'Contrôle la cadence de mise à jour de la mesure.', '15 messages par seconde.'),
    ),
  ],
  mx_beatClick: [
    group(
      'Horloge locale',
      ['TempoClock.new'],
      derived(
        'tempo',
        ['bpm'],
        'En mode métronome seul, SCMixer divise le tempo manuel (1 à 600 BPM) par 60 pour fournir les temps par seconde. Départ 50 ms après la commande.',
      ),
    ),

    group(
      'Impulsion de Cue',
      ['Decay2.kr'],
      signal('in', 'Déclenchement sur chaque temps de la grille.'),
      fixed('attackTime', 'Attaque de 1 ms.', 'Clic court.'),
      fixed('decayTime', 'Décroissance de 25 ms.', 'Clic court.'),
    ),
    group('Clic', ['SinOsc.ar'], fixed('freq', 'Sinusoïde de 1 kHz.', 'Repère audible.')),
    group(
      'Sortie',
      ['Out.ar'],
      signal('bus', 'Somme Cue avant traitements, sans envoi au Master.'),
      derived(
        'channelsArray',
        ['level', 'accent', 'meter'],
        'Deux copies du clic. Niveau en dB augmenté de l’accent au premier temps de la mesure puis converti en amplitude.',
      ),
    ),
  ],
  'mx_laneBeat_{width}': [
    group(
      'Lecture du signal',
      ['In.ar', 'Sanitize.ar', 'Mix.new'],
      signal('bus', 'Signal au point choisi, sans écriture sur le bus.'),
      fixed('numChannels', 'Un canal ou la moyenne de deux canaux.', 'Sélection dans l’inspecteur.'),
    ),
    group(
      'Filtre de détection',
      ['LPF.ar', 'Select.ar'],
      audio,
      direct('freq', 'lowHz', 'Coupure en Hz sur la copie analysée uniquement.'),
      derived('which', ['lowHz'], 'Zéro laisse passer la copie entière, sinon analyse du grave.'),
    ),
    group(
      'Enveloppe',
      ['Impulse.kr', 'Peak.kr', 'SendReply.kr'],
      fixed('freq', '50 lectures par seconde.', 'Une crête absolue par fenêtre de 20 ms.'),
      signal('trig', 'Réinitialise la crête et la transmet à la grille.'),
    ),
    group(
      'Analyse spectrale',
      ['LocalBuf.new', 'FFT.new'],
      fixed('numFrames', 'Taille de la FFT.', '1024 à 44.1 et 48 kHz, 2048 à 88.2 et 96 kHz selon BeatTrack.'),
      audio,
    ),
    group(
      'Pulsation et attaques',
      ['BeatTrack.kr', 'Onsets.kr'],
      signal('chain', 'Spectre du signal. Tempo candidat en temps par seconde et attaques détectées.'),
    ),
    group(
      'Intervalles',
      ['Timer.kr', 'SendReply.kr'],
      signal('trig', 'Chaque attaque transmet sa durée depuis la précédente et le tempo candidat à sclang.'),
    ),
  ],
  'mx_laneSpectrum_{width}': [
    group(
      'In.ar / Mix',
      ['In.ar', 'Mix.new'],
      signal(
        'bus',
        'Bus du point de mesure : en fin de couloir, avant ses envois (bus privé de la source, du couloir de bus ou de la bande, ou bus de sortie avant le writer de Master et Cue), ou juste après une étape, sur le bus de cette étape. Le nœud lit le bus sans l’écrire. Les canaux sont moyennés en un mid.',
      ),
      fixed('numChannels', 'Largeur du couloir.', 'Fixée à la compilation : une SynthDef par largeur.'),
    ),
    group(
      'BPF.ar × 2',
      ['BPF.ar'],
      audio,
      fixed(
        'freq',
        'Centre de chacune des bandes mesurées.',
        '31 fréquences espacées d’un tiers d’octave, les mêmes que l’analyseur Master (choix SCMixer).',
      ),
      fixed(
        'rq',
        'Règle la largeur et le recouvrement des bandes.',
        'Inverse de Q choisi de 0.2316, comme l’analyseur Master.',
      ),
    ),
    group(
      'Diagnostic et mesures temporelles',
      ['CheckBadValues.ar', 'Sanitize.ar', 'RunningSum.kr', 'Delay1.ar', 'PulseCount.kr', 'Select.kr', 'Clip.kr'],
      audio,
      fixed(
        'id, post, replace',
        'CheckBadValues détecte les valeurs non finies ou dénormalisées sans journalisation (id et post à 0). Sanitize les remplace par zéro dans la copie analysée.',
        'Analyse seule, sans écriture sur le bus. Le défaut reste visible jusqu’au retrait du point.',
      ),
      fixed(
        'numsamp',
        'Moyennes par bloc puis sur 400 ms pour RMS, continu et corrélation centrée. Sur 3 s pour le niveau court.',
        'Fenêtres arrondies au bloc audio. Corrélation stéréo bornée à ±1, absente sans variance. Les écarts types gauche et droit servent à tracer l’ellipse stéréo sans transmettre d’audio.',
      ),
      fixed(
        'trig',
        'Comptage à 10 Hz pour les blocs de sonie intégrée et pas de 1 s pour la plage de sonie.',
        'Blocs de 400 ms tous les 100 ms. Mesure depuis la pose de la sonde.',
      ),
      fixed(
        'in',
        'Estimation des crêtes entre échantillons par interpolation ×4.',
        'Trois phases de sinc à fenêtre de Hann de 16 échantillons avec Delay1. Mono et stéréo.',
      ),
    ),
    group(
      'Peak.kr / SOS.ar / RunningSum.ar',
      ['Peak.kr', 'SOS.ar', 'RunningSum.ar', 'A2K.kr', 'Impulse.kr'],
      audio,
      fixed(
        'trig',
        'Crête maximale des canaux entre deux messages.',
        'Déclenchement par Impulse.kr à la cadence du spectre.',
      ),
      fixed(
        'a0, a1, a2, b1, b2',
        'Pondération K indépendante par canal, avant la somme des puissances.',
        'Deux biquads selon ITU-R BS.1770 calculés à la fréquence du serveur. Mono et stéréo uniquement, faute de positions connues au-delà.',
      ),
      fixed(
        'numsamp',
        'Puissance moyenne pour le niveau momentané en LUFS.',
        'Fenêtre glissante de 400 ms en échantillons, selon EBU Mode. Conversion par le relais : −0.691 + 10 log10(P).',
      ),
    ),
    group(
      'LPF.ar / SendReply.kr',
      ['LPF.ar', 'SendReply.kr'],
      fixed('freq', 'Lisse la puissance avant de calculer le niveau RMS.', 'Coupure de 8 Hz.'),
      fixed(
        'rate',
        'Contrôle la cadence de mise à jour de la colonne Spectre.',
        '15 messages par seconde, comme l’analyseur Master. Sclang remplace le nœud par le point de mesure (« couloir » ou « couloir@étape ») avant de relayer /mx/lane-spectrum.',
      ),
    ),
  ],
  mx_record: [
    fn(
      'DiskOut.ar',
      signal('bufnum', 'Buffer de fichier, alloué et configuré par le moteur d’enregistrement.'),
      signal('channelsArray', 'Signal stéréo lu sur le bus de Master.'),
    ),
  ],
  mx_bench_dynamics_source: [
    group(
      'SinOsc.ar / Mix',
      ['SinOsc.ar', 'Mix.new'],
      fixed('freq', 'Fréquences du signal d’essai, distinctes pour les trois bandes.', '100, 1 000 et 8 000 Hz.'),
      fixed('phase', 'Fixe la phase de départ des sinusoïdes.', '0 radian.'),
      fixed('mul', 'Règle l’amplitude de chaque sinusoïde.', '0.25.'),
    ),
  ],
  mx_bench_dynamics_meter: [
    fn(
      'SendPeakRMS.kr',
      signal('in', 'RMS stéréo calculé comme racine de la moyenne des deux puissances.'),
      fixed('replyRate', 'Cadence de la mesure d’essai.', '1 Hz.'),
      fixed('peakLag', 'Temps de décroissance de la crête.', '0.25 s.'),
    ),
  ],
  mx_eqlab_noise: [
    fn(
      'PinkNoise.ar',
      fixed('mul', 'Niveau du bruit d’excitation envoyé au banc.', 'Amplitude 0.2 par défaut, sans commande publique.'),
    ),
  ],
  mx_eqlab_legacy: [
    group(
      'Lag.kr / produit des gains',
      ['Lag.kr'],
      ...['low', 'mid', 'high'].map((key) =>
        derived(
          key,
          [key],
          'Convertit le réglage de 0 à 1 en gain entre 0.5 et 2. Le produit des trois gains est appliqué deux fois.',
        ),
      ),
      fixed('lagTime', 'Lisse les mouvements des réglages d’essai.', '50 ms.'),
    ),
  ],
  mx_eqlab_threeband: [
    ...[
      ['BLowShelf.ar', 'low', '80 Hz, rs = 0.5'],
      ['BPeakEQ.ar', 'mid', '1 000 Hz, rq = 0.7'],
      ['BHiShelf.ar', 'high', '8 000 Hz, rs = 0.5'],
    ].map(([name, key, values]) =>
      fn(
        name,
        audio,
        fixed('freq / rs ou rq', 'Définit la forme de la bande du banc.', values),
        derived(
          'db',
          [key],
          'Convertit la commande de 0 à 1 en gain de −12 à +12 dB. Le filtre est appliqué deux fois.',
        ),
      ),
    ),
    fn('Lag.kr', fixed('lagTime', 'Lisse les mouvements des réglages d’essai.', '50 ms.')),
  ],
  mx_lab_monitor: [
    group(
      'In.ar / ReplaceOut.ar',
      ['In.ar', 'ReplaceOut.ar'],
      audio,
      signal('out', 'Remplace temporairement Master par la sortie du banc EQ.'),
    ),
  ],
  mx_probe_faustRMS: [
    fn(
      'MixetteFaustRMS.ar',
      signal('left', 'Canal gauche silencieux produit par DC.ar(0).'),
      signal('right', 'Canal droit silencieux produit par DC.ar(0).'),
      fixed('thresholdDb', 'Seuil de compression du nœud de test.', '−20 dB.'),
      fixed('slopeBelow', 'Pente sous le seuil du nœud de test.', '1.'),
      fixed('slopeAbove', 'Pente au-dessus du seuil du nœud de test.', '0.25.'),
      fixed('attackMs', 'Attaque du nœud de test.', '10 ms.'),
      fixed('releaseMs', 'Relâchement du nœud de test.', '100 ms.'),
    ),
  ],
};
