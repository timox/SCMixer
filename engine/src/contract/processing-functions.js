import { argument, LAG_FUNCTION, synthDefFunctions, outputSynthDefEntry } from './synthdef-catalog.js';

const direct = (name, key, impact, constraint) => argument(name, 'direct', impact, [key], constraint);
const derived = (name, controls, impact, constraint) => argument(name, 'derived', impact, controls, constraint);
const fixed = (name, impact, project) => argument(name, 'fixed', impact, [], { project });
const signal = (name, impact) => argument(name, 'signal', impact);
const fn = (name, ...parameters) => ({ name, parameters });
const group = (name, callNames, ...parameters) => ({ name, callNames, parameters });
const audio = signal('in', 'Signal entrant dans cet étage, fourni par le graphe.');
const gain = (key = 'mul') => direct('mul', key, 'Multiplie l’amplitude en sortie de la fonction.');
const offset = (key = 'add') => direct('add', key, 'Ajoute une composante continue à la sortie.');
const enabled = direct('enabled', 'enabled', 'Active le traitement ou laisse passer le signal direct.');
const unity = argument('mul', 'fixed', '1 par défaut, le niveau de la bande est conservé après le filtre.');
const zero = argument('add', 'fixed', '0 par défaut, le filtre n’ajoute pas de décalage.');

const lr4Phase = fn('BAllPass.ar', audio,
  direct('freq', 'midHighFreq', 'Aligne la phase du grave sur le raccord médium/aigu pour obtenir une somme plate à gains unitaires.'),
  fixed('rq', '√2 correspond à l’inverse du Q Butterworth.', 'Valeur déduite du raccord Linkwitz–Riley du quatrième ordre.'), unity, zero);

function eqFunctions(extraBands) {
  const bands = [['low', 'BLowShelf.ar', 'rs', 'Rs'], ['mid', 'BPeakEQ.ar', 'rq', 'Rq'], ['high', 'BHiShelf.ar', 'rs', 'Rs']];
  return [
    ...bands.map(([band, name, shape, suffix]) => fn(name, audio,
      direct('freq', `${band}Freq`, 'Déplace la fréquence centrale ou de transition de la bande.'),
      direct(shape, `${band}${suffix}`, 'Change la pente du plateau ou la largeur de la cloche.'),
      derived('db', [band, 'rangeDb'], 'Gain de la bande en dB, calculé par (2 × valeur − 1) × rangeDb.'),
      gain(`${band}Mul`), offset(`${band}Add`))),
    lr4Phase,
    group('LPF.ar / HPF.ar en mode solo ou coupure', ['LPF.ar', 'HPF.ar'], audio,
      derived('freq', ['lowMidFreq', 'midHighFreq'], 'Règle les deux frontières du signal réparti entre les bandes.'),
      fixed('Nombre de cellules', 'Deux filtres identiques par cascade déterminent la pente de séparation.', 'Deux cellules choisies pour cette répartition.'),
      fixed('Transition solo / coupure', 'Le Lag de 10 ms adoucit le changement de combinaison des bandes.', 'Durée choisie dans SCMixer.'),
      ...bands.flatMap(([band]) => [direct(`${band}Mute`, `${band}Mute`, 'Coupe cette bande avant la somme, même si son solo est actif.'),
        direct(`${band}Solo`, `${band}Solo`, 'Additionne cette bande aux autres solos actifs. Sans solo ni coupure, le signal suit les filtres en série.')])),
    ...extraBands.flatMap((band, index) => {
      const freq = derived('freq', [`${band}Freq`], 'Déplace le centre de la bande. La valeur est limitée à 45 % de la fréquence d’échantillonnage.', {
        project: 'Marge choisie par rapport à Nyquist (50 %).',
      });
      return [group(`BPeakEQ.ar · bande ${index + 4}`, ['BPeakEQ.ar'], audio, freq,
        derived('rq', [`${band}Bandwidth`, `${band}Freq`], 'Convertit la largeur en octaves en inverse de Q en tenant compte de la fréquence numérique.'),
        direct('db', `${band}Gain`, 'Amplifie ou atténue autour de la fréquence centrale.'), unity, zero),
      group(`BBandStop.ar · bande ${index + 4}`, ['BBandStop.ar'], audio, freq,
        direct('bw', `${band}Bandwidth`, 'Élargit ou resserre la bande supprimée, en octaves.'), unity, zero),
      group(`BPF.ar · bande ${index + 4}`, ['BPF.ar'], audio, freq,
        derived('rq', [`${band}Bandwidth`, `${band}Freq`], 'Pour w = 2π × fréquence / fréquence d’échantillonnage et α = sin(w) × sinh(ln(2)/2 × largeur × w/sin(w)), rq = 2 × atan(α)/w. Les limites à −3 dB coïncident avec celles du coupe-bande. Élargir la bande laisse passer davantage de fréquences.'), unity, zero),
      fn(`Sélection de la bande ${index + 4}`,
        direct('Libellé de session', `${band}Name`, 'Nomme cette bande dans le graphe et les presets. Ce texte reste dans la session et ne pilote aucun argument de SynthDef.'),
        direct('notch', `${band}Notch`, 'Active le coupe-bande. Lorsque les deux sélecteurs sont éteints, la cloche utilise le gain de la bande.'),
        direct('bandPass', `${band}BandPass`, 'Active le passe-bande en série. Tout le signal traverse le filtre. Le gain est unitaire à la fréquence centrale.'),
        direct('enabled', `${band}Enabled`, 'Ajoute ou retire l’effet de cette bande sur le signal.'))];
    }),
  ];
}

