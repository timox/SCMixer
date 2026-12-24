# Système de design SCMixer · référence d'utilisation

Ce document fixe le cadre graphique et ergonomique de l'interface Qt de SCMixer. Il sert de référence commune aux personnes et aux agents qui conçoivent, codent ou relisent un écran. En cas de doute sur une couleur, une taille, un composant ou un comportement, c'est ici qu'on tranche ; ce qui n'y figure pas se décide puis s'ajoute ici.

| Source | Contenu |
|---|---|
| Design system « SCMixer » (artefact Claude) | tokens, composants avec aperçu, quatre maquettes, sections *Propositions*, *Adhérence code ↔ GUI*, *Graphe audio* |
| `desktop/design/tokens.json` | les tokens, source unique une fois le lot 1 de la restructuration fait |
| `desktop/qml/theme/Theme.qml` | le thème généré depuis `tokens.json` ; **ne jamais l'éditer à la main** |
| `restructuration-gui-agent.md`, `restructuration-graphe-audio-agent.md` | la restructuration qui met le code en état d'appliquer ce cadre |
| `refonte-graphique-agent.md` | la mise en œuvre des maquettes |
| `AGENTS.md`, `desktop/README.md` | les règles du dépôt ; elles priment sur ce document |

> **Deux états coexistent pendant la transition.** Tant que la restructuration n'est pas fusionnée, le code lit `Theme.js` avec les noms historiques (`Theme.bg`, `Theme.dim`…). Après le lot 1, il lit le singleton `Theme` avec les **rôles** décrits ici. Écris du code neuf avec les rôles dès qu'ils existent ; la table « Rôles » donne la correspondance.

---

## 1 · Principes

1. **L'écran montre l'état confirmé.** Aucun contrôle n'affiche une valeur que l'API n'a pas confirmée. Pendant une saisie : `accent`. Refus ou erreur : `stateDanger` / `stateDangerText`. Jamais d'état optimiste.
2. **Un accent, un seul rôle.** `accent` dit « actif, sélectionné, focalisé » : onglet courant, arc de knob, étage ouvert, focus. Il n'est jamais une couleur de signal ni de statut.
3. **Les couleurs de signal parlent du son.** `stateOk` / `stateWarn` / `stateDanger` pour niveaux et états ; `bandLow` / `bandMid` / `bandHigh` pour les bandes ; `dynamics` pour les courbes de compression ; `dspHighlight` pour le lien réglage ↔ code DSP. On n'en détourne aucune pour décorer.
4. **La couleur ne porte jamais seule une information.** Un état se lit aussi par une forme (voyant plein / creux), un style de trait (plein / pointillé), un glyphe ou un mot.
5. **Rien n'est écrit en dur.** Couleur, taille, rayon, espacement, police : tout passe par le thème. Plages, pas, bornes et défauts viennent de `GET /api/parameters`. Un besoin nouveau devient un token, pas un littéral.
6. **Naviguer ne modifie rien.** Sélectionner, replier, zoomer, changer de niveau de détail : états d'interface locaux, aucune requête de modification. Toute mutation est un geste explicite et nommé, confirmé avant envoi quand elle touche au traitement (déplacer un bloc du graphe audio en est une).
7. **Le traitement du son n'est pas l'affaire de l'interface.** L'interface affiche ce que le moteur publie ; elle n'invente ni mesure, ni champ, ni comportement audio. Une donnée absente laisse un emplacement vide et se signale.

## 2 · Couleurs

### 2.1 Rôles

Utilise les rôles dans le code. La colonne « Aujourd'hui » donne la valeur actuelle (direction Ardoise) ; « Cible » donne la valeur après l'étape A de la refonte quand elle change.

