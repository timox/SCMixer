# SCMixer

Le système graphique de l'interface Qt de SCMixer, console de mixage pilotée par un moteur SuperCollider, reconstitué depuis le code du dépôt `timox/SCMixer` (commit `0bfcde7`).

Interface sombre et sobre, faite pour des sessions longues : des surfaces ardoise étagées, un seul accent bleu-vert pour ce que l'on manipule, des couleurs de signal réservées aux mesures et aux bandes de fréquence. La direction s'appelle **Ardoise** dans le code (`desktop/qml/controls/Theme.js`, en-tête « direction Ardoise, docs/maquettes/directions/index.html »).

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
|---|---:|
| `text` sur `panel` / `bg` | 10,5 / 12,3 |
| `dim` sur `panel` / `panel2` | 6,6 / 5,1 |
| `title` sur `panel` | 9,1 |
| `bg` sur `accent` (onglet actif) | 8,8 |
| `mute` sur `panel` | **4,05** : sous 4,5 pour un texte courant |
| `line` sur `panel` (bordure de contrôle) | **1,79** : sous 3 pour délimiter un contrôle |
| statut d'étage inactif (`dim` à 65 % sur `bg`) | **4,06** |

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
