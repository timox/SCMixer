# SCMixer

Le système graphique de l'interface Qt de SCMixer, console de mixage pilotée par un moteur SuperCollider, reconstitué depuis le code du dépôt `timox/SCMixer` (commit `0bfcde7`).

Interface sombre et sobre, faite pour des sessions longues : des surfaces ardoise étagées, un seul accent bleu-vert pour ce que l'on manipule, des couleurs de signal réservées aux mesures et aux bandes de fréquence. La direction s'appelle **Ardoise** dans le code (`desktop/qml/controls/Theme.js`, en-tête « direction Ardoise, docs/maquettes/directions/index.html »).

## Direction cible (8 décembre 2026)

Une nouvelle direction est validée : fonds étagés, IBM Plex Sans et Mono, couleurs séparées par sens (catégorie, signal, état), barre d'outils unique, accent `#8fd3dc`. Ses valeurs sont dans le thème **`cible`** des jetons ; le thème `ardoise` reste celui du code actuel jusqu'à la mise en œuvre. Principes et règles : section **Direction cible**. Maquettes : groupe **Direction cible** (`CibleControles`, `CibleMixage`, `CibleCouloirs`, `CibleEtape`). La vue Couloirs devient une **carte de nœuds** (décision du 12 décembre 2026), puis, après essai, **une carte par couloir** : `CarteCouloirSignal`, `CarteCouloirBus`, `CarteMenusContextuels`, `CarteCouloirNeuf`, `CouloirsListe`, règles dans **Couloirs** § 10 (les anciennes `CarteCouloirsEnsemble` et `CarteCouloirsDetail` sont remplacées). Consigne pour l'agent de code : `assets/design-system/consignes-agents/direction-cible-agent.md` dans le dépôt.

## Principes

- **L'état affiché est l'état confirmé.** Aucun contrôle ne suppose le résultat d'une commande : le fader, le knob et le bloc de chaîne affichent ce que l'API a confirmé. Une saisie en cours se signale en `accent`, un refus en `mute`.
- **Un accent, un seul rôle.** `accent` désigne ce qui est actif, sélectionné ou focalisé : onglet courant, arc de knob, cadre de l'étage ouvert, bordure de focus. Il n'est jamais une couleur de signal.
- **Les couleurs de signal parlent du son.** `ok` / `warn` / `mute` pour les niveaux et les états, `bandLow` / `bandMid` / `bandHigh` pour les bandes de fréquence, `dynamics` pour les compresseurs, `dspHighlight` pour le lien entre un réglage et le code DSP.
- **Trois niveaux de lecture.** L'onglet situe l'activité (`tab`), le titre situe le panneau ou la cible (`panelTitle`, `workspaceTitle`), le reste est secondaire en `dim` (`small`). Consolas est réservée au code, aux journaux et aux données alignées.

## Fondations visuelles

### Surfaces

| Niveau | Token | Où |
|---|---|---|
| 0 | `meterBg` | fond des vumètres et des graphes |
| 1 | `bg` | fenêtre, barre d'onglets |
| 2 | `panel` | panneaux, blocs de chaîne inactifs |
| 2 bis | `sourceStrip`, `outputStrip` | tranches de la console |
| 3 | `panel2` | élément sélectionné ou enfoncé, poignée, infobulle |

Les panneaux se séparent par `line` et par un rayon `radius-lg` (5 px). Pas d'ombre portée : la profondeur vient seulement du pas de luminance entre surfaces.

### Texte et contraste (mesurés)

| Couple | Rapport |
| --- | --- |
| `text` sur `panel` / `bg` | 10,5 / 12,3 |
| `dim` sur `panel` / `panel2` | 6,6 / 5,1 |
| `title` sur `panel` | 9,1 |
| `bg` sur `accent` (onglet actif) | 8,8 |
| `mute` sur `panel` | **4,05** : sous 4,5 pour un texte courant |
| `line` sur `panel` (bordure de contrôle) | **1,79** : sous 3 pour délimiter un contrôle |
| statut d'étage inactif (`dim` à 65 % sur `bg`) | **4,06ÿ** |

### Typographie

Segoe UI partout (police système Windows, aucun fichier dans le dépôt), en six tailles : 17 (`panelTitle`, DemiBold), 15 (`workspaceTitle`, gras), 14 (`tab`), 13 (`body`), 12 (`small`, la plus utilisée) et 10 (`graphLabel`, graduations Canvas). Consolas pour le code. Les valeurs numériques restent en Segoe UI, à chasse proportionnelle.

### Espacement et rayons

Pas dominant de 8 px (`space-4`), marges de panneau à 10 px (`space-5`). Rayons de 2 à 6 px selon la taille de l'objet : 2 pour un vumètre, 3 pour un bouton, 5 pour un panneau, 6 pour une carte de tranche.

### Réglages

Un réglage continu est un `Knob` (cellule 108 px, disque 52 px, dense 96/44). Un volume est un `Fader` à côté d'un `Meter`. Un booléen est un `Toggle` à libellé. Les réglages rares vont dans un groupe replié « Réglages avancés (n) » ouvert par un `SectionButton`.