| Rôle | Nom historique | Aujourd'hui | Cible | Emploi |
|---|---|---|---|---|
| `surfaceDeep`* | `meterBg` | `#0f1114` | — | fond des vumètres, graphes, cartes de routage |
| `surfaceBase` | `bg` | `#171e25` | — | fenêtre, barre commune, intérieur des cartes de bande |
| `surfacePanel` | `panel` | `#212b35` | — | panneaux, blocs inactifs |
| `surfaceRaised` | `panel2` | `#303e4b` | — | élément sélectionné ou enfoncé, poignée, infobulle |
| `surfaceSource`* | `sourceStrip` | `#26333e` | — | tranche source |
| `surfaceOutput`* | `outputStrip` | `#293741` | — | tranches Master et Cue |
| `line` | `line` | `#43525f` | — | filets et séparateurs **uniquement** |
| `controlBorder` | (`line`) | `#43525f` | `#7a8c9b` | contour de bouton, toggle, champ, piste, rail de graphe |
| `focusRing` | (`accent`) | `#99c3cb` | — | anneau de focus clavier, 2 px |
| `selection` | (`accent`) | `#99c3cb` | — | cadre de sélection |
| `accent` | `accent` | `#99c3cb` | — | onglet actif (fond), arc actif, saisie en cours |
| `onAccent` | littéral | `#101215` | — | texte sur `accent`, sur un toggle coché, sur un bouton plein |
| `textPrimary` | `text` | `#d3dee6` | — | texte courant, valeurs |
| `textSecondary` | `dim` | `#a4b2be` | — | légendes, métadonnées, statuts |
| `textTitle` | `title` | `#c3d0db` | — | titres de panneau et de carte |
| `stateOk` | `ok` | `#6cc08b` | — | actif, connecté, son détecté |
| `stateWarn` | `warn` | `#e0b354` | — | attente, écart modèle demandé / chargé, crête haute |
| `stateDanger` | `mute` | `#d9645a` | — | coupure, panne, crête > −1 dB (fond, trait, voyant) |
| `stateDangerText` | — | — | `#e8766b` | **texte** d'alerte (saisie invalide, erreur, « REC ») |
| `recActive` | — | — | alias `stateDanger` | prise en cours |
| `dangerBg` | littéral | `#3a1f1f` | — | bandeau d'erreur, carte de prise en cours |
| `cautionBg` | littéral | `#33301f` | — | bandeau d'attente |
| `signalPost` | — | — | alias `accent` | tracé principal d'un graphe, trait plein |
| `signalPre` | — | — | alias `textSecondary` | tracé secondaire, **toujours en pointillé** |

\* Rôles absents de la liste du lot 1 de la restructuration : les ajouter comme alias des noms historiques à la prochaine génération du thème. `stateDangerText` arrive à l'étape A de la refonte.

### 2.2 Couleurs de domaine

| Groupe | Tokens | Emploi |
|---|---|---|
| Bandes | `bandLow` `#d9845a`, `bandMid` `#6cc08b`, `bandHigh` `#5aa9e6` | courbes, poignées et en-têtes de bande ; doubler par le libellé (G / M / A) |
| Dynamique | `dynamics` (alias `stateWarn`) | courbes de transfert |
| Lien DSP | `dspHighlight` `#ffc46b`, `dspHighlightBg` `#392e20` | anneau du knob survolé, ligne de code surlignée |
| Vumètre | `meterLow` `#2f7a4c` → `stateOk` → `stateWarn` (→ `stateDanger` au-dessus de −3 dB) | dégradé de la barre RMS |
| Familles de panneaux | `familyMixage`, `familyTraitements`, `familyMesures`, `familySession`, `familyDiagnostic` | repère au-dessus du titre d'un panneau flottant ; jamais en fond |
| Code | `codeComment`, `codeString`, `codeNumber`, `codeIdent` | coloration SuperCollider, fiche DSP |
| Graphe audio | `node{Source,Output,Synth,Vst,Merge,Group,Bus}` + `…Bg` + `…Line` | pastilles `GraphBadge` ; le glyphe porte le type, la couleur l'accompagne |
| Aperçu | `preview` `#ffffff` | courbe fantôme pendant un glissement, rien d'autre |
| Marque | `brandNavy`, `brandNavy2`, `brandBlue` | icône et lockup uniquement ; **jamais dans l'interface** (décision d'alignement en attente) |

