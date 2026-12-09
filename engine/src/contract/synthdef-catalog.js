const passSnippet = Object.freeze({ file: 'sc/source-defs.scd', shared: Object.freeze(['mxPassDef']) });

function butterworthModel(stage, ugen) {
  return Object.freeze({
    id: ugen,
    def: `mx_${stage}${ugen}_{width}`,
    ugen,
    response: Object.freeze({ kind: 'biquad', sections: 1, fixedQ: Math.SQRT1_2 }),
    args: ['freq', 'mul', 'add'],
    mapping: {
      freq: 'Coupure à −3 dB du filtre Butterworth du deuxième ordre, en Hz. Sa forme est propre à la fonction SuperCollider.',
    },
    gui: ['inserted', 'model', 'enabled', 'freq', 'minHz', 'maxHz', 'mul', 'add', 'controlLag'],
  });
}

/** Catalogue fermé des SynthDef internes insérables dans les chaînes source et Master/Cue. */
export const SYNTHDEF_CATALOG = Object.freeze({
  source: Object.freeze({
    hp: Object.freeze({
      slot: 'hp',
      snippet: passSnippet,
      structural: ['bus'],
      availability: 'UGen standard SuperCollider ; SynthDef vérifié au chargement de la chaîne.',
      position: 'Après EQ, avant passe-bas',
      channels: 'Largeur de la source',
      label: 'Passe-haut',
      models: Object.freeze([
        Object.freeze({
          id: 'BHiPass',
          def: 'mx_hpBHiPass_{width}',
          ugen: 'BHiPass',
          response: Object.freeze({ kind: 'biquad', sections: 1 }),
          args: ['freq', 'rq', 'mul', 'add'],
          mapping: { freq: 'fréquence affichée en Hz, calculée avec minHz et maxHz', rq: 'inverse du contrôle q' },
          gui: ['inserted', 'model', 'enabled', 'freq', 'q', 'minHz', 'maxHz', 'mul', 'add', 'controlLag'],
        }),
        Object.freeze({
          id: 'RHPF',
          def: 'mx_hpRHPF_{width}',
          ugen: 'RHPF',
          response: Object.freeze({ kind: 'biquad', sections: 1, minHzControl: 'floorHz', approximate: true }),
          args: ['freq', 'rq', 'mul', 'add'],
          mapping: {
            freq: 'fréquence affichée en Hz, calculée avec minHz et maxHz puis limitée par floorHz',
            rq: 'inverse du contrôle q',
          },
          gui: ['inserted', 'model', 'enabled', 'freq', 'q', 'minHz', 'maxHz', 'floorHz', 'mul', 'add', 'controlLag'],
        }),
        Object.freeze({
          id: 'BHiPass4',
          def: 'mx_hpBHiPass4_{width}',
          ugen: 'BHiPass4',
          response: Object.freeze({ kind: 'biquad', sections: 2, qTransform: 'sqrt' }),
          args: ['freq', 'rq', 'mul', 'add'],
          mapping: { freq: 'fréquence affichée en Hz, calculée avec minHz et maxHz', rq: 'inverse du contrôle q' },
          gui: ['inserted', 'model', 'enabled', 'freq', 'q', 'minHz', 'maxHz', 'mul', 'add', 'controlLag'],
        }),
        butterworthModel('hp', 'HPF'),
      ]),
    }),
    lp: Object.freeze({
      slot: 'lp',
      snippet: passSnippet,
      structural: ['bus'],
      availability: 'UGen standard SuperCollider ; SynthDef vérifié au chargement de la chaîne.',
      position: 'Après passe-haut, avant transposition',
      channels: 'Largeur de la source',
      label: 'Passe-bas',
      models: Object.freeze([
        Object.freeze({
          id: 'BLowPass',
          def: 'mx_lpBLowPass_{width}',
          ugen: 'BLowPass',
          response: Object.freeze({ kind: 'biquad', sections: 1 }),
          args: ['freq', 'rq', 'mul', 'add'],
          mapping: { freq: 'fréquence affichée en Hz, calculée avec minHz et maxHz', rq: 'inverse du contrôle q' },
          gui: ['inserted', 'model', 'enabled', 'freq', 'q', 'minHz', 'maxHz', 'mul', 'add', 'controlLag'],
        }),
        Object.freeze({
          id: 'RLPF',
          def: 'mx_lpRLPF_{width}',
          ugen: 'RLPF',
          response: Object.freeze({ kind: 'biquad', sections: 1, approximate: true }),
          args: ['freq', 'rq', 'mul', 'add'],
          mapping: { freq: 'fréquence affichée en Hz, calculée avec minHz et maxHz', rq: 'inverse du contrôle q' },
          gui: ['inserted', 'model', 'enabled', 'freq', 'q', 'minHz', 'maxHz', 'mul', 'add', 'controlLag'],
        }),
        Object.freeze({
          id: 'BLowPass4',
          def: 'mx_lpBLowPass4_{width}',
          ugen: 'BLowPass4',
          response: Object.freeze({ kind: 'biquad', sections: 2, qTransform: 'sqrt' }),
          args: ['freq', 'rq', 'mul', 'add'],
          mapping: { freq: 'fréquence affichée en Hz, calculée avec minHz et maxHz', rq: 'inverse du contrôle q' },
          gui: ['inserted', 'model', 'enabled', 'freq', 'q', 'minHz', 'maxHz', 'mul', 'add', 'controlLag'],
        }),
        Object.freeze({
          id: 'MoogFF',
          def: 'mx_lpMoogFF_{width}',
          ugen: 'MoogFF',
          response: Object.freeze({ kind: 'moog', approximate: true }),
          args: ['freq', 'gain', 'reset', 'mul', 'add'],
          mapping: {
            freq: 'fréquence affichée en Hz, calculée avec minHz et maxHz',
            gain: 'gain de résonance MoogFF',
            reset: 'action « Réinitialiser l’état du filtre »',
          },
          gui: ['inserted', 'model', 'enabled', 'freq', 'minHz', 'maxHz', 'gain', 'mul', 'add', 'controlLag'],
          actions: ['reset'],
        }),
        butterworthModel('lp', 'LPF'),
      ]),
    }),
  }),
  output: Object.freeze({
    compressor: Object.freeze({
      slot: 'compressor',
      snippet: Object.freeze({
        file: 'sc/graph.scd',
        shared: Object.freeze(['mxCompanderGain', 'mxMeasuredGain', 'mxOutputCompressorDef']),
      }),
      structural: ['bus'],
      availability: 'Compander est fourni avec SuperCollider ; les SynthDef sont vérifiés au démarrage.',
      position: 'Après écrêteur, avant limiteur',
      channels: 'Stéréo',
      label: 'Compresseur Master/Cue',
      models: Object.freeze([
        Object.freeze({
          id: 'Compander',
          def: 'mx_output_compander',
          ugen: 'Compander',
          args: ['thresh', 'slopeBelow', 'slopeAbove', 'clampTime', 'relaxTime', 'mul', 'add'],
          mapping: { thresh: 'dbamp(thresholdDb)', clampTime: 'attackMs / 1000', relaxTime: 'releaseMs / 1000' },
          gui: [
            'inserted',
            'model',
            'thresholdDb',
            'slopeBelow',
            'slopeAbove',
            'attackMs',
            'releaseMs',
            'mul',
            'add',
            'bypass',
            'controlLag',
          ],
        }),
        Object.freeze({
          id: 'CompanderD',
          def: 'mx_output_companderD',
          ugen: 'CompanderD',
          implementation: ['Compander', 'DelayN'],
          args: ['thresh', 'slopeBelow', 'slopeAbove', 'clampTime', 'relaxTime', 'mul', 'add'],
          mapping: {
            thresh: 'dbamp(thresholdDb)',
            clampTime: 'attackMs / 1000 et délai interne',
            relaxTime: 'releaseMs / 1000',
          },
          gui: [
            'inserted',
            'model',
            'thresholdDb',
            'slopeBelow',
            'slopeAbove',
            'attackMs',
            'releaseMs',
            'mul',
            'add',
            'bypass',
            'controlLag',
          ],
        }),
        Object.freeze({
          id: 'FaustRMS',
          def: 'mx_output_faustRMS',
          ugen: 'MixetteFaustRMS',
          args: ['threshold', 'slopeBelow', 'slopeAbove', 'attack', 'release', 'mul', 'add'],
          mapping: {
            threshold: 'thresholdDb transmis en dB',
            attack: 'attackMs transmis en ms',
            release: 'releaseMs transmis en ms',
          },
          gui: [
            'inserted',
            'model',
            'thresholdDb',
            'slopeBelow',
            'slopeAbove',
            'attackMs',
            'releaseMs',
            'mul',
            'add',
            'bypass',
            'controlLag',
          ],
          availability: 'Nécessite le plug-in FaustRMS installé et chargé par SuperCollider.',
        }),
      ]),
    }),
    limiter: Object.freeze({
      slot: 'limiter',
      snippet: Object.freeze({ file: 'sc/graph.scd', shared: Object.freeze(['mxMeasuredGain']) }),
      structural: ['bus'],
      availability: 'UGen standard SuperCollider ; SynthDef vérifié au démarrage.',
      position: 'Après compresseur',
      channels: 'Stéréo',
      label: 'Limiteur',
      models: Object.freeze([
        Object.freeze({
          id: 'Limiter',
          def: 'mx_output_limiter',
          ugen: 'Limiter',
          args: ['level', 'dur'],
          mapping: { level: 'dbamp(ceilingDb)', dur: 'durMs / 1000, fixé à la création' },
          gui: ['inserted', 'enabled', 'ceilingDb', 'durMs', 'controlLag'],
        }),
      ]),
    }),
  }),
});

