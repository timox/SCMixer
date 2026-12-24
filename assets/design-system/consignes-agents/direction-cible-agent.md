# Direction graphique cible : mise en œuvre dans le QML

Consigne destinée à un agent de code qui travaille dans `timox/SCMixer`.
**Date :** 8 décembre 2026. **Statut :** direction validée par l'utilisateur ; accent `#8fd3dc` retenu.

Ce document **complète et amende** `refonte-graphique-agent.md`. Il ne le remplace pas : les règles, les prérequis, le hors-périmètre et la validation de fin de ce fichier restent valables. Il ne contient **aucun code**. Il dit quoi changer, où, dans quel ordre, et comment vérifier.

## Références

| Quoi | Où |
|---|---|
| Audit graphique et code (44 constats, maquettes M-1 à M-8) | `docs/design/direction-cible-2026-12-08/audit-scmixer.md` |
| Direction graphique : principes repris de ZestBay, jetons, ce qu'on ne reprend pas | `docs/design/direction-cible-2026-12-08/direction-graphique.md` |
| Maquettes cibles (PNG + HTML source) | `docs/design/direction-cible-2026-12-08/maquettes/` |
| Jetons cibles, lisibles par une machine | `docs/design/direction-cible-2026-12-08/tokens-cible.json` |
| Polices IBM Plex Sans et Mono + licence OFL | `docs/design/direction-cible-2026-12-08/maquettes/fonts/` |
| Captures de l'état de départ (0.1.43.3) | `d90ef42:docs/design/captures-2026-12-07/` |

Les maquettes servent de **référence visuelle**. Le HTML n'est pas du code à transposer. Seuls les jetons et les cotes de ce document font foi.

## Ta mission

Donner à l'interface Qt l'apparence des maquettes cibles :
- des fonds étagés ;
- deux polices aux rôles nets (Sans pour le texte, Mono pour les valeurs) ;
- des couleurs séparées par sens (catégorie, signal, état) ;
- une seule action principale par écran ;
- une barre d'outils unique et une barre d'état ;
- des lignes de réglage normalisées.

Tu le fais **par lots qui livrent chacun une application utilisable**, sans réécrire l'architecture.

---

## Étape 0 · Vérifications avant tout changement (obligatoire)

Ne modifie rien tant que cette étape n'est pas faite. Joins son résultat au rapport du premier lot.

1. **Identifie la branche de travail.** `main` (`6576f81`) porte une interface antérieure : `desktop/qml/controls/Theme.js`, 54 fichiers QML, 12 couleurs et 10 tailles de police écrites en dur. La version capturée (0.1.43.3) correspond à un code plus récent. Sur les branches publiées, la plus proche est `refonte/diagnostic-dictionnaire` (5 décembre, 112 fichiers QML, `Theme` généré depuis `desktop/design/tokens.json` par `desktop/tools/gen-theme.mjs`). **Demande à l'utilisateur quelle branche porte le code courant si ce n'est pas clair.** Ne travaille pas sur `main` tel quel.
2. **Vérifie les prérequis** de `refonte-graphique-agent.md` (thème généré, style Qt Quick Controls « SCMixer », `tst_notheme`). Si le thème n'est pas encore généré depuis `tokens.json`, arrête-toi et signale-le : cette consigne suppose la restructuration faite.
3. **Revérifie l'évaluation ci-dessous sur ta branche.** Les chiffres viennent de `refonte/diagnostic-dictionnaire`. Mesure de nouveau et note les écarts :
   - nombre de références `Theme.` ;
   - couleurs littérales hors du thème ;
   - tailles de police littérales ;
   - rayons littéraux ;
   - dimensions littérales (largeur, hauteur, marges, espacements de 10 et plus) ;
   - nombre de fichiers qui utilisent `ActionButton`, `Toggle` et `SectionButton` ;
   - contrôles Qt utilisés tels quels (`Button`, `CheckBox`, `Slider`, `Dialog`).
4. **Vérifie chaque constat de l'audit** que tu traites (tableau « Étape 0 » de `audit-scmixer.md`) : confirmé, infirmé ou partiel, avec le fichier courant responsable. Un constat infirmé n'est pas corrigé.
5. **Vérifie les contrastes des jetons cibles** (tableau du lot 1) : 4,5:1 pour le texte et 3:1 pour les contours de contrôle et l'accent, sur leurs fonds réels. Ajuste une valeur qui échoue et note-le. Ne change pas l'accent `#8fd3dc` sans l'accord de l'utilisateur.