### 2.3 Contraste (minimums vérifiés par `tst_contrast`)

| Élément | Minimum | Exemple de couple |
|---|---|---|
| Texte courant et valeurs | 4,5:1 | `textPrimary` / `surfacePanel` 10,5:1 ; `textSecondary` / `surfaceRaised` 5,1:1 |
| Texte ≥ 24 px ou gras ≥ 19 px | 3:1 | |
| Contour d'un contrôle, piste, focus, icône | 3:1 | `controlBorder` cible / `surfacePanel` 4,1:1 |
| Texte d'alerte | 4,5:1 | `stateDangerText` / `surfacePanel` 4,95:1 (pas `stateDanger` : 4,05:1) |

Interdits : texte de statut rendu par opacité (65 % de `textSecondary` tombe à 4,06:1) ; `line` comme contour de contrôle (1,79:1) ; champ de saisie sur le fond blanc du style Basic.

## 3 · Typographie

Segoe UI pour l'interface, Consolas pour le code et les valeurs qui changent en continu. (Embarquer une police est une décision en attente.)

| Rôle | Taille / graisse | Emploi |
|---|---|---|
| `fontPanelTitle` | 17 px, DemiBold | titre de panneau, en `textTitle` |
| `fontTitle` | 15 px, gras | titre de cible (« Source mono — src-1 · canal 1 »), en-tête d'inspecteur |
| `fontTab` | 14 px | onglets d'espace, nom de tranche (gras) |
| `fontNormal` | 13 px | texte courant, valeur de knob, nom d'étage |
| `fontSmall` | 12 px | légendes, statuts, boutons, métadonnées |
| `fontCaption` | 11 px | titres de section en capitales espacées de 0,08 em, unités, graduations secondaires |
| `fontGraph` | 10 px | graduations de graphe seulement |
| `fontMono` | Consolas 11–15 px | code, journal, valeurs vivantes (dB, crête, RMS, durée), noms de SynthDef |

Règles : **aucun texte sous 10 px**, aucun texte de carte ou de liste sous 11 px ; un zoom change le niveau de détail, jamais la taille du texte. Une légende qui ne tient pas s'élide (avec infobulle) ou passe sur deux lignes ; on ne réduit pas la police pour la faire tenir.

## 4 · Espacement, rayons, tailles

| Espacement | Valeur | Emploi |
|---|---|---|
| `space-1` | 2 px | légende ↔ valeur sous un knob |
| `space-2` | 4 px | boutons d'une même barre, puces d'une chaîne |
| `space-3` | 6 px | marge interne d'un bloc, écart entre étapes Master |
| `space-4` | 8 px | **pas par défaut** : écart entre tranches, padding de section |
| `space-5` | 10 px | marges de panneau, écart entre panneaux |
| `space-6` | 12 px | écart entre groupes de réglages |
| `space-7` | 16 px | séparation de zones, en-tête de barre commune |

| Rayon | Valeur | Emploi |
|---|---|---|
| `radiusXs` | 2 px | vumètre, piste |
| `radiusSm` | 3 px | bouton, toggle, champ, poignée, bouton de section |
| `radiusMd` | 4 px | onglet actif, ligne d'arbre |
| `radiusLg` | 5 px | panneau, carte, bloc de chaîne, puce de graphe |
| `radiusXl` | 6 px | tranche de console, carte de bande, carte d'étape Master, prise |
| pilule | moitié de la hauteur | pastilles d'état, interrupteurs |

