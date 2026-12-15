# Couloirs

> **12 décembre 2026, après essai · une carte par couloir.** La section 10 fait foi pour l'organisation : une carte par couloir, navigation par sélecteur et par les envois, enchaînements composés à la demande, zoom optique seul, étapes fixes contournées cachées par défaut, menus au clic droit. Elle remplace les § 9.1 (groupes sur une carte commune), 9.4 (échelle) et 9.5 (barre). Les § 9.2, 9.2 bis et 9.3 (nœuds, deux états, liens) restent valables.
>
> **12 décembre 2026 · la vue devient une carte de nœuds.** La section 9 fait foi pour la présentation (groupes, nœuds, liens, bandes, échelle de 30 sources). Elle remplace les § 3 (disposition), § 4 (carte d'étape de 126 px) et § 6 (rails colorés). Les § 1, 2, 5, 7 et 8 (vocabulaire, limites, couleurs de bande, mutations, données lues) restent valables.

Définitions figées de la vue **Traitements › Couloirs** (maquette 10, `MaquetteCouloirs`). Cette section fait foi pour le vocabulaire, les limites et les règles d'affichage ; `couloirs-agent.md` s'y réfère. Décisions de l'utilisateur des 4 et 5 décembre 2026 (dont, le 5 : VST3 multicanal, inserts enregistrés dans la session, Master et Cue en couloirs) ; les points marqués *figé ici* sont des choix du design system, à rouvrir seulement par l'utilisateur.

## 1 · Vocabulaire

| Terme | Définition | Ce que ce n'est pas |
|---|---|---|
| **Couloir** | Une chaîne ordonnée d'étapes avec **une entrée** et **au moins une destination**. Se lit de gauche à droite dans l'ordre d'exécution SuperCollider. | Pas une piste d'enregistrement ; pas un groupe scsynth (le moteur peut en utiliser plusieurs pour un couloir). |
| **Couloir de source** | Couloir dont l'entrée est une source SCMixer (avec ses paires d'entrées). Une source a **un et un seul** couloir. | |
| **Couloir de sortie** | Couloir de **Master** ou de **Cue** : son entrée est la somme des envois qu'il reçoit, sa chaîne reprend les étages de sortie actuels, et il se termine sur les sorties physiques (« 1–2 », « 3–4 »). | |
| **Couloir de bus** | Couloir dont l'entrée est la **somme des envois** d'autres couloirs. Il a sa propre chaîne et ses destinations. | Pas un bus scsynth affiché tel quel : le moteur l'implémente comme il veut. |
| **Étape** | Un élément de la chaîne, avec un **identifiant stable** attribué par le moteur (`step-…`), jamais réutilisé. Types : *traitement*, *VST3*, *répartiteur*, *somme*, *sélecteur A/B*. | Le « gain » ou l'« égaliseur » ne sont pas des types : ce sont des traitements (modèles du catalogue, variantes comprises). |
| **Carte** | La représentation d'une étape dans un couloir (§ 4). | |
| **Répartiteur de bandes** | Étape qui divise le signal en **2 à 6 bandes** par 1 à 5 fréquences de coupure. | Pas le compresseur multibande actuel, qui reste un traitement à bandes fixes. |
| **Bande** | Une des sorties d'un répartiteur, avec sa plage de fréquences. Elle porte sa propre chaîne, affichée dans un **sous-couloir**. | |
| **Sous-couloir** | La chaîne d'une bande, affichée en retrait sous son couloir parent. N'a pas de destination propre : il se termine toujours dans la somme de son répartiteur. | |
| **Niveau** | Profondeur d'un couloir : 0 = couloir, 1 = sous-couloir, 2 = sous-couloir d'une bande redécoupée. | |
| **Somme** | Étape qui réunit les bandes d'un répartiteur et rend un seul signal au couloir parent. | |
| **Sélecteur A/B** | Étape qui fait entendre soit **A** (le signal qui lui arrive), soit **B** (le signal pris à un point antérieur du même couloir), avec un fondu. | Pas un routage entre couloirs. |
| **Destination** | Où va la sortie d'un couloir de source ou de bus : le couloir **Master**, le couloir **Cue**, ou un **couloir de bus**. Chaque destination a un niveau (dB, défaut 0) et un bouton muet. Un couloir de sortie a pour destination des canaux de sortie physiques. | |
| **Contournée** | État d'une étape dont le signal passe sans traitement. L'étape reste en place et garde ses réglages. | Pas retirée. |
| **Mutation** | Toute action qui change le traitement SuperCollider : déposer, déplacer, retirer, contourner, changer de destination, ajouter ou retirer une coupure. | Sélectionner, replier ou faire défiler n'en sont pas. |

