# Refonte graphique de l'interface Qt de SCMixer

> **Mise à jour du 8 décembre 2026.** La direction graphique cible (fonds étagés, IBM Plex, couleurs par sens, barre unique) est validée. Elle **amende** les étapes A (palette), B (barre), C et D (console, traitements) de ce document : lire d'abord [`direction-cible-agent.md`](direction-cible-agent.md). Les règles, prérequis, hors-périmètre et la validation de fin ci-dessous restent valables. La décision « Police » est tranchée : IBM Plex Sans et Mono embarquées.

Consigne pour un agent de code qui travaille dans `timox/SCMixer`, **après** la restructuration décrite dans `restructuration-gui-agent.md` et son complément `restructuration-graphe-audio-agent.md` (lot 7). Référence d'analyse : commit `0bfcde7`.

## Ta mission

Réaliser dans le QML les quatre maquettes de la direction Ardoise (console, traitements, master, graphe audio) et les ajustements de palette qui les accompagnent. Le travail est visuel et ergonomique : il s'appuie sur le thème en rôles, les objets de ressource, le registre d'étages, les actions globales et les composants préparés par la restructuration.

Les maquettes sont dans le design system « SCMixer » (artefact Claude, groupe *Propositions* : `MaquetteConsole`, `MaquetteChaine`, `MaquetteMaster`, `MaquetteGraphe` ; section *Graphe audio*). Si l'utilisateur te les fournit en PNG ou en HTML, sers-t'en comme référence visuelle. Les cotes ci-dessous font foi.

## Prérequis à vérifier avant de commencer

Ne commence pas si l'un de ces points manque. Signale-le et arrête-toi.

| Prérequis | Vérification |
|---|---|
| Thème généré depuis `desktop/design/tokens.json`, rôles présents, `Theme.js` supprimé | `qml/theme/Theme.qml` existe, `tst_notheme` au vert |
| Style Qt Quick Controls « SCMixer » en place | champs de saisie à au moins 4,5:1 |
| Aucun chemin `/api/` dans `qml/`, objets `SourceProcessing`, `OutputProcessing`, `Recording` disponibles | recherche + `tst_resources` |
| `StagePageRegistry` et bloc `ui` des étages dans `GET /api/parameters` | plus de `switch` dans `ProcessingWorkspace.qml` |
| `GlobalActions` et `RecordStatus` | raccourcis Panic et arrêt de prise actifs |
| `ScaleAxis`, `MeterModel`, `ChainStage.bypassable`, `display.kind: "db"` | tests QML du lot 6 au vert |
| Route de réponse des étages (lot 4) | **facultatif** : sans elle, les vignettes de réponse (étapes D et E) utilisent `CurveMath` |
| `SignalTopology` (topologie exécutée, identités stables, révision, indices facultatifs), rendu sans vocabulaire du moteur, `detailLevel`, tokens `node*` | lot 7 relu ; **nécessaire pour l'étape G seulement** |
| Captures de référence de fin de restructuration | `captures/reference-restructuration/` |

## Hors périmètre, sans exception

- **Le traitement du son.** Aucune modification de `engine/sc/`, des SynthDefs, des valeurs par défaut, des mesures ni du routage. Les maquettes n'affichent que des données que l'interface reçoit déjà : état des sources et sorties, graphe de traitement, catalogue des paramètres, mesures crête/RMS, analyseur Master, état d'enregistrement. Si un élément semble demander une donnée absente, n'invente ni mesure ni champ : laisse l'emplacement vide, note-le dans le rapport.
- La marque (logo SCMix, `brandBlue`, `brandNavy`) : voir « Décisions à demander ».
- Pousser, fusionner, publier. Une branche par étape (`refonte/etape-X-…`), l'utilisateur relit.

## Règles