## Iconographie

Pas de jeu d'icônes : les rares symboles sont des caractères de texte (`▸ ▾ ↗ → +`) dessinés dans la police de l'interface, en `dim`. Les voyants sont des disques de 8 à 9 px, pleins pour actif, creux pour inactif : la forme porte l'état autant que la couleur.

La marque (`assets/Logos`) est une forme d'onde de neuf barres `brandBlue` sur un carré `brandNavy` arrondi, avec le mot « SCMix » en Public Sans. Elle sert d'icône d'application (`desktop/resources/scmixer-*.png`, `.ico`) et ne partage aucune couleur avec l'interface.

## Ton des textes

Français, phrases courtes, vocabulaire de studio : « Coupure », « Contournement », « Envoi Cue », « Copier Master → Cue ». Les boutons sont des verbes à l'infinitif (« Arrêter », « Réinitialiser la source »). Une action destructive demande une confirmation explicite qui dit sa portée (« Confirmer : toute la chaîne, volume compris »).

## Écarts entre le code et ses propres références

- **Trois générations de palette coexistent.** Les 20 captures de `desktop/docs/captures` montrent un thème gris neutre (`#16181c`, onglet actif blanc, onglets Console/Traitements/Presets/Routage/Moteur). Les captures d'audit du 2 décembre montrent un gris bleuté (`#1b1f24` / `#252a30`) et cinq espaces. `Theme.js` est passé à Ardoise (`#171e25` / `#212b35`). Ce système suit `Theme.js` ; les deux jeux de captures sont dans `assets/Captures` comme historique.
- **12 couleurs écrites en dur hors du thème** dans 7 fichiers (plus 21 dans `GraphBadge.qml` du graphe audio, repris en tokens `node*`) : `dangerBg`, `cautionBg`, `onAccent`, `meterLow` et les 4 couleurs de coloration du code. Elles sont reprises ici sous un nom, avec leur fichier d'origine dans la note d'usage.
- **10 tailles de police en dur** (10, 11, 14, 15 px) dans 9 fichiers, et un `"10px sans-serif"` dans `TransferGraph.qml` qui ignore Segoe UI.
- **La marque et l'interface ne se parlent pas** : bleu `#2563eb` et navy `#0e1a2e` d'un côté, ardoise et `accent #99c3cb` de l'autre ; « SCMix » dans le logo, « SCMixer » partout ailleurs.

## Propositions et architecture