## 2 · Limites et valeurs par défaut

| Règle | Valeur | Origine |
|---|---|---|
| Bandes par répartiteur | 2 à 6 ; défaut 3 | décision du 4 décembre |
| Filtres du répartiteur | **LR4** (Linkwitz-Riley 4ᵉ ordre, 24 dB/octave) par défaut ; autres pentes seulement si le catalogue du moteur les publie | décision du 5 décembre |
| Coupures par défaut | 2 bandes : 1 kHz ; 3 bandes : 120 Hz et 2,5 kHz ; au-delà : réparties en logarithme entre 80 Hz et 8 kHz | *figé ici* |
| Redécoupage d'une bande | permis | décision du 5 décembre |
| Profondeur maximale | **niveau 2** (une bande redécoupée une fois). Au niveau 2, « Répartiteur de bandes » est désactivé dans la bibliothèque, avec l'infobulle « Deux niveaux de découpage au maximum » | *figé ici* (lisibilité, coût CPU) |
| Somme | **obligatoire** : chaque répartiteur est refermé par sa somme, dans le même couloir et au même niveau, avant toute étape suivante. Le moteur crée la somme avec le répartiteur ; on ne peut pas la retirer seule | *figé ici* |
| Destinations | au moins une ; plusieurs permises (Master **et** Cue, un ou plusieurs couloirs de bus) | décision du 5 décembre |
| Envoi | après la dernière étape du couloir | *figé ici* |
| Couloirs de bus | permis ; **aucun cycle** : un couloir ne peut pas envoyer, directement ou non, vers un bus qui l'alimente. La destination interdite est grisée avec l'infobulle « Créerait une boucle » | décision du 5 décembre ; règle de cycle *figée ici* |
| Couloir sans destination | refusé : retirer la dernière destination est désactivé | *figé ici* |
| VST3 | sur tout couloir ou bande, **quelle que soit la largeur** (8 canaux pour mixxx) ; un plugin qui n'accepte pas cette largeur est refusé avec la raison | décision du 5 décembre |
| Enregistrement | les étapes VST3 sont **enregistrées dans la session** (plugin, état, réglages) ; au rechargement, un plugin absent apparaît en état « écart » (`missing`) à sa place, sans casser le couloir | décision du 5 décembre |
| Couloirs de sortie | Master et Cue sont des couloirs ; ils ne peuvent envoyer que vers des canaux physiques (pas vers un bus ni vers l'autre sortie) | décision du 5 décembre ; restriction *figée ici* |
| Sélecteur A/B | point B choisi parmi l'entrée du couloir et les sorties des étapes antérieures du même niveau ; fondu 20 ms par défaut | *figé ici* |

## 3 · Disposition

- **Ordre des couloirs** : couloirs de source dans l'ordre des sources, puis couloirs de bus (intertitre « Bus »), puis couloirs de sortie Master et Cue (intertitre « Sorties »). Les sous-couloirs suivent immédiatement leur couloir parent.
- **En-tête de couloir** (176 px) : nom ; sous-titre (source et entrées, ou « Bus · *n* couloirs ») ; vumètre stéréo ; Muet / Solo. Couloir de bus : liseré gauche `nodeBusLine`.
- **En-tête de sous-couloir** : retrait de 12 px par niveau ; liseré de bande (§ 5) ; nom de bande et plage (« Médium · 120 Hz – 2,5 kHz ») ; vumètre ; Solo de bande. Niveau 2 : chemin court en sous-titre (« Médium › 2 / 2 »).
- **Colonne Sortie** (96 px) : une gélule par destination, empilées. Couloirs Master et Cue en `nodeOutput*` ; un couloir de bus en `nodeBus*` avec son nom ; pour un couloir de sortie, ses canaux physiques (« 1–2 »). Un clic sur une gélule fait défiler jusqu'au couloir de destination. Plus de deux destinations : les deux premières puis « +*n* ».
- **Couloir de sortie** : liseré gauche `nodeOutputLine` ; sous son en-tête, comme pour un bus, la rangée des couloirs qui l'alimentent.
- **Couloir de bus** : sous son en-tête, une rangée de pastilles des couloirs qui l'alimentent (cliquables, sélectionnent le couloir d'origine).