| Taille | Valeur | Emploi |
|---|---|---|
| `cellWidth` / `dialSize` | 108 / 52 px | knob ; dense : 96 / 44 |
| `controlHeight` | 24 px | bouton d'action ; toggle 22 ; bouton de section 28 ; bouton principal 32 |
| `chainBlockHeight` | 54 px (66 en grille) | bloc d'étage |
| `meterWidth` | 8 px | vumètre (6 px en mini-vumètre de liste) |
| Barre commune | 42 px | |
| Tranche source / sortie | 150 / 190 px | console |
| Volet DSP, inspecteur | 300 / 290 px | Traitements, Graphe audio |
| Colonne étroite | 355 px | toute vue doit rester utilisable à cette largeur |

Formats de référence : 1280 × 800 et 1440 × 900 ; 355 px pour une colonne détachée.

## 5 · Structure de l'application

- **Espaces par activité** : Mixage, Traitements, Dictionnaire DSP, Mesures, Session, Diagnostic, Effets VST3, plus les espaces personnels. Le Dictionnaire DSP est une référence de lecture (fiche DSP de chaque étage) ; le Diagnostic ne garde que *Moteur et journal* et *API*. Onglet actif : fond `accent`, texte `surfaceBase`.
- **Barre commune** (tous les espaces, toutes les fenêtres détachées), de gauche à droite : onglets · contexte (« Source **Voix** › **Égaliseur** ») · trois pastilles d'état (Qt, API, scsynth) · état de prise pendant un enregistrement · **PANIC** isolé à droite. Les commandes Démarrer / Arrêter / Redémarrer vivent dans Diagnostic (décision à confirmer).
- **Panneaux** (`Panel`) : fond `surfacePanel`, contour `line`, rayon `radiusLg`, en-tête repliable, titre `fontPanelTitle`, détachables en fenêtre satellite sans perdre leur état.
- **Hiérarchie** : un titre par niveau, pas plus. Un écran n'empile pas « panneau › vue › sous-vue › zone » en quatre titres : le contexte va dans la barre commune, les modes dans un sélecteur segmenté.
- **Bandeaux** : erreur en `dangerBg`, attente en `cautionBg`, sous la barre commune.

## 6 · Composants