- `AGENTS.md` et `desktop/README.md` priment sur ce fichier.
- **Aucune couleur, taille, rayon ou police écrits en dur.** Tout passe par le thème ; un besoin nouveau devient un token dans `tokens.json`, puis `gen-theme.mjs`. `tst_notheme` reste au vert à chaque commit.
- **Les composants lisent des rôles**, jamais des teintes : `controlBorder`, pas `line` ; `stateDanger`, pas `mute`.
- L'affichage suit l'état confirmé par l'API ; une saisie en cours se signale en `accent`, un refus en `stateDanger`.
- Les valeurs chiffrées qui changent en continu (dB, crête, RMS, durée) s'affichent en `fontMono` (Consolas), pour qu'elles ne bougent pas latéralement en défilant.
- Chaque élément interactif a un focus clavier visible (`focusRing`, 2 px) et un `Accessible.name`.
- Les deux formats de référence sont 1280 × 800 et 1440 × 900 ; une colonne étroite descend à 355 px.

---

## Étape A · Palette et rôles

**But.** Corriger les contrastes insuffisants mesurés sur Ardoise, sans changer l'identité.

1. Dans `desktop/design/tokens.json`, donne aux rôles leurs valeurs définitives :

   | Rôle | Valeur | Avant | Raison |
   |---|---|---|---|
   | `controlBorder` | `#7a8c9b` | `line` `#43525f` (1,79:1 sur `panel`) | 4,1:1 sur `panel`, 3,2:1 sur `panel2` : contour de bouton, toggle, champ, piste |
   | `stateDangerText` (nouveau) | `#e8766b` | `mute` `#d9645a` (4,05:1) | 4,95:1 sur `panel` : texte d'alerte |
   | `recActive` | alias `mute` | — | prise en cours, distinct de la coupure |
   | `signalPre` | alias `dim` | — | second tracé d'un graphe, toujours en pointillé |
   | `signalPost` | alias `accent` | — | tracé principal, trait plein |
   | `focusRing` | alias `accent` | — | 2 px |

   `line` reste pour les filets et les séparateurs, plus jamais pour délimiter un contrôle.
2. Régénère le thème. Remplace dans les composants : contours de `ActionButton`, `Toggle`, `ConfirmButton`, champs → `controlBorder` ; textes rouges (saisie invalide, erreurs, « REC ») → `stateDangerText`.
3. Les statuts d'étage inactifs ne sont plus rendus par opacité (65 % donnait 4,06:1) : couleur `textSecondary` pleine.
4. Ajoute `tests/tst_contrast.cpp` : lit `tokens.json` et vérifie texte ≥ 4,5:1 et contours ≥ 3:1 pour chaque couple déclaré dans une table (`text`/`panel`, `textSecondary`/`panel2`, `controlBorder`/`panel`, `stateDangerText`/`panel`, `bg`/`accent`, `onAccent`/`accent`…).

**Sortie.** `tst_contrast` au vert ; captures : seuls les contours, les textes rouges et les statuts inactifs changent.

## Étape B · Barre commune

**But.** L'en-tête porte l'état du système, la prise et Panic dans les cinq espaces et les fenêtres détachées.

Disposition de gauche à droite, hauteur 42 px, fond `surfaceBase`, filet bas `line`, marges 6 × 10 px, écart 16 px :

1. **Onglets d'espace** : inchangés (fond `accent` et texte `bg` pour l'actif, `radiusMd`).
2. **Contexte** (Traitements et Mesures seulement) : « Source **Voix** · src-1 · canal 1 › **Égaliseur** », `fontNormal`, cible et étage en `textPrimary`, reste en `textSecondary`.
3. **Pastilles d'état** : remplacent la phrase de `EngineBar`. Trois pastilles de 24 px de haut, rayon 12, fond `surfacePanel`, texte `fontSmall` `textSecondary`, voyant de 8 px (`stateOk`, `stateWarn` en attente, `stateDanger` en échec) : « Qt », « API », « scsynth · 48 kHz · 3,1 % CPU » (valeurs lues dans l'état existant ; si le CPU n'est pas publié, ne l'affiche pas). Infobulle : la phrase complète d'aujourd'hui. Le bandeau rouge ou jaune d'échec reste, sous la barre, comme aujourd'hui.
4. **`RecordStatus`**, aligné à droite, seulement pendant une prise : hauteur 30, fond `dangerBg`, rayon `radiusXl`, voyant `recActive` 8 px avec halo de 3 px `dangerBg`, « REC » `fontSmall` gras `stateDangerText` espacé de 0,06 em, durée `fontMono` 13, format en `textSecondary`, bouton « ■ Arrêter » (24 px, contour `controlBorder`).
5. **PANIC**, isolé à droite : 30 × ~70 px, fond transparent, texte `stateDangerText` gras 12 espacé de 0,08 em, contour 2 px `mute`, `radiusSm`. Infobulle avec le raccourci de `GlobalActions`.