## 4 · Carte d'étape

Largeur 126 px, hauteur du couloir moins 12 px. De haut en bas : filet supérieur 2 px de la couleur du type ; pastille de forme du graphe audio (traitement : carré arrondi `nodeSynth*` ; VST3 : hexagone `nodeVst*` ; sélecteur : losange `nodeMerge*` ; répartiteur et somme : gélule `nodeBus*`) + nom ; ligne d'état `fontMono` 11 (réglage clé ou mesure : « 2:1 · −2,4 dB », « 3 bandes · LR4 ») + voyant actif / contourné.

| État | Rendu |
|---|---|
| Confirmée, active | contour `line`, voyant `ok` |
| Contournée | contour pointillé, ligne d'état « contournée » en `warn`, voyant vide |
| Sélectionnée | fond `panel2`, anneau `accent` 2 px |
| Demandée (mutation en cours) | contour pointillé `accent`, ligne d'état « Insertion demandée… » ou « Déplacement demandé… » |
| Refusée | contour `stateDanger`, message du moteur en ligne d'état, la carte revient à sa place à la confirmation suivante |
| Écart (modèle ou VST3 absent) | contour `warn`, ligne d'état écrite en toutes lettres (« modèle chargé : RHPF ») |

## 5 · Couleurs de bande

Six rôles, attribués **selon le nombre de bandes** du répartiteur, toujours du grave vers l'aigu :

| Bandes | Couleurs |
|---|---|
| 2 | `bandLow`, `bandHigh` |
| 3 | `bandLow`, `bandMid`, `bandHigh` |
| 4 | `bandLow`, `bandLowMid`, `bandHighMid`, `bandHigh` |
| 5 | `bandLow`, `bandLowMid`, `bandMid`, `bandHighMid`, `bandHigh` |
| 6 | `bandLow`, `bandLowMid`, `bandMid`, `bandHighMid`, `bandHigh`, `bandAir` |

Une bande redécoupée (niveau 2) : ses sous-bandes **gardent la couleur de la bande parente** et sont distinguées par leur numéro (« 1 / 2 », « 2 / 2 ») et leur plage, jamais par une nouvelle couleur. Deux couleurs voisines ayant des luminances proches, la bande est **toujours** aussi nommée et chiffrée.

## 6 · Rails

Le trait qui relie les cartes suit la règle du graphe audio : son détecté, trait plein 3 px `ok` ; silence mesuré, trait fin `line` ; non mesuré, pointillé. Dans un répartiteur, chaque rail de bande prend la couleur de sa bande jusqu'à la somme. Un envoi vers un couloir de bus est un trait `nodeBusLine` qui finit sur la gélule de destination.

## 7 · Mutations