| Composant | Quand l'employer | Règles clés |
|---|---|---|
| `Knob` | réglage continu publié par le catalogue | arc 270° (`controlBorder` / `accent`) ; valeur éditable (Entrée valide, Échap annule, hors bornes en `stateDangerText`) ; anneau `dspHighlight` au survol d'un argument DSP |
| `Fader` + `Meter` sur une `ScaleAxis` | volume d'une tranche | **même graduation en dB** pour les deux (0, −6, −12, −24, −48, −∞ ; 0 en haut, le volume est borné à 1) ; valeur en dB en `fontMono`, éditable |
| `Meter` / `MeterModel` | toute mesure crête / RMS | dégradé du vumètre, trait de crête 2 px ; jamais de niveau inventé pour un point non mesuré |
| `Toggle` | booléen (coupure, solo de bande, contournement) | 22 px, coché en `accent` (ou `stateDanger` pour une coupure) avec texte `onAccent` |
| `ActionButton` | action secondaire | 24 px, contour `controlBorder` ; action destructive : `ConfirmButton` qui dit sa portée |
| Bouton principal | l'action attendue d'une carte (« Arrêter la prise ») | 32 px, plein, texte `onAccent` gras ; un seul par zone |
| PANIC | arrêt d'urgence | contour 2 px `stateDanger`, texte `stateDangerText` gras espacé, isolé, raccourci clavier |
| Sélecteur segmenté | modes exclusifs (« Réglages \| Graphe audio », niveau de détail) | contour `controlBorder`, segment actif `surfaceRaised` en gras |
| `SectionButton` | groupe repliable de réglages | « Réglages avancés · 17 » : le libellé dit le nombre |
| `ChainStage` | étage d'une chaîne | voyant plein / creux, statut en clair, écart de modèle écrit (« RHPF ≠ BHiPass ») en `stateWarn`, interrupteur de contournement si `bypassable` |
| Carte de chaîne | résumé d'une chaîne dans une tranche | une pastille par étage dans l'ordre du moteur ; pleine = actif, creuse = inactif, `stateWarn` = écart de modèle ; clic → l'étage dans Traitements |
| Pastille d'état | état d'un service | pilule 24 px, voyant 8 px, libellé court ; la phrase complète en infobulle |
| `GraphBadge` | type d'un nœud du graphe | type lu dans l'indice `kind`, repli générique ; glyphe + couleur `node*` ; ajouter un type = ajouter des tokens, sans toucher au rendu |
| `CodeView` | code SuperCollider, formule d'une variante, exemple d'aide | `fontMono` 11,5–12 ; numéros de ligne ; **jamais de retour à la ligne** (défilement horizontal) ; coloration `codeComment` / `codeString` / `codeNumber` / `codeIdent` ; plage de lignes mise en valeur en `selectionZone3` + filet `accent` ; « Copier » |
| `MonoLine` | ligne de journal | colonnes heure (96 px, `textSecondary`) · pastille de source · message `fontMono` 12 ; coupure **aux mots** seulement, espaces de tête conservés ; couleur réservée au service (`accent`) et aux erreurs (`stateDangerText`) |
| Fiche DSP (`DspSheetView`) | détail d'un étage | intégrée au Dictionnaire DSP, détachable ; onglets soulignés dans cet ordre : Réglages et fonctions · Code · Variantes · Notes · Aide · Graphe (toujours le dernier) ; un onglet sans données affiche un état vide qui dit pourquoi, jamais une liste vide |
| Groupe d'incidents | liste d'échecs répétitifs (incidents VST3…) | regroupement par cause publiée par le moteur, puis par dossier ; compteur et action groupée (« Exclure les 58… ») ; détail technique replié ; avertissement sur le voyant, pas sur le texte |
| `RecordStatus` | prise en cours | voyant `recActive`, « REC », durée `fontMono`, bouton Arrêter ; présent dans la barre commune et dans Session |

Créer un composant commun dès qu'un motif sert **deux fois**, pas avant. Un composant lit des rôles, émet des intentions (`moved`, `toggled`, `bypassToggled`) et n'appelle jamais l'API lui-même.

## 7 · Graphes et visualisations

