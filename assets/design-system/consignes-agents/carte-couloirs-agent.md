# Consigne agent · Vue Couloirs en carte de nœuds

> **Remplacée pour l'organisation de la vue** le 12 décembre 2026, après essai : suivre `carte-couloirs-b-agent.md` (une carte par couloir, Couloirs § 10). Les règles sur les nœuds, les liens, les deux états et le pilotage par événements restent valables.

Décision de l'utilisateur du 12 décembre 2026 : la vue **Traitements › Couloirs** devient une **carte** (canevas déplaçable et zoomable) faite de **groupes**, de **sous-groupes** et de **nœuds typés**, à la manière de React Flow.

**Définitions qui font foi** : `design-system/couloirs.md`, **§ 9** (nouveau). Les § 3, 4 et 6 (disposition en lignes, carte de 126 px, rails colorés) sont **remplacés**. Les § 1, 2, 5, 7 et 8 (vocabulaire, limites, couleurs de bande, mutations, données lues) restent valables.

**Références visuelles** :

| Maquette | Fichier |
|---|---|
| Vue d'ensemble, 30 sources, zoom 60 % | `design-system/components/CarteCouloirsEnsemble/` · `rendus/CarteCouloirsEnsemble.png` |
| Master ouvert, zoom 100 % | `design-system/components/CarteCouloirsDetail/` · `rendus/CarteCouloirsDetail.png` |
| Planche commentée | `docs/design/couloirs-carte-2026-12-12/maquettes-carte.html` (+ PNG) |

Les pastilles numérotées 1, 2, 3 sur fond accent dans les maquettes sont des **annotations**, pas de l'interface.

Cette consigne **amende** `couloirs-agent.md` pour la présentation seulement. Elle ne touche ni au moteur ni au modèle de couloir.

## Règles qui ne se discutent pas

1. **Pas de style en dur.** Couleurs, tailles, rayons, polices et ombres viennent de `Theme` (jetons du thème `cible`). Une valeur manquante se signale ; on ne l'invente pas dans un QML.
2. **Graphisme actuel conservé.** Les nœuds de traitement gardent l'aspect de `LaneTreatmentCard.qml` (en-tête icône + nom + badge, deux réglages en mono, pied « Actif · Contourner · Fiche »). Ce lot change l'**organisation**, pas l'apparence des cartes.
3. **L'affichage reflète l'état réel du moteur** : un nœud, une bande, un lien n'existent à l'écran que s'ils existent dans la session lue (`GET /api/lanes`, graphes de traitement). Aucun état optimiste qui survit à un refus.
4. **Chaque réglage affiché donne accès à sa fiche DSP** (bouton « Fiche » et clic sur le réglage).
5. **Le routage appartient à TimoxVasio** : les entrées d'un couloir sont lues, jamais éditées ici.
6. Pas de push sur `main`, pas de merge. Une branche par lot, commits en français à l'impératif.

## Principe · deux états à ne jamais confondre

Décision de l'utilisateur du 12 décembre 2026, règles dans `design-system/couloirs.md` **§ 9.2 bis**. Une étape a deux états **indépendants** :

