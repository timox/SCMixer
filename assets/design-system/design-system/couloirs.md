# Couloirs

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