function sourceMixFunctions() {
  const position = derived('pos', ['balance'], 'Convertit 0 à 1 en −1 à +1 pour déplacer le mono ou atténuer un canal du signal stéréo.');
  return [
    { ...fn('Pan2.ar', audio, position, direct('level', 'panLevel', 'Ajuste le niveau de la panoramisation mono.')), width: 'mono' },
    { ...fn('Mix.new', signal('array', 'Par côté, additionne les entrées de la source. À la création du nœud, pairSideN vient du routage : −1 pour la gauche, +1 pour la droite, 0 pour un mono envoyé aux deux côtés. Aucun diviseur.')), width: 'stereoOrMore' },
    fn('Choix du mixage', direct('useSplay', 'useSplay', 'Désactivé : somme stéréo des paires. Activé : spatialisation Splay. La transition suit le lissage de la source.')),
    { ...fn('Splay.ar', signal('inArray', 'Canaux de la source à répartir sur deux sorties.'),
      direct('spread', 'spread', 'Resserre ou élargit la distribution des canaux.'),
      direct('level', 'splayLevel', 'Ajuste le niveau de répartition.'),
      direct('center', 'center', 'Déplace le centre de la répartition.'),
      direct('levelComp', 'levelComp', 'Modifie la compensation de niveau liée au nombre de canaux.')), width: 'stereoOrMore' },
    { ...fn('Balance2.ar', signal('left', 'Canal gauche du mixage choisi (somme ou Splay).'),
      signal('right', 'Canal droit du mixage choisi (somme ou Splay).'),
      position, direct('level', 'balanceLevel', 'Ajuste le niveau après la balance stéréo.')), width: 'stereoOrMore' },
    fn('Niveau et envoi Cue', direct('volume', 'volume', 'Change le niveau de la tranche.'),
      direct('mute', 'mute', 'Coupe le signal avant la distribution.'), direct('cue', 'cue', 'Dose le signal stéréo envoyé à Cue.')),
    fn('VarLag.kr', signal('in', 'Porte commandée par le moteur à la création et au retrait de la source.'),
      fixed('time', 'Le fondu de 50 ms atténue la rupture à l’ajout ou au retrait.', 'Durée du fondu choisie dans SCMixer.'),
      fixed('warp', 'La variation du gain suit une droite.', 'Rampe linéaire.'),
      fixed('start', 'Le début du fondu est silencieux.', 'Amplitude initiale égale à zéro.')),
  ];
}

const compander = synthDefFunctions('compressor', outputSynthDefEntry('compressor', 'Compander'))[0];
const linkedCompression = [fn('Compander.ar', ...compander.parameters.map((param) => param.name === 'control'
  ? signal('control', 'Signal direct en mono. En multicanal, maximum des amplitudes absolues des canaux pour appliquer le même gain à chacun.') : param)),
fn('Select.ar', direct('which', 'bypass', 'Choisit le signal direct ou compressé.'))];