Trois sections suivent ce livre : **Propositions** (quatre maquettes, rangées dans le groupe « Propositions » des composants), **Adhérence code ↔ GUI** (évaluation et plan de remédiation aligné sur ces maquettes) et **Graphe audio** (la vue arbre / carte / inspecteur en cours d'écriture, d'après l'archive VST3 du 3 décembre).

## Non synchronisé

- Polices : aucun fichier (Segoe UI et Consolas sont des polices système Windows, Public Sans n'est pas dans le dépôt). `type.fonts` est vide ; les aperçus tombent sur `system-ui`.
- Composants : SCMixer est en QML, il n'y a pas de bibliothèque web à construire. Les neuf composants sont des reproductions statiques écrites à la main, chacune indiquant son fichier `.qml` d'origine. Non repris : `ParameterControl`, `RangeControl`, `ModelSelector`, `ConfirmButton`, `ErrorBanner`, `StageControls`, `DspImplementation`, `DspVariants`, les graphes (`desktop/qml/graphs`).
- Le dépôt n'a pas été modifié.

---

## Consuming this system (generated — do not edit)

Every path named below is under `project/` in this design system: read `project/api/tokens.md`, not `api/tokens.md`.

27 components are documented without a runnable `components/bundle.js`: read each component’s card, and its README where it has one (`components/<Comp>/README.md`), and build to those guidelines. Tokens: the values are on `api/tokens.md`; a Slides deck or Design canvas also takes `tokens.json` by file path. On a Design canvas, also copy `tokens.css` to `project/ds/<folder>/tokens.css` in the call that installs this system, and link it in each artboard that uses this system, right after the `support.js` line and before the system’s other stylesheets: `<link rel="stylesheet" href="ds/<folder>/tokens.css">` (with one `../` in front for each folder the artboard is in).

**Read, per thing:** a component’s props, parts and examples: `api/components/<Comp>.md`; token values: `api/tokens.md`; stored assets and their paths: `api/assets/<Group>.md`. After this README, fetch the cards and fonts you need in ONE message as parallel calls — none depends on another.

**Two rules.** Before you use a thing — a component, a token group, an icon, an asset — read its card from the index below; a value you did not read from a card is a guess. `tokens.json`, `manifest.json` and `design-system.json` are sources for tools: hand them over. `components/<Comp>/README.md` and `assets/<Group>/README.md` are the long-form second read a card links to; `SKILL.md` and `artifact-type/` beside them are authoring guidance, not needed to consume the system.

## Index (generated — do not edit)

**Tokens**

- `api/tokens.md` — Every token: text, palette, type, spacing, radius, size. (13.3k)

**Icons and assets**

- `api/assets/Logos.md` — 5 files, by asset id. (1.6k)
- `api/assets/Captures.md` — 24 files, by asset id. (3.3k)
- `api/assets/Graphe.md` — 11 files, by asset id. (2.1k)

**Guidelines** (the rest of this brand book, a file each)

- `architecture.md` · `couloirs.md` · `graphe-audio.md` · `propositions.md`

**Components** (`api/components/<Comp>.md`, 27; 17 of them showcase pages)

- **Actions**: `ActionButton` — Bouton d'action secondaire : texte small 12 px, fond transparent, bordure line, 24 px de haut ; survol et focus en accent, enfoncé en panel2, désactivé à 50 % · `Toggle` — Bascule à libellé (case à cocher accessible) : 22 px de haut, fond panel2, cochée en onColor (par défaut accent) avec texte onAccent
- **Traitements**: `ChainStage` — Bloc d'un étage dans le bandeau de chaîne de Traitements : voyant plein/creux, nom, statut (modèle chargé · Actif/Inactif), cadre de sélection et pastille d'éc…
- **Réglages**: `Fader` — Glissière verticale de volume des tranches source, Master et Cue : piste line de 4 px, poignée panel2 bordée accent, valeur sous la piste · `Knob` — Potentiomètre rotatif de SCMixer : un arc de 270° (fond line, part active accent), une valeur éditable au clavier et une légende sur deux lignes
- **Graphe audio**: `GraphBadge` — Pastille qui identifie le type d'un élément du graphe audio
- **Propositions**: `MaquetteChaine` (showcase page) — Maquette 2 de la section Propositions : chaîne complète en grille avec contournement par étage, éditeur à graphe pleine largeur et poignées de bande, fiche DSP… · `MaquetteConsole` (showcase page) — Maquette 1 de la section Propositions : console Mixage avec fader et vumètre sur une échelle commune en dB, carte de chaîne par tranche, balance et envoi Cue e… · `MaquetteCouloirs` (showcase page) — Maquette 10 de la section Propositions : vue Couloirs, à côté de Réglages et Graphe audio · `MaquetteDiagnostic` (showcase page) — Maquette 7 de la section Propositions : espace Diagnostic, vue Moteur et journal · `MaquetteDiagnosticApi` (showcase page) — Maquette 7 bis de la section Propositions : espace Diagnostic, vue API · `MaquetteDictionnaireDsp` (showcase page) — Maquette 8 de la section Propositions : le dictionnaire DSP devient un onglet du menu principal, après Traitements, et chaque étage s'y lit comme une fiche DSP… · `MaquetteFicheDspAide` (showcase page) — Maquette 8 bis de la section Propositions : onglet Aide de la fiche DSP · `MaquetteFicheDspGraphe` (showcase page) — Maquette 8 quater de la section Propositions : onglet Graphe de la fiche DSP, dernier onglet · `MaquetteFicheDspVariantes` (showcase page) — Maquette 8 ter de la section Propositions : onglet Variantes de la fiche DSP, pour dupliquer un traitement et le modifier · `MaquetteGraphe` (showcase page) — Maquette 4 de la section Propositions : Traitements › Graphe audio illustrée sur la topologie du relevé de l'archive : bus en rails, sommes (bus à plusieurs éc… · `MaquetteGrapheGroupes` (showcase page) — Maquette 4 bis de la section Propositions : Traitements › Graphe audio au niveau Groupes, sur les données de la capture du 3 décembre (21 h 42) · `MaquetteGrapheNoeuds` (showcase page) — Maquette 4 ter de la section Propositions : Traitements › Graphe audio au niveau Nœuds · `MaquetteMaster` (showcase page) — Maquette 3 de la section Propositions : vue d'ensemble des sept étages Master, analyseur pleine largeur, courbes de l'écrêteur, du limiteur et du compresseur,… · `MaquetteMesures` (showcase page) — Maquette 9 de la section Propositions : espace Mesures · `MaquetteSource` (showcase page) — Maquette 6 de la section Propositions : dialogue « Modifier la source » par paires d'entrées nommées · `MaquetteVst3` (showcase page) — Maquette 5 de la section Propositions : espace Effets VST3 · `MaquetteVst3Incidents` (showcase page) — Maquette 5 bis de la section Propositions : onglet Incidents de l'espace Effets VST3
- **Mesure**: `Meter` — Vumètre vertical de 8 px : barre RMS en dégradé meterLow → ok → warn (ou mute au-dessus de -3 dB), trait de crête de 2 px, fond meterBg
- **Structure**: `Panel` — Conteneur de tout panneau d'espace : fond panel, bordure line, rayon radius-lg, en-tête avec repli, titre panelTitle et commande de détachement vers une fenêtr… · `SectionButton` — En-tête repliable d'un groupe de réglages (« ▸ Égaliseur ») : 28 px, fond panel, panel2 au survol ou ouvert, titre en title ou dans la couleur de bande · `WorkspaceTabs` — Barre des cinq espaces par activité (Mixage, Traitements, Mesures, Session, Diagnostic) suivie du bandeau d'état moteur et de ses commandes globales