- Fond `surfaceDeep`, quadrillage `line`, graduations `fontGraph` `textSecondary`, 0 dB en trait plus épais.
- **Échelle** : une réponse en fréquence s'affiche par défaut à **échelle ajustée** à la courbe confirmée (haut et bas toujours libellés), avec des échelles fixes au choix ; une valeur hors cadre est signalée au bord. Une courbe neutre réduit le graphe et le dit en clair (« Chaîne neutre… »).
- **Un graphe de mesure ne se replie jamais à vide** : arrêté, il garde sa place et affiche ce qui manque et le bouton qui le lance (« Démarrer l'analyse », « Afficher l'onde »).
- **Repères chiffrés** aux points remarquables (coupure à −3 dB, sommets) en `fontMono` 11, plutôt qu'une lecture à l'œil.
- Plusieurs tracés : distingués par **le style de trait** autant que par la couleur (somme en trait plein 2,5 px `textPrimary`, bandes en pointillé dans leur couleur ; avant / après en `signalPre` pointillé / `signalPost` plein).
- Poignées : disque de 9 px de rayon dans la couleur de la bande, lettre en `onAccent`.
- **Graphe audio : le rendu ne sait rien de SCMixer.** La structure (groupes, ordre d'exécution, nœuds, bus, sommes) est imposée par SuperCollider ; l'interface la représente sans en figer quoi que ce soit. Le dessin se déduit des bus lus et écrits : bus suivi par des nœuds successifs d'un groupe = rail horizontal ; bus à plusieurs écrivains = rail vertical relié par des traits orthogonaux, un point par connexion ; bus privé relu plus loin = dérivation ; écriture sur une sortie du serveur = puce terminale ; cycle = retour pointillé marqué.
- Aucun nom d'étape, de type, de sortie ou de SynthDef dans le code du graphe ; aucun nombre fixe de colonnes, rangées ou rails ; dimensions en tokens. Les indices publiés par le moteur (`kind`, `alignKey`, `instrumented`, libellés, liens) améliorent la lecture mais restent facultatifs : sans eux, le graphe reste juste.
- Activité : son détecté = trait plein 3 px `stateOk` ; silence mesuré = trait plein 2 px `controlBorder` ; non mesuré = pointillé. Niveaux de détail *Groupes · Nœuds · Détail* ; le texte ne rétrécit jamais. Légende générée à partir de ce qui est affiché.
- **Vue Couloirs** : vocabulaire (couloir, étape, répartiteur, bande, sous-couloir, somme, sélecteur A/B, destination), limites (6 bandes, LR4, 2 niveaux, somme obligatoire, pas de cycle), états de carte et couleurs de bande figés dans la section **Couloirs** du design system (`couloirs.md`), qui fait foi.
- **Graphe d'une SynthDef (onglet Graphe de la fiche DSP)** : convention de l'écosystème SC (hsc3-dot, scalacollider-dot). UGen = case à compartiments (ports d'entrée nommés en haut, `index_nom` et taux au milieu, sorties en bas) ; contrôle = trapèze « nom : défaut » ; constante écrite dans le port, sans nœud ; sens de haut en bas dans l'ordre d'exécution ; taux lu à la couleur **et** au trait (`ar` plein `controlBorder`, `kr` tirets `nodeSynth`, `ir` pointillés, `dr` tirets longs `stateWarn`). Données lues par le moteur dans la SynthDef compilée, jamais reconstruites depuis le code ; UGens de l'étage dans une zone `selectionZone2`, le reste estompé.
- **Déplacer un bloc modifie le traitement SuperCollider** (ordre d'exécution, groupe). La carte n'a donc aucune position manuelle : elle projette la topologie confirmée. Le geste suit le cycle cibles permises (données par le moteur) → aperçu des conséquences (données par le moteur) → confirmation → état « Déplacement demandé » → topologie recalculée, avec annulation par le mouvement inverse. Détail : `deplacement-blocs-agent.md`.

## 8 · États et retours

| Situation | Rendu |
|---|---|
| Saisie en cours | valeur ou poignée en `accent` |
| Valeur refusée par l'API | valeur précédente rétablie, message court en `stateDangerText` près du contrôle |
| Écart demandé / chargé | `stateWarn`, écrit en clair, infobulle explicative |
| Donnée absente ou non mesurée | emplacement vide ou « — », style « non mesuré » ; jamais une valeur par défaut affichée comme réelle |
| Moteur arrêté, déconnecté, relevé ancien | dit en toutes lettres, avec l'heure du dernier relevé |
| Action longue (ouverture d'un plug-in) | état intermédiaire nommé (« Ouverture demandée ») jusqu'à la confirmation |
| Désactivé | 50 % d'opacité sur le contrôle entier, jamais sur un texte de statut |

- **Texte technique** (message brut, commande, chemin, JSON) : jamais en vue principale ni en rouge ; replié sous « Détail » ou « JSON brut », en `fontMono` `textSecondary`. Le QML ne lit pas le texte d'un message pour en tirer une cause : le moteur publie une clé et un libellé.
- **Bouton indisponible** : bordure pointillée `controlBorder`, texte `textSecondary`, et la raison écrite à côté.

## 9 · Interaction et accessibilité

- Tout élément interactif : focus clavier visible (`focusRing` 2 px) et `Accessible.name`.
- Clavier : Tab dans un ordre logique ; flèches pour passer d'un étage, d'une bande ou d'un nœud au voisin ; Entrée pour ouvrir ; Échap pour annuler une saisie ou fermer un volet.
- Raccourcis globaux : Panic et arrêt de prise, valables dans toutes les fenêtres.
- Une seule action principale par zone ; une action destructive se confirme et dit ce qu'elle touche.
- À 355 px : les commandes d'urgence et d'arrêt restent sur la première ligne, le reste passe dessous ou en liste.

## 10 · Textes

- Français, phrases courtes, vocabulaire de studio : « Coupure », « Contournement », « Envoi Cue », « Copier Master → Cue ».
- Boutons : verbe à l'infinitif (« Arrêter la prise », « Réinitialiser la source »).
- Valeurs : unité toujours affichée, point décimal quelle que soit la langue du système (décision du 24 décembre 2026) (« −3.2 dB », « 1.00 kHz »), signe moins typographique.
- Identifiants techniques (`mx_eq_8`, numéros de nœud et de bus) : en `fontMono`, au niveau *Détail* ou dans l'inspecteur, jamais comme titre.
- Le nom de l'application est **SCMixer**.

## 11 · Faire évoluer le système

1. **Un besoin nouveau** (couleur, taille, rôle) : l'ajouter à `desktop/design/tokens.json` avec une note d'usage, régénérer le thème (`node desktop/tools/gen-theme.mjs`), mettre à jour le design system et ce document.
2. **Un composant nouveau** : vérifier qu'il sert deux fois, l'écrire avec des rôles et des intentions, ajouter son aperçu et ses consignes au design system, l'inscrire au tableau du § 6.
3. **Une exception** (un écran qui ne peut pas suivre une règle) : la noter dans la PR avec la raison et la règle concernée ; si elle se répète, c'est la règle qui change, ici.
4. **Un changement de valeur** : il se fait sur le rôle, jamais composant par composant.

## 12 · Liste de contrôle d'une modification d'interface

- [ ] Aucune couleur, taille, rayon, police ni plage écrits en dur (`tst_notheme`, `tst_noranges` au vert).
- [ ] Les composants lisent des rôles, pas des teintes.
- [ ] Contrastes : texte ≥ 4,5:1, contours ≥ 3:1 (`tst_contrast` au vert).
- [ ] Aucune information portée par la couleur seule.
- [ ] L'affichage suit l'état confirmé ; refus et données absentes sont visibles.
- [ ] Aucune requête de modification pour un geste de navigation.
- [ ] Focus visible, nom accessible, utilisable au clavier.
- [ ] Rendu vérifié à 1280 × 800, 1440 × 900 et 355 px (`--capture`).
- [ ] Aucun changement du traitement du son.
- [ ] Design system et ce document mis à jour si un token, un composant ou une règle a changé.

## Décisions en attente

| Sujet | Question |
|---|---|
| Marque | Aligner le logo (bleu sur navy, « SCMix ») sur Ardoise et sur le nom SCMixer ? |
| Police | Embarquer une police dans le dépôt plutôt que Segoe UI / Consolas système ? |
| Commandes moteur | Déplacer Démarrer / Arrêter / Redémarrer vers Diagnostic ? |
| Graphe audio | Arbre SuperCollider ouvert ou fermé par défaut ? Déplacement des blocs : mouvements permis, conséquences, bascule audio, enregistrement dans la session (côté moteur) ? |
## Dimensions utilisées dans Qt

Le thème de `desktop/design/tokens.json` porte les largeurs de tranche (`sourceStripWidth`, 150 px, et `outputStripWidth`, 190 px), la largeur minimale d’une carte (`chainStageWidthMin`, 88 px) et sa hauteur compacte (`chainStageHeight`, 66 px). Les vignettes mesurent 40 × 16 px. Le graphe d’égaliseur a une hauteur préférée de 340 px et ses poignées un diamètre de 18 px. Les tranches, les potentiomètres et les cartes d’étage suivent la même propriété `Theme.density`.