Les commandes Démarrer / Arrêter / Redémarrer / Tout réinitialiser quittent la barre pour le panneau Moteur de l'espace Diagnostic.

**Sortie.** Test QML : à 1280 px et à 355 px, Panic et Arrêter la prise visibles et activables au clavier dans les cinq espaces et dans une fenêtre satellite.

## Étape C · Console (maquette 1)

**But.** Lire niveaux et réglages d'une tranche d'un coup d'œil.

**Tranche source** (`SourceStrip.qml`) : largeur 150, fond `sourceStrip`, rayon `radiusXl`, marge 10, écart vertical 8. De haut en bas :

1. Nom `fontTab` gras ; dessous « src-1 · canal 1 » `fontSmall` `textSecondary`.
2. **Carte de chaîne** : neuf pastilles égales de 14 px de haut, écart 3, dans un cadre `bg` de 6 px de marge, rayon `radiusSm`. Pastille pleine `stateOk` si l'étage est actif, creuse (contour 1,5 px `textSecondary`) sinon, pleine `stateWarn` si modèle chargé ≠ demandé. Ordre et état lus dans `SourceProcessing(sourceId).graph`, partagé avec Traitements. Sous la carte, « Entrée » à gauche et « Mix » à droite, `fontCaption`. Clic sur une pastille : ouvre l'étage dans Traitements. Infobulle : nom et statut de l'étage.
3. **Fader et vumètre sur une même `ScaleAxis`**, qui occupe la hauteur restante :
   - graduation à gauche, 22 px, `fontGraph` `textSecondary`, repères `0`, `−6`, `−12`, `−24`, `−48`, `−∞` ; `0` en `textPrimary` gras ;
   - fonction de position (fraction depuis le haut), linéaire par morceaux : 0 dB → 0 ; −6 → 0,18 ; −12 → 0,36 ; −24 → 0,60 ; −60 → 1. Le volume du schéma est borné à 1, soit 0 dB : rien au-dessus ;
   - fader 30 px : piste 4 px `line`, trait de repère 0 dB `controlBorder` sur toute la largeur, poignée 28 × 16 `surfaceRaised`, contour `accent`, rayon `radiusSm`, trait central 2 px `textPrimary` ;
   - vumètres de 8 px, un par canal (un en mono, deux en stéréo), écart 3, positionnés par la **même** fonction : le haut de la barre RMS et le trait de crête tombent sur la graduation.
4. **Lecture** : volume « −3,2 dB » `fontMono` 15, éditable comme le `Knob` (Entrée valide, Échap annule, hors bornes en `stateDangerText`), conversion via `display.kind: "db"` ; à droite « pic −8,4 » `fontMono` 12 `textSecondary`, `stateDangerText` au-dessus de −1 dB, « — » sous −60.
5. **Balance** : mini-curseur, libellés « G » et « D », piste 4 px `line`, index 2 × 12 `accent`, valeur en clair à droite (« Centre », « G 30 % »).
6. **Envoi Cue** : même mini-curseur, valeur en pourcentage du champ `mix.cue` existant. Il remplace le knob du groupe replié.
7. Deux boutons sur une grille 1fr/1fr, 24 px : **Coupure** (`Toggle`, plein `mute` texte `onAccent` quand actif) et **Traitements**.

Le groupe replié « Gain et transposition / Égaliseur » de la tranche compacte disparaît : ces réglages vivent dans Traitements, la carte de chaîne y mène.

