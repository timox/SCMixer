# Audit graphique et code — SCMixer 0.1.43.3

> **Référence de conception de décembre 2026.** Les constats et résultats de tests concernent la révision examinée. Pour utiliser la version publiée, consultez le [guide de démarrage](../../guide-demarrage.md).

**Date :** 8 décembre 2026
**Captures auditées :** `d90ef42:docs/design/captures-2026-12-07/` (branche `design/captures-2026-12-07`, commit `ecf0bc9`, 54 captures 1800×1075)
**Code audité :** `desktop/qml` de la branche `refonte/diagnostic-dictionnaire` (5 décembre 2026, 112 fichiers QML). `main` (`6576f81`) porte une version antérieure de l'interface (`Theme.js`, 54 fichiers QML) : le code de la version capturée 0.1.43.3 n'y est pas encore fusionné.
**Destinataire :** agent chargé des corrections. Ce document propose des maquettes : il ne contient **aucun code**.

---

## 0. À lire avant toute action

### 0.1 Règles à respecter

1. **Aucun style en dur.** Toute couleur, taille de texte, marge ou rayon passe par un rôle du `Theme` (règle R1 de `assets/design-system/design-system/architecture.md`). Si un rôle manque, on l'ajoute d'abord dans `tokens.json`, puis on régénère le `Theme`.
2. **Le routage appartient à TimoxVasio.** Dans SCMixer, il reste en lecture seule. Aucune correction ne doit ajouter d'édition de route.
3. **Chaque réglage affiché donne accès à sa fiche DSP.**
4. **L'affichage reflète l'état réel du moteur.** Rien n'est simulé. Un état inconnu s'affiche comme inconnu (« — »), jamais comme une valeur par défaut.
5. Les maquettes de ce document servent de **cible visuelle**. On ne réécrit pas le code au-delà de ce qu'exige chaque correction.
6. Les éléments marqués **⚙ nécessite du code** demandent plus qu'un changement de style ou de libellé (logique, modèle, API…). Ils sont signalés sans solution de code.

### 0.2 Étape 0 — vérifier chaque constat (obligatoire)

Le code audité date du **5 décembre**. Les captures datent du **7 décembre**. Certaines vues capturées sont absentes de la branche auditée : la boîte « Destinations · vlc » (capture 54), la carte des entrées en grille (capture 50) et la vue Couloirs (captures 17 à 19). **Chaque constat doit donc être revérifié sur le code courant avant d'être corrigé.**

Pour chaque constat (identifiant `G-xx`, `V-xx` ou `C-xx`), l'agent :

1. relit la capture citée ;
2. retrouve dans le code courant le fichier responsable (`grep` sur le libellé visible) ;
3. confirme ou infirme le constat ;
4. remplit le tableau ci-dessous et le joint à sa PR.

| ID | Confirmé ? (oui / non / partiel) | Fichier(s) courant(s) | Remarque |
|---|---|---|---|
| G-01 | | | |
| … | | | |

Un constat **infirmé** n'est pas corrigé ; on le signale dans la PR. Un constat **partiel** est corrigé seulement sur la partie confirmée.

### 0.3 Priorités

