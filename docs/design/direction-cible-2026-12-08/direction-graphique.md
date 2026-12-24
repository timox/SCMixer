# SCMixer — direction graphique inspirée de ZestBay

**Date :** 8 décembre 2026
**Référence :** [lemonxah/zestbay](https://github.com/lemonxah/zestbay), commit `b7b6131`, licence MIT, polices IBM Plex sous licence OFL
**Complète :** [`audit-scmixer.md`](audit-scmixer.md)
**Maquettes :** [`maquettes/01-mixage.png`](maquettes/01-mixage.png), [`maquettes/02-couloirs.png`](maquettes/02-couloirs.png), [`maquettes/03-page-etape.png`](maquettes/03-page-etape.png), comparaison des accents [`maquettes/04-comparaison-accent.png`](maquettes/04-comparaison-accent.png), et la source [`maquettes/maquettes.html`](maquettes/maquettes.html), dont toutes les valeurs visuelles viennent d'un unique bloc de jetons.
**Statut :** direction **validée** par l'utilisateur le 8 décembre 2026, accent `#8fd3dc` **retenu**.
**Consigne de mise en œuvre :** [`assets/design-system/consignes-agents/direction-cible-agent.md`](../../../assets/design-system/consignes-agents/direction-cible-agent.md)

Ce document dit quoi reprendre, quoi ne pas reprendre, et comment. Il ne contient **pas de code**.

---

## 1. Pourquoi ZestBay est réussi

Ces constats ont été vérifiés dans le dépôt, notamment dans `qml/Theme.qml` et les composants `Zb*`.

| # | Principe | Comment ZestBay l'applique | Ce que fait SCMixer aujourd'hui |
|---|---|---|---|
| Z1 | **Surfaces étagées** | 8 niveaux nommés : `bgCanvas`, `bgPanel`, `bgSurface`, `bgRaised`, `bgInset`, `bgHover`, `bgSubtle`, `bgMenu`. Les champs de valeur sont *en creux* (`bgInset`), les cartes *en relief* (`bgSurface` + ombre). | 3 niveaux (`bg`, `panel`, `panel2`). Tout est au même plan, d'où l'impression d'aplat. |
| Z2 | **Bordures fines à 3 niveaux** | `borderStrong`, `borderHairline`, `borderPanel`. | Une seule couleur de ligne. |
| Z3 | **Échelle de rayons** | 12 / 10 / 8 / 6 / 5 / 4 px : fenêtre, carte, contrôle, petit, puce, étiquette. | Rayons hétérogènes, souvent nuls. |
| Z4 | **Géométrie en jetons** | Grille de 4 px. `controlHeight` 32, `compactButtonHeight` 26, `toolbarHeight` 52, `statusBarHeight` 32, `rowTable` 44, `cardPadding` 14… | 96 dimensions écrites en dur (C-03 de l'audit). |
| Z5 | **Deux polices, rôles nets** | IBM Plex Sans pour le texte, IBM Plex Mono pour **toutes** les valeurs, ports, compteurs et badges. Échelle courte : 18 / 14 / 13 / 12 / 11 / 10 / 9 px. | Police système. Le mono n'apparaît qu'à quelques endroits. |
| Z6 | **Catégorie ≠ signal ≠ état** | Trois familles de couleurs distinctes : `cat*` (matériel, appli, plugin…), `sig*` (audio, MIDI, vidéo), états (`accent`, `bypass`, `textDestructive`). | Couleurs réutilisées pour plusieurs sens. |
| Z7 | **Pastilles teintées** | Badge = couleur de catégorie à 14–16 % d'opacité en fond, plus le texte dans la couleur pleine (`ZbBadge`, `badgeAlpha`). | Badges pleins ou simplement bordés. |
| Z8 | **Une seule action principale par écran** | Bouton `primary` (accent plein) unique ; tous les autres sont `ghost` ou `subtle`. | Plusieurs boutons de même poids. PANIC et Ajouter se confondent. |
| Z9 | **Contournement : sa propre couleur** | `bypass` ambre, distinct de l'erreur et de l'actif. | « Contournée » en jaune texte, peu visible. |
| Z10 | **Barre d'outils unique + barre d'état** | 52 px en haut (contrôles segmentés groupés), 32 px en bas (compteurs, légende, CPU, état). | 2 lignes en haut et une barre d'état peu informative (G-01). |
| Z11 | **Ligne de réglage normalisée** | Libellé · champ de valeur mono en creux · bouton rétablir ; curseur pleine largeur ; bornes min/max en mono dessous (capture `parameters.png`). | Réglages minuscules, sans bornes ni rétablissement (V-19, V-21). |
| Z12 | **Lignes de liste à deux niveaux** | Titre + badge, puis une méta-ligne mono (« 2 in · 2 out · 9 controls ») et l'action à droite (`add-plugin.png`, `rules.png`). | Listes plates (Catalogue VST3, Presets). |
| Z13 | **Étiquettes de section** | Capitales espacées (+8 %) en `textMuted`, suivies d'une phrase d'aide en casse normale. | Titres de panneaux trop gros (G-07). |
| Z14 | **Discipline du thème** | **0** couleur hexadécimale hors de `Theme.qml`. Palettes interchangeables (Zest, Catppuccin, Gruvbox, Nord, Solarized), mode clair et sombre. | Presque conforme (C-01), sans palettes. |
| Z15 | **Aides contextuelles discrètes** | Bulle flottante en bas du canevas (« Hold Shift and drag to select »), touches en `kbd`. | Aucune. |

---

## 2. Ce qu'on ne reprend pas

- **L'identité de ZestBay** : logo, accent citron `#c9e265`, nom. SCMixer garde son accent sarcelle, légèrement plus saturé (`#8fd3dc` proposé contre `#99c3cb` actuel) pour gagner en contraste sur `bgCanvas`. **Retenu par l'utilisateur le 8 décembre 2026.**
- **L'édition des liaisons.** ZestBay est une baie de brassage où l'on tire des fils. Dans SCMixer, le routage reste **en lecture seule** (TimoxVasio). Les fils des Couloirs montrent l'ordre de traitement, pas des routes.
- **Les menus contextuels de ports** (« Rename port », « Disconnect ») : sans objet.
- **L'anglais** : tout est en français. Les nombres s’écrivent avec un point décimal (décision du 24 décembre 2026, qui remplace la virgule).
- **Les paramètres bruts sans unité** (« 1.250 », « 0.800 ») : ZestBay affiche ce que donne le plugin. SCMixer, lui, connaît ses DSP et affiche des dB, des Hz et des ms (G-04).

---

## 3. Transposition : jetons proposés pour SCMixer

Les rôles viennent de ZestBay, les valeurs sont adaptées à la palette SCMixer. Ces jetons sont à ajouter dans `tokens.json`, puis le `Theme` est régénéré (règle R1).

| Rôle | Valeur sombre proposée | Remplace |
|---|---|---|
| `bgCanvas` | `#10151a` | — (nouveau, fond des canevas) |
| `bgPanel` | `#151b21` | `bg` |
| `bgSurface` | `#1b232a` | `panel` |
| `bgRaised` | `#212a33` | `panel2` |
| `bgInset` | `#0d1216` | `meterBg` (champs de valeur) |
| `bgHover` / `bgSubtle` | `#252f39` / `#2a3540` | — |
| `borderStrong` / `borderHairline` | `#33404c` / `#26313b` | `line` |
| `textStrong` / `textPrimary` / `textSecondary` / `textMuted` / `textDisabled` | `#eef3f6` / `#d3dee6` / `#a4b2be` / `#8796a3` / `#5f6d7a` | `title`, `text`, `dim` |
| `accent` / `accentFaint` / `accentRing` | `#8fd3dc` / accent 14 % / accent 28 % | `accent` |
| `bypass` / `bypassFaint` | `#e0b354` / 15 % | `warn` (pour l'état contourné) |
| `catSource` / `catStage` / `catPlugin` / `catBus` / `catOut` | `#39c6b0` / `#5aa9e6` / `#a78bfa` / `#e0b354` / `#6cc08b` | `node*` |
| `sigAudio` | `#63b3ff` | — (fils des Couloirs et du Graphe) |
| `meterLow` / `meterHot` / `meterClip` / `meterTrack` | `#199e70` / `#c98500` / `#e66767` / `#222c35` | — |
| Rayons | 12 / 10 / 8 / 6 / 5 / 4 | — |
| Hauteurs | barre d'outils 52, barre d'état 32, contrôle 32, compact 26, discret 22, ligne de tableau 44 | — |
| Typo | Sans 18 / 14 / 13 / 12 / 11 ; Mono 11 / 10 / 9 | rôles actuels |

Les fonds teintés (`*Faint`) se **dérivent** de la couleur de base et d'un coefficient de jeton (`badgeAlpha`), sans valeur `rgba` écrite à la main. C'est ce que fait ZestBay avec sa fonction `tint()` : **⚙ nécessite du code** dans le générateur de `Theme`.

---

## 4. Les trois maquettes

### Écran 1 · Mixage
- Barre unique de 52 px : marque, sélecteur d'espace, onglets en contrôle segmenté, **une** action principale (« + Ajouter une source »), PANIC en style destructif. → résout G-01, G-02.
- Tranches en cartes, largeur fluide (150–200 px) ; en-tête avec pastille de catégorie, nom et badge « 2 ch » ; méta-ligne mono « Entrées 15–16 ». → V-01, V-03.
- **Mini-chaîne libellée** : vert = active, ambre = contournée, violet = VST3. → V-02.
- Valeurs en mono, dans des champs en creux, point décimal, « — » si inconnue. → G-03, V-04.
- Sorties Master/Cue : paire affichée **en lecture seule avec un cadenas**. → V-05.
- Barre d'état : compteurs, légende, CPU, état réel de scsynth et de TimoxVasio. → G-09.

### Écran 2 · Couloirs
- Canevas pointillé (grille de 24 px), cartes à la ZestBay : en-tête (pastille, nom, badge SC/VST3), corps en mono (2 réglages clés), pied **Active / Contourner / Fiche**. → G-05, V-09, et règle « chaque réglage mène à sa fiche ».
- Étape contournée : carte atténuée, fil ambre en tirets. → V-12.
- Les noms internes (`BLowPass`, `eq`…) disparaissent des cartes.
- Bulle d'aide en bas : « Glisser depuis la bibliothèque… ».

### Écran 3 · Page d'étape (Égaliseur)
- Deux colonnes : courbe à gauche, panneau de réglages de 480 px à droite. → V-20, V-21.
- En-tête repris de ZestBay : grande pastille, titre, contexte mono « vlc · étape 6 sur 11 », **un seul interrupteur** Active. → V-18.
- Onglets Réglages / Fiche DSP / Variantes ; champ « Filtrer les réglages », compteur, « Tout réinitialiser ».
- Groupes en étiquettes de section (« GRAVE · étagère, sous 120 Hz »).
- Ligne de réglage normalisée (Z11), gains en dB. → G-04, V-19.
- « Coupure grave » devient un interrupteur à l'état écrit. → V-19.

---

## 5. Consigne pour l'agent

### Étape 0 — vérifications (obligatoire)
1. Relire `qml/Theme.qml` de ZestBay et confirmer chaque ligne du tableau §1 (colonne ZestBay). Toute ligne infirmée est signalée et retirée du lot.
2. Sur le code SCMixer **courant**, confirmer chaque ligne de la colonne « SCMixer aujourd'hui ».
3. Vérifier que les contrastes du tableau §3 respectent le niveau AA : 4,5:1 pour `textPrimary`, `textSecondary` et `textMuted` sur `bgSurface` et `bgPanel` ; 3:1 pour `accent` sur `bgPanel`. Ajuster les valeurs si besoin et le noter dans la PR.
4. L'accent `#8fd3dc` est validé (8 décembre 2026) ; ne pas le remettre en cause sans demande de l'utilisateur.

### Ordre des lots
1. **Jetons** : ajouter les rôles du §3 dans `tokens.json`, régénérer le `Theme`, et étendre la CI aux rayons et dimensions (**⚙ nécessite du code**).
2. **Polices** : embarquer IBM Plex Sans et Mono (licence OFL, fichier `OFL.txt` joint), puis créer les rôles `fontSans` et `fontMono` (**⚙ nécessite du code** pour le chargement des polices).
3. **Contrôles de base thémés** : bouton (primary / ghost / subtle / destructif), contrôle segmenté, interrupteur, champ de valeur en creux, badge teinté, étiquette de section, bulle d'aide. Ils s'appuient sur la surcharge du style Basic (C-06 de l'audit).
4. **Barres** : barre d'outils unique et barre d'état (écran 1).
5. **Écrans** : Mixage, puis Couloirs, puis pages d'étape, en suivant les maquettes.
6. **Listes** : Catalogue VST3, Presets et Routage passent au modèle de ligne à deux niveaux (Z12).

### Règles
- Aucune valeur visuelle hors du `Theme`. Les maquettes HTML servent de référence visuelle, **pas de code à copier**.
- Aucune fonction d'édition de route n'est ajoutée.
- Chaque PR joint une capture avant/après à 1440 × 900 et le tableau de l'Étape 0 rempli.