**Tranches Master et Cue** (`OutputStrip.qml`) : largeur 190, fond `outputStrip`. Nom et « sorties 1/2 » (lu dans l'état), même `ScaleAxis` avec deux vumètres, volume en dB, puis grille 2 × 2 `fontCaption` : Crête G, Crête D, RMS G, RMS D, valeurs `fontMono` 13. Carte de chaîne de la sortie (7 pastilles). Cue seulement : « Copier Master → Cue ». Puis « Traitements… ».

**Zone libre** : après la dernière source, une **tranche fantôme** de 150 px, contour 1 px pointillé `controlBorder`, « + » 28 px `accent` et « Ajouter une source » ; elle ouvre l'ajout existant.

**Sortie.** Test QML : pour un volume de 0,5, la poignée et le haut d'une barre RMS de −6 dB sont à la même ordonnée (± 1 px). Captures console à 1280 et 1440.

## Étape D · Traitements (maquette 2)

**But.** Voir toute la chaîne, régler un étage avec son graphe sous les yeux, lire le code DSP sans quitter la page.

Disposition : liste des cibles (180) · zone de travail (reste) · fiche DSP (300). Écarts 10, marges 10.

1. **Liste des cibles** : fond `surfacePanel`. Titres de groupe « SOURCES », « SORTIES » `fontCaption` semi-gras, capitales, espacés de 0,08 em. Ligne : nom `fontNormal`, identifiant `fontCaption` `textSecondary`, mini-vumètre 6 × 26 à droite (`MeterModel`). Sélection : fond `surfaceRaised`, contour 1 px `accent`.
2. **Chaîne en grille** : autant de colonnes égales que d'étages servis (9 pour une source, 7 pour une sortie), écart 4, dans un cadre `surfacePanel` de 8 px de marge. Bloc `ChainStage` de 66 px :
   - nom `fontSmall` semi-gras, élidé ; statut `fontCaption` `textSecondary` (modèle chargé et réglage principal) ;
   - **écart de modèle écrit en clair** dans le statut, en `stateWarn` : « RHPF ≠ BHiPass » (fin de la pastille seule) ;
   - vignette de réponse 40 × 16 en bas à gauche, trait 1,5 px `accent` (route de réponse si présente, sinon `CurveMath`) ;
   - interrupteur de contournement 24 × 12 en bas à droite (`bypassable: true`) : fond `stateOk`, bouton `onAccent` à droite quand l'étage est actif ; fond `line`, bouton `textSecondary` à gauche sinon. Il agit par `setEnabled` ;
   - sélection : fond `surfaceRaised`, contour 2 px `accent` ; focus clavier : contour 2 px `focusRing` ; flèches gauche/droite conservées ;
   - le bandeau ne défile plus. Sous 1100 px de large, la grille passe sur deux rangées.
3. **Éditeur** (page donnée par `StagePageRegistry`) : graphe en **pleine largeur**, hauteur 340 à 1280 × 800, fond `meterBg`. Pour l'égaliseur et les filtres :
   - courbe de chaque bande en pointillé 1,5 px dans sa couleur (`bandLow`, `bandMid`, `bandHigh`), **somme en trait plein 2,5 px `textPrimary`** : la lecture tient en niveaux de gris ;
   - poignée par bande : disque de 9 px de rayon dans la couleur de bande, contour 2 px `meterBg`, lettre G / M / A `fontGraph` gras `onAccent` ; glisser modifie fréquence (horizontal) et gain (vertical) par les intentions de `SourceProcessing` ;
   - légende en tête : pastilles de bande et « Somme », modèles utilisés en `textSecondary`.
4. **Colonnes de bande** sous le graphe, grille 3 × 1fr, écart 10, fond `surfaceBase`, rayon `radiusXl`. En-tête : disque 10 px de la couleur de bande, nom semi-gras, à droite le `Toggle` « Solo » du champ existant (`lowSolo`, `midSolo`, `highSolo`). Knobs denses (`cellWidthDense`).
5. Les pages compactes (Entrée, Transposition, Mix) gardent cette structure : graphe ou indicateur en tête s'il existe, réglages dessous ; plus de grande zone vide.
6. **Fiche DSP en volet latéral** (300 px, repliable), à la place de la fenêtre séparée : titre « Fiche DSP » `fontPanelTitle` ; onglets existants **Paramètres, Code, Notes, Variantes, Aide** ; ligne « Modèle `BPeakEQ` chargé ✓ » (`stateOk`) ou l'écart en `stateWarn` ; code `fontMono` 11,5 / 1,5 sur `surfaceBase` avec les quatre couleurs `code*` ; argument survolé surligné (`dspHighlightBg`, contour `dspHighlight`) ; carte de correspondance « `freq` de BPeakEQ ← champ `midFreq` » à contour `dspHighlight`. Le survol reste réciproque : knob survolé → ligne surlignée, ligne survolée → anneau `dspHighlight` sur le knob. La fenêtre séparée reste disponible par « ↗ » pour un second écran.
7. **Réglages avancés** : liste à deux colonnes (nom, valeur `fontMono`) avec un champ de filtre, dans le volet. Le libellé dit le nombre : « Réglages avancés · 17 ».

**Sortie.** Captures des neuf pages source et des sept pages Master ; test QML : contourner un étage depuis la grille envoie un seul `setEnabled` et l'interrupteur suit la réponse.

## Étape E · Master dans Mesures (maquette 3)

**But.** Une page qui montre la chaîne Master, ce qu'elle fait au spectre et l'état de la prise.

Disposition : colonne principale (reste) · colonne latérale 330. Cartes `surfacePanel`, rayon `radiusLg`, marge 10, titre `fontTab` semi-gras `textTitle` suivi d'une précision `fontSmall` `textSecondary`.

1. **Chaîne Master** : les étages servis par `OutputProcessing("master").graph`, sur une rangée, écart 6. Carte d'étage `surfaceBase`, rayon `radiusXl`, marge 8 : nom, réglage principal, vignette de réponse 60 × 28, voyant et « Actif » / « Inactif ». Clic : ouvre l'étage dans Traitements. Sélection : contour `accent`, fond `surfaceRaised`.
2. **Analyseur Master** pleine largeur, 262 px à 1280 × 800 : données `Engine.masterSpectrum` existantes ; spectre en trait plein 2 px `signalPost`, crête maintenue en pointillé 1,5 px `signalPre` **si l'analyseur la fournit** (sinon une seule courbe, sans légende pour la seconde) ; graduations 20 Hz–20 kHz et 0 à −90 dB, `fontGraph`. L'ancien partage 1065 × 79 / 355 × 697 disparaît.
3. **Courbes** sur une grille 2 × 1fr, 140 px : écrêteur et limiteur superposés (limiteur trait plein `dynamics`, écrêteur pointillé `textPrimary`) ; transfert du compresseur avec la diagonale de référence en pointillé `line` et le seuil annoté. Courbes de `CurveMath` ou de la route de réponse, rien de nouveau.
4. **Colonne latérale** :
   - **Sorties** : vumètres 8 × 120 de Master et Cue (`MeterModel`), grille 2 × 2 Crête/RMS G/D en `fontMono` 15, crête au-dessus de −3 dB en `stateWarn` ;
   - **Prise** : carte `dangerBg` à contour `mute` pendant une prise (`surfacePanel` sinon). Titre « Prise » et état (« ● En cours » en `stateDangerText`). Durée `fontMono` 30 semi-gras. Source et format, chemin du fichier, espace disque (barre 6 px) s'ils sont publiés par `Recording`. Boutons de 32 px : **« ■ Arrêter la prise »** plein `mute` texte `onAccent` gras 13, puis Pause et Repère **seulement si** l'API les propose.
5. **Colonne étroite (355 px)** : l'état et « Arrêter la prise » restent sur la première ligne de la carte ; format, chemin et disque passent dessous ; les deux colonnes s'empilent sous 900 px.

**Sortie.** Captures Mesures à 1280, 1440 et en colonne de 355 px ; test QML : à 355 px, « Arrêter la prise » est entièrement visible.

## Étape F · Finitions

1. **Mode dense** : une propriété unique dans le thème (`Theme.density`), lue par `Knob`, `ChainStage`, tranches ; supprime les propriétés `dense` locales.
2. **Fenêtres satellites** : vérifie barre commune, Panic et focus dans une fenêtre détachée.
3. **Clavier** : ordre de tabulation logique dans chaque espace ; Échap ferme le volet DSP.
4. **Archive de captures** : `desktop/docs/captures` montre une palette abandonnée depuis deux versions. Remplace-la par les nouvelles captures (`--capture`) et mets à jour `desktop/README.md`.
5. **Documentation** : `docs/maquettes/directions` reçoit une note « réalisée » ; `desktop/docs/restructuration.md` reçoit la section refonte (ce qui a changé, captures avant/après).

## Étape G · Graphe audio (maquette 4)

**But.** Rendre la carte lisible à toute taille et faire de l'inspecteur le point d'entrée vers les réglages, **sans aucune adhérence au code de SCMixer et sans rien figer** de la structure imposée par SuperCollider. Ne commence que si le lot 7 est fusionné. Sélectionner, replier ou changer de niveau de détail n'envoient **aucune** mutation. Pour le rendu (antialiasing, couches, pastilles, cadres, rails emboîtés), applique `rendu-graphe-audio-agent.md` et la maquette 4 bis.

**Règle de l'étape.** Tout ce qui suit s'exprime en concepts SuperCollider (groupe, nœud, bus, écrivain, lecteur, ordre d'exécution) et en indices facultatifs publiés par le moteur. La maquette 4 montre une topologie parmi d'autres : n'en recopie ni le nombre de rangées, ni les colonnes, ni les noms. Le QML et le JavaScript du graphe ne contiennent aucun nom d'étape, de type, de sortie ou de SynthDef, ni aucun nombre fixe de colonnes, de rangées ou de rails.

1. **En-tête unique**, sous la barre commune : sélecteur segmenté `Réglages | Graphe audio` (remplace « Retour » et le titre « Graphe audio »), sélecteur de niveau de détail, `Toggle` « Circuits actifs » (fin de la `CheckBox` Basic), horodatage « Relevé hh:mm:ss » lu dans `capturedAt` (« Moteur arrêté », « Déconnecté » ou « Relevé ancien » selon `status`), bouton Actualiser. Supprime les titres « Arbre SuperCollider » et « Cheminement du signal » au-dessus des panneaux.
2. **Arbre en tiroir** : bande de 34 px à gauche (`surfacePanel`, libellé vertical « Arbre SC »), largeur ouverte 260 px ; sélection toujours synchronisée. État par défaut : réglage de la vue (décision en attente).
3. **Carte en rails** (`SignalRoutingMap`, fond `surfaceDeep`), dessinée depuis la géométrie que produit `GraphLayout.js` :
   - une rangée par groupe de premier niveau qui contient des nœuds : pastille `GraphBadge` (type = `hints.kind`, repli générique), libellé (`hints.label`, sinon nom du groupe) `fontNormal` semi-gras élidé, plage et largeur du bus dessous en `fontCaption` `textSecondary` ;
   - **rail horizontal** = bus lu et réécrit par des nœuds successifs ; puces (`surfaceRaised`, contour `controlBorder`, rayon `radiusLg`, libellé `fontSmall` court ou élidé) posées dessus ; pas de pastille de bus entre deux puces d'un même rail, une pastille au début du rail pour le sélectionner ;
   - **colonnes** par `alignKey` quand il est publié, en-têtes = `alignLabel` en `fontCaption`, en quinconce s'ils se touchent ; sinon rang d'exécution, sans en-tête ;
   - **rail vertical** pour chaque bus à plusieurs écrivains ou reliant plusieurs groupes, autant qu'il y en a ; envois en traits **orthogonaux** avec un point de connexion par écrivain ; aucune courbe de Bézier ; ce qui lit la somme part de l'extrémité du rail ;
   - **dérivation** (nœud qui lit le rail et écrit un bus privé relu plus loin) sous le rail, retour en pointillé ; couleurs de sa pastille selon `hints.kind` ;
   - **sortie matérielle** en puce terminale ; **cycle** en liaison de retour pointillée avec une marque ;
   - toutes les dimensions (puce, écarts, rangée, écart entre rails) viennent de tokens à créer dans `tokens.json` (`graphNodeWidth`, `graphNodeHeight`, `graphRowGap`, `graphRailGap`…), jamais de constantes.
4. **Activité** (si « Circuits actifs » est activé) : son détecté → trait 3 px `stateOk` ; silence mesuré → trait 2 px `controlBorder` ; non mesuré (hors `instrumented`, ou indice absent) → pointillé 2 px `controlBorder`. Sélection → trait 3 px `accent` sur le chemin sélectionné. **Légende générée** à partir des styles et types effectivement présents.
5. **Niveaux de détail** (`detailLevel`) : *Groupes* (une ligne de pastilles par rangée, une par nœud), *Nœuds* (puces), *Détail* (SynthDef, numéro de nœud, plages de bus en `fontMono` 11). Les libellés affichés peuvent venir d'indices (« Sources · Chaînes · Détail ») ; sinon libellés génériques. **Aucun texte sous 11 px** ; si la carte déborde, elle défile. Supprime les boutons « − / + » et le zoom géométrique.
6. **Inspecteur** (290 px, `surfacePanel`) construit depuis le modèle : en-tête avec `GraphBadge` 28 px, libellé `fontTitle`, détail `fontSmall` ; *Écrit par · ordre d'exécution* (liste numérotée, groupe et SynthDef en `fontCaption`, niveau `son` / `silence` / `?`), *Lu par*, *Aller à* (seulement les liens que publie `settingsLink` / `sheets`). Pied : « Sélectionner ne modifie jamais le câblage » et les raccourcis. Liens orphelins sous « Liaisons non rapprochées » en `stateWarn`.
7. **Déplacement des blocs** : hors de cette étape. Déplacer un bloc modifie le traitement SuperCollider ; c'est l'objet de `deplacement-blocs-agent.md`, à mettre en œuvre quand l'utilisateur aura spécifié le côté moteur. Ici, aucune position manuelle, pas de « Réorganiser ».
8. **Panneau d'insert VST3** (`SourceInserts.qml`) : contours `controlBorder`, état de l'instance en clair avec voyant, tel que publié par le moteur (aujourd'hui : `Ouverture demandée`, `Actif`, `Sans réponse`, `Panne`, `Module introuvable`, `Éjecté`, `Direct confirmé`) ; un état inconnu s'affiche avec son libellé brut et un voyant neutre. Raison de panne en `stateDangerText` ; Éjecter et Retirer séparés (Retirer en `ConfirmButton`).
9. **Colonne étroite (355 px)** : liste ordonnée par bus (sélecteur de groupe en tête, puis les nœuds dans l'ordre d'exécution, détail sous la ligne) ; inspecteur sous la liste.

**Sortie.** Captures à 1280 × 800, 1500 × 920 et 355 px sur les fixtures du lot 7 (1, 4 et 20 sources, 3 sommes, 2 dérivations, un cycle, sans indice, indices inconnus) ; tests : aucun texte de la carte sous 11 px à chaque niveau ; zéro mutation pour les gestes de navigation ; recherche dans `Graph*` / `Signal*` sans nom d'étape, de type, de sortie, de SynthDef ni constante de dimension.

## Validation de fin

- `ctest` et `npm test` au vert ; `tst_notheme`, `tst_contrast` et `tst_noranges` compris.
- Nouvelles captures de référence à 1280 × 800 et 1440 × 900, comparées aux maquettes : même structure, mêmes rôles de couleur, mêmes hiérarchies ; écarts justifiés dans le rapport.
- Aucun texte sous 4,5:1, aucun contour de contrôle sous 3:1, sur toutes les captures.
- Aucune donnée affichée qui n'existe pas dans l'API : la liste des emplacements laissés vides figure dans le rapport.
- Rapport final : étapes faites, branches, captures avant/après, écarts aux maquettes, décisions en attente.

## Décisions à demander à l'utilisateur, sans les trancher

- **Marque** : le logo (bleu `#2563eb` sur navy `#0e1a2e`, mot « SCMix ») ne partage rien avec Ardoise, et l'application s'appelle SCMixer. Faut-il aligner l'un sur l'autre ?
- **Police** : Segoe UI et Consolas sont des polices système Windows. Faut-il embarquer une police (fichiers dans le dépôt) pour un rendu identique sur toutes les machines ?
- **Commandes moteur** : leur déplacement vers Diagnostic (étape B) change une habitude ; à confirmer avant la fusion.
- **Arbre SuperCollider** : fermé ou ouvert par défaut dans le graphe audio (étape G) ?
- **Déplacement des blocs** : côté moteur à spécifier (mouvements permis, conséquences, bascule audio, session), voir `deplacement-blocs-agent.md`.