## Évaluation de l'ampleur (mesurée le 8 décembre sur `refonte/diagnostic-dictionnaire`)

**Ce n'est pas une grosse refonte.** Le code est déjà bien centralisé :
- **1 646 références** au `Theme`, et aucune taille de police littérale ;
- **3 couleurs littérales** seulement (`graphs/TransferGraph.qml` l. 78, `graphs/StereoPosition.qml` l. 38 ; `panels/SourcePairMap.qml` l. 12 est conforme) ;
- **103 rayons** passent par le `Theme`, aucun n'est écrit en dur ;
- **contrôles partagés** : `ActionButton` dans 39 fichiers, `Toggle` dans 14, `SectionButton` dans 11 ;
- **contrôles Qt tels quels** : 9 `Button`, 3 `Dialog`, 2 `Slider`, 1 `CheckBox` ;
- **police** : un rôle `fontFamily`, mais 2 « Segoe » écrits en dur et 130 `Label` qui héritent de la police de l'application ;
- **mono** : déjà utilisé à 34 endroits ;
- **96 dimensions littérales**, à corriger au fil de l'eau.

| Lot | Contenu | Effort estimé | Effet visible |
|---|---|---|---|
| 1 | Palette, rôles, police par défaut, rayons | petit | ≈ 70 % de l'apparence cible |
| 2 | Polices IBM Plex embarquées, mono pour les valeurs | petit à moyen | lisibilité des chiffres |
| 3 | Contrôles partagés et style Qt Quick Controls | moyen | boutons, interrupteurs, champs, badges, contrôles segmentés |
| 4 | Barre d'outils unique et barre d'état | moyen | gain de hauteur, état lisible |
| 5 | Mises en page : console, page d'étape, cartes des couloirs | le plus gros | structure des écrans |
| 6 | Listes à deux niveaux (Catalogue VST3, Presets, Routage) | petit à moyen | finition |

**Point d'attention.** Le `Theme` contient deux générations de noms pour le même rôle : `dim` et `textSecondary`, `panel` et `surfacePanel`, `line` et `controlBorder`… soit 139 rôles distincts pour une cinquantaine de besoins réels. **Fusionne les doublons au lot 1.** Sinon, une partie des écrans garde l'ancienne couleur.

---

## Règles propres à cette direction

Elles s'ajoutent aux règles de `refonte-graphique-agent.md`.

- **Aucune valeur visuelle hors du thème** : couleurs, tailles, rayons, hauteurs, marges, polices, opacités de teinte. Un besoin nouveau devient un jeton dans `desktop/design/tokens.json`, puis tu régénères le thème.
- **Teintes dérivées.** Les fonds teintés (`accentFaint`, `bypassFaint`, `cat*Faint`…) se dérivent d'une couleur de base et d'un coefficient de jeton. Aucune valeur `rgba` n'est écrite à la main dans un composant. **⚙ nécessite du code** dans le générateur du thème : à toi de concevoir le mécanisme.
- **Trois familles de couleurs, jamais mélangées :**
  - catégorie (`cat*`) : nature d'un élément (source, étape, VST3, bus, sortie) ;
  - signal (`sigAudio`, `meter*`, `band*`) : le son ;
  - état (`accent`, `ok`, `bypass`, `mute`) : sélection, activité, contournement, erreur.
- **Une seule action principale par écran**, en `accent` plein. Toutes les autres sont neutres ou discrètes. PANIC garde son style destructif propre.
- **Police mono pour toute valeur** : dB, Hz, ms, %, compteurs, identifiants, badges. La police Sans pour le texte.
- **Valeur inconnue = « — »**, jamais une valeur par défaut.
- **Point décimal** partout, quelle que soit la langue du système (décision du 24 décembre 2026, qui remplace la virgule de l’audit G-03). Formatage par `Theme.decimal` et `Theme.formatValue`, jamais par `Qt.locale()`.
- **Le routage reste en lecture seule.** Les fils des Couloirs montrent l'ordre de traitement, pas des routes. Aucune édition de route n'est ajoutée.
- **Chaque réglage affiché mène à sa fiche DSP** (`AGENTS.md`). Le bouton « Fiche » des cartes et l'onglet « Fiche DSP » des pages d'étape en sont le point d'entrée.
- **Rien n'est repris de l'identité de ZestBay** : ni logo, ni accent citron, ni nom.

---

## Lot 1 · Palette, rôles, rayons, police par défaut

**But.** L'application prend l'apparence cible sans qu'aucun écran soit restructuré.