const defNames = new Set();
for (const [family, slots] of Object.entries(SYNTHDEF_CATALOG)) {
  const defPattern = family === 'source' ? /^mx_[A-Za-z][A-Za-z0-9_]*_\{width\}$/ : /^mx_output_[A-Za-z][A-Za-z0-9_]*$/;
  for (const [slot, catalog] of Object.entries(slots)) {
    if (catalog.slot !== slot) throw new Error(`Emplacement DSP incohérent : ${family}.${slot}.`);
    const modelIds = new Set();
    for (const model of catalog.models) {
      if (modelIds.has(model.id)) throw new Error(`Modèle DSP dupliqué : ${family}.${slot}.${model.id}.`);
      if (!defPattern.test(model.def)) throw new Error(`Nom de SynthDef invalide : ${model.def}.`);
      if (defNames.has(model.def)) throw new Error(`SynthDef dupliquée dans le catalogue : ${model.def}.`);
      modelIds.add(model.id);
      defNames.add(model.def);
    }
  }
}

export function synthDefEntry(slot, model) {
  const entry = SYNTHDEF_CATALOG.source[slot];
  return entry?.models.find((candidate) => candidate.id === model) ?? null;
}

export function synthDefModelIds(slot) {
  return SYNTHDEF_CATALOG.source[slot].models.map(({ id }) => id);
}

