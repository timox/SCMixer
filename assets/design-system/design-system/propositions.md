# Propositions

Quatre maquettes à 1280 × 800, la taille des captures d'audit, construites avec les tokens de ce système. Elles gardent ce qui fonctionne (cinq espaces par activité, panneaux détachables, état confirmé, palette Ardoise) et traitent les difficultés de lecture relevées sur les captures et dans le code. Elles sont dans le groupe **Propositions** des composants : `MaquetteConsole`, `MaquetteChaine`, `MaquetteMaster`, `MaquetteGraphe`.

## 1 · Console : lire le signal d'un coup d'œil

**Constats** (captures `01-console`, `audit-mixage`)
- Le fader affiche le gain linéaire brut (« 1.00 ») alors que le vumètre voisin est en dB, sans graduation : on ne sait ni à combien on est ni à combien on joue.
- Coupure et Traitements sont deux petits boutons identiques ; l'envoi Cue est un knob caché dans un groupe replié.
- L'état moteur est une phrase continue. Pendant une prise, l'arrêt n'est accessible que depuis Session ; Panic est un bouton ordinaire.
- Avec peu de sources, la console laisse un grand vide.

**Proposition**
- Fader et vumètre sur **une échelle commune en dB** (0 à −∞ : le schéma borne le volume à 1, soit 0 dB ; segment compressé sous −24), repère 0 dB, valeur en dB éditable et pic chiffré sous la tranche.
- **Carte de chaîne** par tranche : neuf pastilles dans l'ordre `SOURCE_GRAPH_ORDER`, pleines si l'étage est actif, `warn` si le modèle chargé diffère du modèle demandé. Un clic ouvre l'étage dans Traitements.
- Balance et envoi Cue en mini-curseurs avec leur valeur en clair ; Coupure en `Toggle` (`mute` quand active) à côté de Traitements.
- Barre haute : trois pastilles d'état, **prise en cours toujours visible avec son arrêt**, **PANIC** isolé à droite, cerné de `mute`.
- Sorties : crête et RMS gauche/droite chiffrées, carte de la chaîne Master ou Cue.
- Le vide devient une tranche fantôme « Ajouter une source ».

## 2 · Traitements : chaîne complète et inspecteur d'étage

**Constats** (captures `02`, `08`, `11`, `audit-traitements`, `audit-egaliseur`)
- À 1280 px la chaîne défile et coupe le 9ᵉ étage (« Compress… ») ; le contournement d'un étage oblige à l'ouvrir.
- Les pages compactes (Entrée, Transposition, Mix) laissent les deux tiers de la zone vides ; le multibande déborde et cache ses réglages sous un défilement.
- La fiche DSP s'ouvre dans une fenêtre séparée, loin du réglage qu'elle explique.
- « Avancé (17) » masque des champs sans permettre de les chercher.

**Proposition**
- **Chaîne en grille** à neuf colonnes égales : nom, statut à pleine opacité, vignette de la réponse, **interrupteur de contournement** dans le bloc. L'écart de modèle s'écrit en toutes lettres (« RHPF ≠ BHiPass »).
- Liste des cibles avec mini-vumètre, fil d'Ariane « Source › étage » dans la barre.
- Éditeur : **graphe pleine largeur** avec poignées de bande déplaçables (G, M, A), courbes de bande en pointillé et somme en trait plein (lisible en niveaux de gris), colonnes de bande avec Solo.
- **Fiche DSP en volet latéral** : modèle chargé, extrait de code réel avec l'argument survolé surligné (`dspHighlight` / `dspHighlightBg`), correspondance champ ↔ argument, réglages avancés en liste filtrable.

## 3 · Master : chaîne, mesures et prise réunies

**Constats** (captures `13` à `20`, `audit-multibande`, audit graphique)
- Les sept étages Master (`OUTPUT_GRAPH_ORDER`) se consultent page par page, sans vue d'ensemble de la chaîne.
- L'analyseur et la réponse se partagent mal la place dans Mesures (1065 × 79 contre 355 × 697 relevés à 1440 px).
- La prise vit dans Session, dans une colonne de 355 px où son arrêt déborde.

**Proposition**
- **Chaîne Master en vue d'ensemble** : les sept étages avec modèle, réglage principal, vignette de réponse et voyant ; un clic ouvre l'étage.
- **Analyseur pleine largeur**, spectre et crête maintenue distingués par le trait (plein / pointillé) autant que par la couleur.
- Courbes de l'écrêteur, du limiteur et du compresseur côte à côte (celles que `CurveMath` calcule déjà).
- Colonne droite : **mesures des sorties** Master et Cue, et **carte de prise** avec durée, format, fichier, espace disque et un bouton « Arrêter la prise » plein, en première ligne même à 355 px.

Les maquettes 1 à 3 n'affichent que des données que l'interface reçoit déjà : état des sources et sorties, graphe de traitement, catalogue des paramètres, mesures crête/RMS, analyseur, état d'enregistrement.

## 4 · Traitements › Graphe audio : rails de bus et zoom sémantique