1. Dans `desktop/design/tokens.json`, donne aux rôles les valeurs de `tokens-cible.json`. Correspondance avec les rôles existants :

   | Rôle cible | Valeur | Rôles existants qu'il remplace ou absorbe |
   |---|---|---|
   | `bgCanvas` | `#10151a` | (nouveau) fond des canevas : couloirs, graphe |
   | `bgPanel` | `#151b21` | `bg`, `surfaceBase` |
   | `bgSurface` | `#1b232a` | `panel`, `surfacePanel`, `sourceStrip`, `outputStrip` |
   | `bgRaised` | `#212a33` | `panel2`, `surfaceRaised` |
   | `bgInset` | `#0d1216` | `meterBg` (fond des champs de valeur et des mètres) |
   | `bgHover`, `bgSubtle` | `#252f39`, `#2a3540` | (nouveaux) survol, fonds de boutons discrets |
   | `borderStrong` | `#33404c` | `line` (contours de carte) |
   | `borderHairline` | `#26313b` | (nouveau) séparateurs internes |
   | `controlBorder` | à recalculer (≥ 3:1 sur `bgSurface`) | `controlBorder` actuel `#7a8c9b` : vérifier qu'il reste conforme |
   | `textStrong` | `#eef3f6` | `title`, `textTitle` |
   | `textPrimary` | `#d3dee6` | `text` |
   | `textSecondary` | `#a4b2be` | `dim` |
   | `textMuted`, `textDisabled` | `#8796a3`, `#5f6d7a` | (nouveaux) méta-lignes, désactivé |
   | `accent` | `#8fd3dc` | `accent` `#99c3cb` |
   | `onAccent` | `#0c1215` | `onAccent` |
   | `ok` | `#6cc08b` | `ok`, `stateOk` |
   | `bypass` | `#e0b354` | `warn` employé pour « contournée » |
   | `mute` | `#e66767` | `mute`, `stateDanger` (vérifier 4,5:1 en texte, sinon garder `stateDangerText`) |
   | `catSource`, `catStage`, `catPlugin`, `catBus`, `catOut` | `#39c6b0`, `#5aa9e6`, `#a78bfa`, `#e0b354`, `#6cc08b` | `node*` (garder les formes GraphBadge) |
   | `sigAudio` | `#63b3ff` | (nouveau) fils des couloirs et du graphe |
   | `meterLow`, `meterHot`, `meterClip`, `meterTrack` | `#199e70`, `#c98500`, `mute`, `#222c35` | `meterLow` actuel, zones du `Meter` |
   | Rayons `radiusWindow`, `radiusCard`, `radiusControl`, `radiusSmall`, `radiusChip`, `radiusTag` | 12, 10, 8, 6, 5, 4 px | `radiusXs` … `radiusXl` (2 à 6 px) |

2. **Fusionne les doublons de rôles.** Pour chaque paire (ancien nom, nom de rôle), remplace l'ancien par le rôle dans le QML, puis supprime l'ancien du `tokens.json`. Garde la liste des fusions dans le rapport.
3. **Police par défaut.** Fixe la police de l'application une seule fois, depuis le rôle `fontFamily`, et supprime les 2 « Segoe » écrits en dur. À ce lot, la police reste la police système : les fichiers IBM Plex arrivent au lot 2.
4. **Couleurs littérales.** Remplace les 2 `Qt.rgba` de `TransferGraph.qml` et `StereoPosition.qml` par des rôles (teinte dérivée de `bypass` et de `bandHigh`).
5. **Tests.** Mets à jour `tst_contrast` avec les nouveaux couples :
   - `textPrimary`, `textSecondary` et `textMuted` sur `bgSurface` et `bgPanel` ;
   - `onAccent` sur `accent` ;
   - `accent` sur `bgPanel` ;
   - `controlBorder` sur `bgSurface`.

   `tst_notheme` reste au vert.

**Sortie.** Captures avant/après de tous les espaces à 1440 × 900. La structure est inchangée, seules les couleurs, les rayons et la police changent. Joins la liste des écrans où une ancienne couleur subsiste.

## Lot 2 · Polices IBM Plex et valeurs en mono