| | **Actif / Contourné** | **Affiché / Masqué** |
|---|---|---|
| Nature | État **audio**, porté par le moteur (`bypass` de l'étape, annoncé par `lanes.changed`). | Choix de **présentation**, porté par la vue. Aucun effet sur le son. |
| Commandes | « Contourner » / « Réactiver » | « Masquer » / « Afficher » |

- **Un traitement contourné peut ne plus être affiché dans le couloir** (« Masquer »). Une étape **active ne peut pas être masquée** : la commande n'existe que sur une étape contournée.
- Une étape masquée qui redevient active, quelle qu'en soit l'origine (cette vue, un preset, l'API), **réapparaît d'elle-même** à l'arrivée de l'événement.
- Masquer n'est pas supprimer : l'étape reste dans la chaîne avec ses réglages.
- **Rien ne disparaît sans trace** : compteur « *n* masquées » dans l'en-tête du groupe (clic = les montrer le temps de la consultation) ; « Afficher les étapes masquées » dans la barre de la vue.
- **Dans le code, deux propriétés distinctes**, deux noms distincts (par exemple `bypassed` pour le moteur, `hidden` pour la vue). Jamais une seule propriété ni un seul booléen pour les deux. Un test le vérifie : masquer ne change pas `bypass` côté moteur ; contourner ne masque pas.
- **Vocabulaire** : « Inactif », « Désactivé », « Activer » sont retirés (constat C3). On dit **Contournée** / **Réactiver** pour l'audio, **Masquée** / **Afficher** pour la présentation.

## Principe · la carte suit les événements du moteur

Demande de l'utilisateur du 12 décembre 2026 : SCMixer suit une logique **pilotée par les événements** (consigne générale : `pilotage-evenements-agent.md`, dont ce chantier traite les écarts V2 et V3). Pour la carte :

- **Le moteur est la seule source de vérité.** La carte se met à jour sur les événements reçus (`lanes.changed`, `laneMeter`, `laneGainReduction`, `laneSpectrum`, `sourceMeter`, `outputMeter`), pas sur la réponse d'une commande ni sur un minuteur.
- **Une commande ne redessine rien par elle-même.** Après un `POST` / `PATCH`, la vue attend l'événement qui confirme le changement. La réponse sert seulement à afficher un refus et à préparer l'annulation.
- **Mise à jour ciblée.** `lanes.changed` porte déjà `{ laneId, revision }` (`engine/src/runtime/engine-process.js`, l. 576 et 580). La carte relit et redessine **ce couloir seulement**, et ignore un événement dont la révision est déjà connue. Elle garde l'état d'ouverture, la sélection, le zoom et la position.
- **Aucune interrogation périodique** pour l'état des couloirs. Un minuteur ne sert qu'à **regrouper** des événements rapprochés (anti-rebond) ou à limiter la fréquence d'affichage des mesures.
- À la **reconnexion**, une seule relecture complète, puis retour aux événements.

## Étape 0 · Vérification (obligatoire, avant toute modification)

Vérifie chaque constat ci-dessous dans le code de `main` et dans l'application lancée. Écris le résultat dans le rapport du lot 0 sous la forme d'un tableau **constat · vérifié / infirmé · preuve (fichier:ligne, capture)**. Un constat infirmé ne se corrige pas.

| # | Constat (relevé sur la capture du 11 décembre et dans `main@5c5fc7c`) | Où regarder |
|---|---|---|
| C1 | La chaîne passe à la ligne avec des retours en diagonale pointillés. | `LanePresentation.js` `scene()` (bouclage `column === columns`), `LaneCanvasLinks.qml` |
| C2 | Les cartes font environ 200 px avec deux réglages et trois boutons. Le § 4 prévoyait 126 px. | `LaneTreatmentCard.qml` |
| C3 | Vocabulaire mélangé : « Inactif / Activer » à côté de « Contourner ». Le design system dit **Contournée** (§ 1). | `LaneTreatmentCard.qml` l. 60, 203, 215–216 |
| C4 | Les bandes sont des boîtes imbriquées côte à côte, avec des liens qui repartent en arrière. La Somme se trouve en bas, sous la barre d'aide. | `LaneRow.qml` l. 329–366 |
| C5 | Deux styles de lien coexistent : rails de couleur et traits pointillés. | `LaneCanvasLinks.qml`, `LaneRow.qml` |
| C6 | Le lien « Mix » aboutit sur « Cue » barré. | capture, `LaneDestinations.qml` |
| C7 | Les gains s'affichent en linéaire (« 1.00 », « Mélange −1.00 ») au lieu du dB. Le point décimal est la règle depuis le 24 décembre 2026. | `Theme.formatValue`, `LanePresentation.js` |
| C8 | Le répartiteur affiche une coupure à 10 Hz (bande Grave 0–10 Hz). Le moteur a pourtant 1 000 Hz par défaut pour 2 bandes (`engine/src/session/lane-steps.js`, l. 131–137). **À établir** : valeur saisie dans le champ « coupures » de `LaneLibrary.qml` (l. 213–221), erreur d'unité (kHz lu comme Hz) ou défaut côté client. | `LaneLibrary.qml`, `LaneView.qml` `insert()` l. 324–350, session enregistrée |
| C9 | Environ 60 boutons sont visibles pour deux couloirs, et le badge « SC » se répète sur chaque carte. | capture |
| C10 | La barre de la vue occupe deux rangées en plus du titre. | `LaneView.qml` |
| C11 | Aucun état « masqué » n'existe aujourd'hui : une étape contournée est toujours dessinée (carte atténuée, fond opaque). Relève aussi tout endroit où « inactif » sert à la fois d'état audio et de libellé (Console, `StripChainMap`, `SignalRoutingMap`, `ParameterControl`, `MixerWindow`). | `LaneTreatmentCard.qml` l. 60 et 89 ; `grep -rn "Inactif" desktop/qml` |
| E1 | Sur `lanes.changed`, la vue relit **tous** les couloirs (`refresh()` → `readLanes`) et compare les JSON entiers, alors que l'événement désigne un couloir et une révision. | `LaneView.qml` l. 41–58 et 466–470 |
| E2 | Après chaque commande, la vue relit tout (`refresh()` dans le rappel de `mutate()`) **en plus** de la relecture déclenchée par l'événement : deux lectures pour un seul changement. | `LaneView.qml` l. 256–310 |
| E3 | Les `Timer` de `StripChainMap.qml` (150 ms), `ProcessingOverview.qml` (120 ms) et `ProcessingWorkspace.qml` (150 ms) sont des anti-rebonds, pas des interrogations périodiques. À confirmer : qui les déclenche ? | ces trois fichiers |
| E4 | La liaison avec TimoxVasio interroge son état toutes les 250 ms pendant l'activation du routage. À établir : TimoxVasio publie-t-il des événements que SCMixer pourrait écouter à la place ? | `engine/src/runtime/timoxvasio-client.js` l. 288 et 515–535 |

Mesure aussi, sans rien changer, le **coût d'affichage** de la vue actuelle avec 30 sources (temps d'ouverture, images par seconde pendant un déplacement du canevas). C'est la base de comparaison du lot 4.

Verdict **GO / NO-GO** pour chaque lot suivant.

## Lot 1 · Modèle de présentation de la carte

Sans toucher au rendu : extrais dans `LanePresentation.js` (ou un nouveau module JS testé) une **description de la carte** à partir de `controller.rows` et `canvasConnections`.

- **groupes** : un par couloir racine (source, bus, sortie), replié ou ouvert ; contenu replié = nom, entrées ou nombre d'envois, mini-chaîne (§ 9.1) ;
- **sous-groupes** : un par bande, avec numéro, couleur de bande (§ 5), plage, état M / S ;
- **nœuds** : type `treatment | vst3 | bypassed | splitter | sum | selector | output`, poignées d'entrée et de sortie ; le répartiteur a une poignée de sortie **numérotée par bande**, la somme une poignée d'entrée **numérotée par bande** ;
- **liens** : `from`, `to`, nature (`chain | bypass | send`), sélectionné ou non.

Tests unitaires sur ces structures (sources sans traitement, 2 bandes, 3 bandes, redécoupage de niveau 2, sélecteur A/B, couloir de bus, 30 sources).

La description se **met à jour par couloir** : une fonction applique un couloir relu, à une révision donnée, sur la description existante, et rend les groupes touchés. Tests : un événement à révision connue ne change rien ; un couloir modifié ne touche pas les autres groupes ; la suppression d'un couloir de bande retire son sous-groupe. Corrige E1 et E2 s'ils sont vérifiés.

## Lot 2 · Groupes, nœuds et liens

- Groupes ouverts et repliés selon § 9.1. **Tous repliés par défaut** ; l'état d'ouverture se garde dans les réglages de la vue.
- Nœuds selon § 9.2. La **gélule contournée** remplace la carte quand l'étape est contournée ; elle est **opaque** et le lien passe **dessous**.
- Liens selon § 9.3 : fins et neutres (`textDisabled`), coudes arrondis, pointillé pour le passage dans une étape contournée, `accent` pour le seul lien sélectionné ou survolé. **Suppression des rails colorés.** La couleur de bande ne sert plus qu'aux pastilles numérotées.
- Passage à la ligne **permis** quand la largeur manque : le lien revient au début de la rangée suivante, en neutre.
- Sous-groupes de bande : cadre pointillé, onglet sur le bord haut (pastille numérotée, nom, plage, M / S), disposés **côte à côte sous le répartiteur**, la somme en dessous.
- Vocabulaire : « Contourner » / « Réactiver », état « Contournée » (corrige C3 si vérifié).
- **Masquage** (§ 9.2 bis) : commande « Masquer » dans le menu contextuel d'une gélule contournée, lien qui traverse sans gélule, compteur « *n* masquées » dans l'en-tête, « Afficher les étapes masquées » dans la barre. Réapparition automatique quand l'étape redevient active. La mini-chaîne d'un groupe replié n'affiche pas les étapes masquées.

## Lot 3 · Échelle de 30 sources

- **Envois tracés seulement pour le groupe sélectionné ou survolé.** Les autres se résument au compteur « *n* envois » du groupe de destination (§ 9.4).
- Recherche « Filtrer les couloirs » et filtres « Tous », « Avec traitements », « Muets / solo » avec leur compte.
- Mini-carte (bas droite) et commandes de zoom (bas gauche : −, valeur, +, « Ajuster », « Tout replier »). Réutilise ce qui existe (`GraphMapControl.qml`, `view.zoomAt`) avant d'écrire du neuf.
- **Zoom sémantique** : sous 70 %, les nœuds n'affichent que leur en-tête ; sous 50 %, les groupes ouverts se dessinent repliés.
- Barre de la vue sur **une seule rangée** (§ 9.5), avec la bascule « Carte / Liste ».

## Lot 4 · Mesure et nettoyage

Refais la mesure de l'étape 0 avec 30 sources et compare les deux. Retire le code devenu mort (rails, disposition en lignes) seulement s'il n'est plus utilisé, en le prouvant par une recherche. Captures avant / après dans le rapport.

## ⚙ Points qui demandent une décision ou du code (à signaler, pas à trancher)

- **Moteur de graphe QML.** React Flow ne s'utilise pas en Qt Quick. Deux voies :
  - **QuickQanava** (bibliothèque de graphe pour Qt Quick, BSD) ;
  - un **canevas maison**, en prolongeant `LaneCanvasLinks.qml` (Shapes) et la navigation déjà présente.

  **Ne choisis pas.** Le lot 0 compare les deux sur : licence, compatibilité Qt 6 et style Basic, dépendance de build Windows, capacité à respecter les jetons sans style en dur, coût de 30 groupes. Il présente ensuite la comparaison à l'utilisateur, qui décide.
- **Disposition automatique** des groupes et des nœuds : algorithme simple maison, ou bibliothèque de mise en page. À proposer, pas à trancher.
- **C8** : si la coupure à 10 Hz vient d'un défaut ou d'une unité mal lue, la correction touche le client ou le moteur. Signale-la, avec la preuve, avant de corriger.
- **C7** (dB) touche le formatage commun (`Theme.formatValue`), utilisé ailleurs que dans la carte. Signale l'étendue avant de le changer.
- **Où garder l'état « masqué »** : dans les réglages locaux de la vue (propre à ce poste) ou dans la session (suit les presets et les autres postes, mais demande un champ côté moteur qui n'a aucun effet audio). Présente les deux à l'utilisateur ; ne choisis pas.
- **Étendue hors de la carte** (C11) : la même distinction vaut partout où une étape est montrée (Console, mini-chaînes, carte des signaux). Liste ces endroits dans le rapport du lot 0 ; ce chantier ne corrige que la carte.
- **Lecture d'un seul couloir.** Si l'API n'offre pas de lecture d'un seul couloir, la mise à jour ciblée demande une route moteur. Signale-le ; en attendant, relis tout mais n'applique que le couloir désigné.
- **E4** : remplacer l'interrogation de TimoxVasio par des événements dépend de TimoxVasio. Ne touche pas à `timoxvasio-client.js` dans ce chantier.
- **Le reste de l'application** relève de `pilotage-evenements-agent.md`. Ce chantier ne traite que la carte.

## Rapport attendu

Un fichier par lot dans `docs/design/couloirs-carte-2026-12-12/` (`rapport-lot-0.md`, `rapport-lot-1.md`…) : tableau de l'étape 0, ce qui a changé (fichiers), captures, tests passés, réserves. Les points ⚙ sont regroupés en tête du rapport du lot 0.