Règle du graphe audio, appliquée telle quelle : **aperçu** (barre d'insertion `accent`, vignette, conséquences listées si elles existent : « crée une somme », « 4 bandes → 5 ») → envoi → carte **demandée** → la vue est **recalculée depuis la topologie confirmée par le moteur** → l'action inverse annule. Aucune carte n'est affichée comme installée avant la confirmation. Les actions interdites par les limites du § 2 sont désactivées **avant** le dépôt, avec leur raison en infobulle.

## 8 · Ce que la vue lit chez le moteur

Couloirs, étapes (avec identifiants et types), bandes et plages, destinations et niveaux, états d'étape, mesures (vumètres par couloir et par bande, réduction de gain des étapes dynamiques), indice `instrumented` pour l'état des rails. La vue ne déduit aucune de ces informations ; un manque s'affiche comme tel.

## 9 · Carte des couloirs (décision du 12 décembre 2026)

Maquettes : `CarteCouloirsEnsemble` (30 sources, zoom 60 %) et `CarteCouloirsDetail` (Master ouvert, zoom 100 %). La vue se lit comme une **carte** : un canevas qu'on déplace et qu'on zoome, avec des **groupes** (couloirs), des **sous-groupes** (bandes) et des **nœuds de types différents**, à la manière de React Flow.

### 9.1 · Groupes

| Élément | Rendu |
|---|---|
| **Groupe replié** (un couloir) | Cadre `radiusCard`, contour `line`. En-tête : chevron, nom, entrées ou « *n* envois » en mono, vumètre, M / S. Dessous : la **mini-chaîne** de la Console (vert actif, ambre contourné, violet VST3, `⑂ n` puis les pastilles de bande, `Σ`). Une poignée de sortie à droite. |
| **Groupe ouvert** | Même en-tête, puis les nœuds du couloir. La chaîne **peut passer à la ligne** quand la largeur manque : le lien revient au début de la rangée suivante. |
| **Ordre** | Sources, puis bus, puis sorties (Master, Cue). Sur la vue d'ensemble : sources en colonnes, bus et sorties dans une colonne à droite. |
| **Sous-groupe de bande** | Cadre en pointillé `line`, fond `bgCanvas`. Onglet posé sur le bord haut : **pastille numérotée** dans la couleur de la bande (§ 5), nom, plage en mono, M / S. Contient les nœuds de la bande. |

### 9.2 · Nœuds

Les nœuds gardent le **graphisme actuel** des cartes de traitement : en-tête avec icône, nom et badge (`SC`, `VST3`), deux réglages clés en mono, pied « ● Actif · Contourner · Fiche ». L'icône d'en-tête dit le type :

| Type | Icône | Particularité |
|---|---|---|
| Traitement | carré arrondi | — |
| VST3 | carré arrondi, badge `VST3` en `catPlugin` | — |
| Étape contournée | — | **Gélule** ambre en pointillé (`bypass`, fond `bypassFaint` opaque), nom en mono ; le lien qui la traverse est en pointillé. Peut être **masquée** (§ 9.2 bis) ; le lien la traverse alors sans gélule. |
| Répartiteur | `⑂` | Une **poignée de sortie numérotée par bande**, sur son bord bas, dans la couleur de la bande. |
| Somme | `Σ` | Une **poignée d'entrée numérotée par bande**, sur son bord gauche. |
| Sélecteur A/B | losange | — |
| Sortie | — | Petit nœud « Sortie · canaux 1–2 ». |

### 9.2 bis · Deux états distincts : actif ou contourné, affiché ou masqué

Une étape a **deux états indépendants**. Ils ne se confondent jamais, ni dans les mots, ni dans les commandes, ni dans le code.

| | **Actif / Contourné** | **Affiché / Masqué** |
|---|---|---|
| Ce que c'est | État **audio**, dans le moteur : le signal passe par l'étape ou la contourne. | Choix de **présentation** : l'étape apparaît ou non dans le couloir. |
| Qui le porte | La session du moteur (`bypass`), annoncée par `lanes.changed`. | La vue (réglage d'affichage), jamais le moteur audio. |
| Commandes | « Contourner » / « Réactiver » | « Masquer » / « Afficher » |
| Effet sur le son | Oui. | **Aucun.** |

Règles :

- **Seule une étape contournée peut être masquée.** Une étape active est toujours affichée : l'affichage doit refléter ce qui traite le signal. La commande « Masquer » n'apparaît donc que sur une étape contournée.
- **Une étape masquée qui redevient active réapparaît d'elle-même**, quelle que soit l'origine du changement (cette vue, un preset, l'API).
- **Rien ne disparaît sans trace.** Un groupe qui contient des étapes masquées l'indique dans son en-tête par un compteur « *n* masquées », en mono, couleur `textMuted`. Un clic sur ce compteur les affiche le temps de la consultation.
- La barre de la vue propose « Afficher les étapes masquées », qui les montre toutes, en gélule contournée avec une opacité réduite.
- Masquer n'est **pas** supprimer : l'étape reste dans la chaîne, avec ses réglages, et se réactive sans perte.
- Mots interdits pour l'un à la place de l'autre : « Inactif », « Désactivé », « Activer ». On dit **Contournée** ou **Masquée**, selon le cas.

### 9.3 · Liens

- **Fins et neutres** : 1,5 px `textDisabled`, coudes arrondis. Plus de grands traits de couleur.
- **Sélection** : seul le lien sélectionné ou survolé passe en `accent`, 2 px.
- **Couleur de bande** : réservée aux **pastilles numérotées** (poignées du répartiteur et de la somme, onglet du sous-groupe, mini-chaîne). Le lien lui-même reste neutre.
- Un lien passe **sous** les nœuds et les gélules, jamais par-dessus.

### 9.4 · Échelle (30 sources et plus)

- Couloirs **repliés par défaut** ; « Tout replier » dans les commandes de zoom.
- **Envois** (couloir → Master, Cue, bus) **tracés seulement pour le groupe sélectionné ou survolé**. Les autres se résument au compteur « *n* envois » du groupe de destination.
- **Recherche et filtres** dans la barre : « Tous », « Avec traitements », « Muets / solo », avec leur compte.
- **Mini-carte** en bas à droite, **zoom** (−, valeur, +, « Ajuster ») en bas à gauche.
- **Zoom sémantique** : en dessous de 70 %, un groupe ouvert montre ses nœuds sans les réglages (en-tête seul) ; en dessous de 50 %, il se replie visuellement.

### 9.5 · Barre de la vue

Une seule rangée : titre, bascule « Carte / Liste », recherche, filtres, puis « Bibliothèque », « Inspecteur », « Annuler ». La bascule « Liste » donne les mêmes couloirs en lignes repliées (variante accordéon), pour qui préfère une liste.

## 10 · Une carte par couloir (décision du 12 décembre 2026, après essai)

L'essai de la carte commune (§ 9) a montré trois défauts : on se perd entre les niveaux de zoom, on ne peut pas choisir ce qui s'affiche, et chaque source montre neuf étapes fixes presque toutes contournées. L'utilisateur a retenu la **proposition B**. Maquettes : `CarteCouloirSignal`, `CarteCouloirBus`, `CarteMenusContextuels`, `CarteCouloirNeuf`, `CouloirsListe`.

### 10.1 · Cartes

- **Une carte par couloir** : le couloir d'une source (la source et sa chaîne de traitement), chaque bus, chaque sortie. La source et son traitement restent **un seul couloir**, donc une seule carte.
- **La carte prend toute la largeur.** Pas de navigateur permanent ; les volets Bibliothèque et Inspecteur restent sur les côtés.
- **Surface sans limite de taille** : on la parcourt avec les barres de défilement et le glisser du fond. Rien n'est réduit ni réorganisé pour tenir dans la fenêtre.
- **Placement libre** : chaque bloc se déplace à la souris ; la carte garde la position, par couloir. Un bloc jamais placé prend une position par défaut (chaîne de gauche à droite). « Ranger automatiquement » (menu du fond) range le couloir en colonnes et en lignes, sans limite de taille : chaîne principale sur une ligne, une ligne par bande entre le répartiteur et sa somme (bandes imbriquées sous leur parent), écarts suffisants pour les cadres et les liens ; aucun bloc ne se chevauche. Les positions sont enregistrées.
- **Points d'attache** : l'entrée et la sortie d'un bloc se placent du côté de l'autre bloc (droite → gauche si la cible est à droite, bas → haut si elle est en dessous, haut → bas au-dessus, gauche → droite à gauche). Ils sont recalculés à chaque affichage, jamais enregistrés. Les poignées numérotées s'adaptent aussi : le répartiteur sort par le bas, ou par le haut si la bande est au-dessus ; la somme reçoit par la gauche, ou par le haut ou le bas selon d'où arrive la bande.
- **Points d'attache choisis à la main** : un point d'attache (rond d'entrée ou de sortie, poignée numérotée) se glisse le long du bord de son bloc ; il se cale au quart, au milieu ou aux trois quarts du côté le plus proche. Le menu du lien propose aussi « Départ du lien ▸ » et « Arrivée du lien ▸ » (Automatique, Droite, Bas, Haut, Gauche). Ces choix sont enregistrés avec les positions du couloir ; « Ranger automatiquement » revient à l'automatique.
- **Une carte d'enchaînement** réunit à la demande plusieurs couloirs (par exemple une source, le bus qu'elle alimente et la sortie). Chaque couloir y garde son cadre et sa taille. Elle s'ouvre par « Ouvrir l'enchaînement jusqu'à … » sur un envoi, et elle s'enregistre (« Gérer les enchaînements… »).

### 10.2 · Navigation

- **Sélecteur de couloir** dans la barre de la vue : « Couloir : *nom* ▾ », avec ◂ ▸ pour le précédent et le suivant. La liste déroulante range les couloirs par **Sources / Bus / Sorties**, avec le nombre d'étapes actives ou de couloirs reçus, et se termine par « Masquer de cette liste… » et « Gérer les enchaînements… ».
- **On suit le signal** : chaque envoi est un **renvoi** (nœud nommé avec ↗) vers la carte de sa destination. Sur la carte d'un bus ou d'une sortie, les couloirs qui arrivent sont des **renvois rangés en colonne**, chacun nommé et cliquable : pas de peigne de fils sur un même port.
- **Sélection et survol** : la sélection garde son lien en `accent` ; le survol éclaire seulement le lien survolé, sans effacer celui de la sélection.
- Sous-titre d'un bus ou d'une sortie : « reçoit *n* » (couloirs qui arrivent), jamais « *n* envois ».

### 10.3 · Zoom et détail

- **Le zoom est optique seulement** : « − · valeur · + · Ajuster » dans l'en-tête de la carte, Ctrl + molette autour du pointeur. Il agrandit ou réduit ce qui est déjà disposé ; il ne change ni la disposition, ni le contenu des blocs, ni le repli.
- **Le niveau de détail se choisit explicitement** dans l'en-tête : « Cartes : **Complètes** / **Compactes** » (compacte = en-tête du bloc et sa valeur clé). Le choix reste visible.
- **Aucun palier automatique** lié au zoom (les seuils « en-têtes » et « replié » du § 9.4 sont supprimés).

### 10.4 · Étapes fixes contournées

- Les **étapes fixes contournées sont cachées par défaut**, sans rien changer au son (§ 9.2 bis : masquer n'est pas contourner). Une étape active est toujours affichée.
- **Trace** : un compteur dans l'en-tête (« *n* contournées masquées · Afficher ») et, sur le lien, une **pastille ambre** en pointillé portant le nombre d'étapes cachées à cet endroit.
- « Cacher les étapes contournées » (menu du fond, coché par défaut) et « Masquer toutes les contournées de ce couloir » (menu d'une étape contournée) règlent cela d'un coup.
- **Un couloir neuf** montre donc ce qui traite le signal : la source, Entrée, les étapes actives par défaut, Mix et ses destinations.

### 10.5 · Insérer ou faire apparaître une étape

- Au survol d'un lien, un **« + »** apparaît. Clic (ou clic droit sur le lien) : menu « Insérer ici ».
- Section « **Étapes fixes contournées, à leur place** » : une étape fixe garde sa place dans la chaîne du moteur. Les étapes qui tombent à cet endroit sont proposées avec « Afficher (reste contourné) » ou « Afficher et réactiver » ; les autres sont grisées avec leur place (« avant Égaliseur »).
- « **Ajouter ici depuis la bibliothèque…** » : la bibliothèque est le seul point d'accès aux traitements et aux effets VST3 ; elle s'ouvre avec cet emplacement comme cible (bandeau « Insertion à l'endroit choisi sur la carte », « Annuler la cible »). Le menu contextuel ne recopie pas la bibliothèque.

### 10.6 · Menus contextuels

Chaque objet de la carte a son menu au clic droit. L'action la plus courante est en tête ; une action impossible est grisée avec sa raison.

| Objet | Actions |
|---|---|
| Étape active | Réglages… (double-clic) · Fiche DSP · Contourner · Insérer avant ▸ · Insérer après ▸ · Remplacer depuis la bibliothèque… · Dupliquer vers un autre couloir ▸ · Retirer (grisé pour une étape fixe : « se contourne ») |
| Étape contournée affichée | Réactiver · Masquer · Masquer toutes les contournées de ce couloir · Réglages… · Fiche DSP |
| Lien | Insérer ici ▸ · Afficher les étapes masquées ici · Aller à l'origine · Aller à la destination |
| Couloir (en-tête, ligne de liste, entrée du sélecteur) | Ouvrir la carte · Ouvrir dans un enchaînement ▸ · Isoler · Muet · Solo · Renommer… · Masquer de la liste · Supprimer le bus (bus seulement) |
| Envoi ou renvoi | Aller à « destination » · Ouvrir l'enchaînement jusqu'à … · Niveau d'envoi… · Couper l'envoi · Fiche DSP de l'envoi |
| Fond de carte | Ajouter une étape ici ▸ · Cacher les étapes contournées (coché) · Cartes complètes / compactes · Ranger automatiquement · Ajuster à la fenêtre · Zoom 100 % |

Le premier clic droit de la session est annoncé une fois par l'astuce « Clic droit : actions ».

### 10.7 · Choisir ce qui s'affiche et Liste

- « **Masquer de la liste** » retire un couloir (Cue, Talkback, une source inutilisée) du sélecteur et des propositions d'enchaînement. Aucun effet sur le son ; le couloir reste accessible par la Liste.
- La présentation **Liste** est un **tableau** : une ligne par couloir, colonnes Couloir, Type, Entrées, Étapes (« *n* actives · *n* contournées »), Destinations, M / S, Dans la liste. Pas de graphe, pas de glisser-déposer de cartes. Double-clic : ouvrir la carte.
- **Rangées retirées (13 décembre 2026)** : l'ancienne présentation « Rangées » n'existe plus. Sa colonne Spectre est remplacée par la mesure posée sur un lien (§ 10.7 bis), son éditeur de destinations par « Régler les envois… » (menu du couloir ou du renvoi), son bouton « Copier Master » par « Copier les réglages de Master » (menu du couloir Cue), son glisser d'ordre par « Déplacer ▸ » et Alt + flèche sur une carte.

### 10.7 bis · Couloir vide et mesure du spectre (13 décembre 2026)

- **Couloir vide** : une source neuve n'a que l'Entrée et le Mix dans le moteur. Un étage fixe absent (`inserted` false) n'est ni dessiné ni compté ; « Insérer ici » le propose à sa place fixe, « Retirer l'étape » le sort du graphe.
- **Spectre à la demande** : « Mesurer le spectre ici » sur un lien pose une carte *Spectre* juste après l'étape d'où part le lien (point « couloir@étape »). Elle mesure le mid en tiers d'octave et n'a aucun effet sur le son. Clic droit : « Retirer la mesure ». Les points sont un réglage local de la vue ; seuls ceux des couloirs affichés sont mesurés. Pas de mesure juste à la sortie d'un répartiteur : la poser après une étape de la bande.

### 10.8 · Mise en œuvre (13 décembre 2026)

- **Fait** : tout ce qui précède, sauf les actions de la liste ci-dessous. On insère aussi en glissant une tuile de la bibliothèque sur un lien. Le glisser d'une carte la place sur la surface sans changer l'ordre audio ; l'ordre se change par le menu « Déplacer ▸ après … ».
- **Pas fait** : « Isoler » (une carte montre déjà un seul couloir). « Régler les envois… » ouvre l'éditeur de destinations.
- **Inspecteur d'une étape VST3** : « Ouvrir l'interface du plug-in » et les paramètres de l'effet (comme dans Inserts par source) ; sinon la raison pour laquelle l'effet n'est pas ouvert.
- Le menu du fond ajoute « Rétablir l'affichage par défaut des étapes » : il oublie les étapes montrées ou cachées une à une.
- Rapport : `d90ef42:docs/design/couloirs-carte-2026-12-12/proposition-b/rapport-mise-en-oeuvre.md`.