1. Embarque IBM Plex Sans (Regular, Medium, SemiBold) et IBM Plex Mono (Regular, Medium) depuis `docs/design/direction-cible-2026-12-08/maquettes/fonts/`, avec `OFL.txt`, dans les ressources de l'application. **⚙ nécessite du code** : chargement des polices au démarrage.
2. Rôles `fontSans` et `fontMono`, échelle de tailles : 18 / 14 / 13 / 12 / 11 px pour la Sans, 11 / 10 / 9 px pour la Mono. Fais correspondre les rôles actuels (`fontPanelTitle`, `fontTitle`, `fontTab`, `fontNormal`, `fontSmall`, `fontCaption`, `fontMono`) à cette échelle, puis fusionne.
   - Aucune taille hors de cette échelle, y compris les grandes lectures et les titres en mono : ils reviennent à 11 px. Seule exception, le rôle `fontCode` (mono 12 px) pour les éditeurs de code (fiche DSP, requêtes API).
   - Graisses : Sans 400, 500 et 600 ; le gras 700 n'existe pas et devient 600. Mono 400 pour les valeurs ; 500 seulement pour une mise en avant.
3. Passe en mono toute valeur affichée : faders, crête, RMS, champs de réglage, compteurs, méta-lignes (« Entrées 15–16 »), badges.

**Sortie.** Captures. Aucune valeur numérique ne doit bouger latéralement quand elle change (vérifie-le sur un fader animé).

## Lot 3 · Contrôles partagés

Restyle **une fois** chaque contrôle. Tous les écrans en héritent.