export function outputSynthDefEntry(slot, model) {
  const entry = SYNTHDEF_CATALOG.output[slot];
  return entry?.models.find((candidate) => candidate.id === model) ?? null;
}

export function outputSynthDefModelIds(slot) {
  return SYNTHDEF_CATALOG.output[slot].models.map(({ id }) => id);
}

export const argument = (name, access, impact, controls = [], constraint) => ({
  name,
  access,
  impact,
  controls,
  ...(constraint ? { constraint } : {}),
});
const signal = (name, description) => argument(name, 'signal', description);
const direct = (name, description) => argument(name, 'direct', description, [name]);
const derived = (name, description, controls) => argument(name, 'derived', description, controls);
const audio = signal('in', 'Signal audio fourni par le bus de traitement.');
const mul = direct('mul', 'Multiplicateur appliqué à la sortie du traitement.');
const add = direct('add', 'Valeur ajoutée à chaque échantillon de sortie.');

export const LAG_FUNCTION = {
  name: 'Lag.kr',
  parameters: [
    signal('in', 'Valeur de contrôle à interpoler, fournie par le câblage de la SynthDef.'),
    argument('lagTime', 'direct', 'Temps d’interpolation en secondes. Zéro applique immédiatement le réglage.', [
      'controlLag',
    ]),
  ],
};