Détail complet dans la section **Graphe audio**. En bref, et sans rien figer de la structure imposée par SuperCollider : chaque bus suivi par plusieurs nœuds d'un groupe devient un rail horizontal, tout bus à plusieurs écrivains un rail vertical relié par des traits orthogonaux, un bus privé relu plus loin une dérivation ; colonnes alignées par une clé publiée par le moteur quand elle existe ; activité portée par le style du trait, zoom par niveau de détail (Sources · Chaînes · Détail) au lieu d'une réduction qui rendait le texte illisible, arbre SuperCollider en tiroir, inspecteur ordonné par exécution.

## 5 à 8 · Maquettes complémentaires (3 et 4 décembre 2026)

Chacune répond à une capture de l'application et a sa consigne d'agent (dossier `consignes-agents/` de l'archive).

| Maquette | Composant | Ce qu'elle corrige | Consigne |
|---|---|---|---|
| 4 bis, 4 ter | `MaquetteGrapheGroupes`, `MaquetteGrapheNoeuds` | graphe audio aux niveaux Groupes et Nœuds, ensembles et sélection translucides | `vue-graphe-audio-agent.md` |
| 5 | `MaquetteVst3` | catalogue VST3 illisible, boutons répétés sur chaque ligne | `panneau-vst3-agent.md` |
| 5 bis | `MaquetteVst3Incidents` | 61 incidents en rouge, chemins et commandes bruts : regroupement par cause puis par dossier, détail replié, action groupée ; panneau des inserts qui dit pourquoi on ne peut pas insérer | `incidents-vst3-agent.md` |
| 6 | `MaquetteSource` | source définie par paires stéréo nommées, identifiant interne, nom par défaut, noms en double signalés ; carte des entrées canal par canal (révision du 4 décembre) | `sources-paires-agent.md`, `carte-entrees-agent.md` |
| 7 | `MaquetteDiagnostic` | moteur replié et vide, journal coupé au caractère : carte Moteur lisible, journal en colonnes filtrable | `diagnostic-dictionnaire-dsp-agent.md` |
| 7 bis | `MaquetteDiagnosticApi` | API en gros blocs centrés et JSON brut : opérations groupées par tag, fiche lisible | idem |
| 8 | `MaquetteDictionnaireDsp` | dictionnaire DSP rangé dans l'API et affiché en JSON : onglet principal avec la fiche DSP intégrée | idem |
| 8 bis | `MaquetteFicheDspAide` | aide schelp brute (titres géants, exemples coupés) : aide à l'échelle de l'application, reliée aux réglages | idem |
| 8 ter | `MaquetteFicheDspVariantes` | modifier l'implémentation dans une variante (traitement personnalisé) (`processing-variants`) | idem |
| 8 quater | `MaquetteFicheDspGraphe` | onglet Graphe vide : le graphe SuperCollider du traitement, dessiné selon la convention de l'écosystème SC (hsc3-dot, scalacollider-dot) | idem |
| 9 | `MaquetteMesures` | espace Mesures presque inutilisable (onde en bandeau vide, réponse plate à +6 / −60 dB sur tout l'écran, spectre replié) : cible propre, onde à hauteur fixe, échelle ajustée et repères chiffrés, spectre déplié et sorties | `mesures-agent.md` |
| 10 | `MaquetteCouloirs` | vue Couloirs pour le mastering multipiste : un couloir par source, chaîne de gauche à droite, découpage en bandes, VST3, bibliothèque à glisser | `couloirs-agent.md` ; définitions dans la section Couloirs |

Préalable aux maquettes 5 bis, 7 et 8 : `verification-diagnostic-dsp-agent.md`. Préalable à la maquette 9 : `verification-mesures-agent.md`.

## Tokens proposés

Les maquettes déclarent localement des rôles qui manquent au thème. Les ajouter à `Theme.js` et à ce système une fois validés :

| Rôle | Valeur | Pourquoi |
|---|---|---|
| `controlBorder` | `#7a8c9b` | 4,1:1 sur `panel`, 3,2:1 sur `panel2` : contour de bouton, de toggle et piste visibles (contre 1,79 pour `line`). |
| `muteText` | `#e8766b` | 4,95:1 sur `panel` : texte d'alerte lisible là où `mute` reste un fond ou un trait. |
| `recActive` | `{mute}` | rôle explicite « prise en cours », distinct de la coupure. |
| `node*`, `node*Bg`, `node*Line` | valeurs de `GraphBadge.qml` | 21 littéraux des pastilles du graphe, déjà repris dans les tokens. |
| `signalPre` / `signalPost` | `{dim}` / `{accent}` | deux tracés superposés sur un graphe, toujours doublés d'un style de trait. |
| `onAccent` | `#101215` | déjà écrit en dur dans deux composants : à déclarer. |
| `dangerBg`, `cautionBg`, `meterLow`, `code*` | valeurs actuelles | littéraux à rapatrier dans le thème. |

## Ce que les maquettes demandent au contrat d'affichage

- Valeurs de fader en dB : conversion d'affichage publiée par le descripteur (`display.kind: "db"`), comme `linexp` et `bipolar` aujourd'hui, au lieu d'un calcul dans le QML.
- Contournement depuis le bloc de chaîne : édition du champ `enabled` existant par `patchStage`.
- Carte de chaîne par tranche : le graphe de traitement de chaque source, aujourd'hui chargé pour une seule cible à la fois (étape R2 de l'architecture).
