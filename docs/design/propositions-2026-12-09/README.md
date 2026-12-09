# Proposition · colonne Spectre dans la vue Couloirs (9 décembre 2026)

**Statut : maquette validée le 9 décembre 2026, implémentée** (branche `feat/couloirs-colonne-spectre`). Valeurs retenues : celles proposées dans le tableau « Choix à soumettre » (mid du couloir, 15 Hz, plancher −72 dB, couloirs affichés seulement, colonne de 200 px).

Écarts avec le plan ci-dessous, constatés dans le code au moment de l'implémentation :
- Les spectres reçus sont gardés dans `LaneView` (`spectra`), comme les vumètres des couloirs (`readings`), et non dans `StateStore`.
- Les couloirs analysés sont ceux de la vue détaillée affichée (le couloir ouvert et ses bandes) ; la vue d'ensemble n'a pas de colonne.
- Le dessin des barres en tiers d'octave est extrait dans `qml/graphs/SpectrumBars.js`, partagé avec `SpectrumGraph` (règle du deuxième usage).
- Le plancher de −72 dB est une propriété du composant `LaneSpectrum`, comme `bottomDb` de `SpectrumGraph`, et non un jeton.

**Inspiration.** [slaygon/sidbase](https://github.com/slaygon/sidbase), éditeur musical C64 en Rust/egui (GPL-2.0+, kit de widgets `egui-daw` sous MIT). Sa vue principale place, au bout de chaque piste, le spectre de cette voix (`editor/sidcore/src/spectrum.rs`, `egui-daw/src/scope.rs`). Une voix coupée y est couverte d'une hachure (`mute_hatch`). Aucun code n'est repris.

Maquette : [`couloirs-colonne-spectre.svg`](couloirs-colonne-spectre.svg). Elle reprend les jetons de `tokens-cible.json` et les cotes de `couloirs.md` (en-tête de 176 px, colonne Sortie de 96 px, couleurs de bande du § 5).

## Le besoin

Le mastering multibande de SCMixer découpe un signal en 2 à 6 couloirs de bande (répartiteur LR4). La vue Couloirs montre la structure, les états et les vumètres. Elle ne montre pas **ce que contient chaque bande**. Pour régler une coupure, il faut aujourd'hui passer par l'analyseur, qui ne lit que le Master, ou par l'oreille.

## Proposition

Une colonne **Spectre** facultative, entre les cartes d'étape et la colonne Sortie :
- un spectre en tiers d'octave (31 bandes) par couloir, mesuré en fin de couloir, avant ses destinations ;
- les barres à la couleur de la bande (`bandLow` … `bandAir`), ou `accent` pour un couloir de source, de bus ou de sortie ;
- la plage de la bande (`fromHz`–`toHz`, lue dans la topologie) éclairée à `couleur + Faint`. Hors plage, les barres restent visibles mais atténuées : on voit ce qui dépasse la coupure ;
- un couloir muet : hachure sur le spectre, sans masquer la mesure. Le rail suit déjà la règle du § 6 ;
- la colonne s'ouvre par un bouton « Spectre » de la barre d'outils de la vue. Fermée, elle ne coûte rien : aucun synthé d'analyse, aucun événement.

Ce que la colonne ne fait pas : elle n'est ni un analyseur de précision (l'analyseur Master reste la référence), ni une réponse en fréquence (c'est le rôle de `StageResponse` et de la fiche DSP).

## Mise en œuvre proposée (pour un agent)

### Lot 0 · Vérifications, verdict GO / NO-GO

1. **Coût CPU.** `engine/sc/analyzer.scd` emploie 2 `BPF` en cascade par bande et par signal : 31 × 2 × 4 = 248 filtres pour le Master (gauche, droite, mid, side). Pour un couloir, proposer un seul signal (le mid du couloir, soit 62 filtres). Mesurer le CPU de scsynth avec 1, 6 et 12 couloirs analysés (`engineRuntimeChanged.cpuAvg`) et le noter dans le rapport.
2. **Point de lecture.** Vérifier qu'il existe pour chaque couloir et chaque bande un bus privé lisible après la dernière étape et avant les envois. Vérifier aussi l'ordre des groupes : l'analyse doit lire le bus après la dernière étape (`Group.after`).
3. **Muet.** Vérifier dans `lanes.js` et dans le modèle de session où se trouve l'état muet d'un couloir (en-tête ou destinations), pour décider ce que la hachure signale.

### Lot 1 · Moteur

1. Généraliser l'analyseur à la demande : `~mxAnaLaneStart.(laneId, bus, width, bands)` et `~mxAnaLaneStop.(laneId)`, sur le modèle de `~mxAnaStart` et `~mxAnaStop`, avec les mêmes refus explicites. Un synthé `mx_lane_analyzer_{width}` lit `In.ar(bus, width)`, calcule le mid et émet `'/mx/lane-spectrum'` avec `[nodeId, laneId, 31 valeurs]`.
2. `engine/src/runtime/meter-relay.js` : décoder `/mx/lane-spectrum` en événement `laneSpectrum { laneId, bands: [31 dB] }`, avec la même validation de taille que `#spectrum`.
3. API : `PUT /api/lanes/spectrum` avec `{ laneIds: [...] }`, l'ensemble des couloirs à analyser (vide = tout arrêter). Le moteur démarre et arrête les synthés par différence. Contrat (`openapi.yaml`, Zod), `ApiRoutes.h` régénéré par `desktop/tools/gen-routes.mjs`.
4. À chaque `lanes.changed`, retirer les synthés des couloirs supprimés. Un couloir modifié garde son analyse si son bus n'a pas changé.
5. Dictionnaire `GET /api/parameters` : documenter le synthé d'analyse (fonctions, arguments, provenance des 31 fréquences, limites : résolution en tiers d'octave, lissage `LPF` 8 Hz, cadence d'émission). Distinguer les contraintes de SuperCollider des choix de SCMixer.

### Lot 2 · Client

1. `StateStore` : `laneSpectra` (`QVariantMap` laneId → 31 valeurs), mis à jour par l'événement, vidé quand la colonne se ferme. Aucune lecture périodique.
2. `LaneView.qml` : bouton « Spectre » dans la barre de la vue, puis appel `PUT /api/lanes/spectrum` avec les couloirs **visibles** à chaque ouverture ou défilement. Un couloir sorti de l'écran sort de l'ensemble.
3. `LaneRow.qml` : une colonne de largeur `Theme.laneSpectrumWidth` (nouveau jeton) entre la bande de cartes et `LaneDestinations`. Elle n'apparaît que si la colonne est ouverte.
4. Composant : `SpectrumGraph.qml` dessine déjà des tiers d'octave sur `ThemeCanvas`. Pour la colonne, une variante compacte sans axe, avec une seule série, `bandsHz` pour la plage éclairée et une propriété `muted` pour la hachure. Suivre la règle d'`AGENTS.md` : extraire un composant commun **si** le même comportement sert deux fois. Sinon, garder la variante dans son contexte.
5. Jetons à ajouter dans `desktop/design/tokens.json`, puis à régénérer : `laneSpectrumWidth`, `spectrumHatch` (couleur et opacité de la hachure), `spectrumOutOfBandOpacity`. Aucune valeur écrite en dur dans le QML.

### Tests

- Moteur : décodage de `/mx/lane-spectrum` (taille juste, taille fausse, valeur non finie) ; `PUT /api/lanes/spectrum` démarre et arrête par différence ; un couloir supprimé libère son synthé ; refus explicites. Introspection sclang du synthé en mono, stéréo et 3 canaux, comme pour les autres SynthDefs.
- Interface : colonne construite depuis une topologie de test (fixtures `node engine/tools/export-fixtures.mjs`) ; plage éclairée pour 2 à 6 bandes aux couleurs du § 5 ; sous-bande à la couleur de sa bande parente ; hachure sur un couloir muet ; colonne fermée = ensemble vide envoyé au moteur.

## Choix à soumettre à l'utilisateur

Ces valeurs ne sont pas tranchées ici :

| Choix | Proposition | Alternative |
|---|---|---|
| Signal analysé | mid du couloir | maximum gauche/droite, ou les deux canaux |
| Cadence d'émission | 15 Hz, comme le Master | 10 Hz, pour réduire la charge avec beaucoup de couloirs |
| Plancher d'affichage | −72 dB | −96 dB, comme `SpectrumGraph` |
| Couloirs analysés | visibles seulement | tous, ou seulement les bandes |
| Largeur de colonne | 200 px | 160 px |

## Écartés après comparaison avec SIDbase

| Idée SIDbase | Pourquoi elle n'est pas proposée |
|---|---|
| Forme d'onde en bande min/max par colonne de pixels (`WaveScope`, `Scope::unipolar`) | déjà en place : `WaveformView.cpp` dessine une bande min/max par paire d'extrêmes |
| Vumètre barre + trait de crête (`meter.rs`) | déjà en place : `controls/Meter.qml`, RMS en barre et crête en trait |
| Palette unique pour tout restyler (`theme.rs`) | déjà en place : `Theme` généré depuis `tokens.json` |
| Dépôt d'un câble sur toute la case du port (`cabling.rs`) | la vue Couloirs procède par glisser-déposer avec barre d'insertion (`couloirs.md` § 7), pas par câbles à tirer |