function crossoverFunctions(cascades) {
  return cascades.map((cascade) => {
    const callee = cascade.endsWith('Hp') ? 'HPF.ar' : 'LPF.ar';
    return group(`${callee} × 2 · ${cascade}`, [callee], audio,
      direct('freq', ['lowLp', 'midHp'].includes(cascade) ? 'lowMidFreq' : 'midHighFreq', 'Déplace la frontière entre deux bandes de compression.'),
      ...[1, 2].flatMap((n) => [gain(`${cascade}${n}Mul`), offset(`${cascade}${n}Add`)]));
  });
}

export const SOURCE_BUS_FUNCTIONS = [
  fn('In.ar', signal('bus', 'Bus privé de la source.'), signal('numChannels', 'Largeur de la source à la construction.')),
  fn('ReplaceOut.ar', signal('bus', 'Même bus privé.'), signal('channelsArray', 'Signal traité, un canal par entrée.')),
];

export function fixedStageImplementations(extraBands, cascades) {
  const stage = (synthDef, name, functions) => ({ name, synthDef, functions: [...functions, LAG_FUNCTION] });
  const entry = 'mx_in_{width}';
  const output = 'mx_output_base';
  const eq = eqFunctions(extraBands);
  return {
    source: {
      input: stage(entry, 'Acquisition source', [fn('SoundIn.ar', signal('bus', 'Un indice matériel par canal (inputChannel0, inputChannel1…), en base zéro, dans l’ordre des entrées choisi dans la source. Un recâblage remplace la chaîne avec fondu.'), gain(), offset()),
        fn('Gain d’entrée', direct('gain', 'gain', 'Multiplie le signal au nœud de gain, après le lissage et la compression dans l’ordre initial.'))]),
      inputCompressor: stage('mx_inputCompressor_{width}', '~mxBandCompress', [...SOURCE_BUS_FUNCTIONS, ...linkedCompression]),
      eq: stage('mx_eq_{width}', '~mxEqChain', eq),
      pitch: stage('mx_pitch_{width}', 'Transposition', [fn('PitchShift.ar', audio,
        direct('windowSize', 'windowSize', 'Change la durée des grains. Modifier cette fenêtre recrée le nœud.', {
          project: 'Maximum choisi de 0,2 s.', supercollider: 'Taille fixée à la création du PitchShift.',
        }),
        derived('pitchRatio', ['semitones'], 'Décale la hauteur selon 2^(demi-tons / 12).'),
        direct('pitchDispersion', 'pitchDispersion', 'Fait varier le rapport de hauteur d’un grain à l’autre.'),
        direct('timeDispersion', 'timeDispersion', 'Fait varier le retard appliqué aux grains.'), gain(), offset()),
      fn('XFade2.ar', signal('inA', 'Signal direct.'), signal('inB', 'Signal transposé.'),
        direct('pan', 'blend', 'Dose le fondu entre direct (−1) et transposé (+1).'),
        direct('level', 'level', 'Ajuste le niveau après le mélange.'))]),
      mix: stage('mx_mix_{width}', 'Distribution stéréo et Cue', sourceMixFunctions()),
      bandCompressor: stage('mx_dyn_{width}', '~mxBandCompress', linkedCompression),
      crossover: stage('mx_dyn_{width}', 'Répartiteur du compresseur multibande', [...crossoverFunctions(cascades),
        group('HPF.ar × 2 · entrée de la branche aiguë', ['HPF.ar'], audio,
          direct('freq', 'lowMidFreq', 'Le passe-haut du premier raccord alimente aussi la branche aiguë.'), unity, zero), lr4Phase]),
    },
    output: {
      eq: stage(output, '~mxEqChain', eq),
      mix: stage(output, 'Volume de sortie', [fn('Multiplication du signal', direct('volume', 'volume', 'Change le niveau avant le compresseur final.'))]),
      infraHpf: stage(output, 'Passe-haut de sortie', [fn('HPF.ar', audio, direct('freq', 'hz', 'Déplace la fréquence de coupure des deux canaux.'), gain(), offset(), enabled)]),
      sideHpf: stage(output, 'Passe-haut latéral', [fn('HPF.ar', signal('in', 'Composante latérale calculée par (gauche − droite) / 2.'),
        direct('freq', 'hz', 'Déplace la coupure de la composante latérale et peut recentrer les basses.'), gain(), offset(), enabled)]),
      clipper: stage(output, 'Écrêtage', [fn('Clip.ar', audio,
        direct('lo', 'lo', 'Borne la valeur minimale des échantillons.'), direct('hi', 'hi', 'Borne leur valeur maximale.'), enabled),
        fn('SendPeakRMS.kr', signal('sig', 'Différence appliquée par Clip sur les deux canaux. Une crête non nulle déclenche le voyant.'),
          fixed('replyRate', '10 mesures par seconde.', 'Cadence des vumètres de sortie.'),
          fixed('peakLag', '0 seconde, crête de la fenêtre courante.', 'Le maintien visuel est géré par Qt.'),
          fixed('cmdName', '/mx/output-clip', 'Adresse de télémétrie interne.'),
          argument('replyID', 'derived', 'Identifiant de sortie, 0 pour Master et 1 pour Cue.'))]),
    },
  };
}