function filterFunction(model) {
  const floor = model.gui.includes('floorHz');
  return {
    name: `${model.ugen}.ar`,
    parameters: [
      audio,
      derived(
        'freq',
        'Déplace la coupure. La fréquence en Hz est calculée par interpolation exponentielle entre minHz et maxHz d’après freq (0 à 1).' +
          (floor ? ' La valeur finale ne peut descendre sous floorHz.' : '') +
          (model.response?.fixedQ
            ? ' À cette fréquence, le filtre Butterworth du deuxième ordre atténue le signal de 3 dB. Sa forme est imposée par la fonction SuperCollider.'
            : ''),
        floor ? ['freq', 'minHz', 'maxHz', 'floorHz'] : ['freq', 'minHz', 'maxHz'],
      ),
      ...(model.args.includes('rq') ? [derived('rq', 'Inverse du facteur de qualité Q : rq = 1 / q.', ['q'])] : []),
      ...(model.args.includes('gain') ? [direct('gain', 'Gain de résonance, entre 0 et 4.')] : []),
      ...(model.actions?.includes('reset')
        ? [
            argument(
              'reset',
              'action',
              'Le bouton « Réinitialiser l’état du filtre » envoie une impulsion qui efface l’état interne du filtre.',
            ),
          ]
        : []),
      mul,
      add,
    ],
  };
}

function dynamicsFunctions(model) {
  if (model.ugen === 'Limiter')
    return [
      {
        name: 'Limiter.ar',
        parameters: [
          audio,
          derived('level', 'Plafond de crête converti des dB en amplitude linéaire.', ['ceilingDb']),
          argument(
            'dur',
            'derived',
            'Augmente l’anticipation, avec une latence de deux fois dur. La valeur en ms est convertie en secondes et le nœud est recréé.',
            ['durMs'],
            {
              project: 'Plafond choisi de 50 ms.',
              supercollider: 'Limiter fixe dur à sa création.',
            },
          ),
        ],
      },
    ];

  const slopes = [
    direct('slopeBelow', 'Pente de la courbe sous le seuil. Une valeur de 1 conserve le niveau.'),
    direct('slopeAbove', 'Pente de la courbe au-dessus du seuil. Une valeur de 0,25 donne une compression 4:1.'),
  ];
  const gain = { name: 'Gain et décalage après compression', parameters: [mul, add] };
  if (model.ugen === 'MixetteFaustRMS')
    return [
      {
        name: 'MixetteFaustRMS.ar',
        parameters: [
          signal('left', 'Canal gauche du bus de traitement.'),
          signal('right', 'Canal droit du bus de traitement.'),
          direct('thresholdDb', 'Seuil de compression exprimé directement en dB.'),
          ...slopes,
          direct('attackMs', 'Temps d’attaque exprimé directement en millisecondes.'),
          direct('releaseMs', 'Temps de relâchement exprimé directement en millisecondes.'),
        ],
      },
      gain,
    ];

  if (model.ugen !== 'Compander' && !model.implementation?.includes('Compander'))
    throw new Error(`Fonctions DSP à documenter pour ${model.id}.`);
  const delayed = model.implementation?.includes('DelayN');
  const compander = {
    name: 'Compander.ar',
    parameters: [
      delayed ? signal('in', 'Signal retardé par DelayN avant compression.') : audio,
      signal('control', 'Signal direct du même bus, utilisé pour mesurer le niveau qui pilote la compression.'),
      derived('thresh', 'Seuil converti des dB en amplitude linéaire.', ['thresholdDb']),
      ...slopes,
      derived('clampTime', 'Temps d’attaque converti des millisecondes en secondes.', ['attackMs']),
      derived('relaxTime', 'Temps de relâchement converti des millisecondes en secondes.', ['releaseMs']),
      ...(delayed
        ? [
            argument('mul', 'fixed', 'Valeur 1 par défaut dans Compander. Le réglage de gain est appliqué ensuite.'),
            argument('add', 'fixed', 'Valeur 0 par défaut dans Compander. Le décalage est appliqué ensuite.'),
          ]
        : [mul, add]),
    ],
  };
  if (!delayed) return [compander];
  return [
    {
      name: 'DelayN.ar',
      parameters: [
        audio,
        argument('maxdelaytime', 'fixed', 'Dimensionne le tampon et plafonne l’anticipation.', [], {
          project: 'Tampon de 100 ms.',
          supercollider: 'DelayN alloue ce tampon à la création du nœud.',
        }),
        derived('delaytime', 'Anticipation égale au temps d’attaque en secondes, plafonnée à 100 ms.', ['attackMs']),
        argument('mul', 'fixed', 'Valeur 1 par défaut : le retard conserve l’amplitude.'),
        argument('add', 'fixed', 'Valeur 0 par défaut : le retard n’ajoute pas de décalage.'),
      ],
    },
    compander,
    gain,
  ];
}