- **P1** : erreur visible ou incohérence de modèle (l'utilisateur risque de se tromper).
- **P2** : lisibilité, place perdue, hiérarchie.
- **P3** : finition.

---

## 1. Synthèse

Le code QML est **propre côté thème**. Aucune taille de police n'est codée en dur hors du `Theme`, et seules trois couleurs littérales subsistent en dehors (détail en C-01). Le graphe audio et le Dictionnaire DSP sont les vues les plus abouties.

Les défauts principaux se trouvent dans **l'organisation de l'espace** et la **cohérence entre vues** :

- Beaucoup d'écrans laissent la moitié de la fenêtre vide (Console, Session, Routage, Limiteur, Mesures) alors que d'autres sont tronqués (Couloir, Graphe).
- La même chaîne de traitements est décrite différemment selon la vue : 11 étapes dans le Couloir, 7 dans la bande de l'Égaliseur.
- Les formats de valeurs varient d'un écran à l'autre : `0,0 dB` (virgule) dans la Console, `-1.00 dB` (point) dans les pages, et des gains linéaires sans unité (`1.00`).
- Des noms internes apparaissent à l'écran : `input`, `BLowPass`, `eq`, `mx_lpBLowPass_2`.
- Il reste des boutons en anglais (`Cancel`) et des boutons-icônes ambigus (⊟).

Le document compte 44 constats : 10 globaux, 27 par vue et 7 sur le code. 11 sont en P1. Huit maquettes sont proposées (section 5).

---

## 2. Constats globaux (toutes vues)

### G-01 · Doublon des voyants d'état · P2
**Captures 01, 15, 44, 45, 47.** Les pastilles `Qt · API · scsynth 48 kHz` de la barre supérieure répètent l'état moteur détaillé dans Diagnostic. Elles occupent une ligne entière (≈ 40 px) avec PANIC et Tout réinitialiser.
**Correction :** fusionner la barre d'onglets et la ligne d'état en **une seule barre de 40 px** : onglets à gauche, voyants compacts au centre-droit, puis PANIC et Tout réinitialiser à droite. Voir la maquette **M-1**.

### G-02 · Commande « + / Panneaux ▾ » quasi invisible · P2
**Toutes les captures.** Le menu Panneaux, en haut à droite, est en `textDim` et en petite taille. C'est pourtant lui qui donne accès aux espaces.
**Correction :** rôle `Theme` des boutons secondaires (bordure `controlBorder`), même hauteur que les onglets. Le libellé `+` devient « + Espace ». Maquette **M-1**.

### G-03 · Séparateur décimal incohérent · P1
**Captures 15 (« 0,0 dB »), 29 (« -1.00 dB »), 40, 43 (« -120,0 »).** Le code contient deux chemins de formatage :
- `theme/ValueFormat.js` utilise `Number.toFixed()`, ce qui donne **toujours un point** ;
- `MeasuredOutputs.qml` et `StageSpectrumProbe.qml` utilisent `toLocaleString(Qt.locale(), …)`, ce qui donne **une virgule** en français.

D'autres fichiers formatent eux-mêmes leurs valeurs (`ResponsePanel.qml`, `TransferGraph.qml`, `CompressorView.qml`, `BenchPanel.qml`, `CompactPage.qml`, `RecordBar.qml`).
**Correction :** une seule règle d'affichage, la **virgule décimale française** (application en français), appliquée partout.
**⚙ nécessite du code :** centraliser le formatage dans `ValueFormat.js` et y faire passer tous les affichages numériques.

### G-04 · Gains linéaires sans unité · P1
**Captures 29, 30, 32 (« Volume 1.00 », « Gain 1.00 »).** L'utilisateur ne sait pas s'il lit un facteur, un pourcentage ou des dB, alors que la Console affiche des dB.
**Correction :** tout gain affiché à l'utilisateur est exprimé **en dB** (0 dB pour un facteur de 1). Le facteur linéaire reste visible dans la fiche DSP uniquement.
**⚙ nécessite du code** (conversion à l'affichage et à la saisie).

### G-05 · Noms internes affichés · P1
**Captures 18, 19, 23, 54 (`input`, `BLowPass`, `eq`, `mx_lpBLowPass_2`, `instance e5979e8d`).** Ce sont des identifiants de SynthDef ou d'instance. Ils n'ont pas de sens pour l'utilisateur et alourdissent les cartes.
**Correction :** sur les cartes, la 2ᵉ ligne affiche **l'état** (Actif / Contournée / Non mesuré). L'identifiant technique passe dans l'infobulle et la fiche DSP, en police `mono` et en `textDim`.

### G-06 · Bouton en anglais « Cancel » · P1
**Capture 54.** `Dialog.Cancel` / `Dialog.Ok` / `Dialog.Yes` affichent les libellés de Qt, et aucun `QTranslator` n'est chargé dans `src/main.cpp`. Le code audité en contient 3 occurrences (`VstCatalogTab.qml` l. 328, `OngletsEspaces.qml` l. 208, plus la boîte Destinations du code courant).
**Correction :** libellés français explicites (« Annuler », « Appliquer », « Exclure »…).
**⚙ nécessite du code :** soit poser les libellés explicitement, soit charger la traduction Qt française.

### G-07 · Titres de panneaux trop hauts · P2
**Toutes les captures.** Chaque panneau perd environ 56 px pour son titre (flèche, titre en grand, icône ↗), et un espace vide le sépare du contenu.
**Correction :** titre de panneau **32 px**, rôle `Theme` `sectionTitle`, la flèche et l'icône ↗ sur la même ligne, contenu collé dessous (marge de 8 px via un token d'espacement).

### G-08 · Boutons-icônes ambigus · P2
**Captures 01, 15, 50 (⊟ sous chaque tranche ; ↻ et × dans la boîte source).** Ces boutons n'ont ni libellé ni infobulle visible.
**Correction :** chaque bouton-icône a une **infobulle** et un libellé accessible. Si la place le permet, on passe à un bouton texte (« Fiche », « Rétablir », « Retirer »).

### G-09 · Écrans à moitié vides · P2
**Captures 01, 15, 44, 48, 40, 42, 43.** Ces écrans n'occupent souvent qu'un tiers ou la moitié de la fenêtre.
**Correction :** voir les maquettes par vue (M-2, M-5, M-6). Règle générale : à 1440 px de large, aucune zone vide de plus de 30 % de la surface **quand du contenu est disponible**.

### G-10 · Boîtes de dialogue sans cadre cohérent · P2
**Captures 50, 53, 54.** Les trois boîtes ont des styles différents :
- 50 : titre en grand, boutons alignés à droite ;
- 53 : titre en petit, boutons pleine largeur ;
- 54 : cases à cocher géantes, bouton « Cancel » démesuré, grande zone vide.

**Correction :** un seul gabarit de dialogue. Maquette **M-8**.

---

## 3. Constats par vue

### Mixage · Console (captures 01, 15)

**V-01 · Place perdue, placeholder géant · P2.** Cinq tranches occupent la moitié de la largeur. La zone « Ajouter une source » occupe une tranche entière, et le reste de la console est vide.
→ Les tranches se répartissent la largeur disponible (min. 140 px, max. 200 px). « + Ajouter une source » devient un bouton dans l'en-tête de la console, à côté de « 5 source(s) ». Maquette **M-2**.

**V-02 · Rangée de 8 carrés cryptique · P1.** Sous le nom de chaque source, 8 carrés verts ou vides représentent les étapes de la chaîne, mais seules « Entrée » et « Mix » sont libellées.
→ On remplace les carrés par une **mini-chaîne libellée au survol**. Chaque segment porte l'initiale de son étape (E, PB, L, V, C, Ég, PH, Mix), et une couleur `ok` signale une étape active, `textDim` une étape contournée. Un clic ouvre l'étape dans Traitements. Maquette **M-2**.

**V-03 · Sous-titres tronqués · P2.** Exemples : « src-8 · 1–2 Entrées 1–2 ·… », « src-11 · 19–20 d1 · 21–2… ».
→ Le sous-titre affiche « Entrées 1–2 + 1 paire ». La liste complète des paires passe dans l'infobulle, et l'identifiant `src-n` passe en infobulle.

**V-04 · Libellés faibles · P3.** « pic – », « Cue · 0 % », « Centre ».
→ « Crête — dB », « Envoi Cue 0 % », « Panoramique centre ». Valeur inconnue = « — » (règle 4).

**V-05 · Sélecteurs de paire de sortie Master/Cue (« 1/2 », « 3/4 ») · P1 — à vérifier.** Ce sont des sélecteurs modifiables dans SCMixer. Si le choix de la paire de sortie relève du routage, il **viole la règle « routage = TimoxVasio »**.
→ Étape 0 : déterminer si ce choix pilote une route TimoxVasio. Si oui, le remplacer par un affichage en lecture seule (« Sorties 1–2 ») avec un lien « Modifier dans TimoxVasio ». **⚙ nécessite du code** si on le passe en lecture seule.

**V-06 · Mètres au repos noirs pleine hauteur · P3.** Les vu-mètres sans signal affichent des barres noires de 500 px, ce qui alourdit la console.
→ Fond du mètre en `meterBg` à 60 % d'opacité (rôle `Theme` dédié) et graduations conservées.

### Vue d'ensemble (capture 16)

**V-07 · État actif signalé seulement par la bordure verte · P2.** « Actif » est répété sur chaque carte.
→ Un badge d'état unique (pastille + mot) en haut à droite de la carte. La bordure reste neutre. Ne jamais coder l'état par la couleur seule.

### Traitements · Couloir (captures 17 à 19, 54)

**V-08 · Une seule source visible, 7 cartes sur 11 sans défilement · P2.** À 1440 px, la chaîne déborde. L'inspecteur de droite (≈ 360 px) est presque vide.
→ Vue Couloirs multi-lignes (déjà maquettée : **MaquetteCouloirs** dans le système de design, 6 bandes max). L'inspecteur se replie par défaut et s'ouvre au clic sur une carte.

**V-09 · Cartes à deux lignes dont une technique · P1.** Voir G-05.

**V-10 · Bibliothèque : liste plate de 263 VST3 mêlés aux étapes · P2.**
→ Deux groupes repliables, « Étapes SCMixer » et « Effets VST3 », avec recherche. Les VST3 sont regroupés par dossier, comme dans le Catalogue (capture 47). **⚙ nécessite du code** pour le regroupement.

**V-11 · Boîte « Destinations · vlc » mal composée · P1 (capture 54).**
- Les cases à cocher sont démesurées par rapport au texte.
- « dB » est placé avant le champ, sans unité ni curseur.
- Un ⊟ flotte sans libellé.
- « Appliquer les destinations » est grisé et éloigné de « Cancel », qui est en anglais et surdimensionné.
- Il y a une grande zone vide.

→ Maquette **M-7** : un tableau compact (Destination · Envoi · Niveau dB · Muet) et des boutons « Annuler / Appliquer » alignés à droite.

**V-12 · Pastilles de sortie « Master / Cue · Muet » sans hiérarchie · P3.** Elles ressemblent à des boutons rouges.
→ Ce sont des pastilles en lecture seule, de forme `bus` (règle GraphBadge), et l'état « Muet » est barré.

### Traitements · Graphe audio (captures 20, 23, 24)

**V-13 · Graphe serré entre l'arbre et l'inspecteur · P2.** Les deux panneaux latéraux fixes (≈ 280 px chacun) laissent environ 50 % de la largeur au graphe, qui est coupé à droite.
→ L'arbre et l'inspecteur sont **repliables**. Un bouton « Ajuster » (fit) est placé dans la barre d'outils, et le zoom sémantique s'applique déjà selon les règles du graphe.

**V-14 · Contrôles segmentés dessinés comme des boutons séparés · P3.**
→ Un contrôle segmenté unique, bordure commune, segment actif en `accent` / `onAccent`.

**V-15 · Nœuds inactifs trop peu contrastés · P2.** Le texte des nœuds grisés passe sous un contraste de 3:1.
→ Le nœud inactif garde un texte `textDim`, au moins à 4,5:1 sur `panel`. Seuls la bordure et le remplissage s'atténuent.

**V-16 · Infobulle de sélection qui recouvre le nœud · P3.**
→ L'infobulle se place au-dessus ou à droite du nœud, jamais dessus.

### Égaliseur, Multibande, Limiteur (captures 29, 30, 32, 40)

**V-17 · Modèle de chaîne incohérent entre vues · P1.** La bande d'étapes de l'Égaliseur montre 7 étapes : Passe-haut et Passe-bas sont fusionnés dans « Égaliseur », et le VST3 est absent. Le Couloir en montre 11.
→ **Une seule liste d'étapes**, issue du modèle moteur, affichée à l'identique partout. **⚙ nécessite du code** (même source de données pour les deux vues).

**V-18 · Double commande d'activation · P2.** Chaque étape a à la fois une pastille d'état et un interrupteur.
→ L'interrupteur seul, avec son état écrit (« Active / Contournée »).

**V-19 · « Coupure grave / Solo grave » ressemblent à des boutons d'action · P2.** Leur état est illisible.
→ Ce sont des bascules : un état visible (enfoncé, `accent`) et un libellé stable.

**V-20 · Panneaux Passe-haut / Passe-bas sous la ligne de flottaison · P2.**
→ Disposition en deux colonnes : courbe à gauche (60 %), réglages à droite (40 %). La fiche DSP passe dans un onglet du panneau de réglages. Maquette **M-5**.

**V-21 · Limiteur : courbe de transfert géante, réglages minuscules · P2 (capture 40).**
→ Courbe limitée à 360 × 360 px. Les réglages en grand (seuil, plafond, relâchement) sont accompagnés du mètre de réduction de gain. Même gabarit que **M-5**.

**V-22 · Bande verticale vide sans libellé à droite (capture 29) · P3.**
→ Si c'est un mètre de sortie de l'étape, lui donner un titre (« Sortie ») et une graduation. Sinon, le retirer.

### Mesures, Vue Master (captures 42, 43)

**V-23 · États vides en grands aplats noirs · P2.** Les boutons « Afficher l'onde » et « Démarrer l'analyse » sont perdus au milieu.
→ L'état vide est centré, avec une icône, une phrase (« Aucune analyse en cours ») et le bouton principal. Le fond reste `panel`, pas `meterBg`. Maquette **M-6**.

### Session, Routage (captures 44, 48)

**V-24 · Session : deux presets dans une page vide · P2.** Le panneau Enregistrement est coincé en haut à droite.
→ Une colonne de 720 px max : Presets (liste + création), puis Enregistrement (format, bouton, état) sous les presets.

**V-25 · Routage : texte brut sans structure · P2.** « Sortie 1 (Master G) → aucune route » répété 8 fois, et sources repliées.
→ Un tableau en lecture seule à 3 colonnes (Sortie · Rôle · Route TimoxVasio), puis un tableau Sources (Nom · Canaux · Entrées). Le bandeau « Les routes se modifient dans TimoxVasio » est mis en avant (rôle `caution`). Maquette **M-4**.

### Diagnostic, Catalogue VST3 (captures 45, 47)

**V-26 · Diagnostic : bonne base ; pastilles de source du journal très larges · P3.**
→ Les pastilles `stdout` / `service` / `stderr` ont une largeur fixe. Les lignes d'erreur restent sur fond `danger` atténué : c'est bien fait, on ne change rien.

**V-27 · Inserts par source : mini-chaîne tronquée (« Mi x ») · P2 (capture 47).**
→ La mini-chaîne utilise les mêmes segments que **V-02** et passe à la ligne au lieu de couper un mot.

### Boîte « Modifier la source » (capture 50)

La carte des entrées en grille a déjà été retravaillée : voir **MaquetteSource** dans le système de design. Restent :
- G-08 (↻ et × sans infobulle) ;
- « Supprimer la source… » doit être en style `danger` secondaire, séparé des boutons de validation.

---

## 4. Constats sur le code (`desktop/qml`)

### C-01 · Couleurs littérales hors `Theme` · P2
Trois occurrences :

| Fichier | Ligne | Valeur | Verdict |
|---|---|---|---|
| `graphs/TransferGraph.qml` | 78 | `Qt.rgba(0.88, 0.70, 0.33, 0.12)` | **Violation R1** : remplissage dérivé de `warn`. Créer un rôle `Theme` (ex. `transferFill`). |
| `graphs/StereoPosition.qml` | 38 | `Qt.rgba(0.35, 0.66, 0.90, 0.25)` | **Violation R1** : dérivé de `bandHigh`. Créer un rôle `Theme` (ex. `stereoFill`). |
| `panels/SourcePairMap.qml` | 12 | `Qt.alpha(Theme.meterBg, 0)` | Conforme (dérivé d'un rôle). |

Les 45 occurrences de `"transparent"` sont acceptables.

### C-02 · Aucune taille de police littérale · conforme
Aucun `pixelSize:` numérique hors `theme/`. La règle R1 est respectée sur ce point.

### C-03 · Géométrie littérale (largeurs, marges, espacements) · P3
96 valeurs numériques de 10 ou plus pour `width`, `height`, `spacing`, `margins` et `radius`. Les plus concernés : `CompactPage.qml`, `MixerWindow.qml`, `MultibandPage.qml`, `Panneau.qml`, `DspSheetButton.qml`, `Fader.qml`. La règle R1 ne couvre pas encore la géométrie.
→ Recommandation : ajouter des tokens d'espacement et de dimensions (`space.xs…xl`, `size.panelSide`, `size.strip.min/max`) et étendre le contrôle de CI aux marges, espacements et rayons. **⚙ nécessite du code** (générateur de `Theme` + CI).

### C-04 · Formatage numérique éclaté · P1
Voir G-03. Il y a 10 fichiers qui formatent eux-mêmes leurs nombres, avec deux conventions incompatibles.

### C-05 · Libellés Qt non traduits · P1
Voir G-06 : il n'y a pas de `QTranslator` dans `src/main.cpp`. On compte 513 `qsTr(` contre 45 `text: "…"` en dur : ces 45 chaînes sont à passer en `qsTr` pour rester cohérent.

### C-06 · Style Basic avec surcharges partielles · P3
`QQuickStyle::setStyle("Basic")` est utilisé. `theme/SCMixer/` ne surcharge que `ComboBox`, `Menu`, `ScrollBar`, `TextField` et `ToolTip`. Les `CheckBox`, `Dialog`, `SpinBox` et `Button` gardent le rendu Basic. C'est la cause des cases géantes de la capture 54 et des sélecteurs « 1/2 » de la capture 15.
→ Ajouter des surcharges thémées pour `CheckBox`, `Switch`, `SpinBox`, `Dialog` et `DialogButtonBox`, en utilisant uniquement les rôles `Theme`.

### C-07 · Code des vues récentes absent de la branche auditée · info
Les écrans Destinations (54), la carte des entrées (50) et les Couloirs (17–19) ne sont pas dans `refonte/diagnostic-dictionnaire`. Ils devront être audités de nouveau une fois poussés (Étape 0).

---

## 5. Propositions de maquettes

Toutes les maquettes utilisent les tokens SCMixer (`bg`, `panel`, `panel2`, `line`, `text`, `textDim`, `accent`, `onAccent`, `ok`, `warn`, `danger`, `cautionBg`, `meterBg`, `controlBorder`, `band*`, `node*`). Aucune valeur en dur. Les schémas ci-dessous fixent la **disposition** ; le rendu détaillé sera à ajouter au système de design (composants `Maquette*`).

### M-1 · Barre supérieure unique (G-01, G-02)

```
┌──────────────────────────────────────────────────────────────────────────────────────────┐
│ SCMixer │ Mixage  Traitements  Dictionnaire DSP  Mesures  Session  Diagnostic  Effets VST3 │
│         │                          ● Qt ● API ● scsynth 48 kHz │ + Espace ▾ │ PANIC │ Réinit.│
└──────────────────────────────────────────────────────────────────────────────────────────┘
  hauteur 40 px · onglet actif = accent/onAccent · PANIC = danger (bordure) · voyants = rôle status*
```
Gain : ≈ 40 px de hauteur utile sur tous les écrans.

### M-2 · Console (V-01 à V-04, V-06)

```
┌ Console ─────────────────────────────────────────── 5 sources · [+ Ajouter une source] ┐
│ ┌vlc──────┐┌mixxx────┐┌firefox──┐┌renoise──┐┌traktor──┐                                 │
│ │Entr.15–16││Entr.1–2+1││Entr.17–18││Entr.9–10 ││Entr.19–20+1│  ← tranches 140–200 px,  │
│ │E PB L V C Ég PH M│ …  mini-chaîne libellée, segment actif = ok, contourné = textDim   │
│ │  fader + mètre (meterBg atténué)                                                   │
│ │  0,0 dB · Crête — dB                                                               │
│ │  Pano centre ──●──                                                                 │
│ │  Envoi Cue 0 % ●────                                                               │
│ │ [Coupure] [Traitements] [Fiche]                                                    │
│ └─────────┘ …                                                                          │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

### M-3 · Cartes d'étape (G-05, V-09)

```
┌──────────────────────┐   ┌──────────────────────┐
│ ∿ Passe-bas          │   │ ⬡ bx_bluechorus2     │
│ ● Active             │   │ ○ Non mesuré         │
└──────────────────────┘   └──────────────────────┘
 infobulle : « SynthDef BLowPass · fiche DSP »       forme GraphBadge (hexagone = plugin)
```

### M-4 · Routage en lecture seule (V-25)

```
┌ Routage ──────────────────────────────────────────────────────────── [Actualiser] ┐
│ ⓘ Les routes se modifient dans TimoxVasio.  (cautionBg)    [Ouvrir TimoxVasio]   │
│ SORTIES                                                                          │
│ Sortie │ Rôle      │ Route TimoxVasio                                            │
│ 1      │ Master G  │ —  aucune route                                             │
│ 2      │ Master D  │ —  aucune route                                             │
│ 3–4    │ Cue G/D   │ —  aucune route                                             │
│ 5–8    │ Libre     │ —                                                           │
│ SOURCES                                                                          │
│ Nom          │ Canaux │ Entrées                                                  │
│ vlc          │ 2      │ 15–16                                                    │
│ mixxx        │ 8      │ 1–2, …                                                   │
└──────────────────────────────────────────────────────────────────────────────────┘
```
« Ouvrir TimoxVasio » : **⚙ nécessite du code** (lancement ou mise au premier plan de TimoxVasio).

### M-5 · Page d'étape à deux colonnes (V-18 à V-22)

```
┌ Égaliseur · vlc ─────────────────────────────── [Active ◉] ┐
│ ┌ courbe (60 %) ─────────────────┐ ┌ Réglages │ Fiche DSP ┐ │
│ │                                │ │ Gain grave   +0,0 dB  │ │
│ │     réponse en fréquence       │ │ Fréq. grave  120 Hz   │ │
│ │                                │ │ [Coupure grave ▣]     │ │
│ │                                │ │ [Solo grave   ▢]      │ │
│ └────────────────────────────────┘ │ Sortie ▮▮▮▯ −12 dB    │ │
│                                     └───────────────────────┘ │
└──────────────────────────────────────────────────────────────┘
```
Même gabarit pour Limiteur, Multibande et Compresseur.

### M-6 · État vide (V-23)

```
┌ Onde avant / après ─────────────────────────┐
│                                             │
│                 ∿                           │
│        Aucune analyse en cours              │
│        [ Démarrer l'analyse ]               │
│                                             │
└─────────────────────────────────────────────┘  fond panel, texte textDim
```

### M-7 · Boîte « Destinations » (V-11)

```
┌ Destinations · vlc ───────────────────────────────┐
│ Destination │ Envoi │ Niveau        │ Muet        │
│ Master      │  ☑    │ [  0,0 ] dB   │  ☐          │
│ Cue         │  ☑    │ [  0,0 ] dB   │  ☑          │
│                                                   │
│                         [Annuler]  [Appliquer]    │
└───────────────────────────────────────────────────┘  cases 16 px, champ numérique thémé
```

### M-8 · Gabarit unique de dialogue (G-10)

```
┌ Titre (sectionTitle) ─────────────────── ✕ ┐
│ phrase d'aide (textDim)                   │
│ contenu                                   │
│───────────────────────────────────────────│
│ [Action destructive]      [Annuler] [OK]  │
└───────────────────────────────────────────┘
 largeur 480/640/800 · action principale = accent · destructive = danger, à gauche
```

---

## 6. Plan de correction proposé

| Lot | Contenu | Constats | Code ? |
|---|---|---|---|
| 1 | Libellés et textes : Cancel, noms internes, sous-titres, libellés faibles | G-05, G-06, V-03, V-04, C-05 | partiel |
| 2 | Surcharges de contrôles thémés (CheckBox, Switch, SpinBox, Dialog) + gabarit M-8 | C-06, G-10, V-11 | oui (QML thème) |
| 3 | Formatage unique des valeurs + gains en dB | G-03, G-04, C-04 | ⚙ |
| 4 | Barre supérieure M-1 et titres de panneaux | G-01, G-02, G-07 | style |
| 5 | Mises en page M-2, M-4, M-5, M-6 | V-01, V-02, V-13, V-20, V-21, V-23 à V-25 | style + disposition |
| 6 | Modèle de chaîne unique + vérification de la règle de routage | V-05, V-17 | ⚙ |
| 7 | Tokens de géométrie + CI | C-01, C-03 | ⚙ |

Chaque lot fait l'objet d'une PR séparée. Chaque PR inclut le tableau de l'Étape 0 rempli pour ses constats, plus une capture avant/après à 1440 × 900.