export const INTERNAL_SYNTH_DEFS = {
  'mx_inputGain_{width}': [...SOURCE_BUS_FUNCTIONS, fn('Gain d’entrée', direct('gain', 'gain', 'Multiplie le signal après le lissage et la compression.')),
    fn('SendPeakRMS.kr', signal('in', 'Signal après gain.'), fixed('replyRate', 'Cadence du vumètre.', '10 Hz.'),
      fixed('peakLag', 'Décroissance des crêtes.', '0,25 s.')), LAG_FUNCTION],
  mx_vst3_2: [
    fn('In.ar', signal('bus', 'Bus privé de la source avant son fader.'), fixed('numChannels', 'Lit la paire gauche et droite.', 'Première version stéréo.')),
    fn('VSTPlugin.ar', signal('input', 'Signal stéréo du bus de la source.'),
      fixed('numOut', 'Le retour du plug-in occupe deux canaux.', 'Deux sorties.'),
      fixed('bypass', 'Le sélecteur externe peut rétablir le direct.', 'Valeur par défaut du UGen, 0.'),
      fixed('params', 'Aucun paramètre du fabricant relié à un contrôle du Synth.', 'Valeur par défaut.'),
      fixed('id', 'Le contrôleur désigne le seul UGen VST du Synth.', 'Valeur par défaut.'),
      fixed('info', 'La classe du module est identifiée à l’ouverture.', 'Valeur par défaut.'),
      fixed('blockSize', 'Le traitement suit la taille de bloc du serveur.', 'Valeur par défaut.')),
    fn('ReplaceOut.ar', signal('bus', 'Bus de retour privé de cette instance.'), signal('channelsArray', 'Deux canaux traités par le plug-in.')),
  ],
  mx_vst3_return_2: [
    fn('In.ar', signal('bus', 'Relit le chemin direct et le retour privé du plug-in.'), fixed('numChannels', 'Les deux chemins sont stéréo.', 'Deux canaux.')),
    fn('Select.ar', signal('which', 'La commande de contournement du moteur choisit entre le signal traité et le direct.'),
      signal('array', 'Signal traité et signal direct de la même source.')),
    fn('ReplaceOut.ar', signal('bus', 'Bus de la source, en amont du Mix.'), signal('channelsArray', 'Signal stéréo sélectionné.')),
  ],
  'mx_eqdirect_{width}': [group('In.ar / ReplaceOut.ar', ['In.ar', 'ReplaceOut.ar'], audio,
    signal('bus', 'Le signal est relu et réécrit sur le même bus sans calcul d’égalisation. Cette variante est choisie par le moteur quand l’EQ est neutre.'))],
  mx_output_writer: [fn('Out.ar', audio, signal('bus', 'Paire matérielle configurée par le routage Master ou Cue.')),
    fn('SendPeakRMS.kr', signal('in', 'Crêtes et niveau RMS mesurés séparément sur les deux canaux.'),
      fixed('replyRate', 'Une cadence plus élevée donne un vumètre plus réactif et augmente les messages.', '10 mesures par seconde.'),
      fixed('peakLag', 'Temps de décroissance de la crête.', '0,25 s.'))],
  'mx_viz_{width}': [group('In.ar / Mix', ['In.ar', 'Mix.new'], signal('bus', 'Avant effets : un bus matériel par canal dans l’ordre des entrées. Après effets : les canaux du bus privé. La sonde moyenne ces lectures et suit le recâblage de la source.')),
    group('Phasor.ar / BufWr.ar', ['Phasor.ar', 'BufWr.ar'], signal('buffer', 'Buffer circulaire alloué par le moteur.'),
      derived('end', [], 'La position reboucle après le nombre de frames du buffer.'),
      fixed('rate', 'Écrit une valeur par échantillon de la source.', 'Pas de 1 frame.')),
    fn('ReplaceOut.kr', signal('phaseBus', 'Bus privé recevant la prochaine position d’écriture pour réordonner la fenêtre.'))],
  mx_analyzer: [group('BPF.ar × 2', ['BPF.ar'], audio,
    fixed('freq', 'Centre de chacune des bandes mesurées.', '31 fréquences espacées d’un tiers d’octave.'),
    fixed('rq', 'Règle la largeur et le recouvrement des bandes.', 'Inverse de Q choisi de 0,2316.')),
  group('LPF.ar / SendReply.kr', ['LPF.ar', 'SendReply.kr'], fixed('freq', 'Lisse la puissance avant de calculer le niveau RMS.', 'Coupure de 8 Hz.'),
    fixed('rate', 'Contrôle la cadence de mise à jour de la mesure.', '15 messages par seconde.'))],
  mx_record: [fn('DiskOut.ar', signal('bufnum', 'Buffer de fichier, alloué et configuré par le moteur d’enregistrement.'),
    signal('channelsArray', 'Signal stéréo lu sur le bus de Master.'))],
  mx_bench_dynamics_source: [group('SinOsc.ar / Mix', ['SinOsc.ar', 'Mix.new'], fixed('freq', 'Fréquences du signal d’essai, distinctes pour les trois bandes.', '100, 1 000 et 8 000 Hz.'),
    fixed('phase', 'Fixe la phase de départ des sinusoïdes.', '0 radian.'),
    fixed('mul', 'Règle l’amplitude de chaque sinusoïde.', '0,25.'))],
  mx_bench_dynamics_meter: [fn('SendPeakRMS.kr', signal('in', 'RMS stéréo calculé comme racine de la moyenne des deux puissances.'),
    fixed('replyRate', 'Cadence de la mesure d’essai.', '1 Hz.'),
    fixed('peakLag', 'Temps de décroissance de la crête.', '0,25 s.'))],
  mx_eqlab_noise: [fn('PinkNoise.ar', fixed('mul', 'Niveau du bruit d’excitation envoyé au banc.', 'Amplitude 0,2 par défaut, sans commande publique.'))],
  mx_eqlab_legacy: [group('Lag.kr / produit des gains', ['Lag.kr'],
    ...['low', 'mid', 'high'].map((key) => derived(key, [key], 'Convertit le réglage de 0 à 1 en gain entre 0,5 et 2. Le produit des trois gains est appliqué deux fois.')),
    fixed('lagTime', 'Lisse les mouvements des réglages d’essai.', '50 ms.'))],
  mx_eqlab_threeband: [
    ...[['BLowShelf.ar', 'low', '80 Hz, rs = 0,5'], ['BPeakEQ.ar', 'mid', '1 000 Hz, rq = 0,7'], ['BHiShelf.ar', 'high', '8 000 Hz, rs = 0,5']]
      .map(([name, key, values]) => fn(name, audio, fixed('freq / rs ou rq', 'Définit la forme de la bande du banc.', values),
        derived('db', [key], 'Convertit la commande de 0 à 1 en gain de −12 à +12 dB. Le filtre est appliqué deux fois.'))),
    fn('Lag.kr', fixed('lagTime', 'Lisse les mouvements des réglages d’essai.', '50 ms.')),
  ],
  mx_lab_monitor: [group('In.ar / ReplaceOut.ar', ['In.ar', 'ReplaceOut.ar'], audio, signal('out', 'Remplace temporairement Master par la sortie du banc EQ.'))],
  mx_probe_faustRMS: [fn('MixetteFaustRMS.ar', signal('left', 'Canal gauche silencieux produit par DC.ar(0).'),
    signal('right', 'Canal droit silencieux produit par DC.ar(0).'),
    fixed('thresholdDb', 'Seuil de compression du nœud de test.', '−20 dB.'),
    fixed('slopeBelow', 'Pente sous le seuil du nœud de test.', '1.'),
    fixed('slopeAbove', 'Pente au-dessus du seuil du nœud de test.', '0,25.'),
    fixed('attackMs', 'Attaque du nœud de test.', '10 ms.'),
    fixed('releaseMs', 'Relâchement du nœud de test.', '100 ms.'))],
};