export const GAIN_METER_FUNCTIONS = [
  {
    name: 'DC.ar',
    parameters: [
      argument(
        'in',
        'fixed',
        'Signal unité qui traverse le second Compander, avec le même détecteur et les mêmes temps que le traitement. Son amplitude donne le gain avant mul et add.',
      ),
    ],
  },
  {
    name: 'Impulse.kr',
    parameters: [
      argument('freq', 'fixed', '10 Hz, cadence des mesures SCMixer. Le contournement suspend les messages.'),
    ],
  },
  {
    name: 'A2K.kr',
    parameters: [signal('in', 'Gain instantané du Compander, minimum des canaux pour une paire stéréo.')],
  },
  {
    name: 'SendReply.kr',
    parameters: [
      signal('trig', 'Impulsion de mesure quand le compresseur est actif.'),
      argument('cmdName', 'fixed', '/mx/gain-reduction'),
      signal('values', 'Gain linéaire avant compensation. Le moteur publie son atténuation en dB.'),
      argument('replyID', 'fixed', '−1 pour un compresseur simple. Pour trois bandes, indice 0, 1 ou 2.'),
    ],
  },
];
export const MEASURED_GAIN_FUNCTIONS = [
  {
    name: 'DC.ar',
    parameters: [
      argument(
        'in',
        'fixed',
        '1 sert uniquement de dénominateur de substitution pour un échantillon de référence nul.',
      ),
    ],
  },
  {
    name: 'Select.ar',
    parameters: [
      signal('which', 'Présence d’un échantillon non nul.'),
      signal('array', 'Valeur de substitution et amplitude de référence.'),
    ],
  },
  { name: 'Impulse.kr', parameters: [argument('freq', 'fixed', '10 Hz pour la fenêtre de mesure.')] },
  {
    name: 'Peak.kr',
    parameters: [
      signal('in', 'Perte maximale d’amplitude relative des canaux.'),
      signal('trig', 'Réinitialise la crête à chaque relevé.'),
    ],
  },
  {
    name: 'SendReply.kr',
    parameters: [
      signal('trig', 'Fin de fenêtre si le traitement est actif.'),
      argument('cmdName', 'fixed', '/mx/gain-reduction'),
      signal('values', 'Gain minimal observé pendant la fenêtre. Un échantillon de référence nul ne contribue pas.'),
      argument('replyID', 'fixed', '−1, mesure de l’étape entière.'),
    ],
  },
];

export function synthDefFunctions(slot, model) {
  const functions = slot === 'hp' || slot === 'lp' ? [filterFunction(model)] : dynamicsFunctions(model);
  const stageControls = [
    argument(
      'inserted',
      'api',
      'Insère ou retire le nœud du graphe sans effacer ses valeurs. Activer le traitement depuis l’interface insère aussi le nœud si nécessaire.',
      ['inserted'],
    ),
  ];
  if (slot !== 'limiter')
    stageControls.push(
      direct('model', 'Change la fonction utilisée. Le moteur remplace le nœud lorsqu’il est inséré.'),
    );
  stageControls.push(
    slot === 'compressor'
      ? direct('bypass', 'Choisit entre le signal direct et le signal compressé.')
      : direct('enabled', 'Active le chemin traité ou laisse passer le signal direct.'),
  );
  const meters =
    slot === 'limiter'
      ? [
          ...MEASURED_GAIN_FUNCTIONS,
          { name: 'SampleRate.ir', parameters: [] },
          { name: 'SampleDur.ir', parameters: [] },
          {
            name: 'DelayN.ar',
            parameters: [
              audio,
              derived(
                'maxdelaytime',
                'Deux fenêtres du limiteur arrondies en échantillons, à la fréquence du serveur.',
                ['durMs'],
              ),
              derived('delaytime', 'Aligne la référence avec les échantillons limités.', ['durMs']),
            ],
          },
        ]
      : slot === 'compressor'
        ? model.id === 'FaustRMS'
          ? MEASURED_GAIN_FUNCTIONS
          : GAIN_METER_FUNCTIONS
        : [];
  return [...functions, ...meters, LAG_FUNCTION, { name: 'Commandes du graphe', parameters: stageControls }];
}