| Contrôle | Cible (maquettes) | Fichiers concernés |
|---|---|---|
| Bouton | 4 variantes : `primary` (accent plein), `ghost` (contour `borderStrong`, fond `bgSurface`), `subtle` (fond `bgSubtle`, sans contour, 22 px), destructif (texte `mute`, fond teinté). Hauteurs 32 / 26 / 22 px. | `ActionButton`, `ConfirmButton`, les 9 `Button` tels quels |
| Contrôle segmenté | Cadre `bgInset` + contour, segment actif `accentFaint` avec texte `accent`, 30 px | onglets d'espace, bascules Couloirs/Graphe, Courbe/Avant-après |
| Interrupteur | 40 × 22 px, actif `accent`, état écrit à côté (« Active », « Désactivée ») | `Toggle` (bascules booléennes ; les cas « Coupure grave » de l'audit V-19) |
| Champ de valeur | Fond `bgInset`, contour `borderStrong`, texte mono aligné à droite, unité incluse | champs de réglage, gain et crête des tranches |
| Badge teinté | Fond = couleur de catégorie teintée, texte = couleur pleine, mono 9–10 px, rayon `radiusTag` | « SC », « VST3 », « 2 ch », états « Active » / « Contournée » |
| Étiquette de section | Capitales espacées (+8 %), 11 px, `textMuted`, suivies d'une phrase d'aide en casse normale | titres de groupe des pages d'étape |
| Bulle d'aide | Pastille flottante en bas du canevas, touches dans un cadre `kbd` | Couloirs, Graphe |
| Dialogue | Gabarit unique (audit M-8), boutons français | les 3 `Dialog` ; aucun `Dialog.Cancel` ni `Dialog.Ok` sans libellé français (audit G-06) |

Chaque contrôle garde un focus clavier visible et un `Accessible.name`. **⚙ nécessite du code** pour les surcharges du style Qt Quick Controls (`CheckBox`, `Switch`, `Slider`, `Dialog`, `DialogButtonBox`).

**Sortie.** Une planche de contrôles (capture d'un écran de test ou d'une page Diagnostic) comparée à `maquettes/03-page-etape.png`.

## Lot 4 · Barre d'outils unique et barre d'état

Ce lot **amende l'étape B** de `refonte-graphique-agent.md`.

- **Une seule barre, 52 px**, fond `bgPanel`, filet bas `borderHairline`. De gauche à droite :
  1. la marque ;
  2. le sélecteur d'espace ;
  3. les onglets, en contrôle segmenté ;
  4. un espace flexible ;
  5. l'action principale de l'écran (« + Ajouter une source » en Mixage, « + Ajouter un traitement » dans Couloirs) ;
  6. PANIC ;
  7. Tout réinitialiser ;
  8. réglages.

  Les pastilles Qt / API / scsynth **quittent la barre** pour la barre d'état (audit G-01).
- **Barre d'état, 32 px**, fond `bgPanel`, filet haut, texte mono 11 px `textMuted`. Elle porte :
  - les compteurs de l'écran ;
  - la légende des couleurs utilisées ;
  - la charge CPU (si elle est publiée ; sinon rien) ;
  - des pastilles d'état réel : « scsynth 48 kHz · bloc 64 », « TimoxVasio · entrées actives ».
- La décision « commandes moteur vers Diagnostic » de l'étape B reste **à confirmer par l'utilisateur**.

**Sortie.** Test QML : à 1280 et à 1440 px, PANIC, l'action principale et l'arrêt de prise sont visibles et activables au clavier dans tous les espaces.

## Lot 5 · Mises en page des écrans

Ce lot amende les étapes C et D de `refonte-graphique-agent.md` et suit les maquettes cibles. Un écran par branche.

1. **Mixage** (`maquettes/01-mixage.png`, audit V-01 à V-06) :
   - tranches en cartes, de largeur fluide (150 à 200 px) ;
   - en-tête avec pastille de catégorie, nom et badge de canaux ;
   - méta-ligne mono avec les entrées ;
   - mini-chaîne libellée (vert = active, ambre = contournée, violet = VST3 ; un clic ouvre l'étape) ;
   - fader et mètres ;
   - champs gain et crête ;
   - curseurs Pano et Cue ;
   - pied avec Coupure, Solo et Chaîne ;
   - sorties Master et Cue dans un panneau séparé, **paire de sortie en lecture seule** avec un cadenas (audit V-05 : vérifie d'abord si le choix pilote une route TimoxVasio).
2. **Couloirs** (`maquettes/02-couloirs.png`, audit V-08 à V-12) :
   - canevas `bgCanvas` avec grille pointillée (pas de 24 px) ;
   - cartes d'étape : en-tête (pastille, nom, badge SC ou VST3), corps mono (2 réglages clés), pied **Active / Contourner / Fiche** ;
   - étape contournée : carte atténuée et fil `bypass` en tirets ;
   - aucun nom de SynthDef à l'écran : il passe dans l'infobulle et dans la fiche (audit G-05).
3. **Page d'étape** (`maquettes/03-page-etape.png`, audit V-17 à V-22) :
   - deux colonnes : courbe à gauche, réglages à droite sur 480 px ;
   - en-tête : grande pastille, titre, contexte mono (« vlc · étape 6 sur 11 »), **un seul interrupteur** ;
   - onglets Réglages, Fiche DSP et Variantes ;
   - filtre des réglages, compteur, « Tout réinitialiser » ;
   - groupes en étiquettes de section ;
   - lignes de réglage : libellé, champ mono, bouton rétablir, puis curseur avec ses bornes en mono ;
   - **gains en dB, jamais un facteur linéaire** (audit G-04, **⚙ nécessite du code**).

**Sortie.** Pour chaque écran : captures avant/après à 1280 × 800 et 1440 × 900, comparées à la maquette, avec les écarts justifiés.

## Lot 6 · Listes à deux niveaux

Catalogue VST3, Presets et Routage en lecture seule (audit V-25, maquette M-4). Chaque ligne a :
- un titre et un badge ;
- une méta-ligne mono (« 2 entrées · 2 sorties · 9 réglages ») ;
- l'action à droite.

---

## Ce que tu ne fais pas

- Aucune modification de `engine/`, des SynthDefs, des valeurs par défaut, des mesures ni du routage audio.
- Aucune donnée inventée : un emplacement sans donnée de l'API reste vide (« — ») et figure dans le rapport.
- Aucune copie du code de ZestBay. Seuls les principes sont repris, décrits dans `direction-graphique.md`.
- Ne pousse pas et ne fusionne pas. Une branche par lot (`refonte/cible-lot-N-…`) ; l'utilisateur relit.

## Rapport attendu à chaque lot

1. Le résultat de l'Étape 0 (premier lot) ou les écarts constatés depuis.
2. La liste des fichiers modifiés et des rôles fusionnés.
3. Les constats d'audit traités, confirmés ou infirmés.
4. Les captures avant/après.
5. Les tests au vert : `tst_notheme`, `tst_contrast`, `ctest`, `npm test`.
6. Les points qui demandent du code non prévu ici, décrits sans les trancher.
7. Les décisions à demander à l'utilisateur.

## Décisions encore ouvertes (à demander, pas à trancher)

- Commandes moteur (Démarrer, Arrêter, Redémarrer) déplacées vers Diagnostic : à confirmer (étape B d'origine).
- Paire de sortie Master/Cue : lecture seule si elle relève du routage TimoxVasio (audit V-05).
- Mode clair : la direction est définie en sombre. Un thème clair n'est pas demandé.
- Marque (logo SCMix) : la question de `refonte-graphique-agent.md` reste ouverte.

**Décision tranchée** (ne plus la demander) : la police. IBM Plex Sans et Mono sont embarquées, ce qui répond à la question « Police » de `refonte-graphique-agent.md`.
