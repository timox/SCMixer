# Couloirs : traitements indépendants et carte contenue Implementation Plan

> For agentic workers: REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Retirer l’arbre abandonné, rendre chaque traitement réellement indépendant et permettre une carte libre contenue dans les couloirs et sous-couloirs propriétaires.

**Architecture:** session.lanes reste la source de vérité audio. Chaque traitement Master/Cue possède son propre nœud ; un lecteur et un écrivain assurent uniquement les entrées/sorties. La carte expose les connexions réelles et conserve ses positions dans les réglages locaux de l’interface, séparés de l’ordre du signal.

**Tech Stack:** Qt 6.12 QML/C++, Node, SuperCollider 3.14.1, API existante de couloirs.

## Brief validé par les échanges

- Le couloir décrit un enchaînement réel, pas une présentation d’un bloc opaque.
- Un split crée des sous-couloirs propriétaires des traitements de chaque bande, puis une recombinaison explicite.
- Les cartes sont positionnables librement dans le conteneur propriétaire ; leur déplacement visuel ne modifie pas le DSP.
- Insertion depuis la bibliothèque et changement d’ordre : uniquement aux points autorisés et après confirmation du moteur. Aucun franchissement de bande par simple glissement.
- Retirer l’arbre et son ancien parcours d’édition, conserver les requêtes internes de vérification des nœuds.
- Ne pas conserver une contrainte après l’écrêteur provenant du bloc DSP groupé.

## 1. Retirer le parcours d’arbre

- [x] Retirer les entrées Arbre/Graphe audio des écrans Traitements et Moteur ; garder le modèle en couloirs.
- [x] Retirer les propriétés et instances QML devenues inutiles ; maintenir le relevé serveur utilisé par la validation interne.
- [x] Remplacer les tests du parcours abandonné par un test de l’accès initial aux couloirs, sans modifier les tests de vérité audio.

## 2. Séparer les traitements de sortie

Fichiers : sc/graph.scd, sc/lane-splitters.scd, src/sc/lane-plan.js, src/sc/commands.js, src/session/lane-steps.js, contrat du dictionnaire et tests concernés, sous engine/.

- [x] Écrire un test prouvant qu’une sortie possède un nœud distinct par traitement et permet une insertion avant l’écrêteur.
- [x] Construire chaque définition avec la seule formule de son étage, en réutilisant les formules existantes.
- [x] Utiliser un lecteur séparé, puis des traitements indépendants sur le bus privé et l’écrivain de sortie.
- [x] Adapter l’application et la vérification des plans, les ancres de split et les contrôles du dictionnaire.
- [x] Conserver les identifiants de session et les réglages ; tester restauration et refus.
- [x] Mesurer sur un serveur de test le signal avant/après, l’ordre des nœuds et la séparation réelle des bandes.

## 3. Carte libre dans les conteneurs

Fichiers : desktop/qml/panels/LaneView.qml, LaneRow.qml, LaneLibrary.qml, LanePresentation.js et tests QML.

- [x] Position initiale répartie dans l’espace disponible, déplacement libre borné au sous-couloir propriétaire.
- [x] Connexions explicites entre étapes ; départs du split reliés aux sous-couloirs étiquetés par plage et retours vers la somme.
- [x] Positions locales à l’interface ; aucun mouvement de carte ne déclenche une mutation audio.
- [x] Zones d’insertion affichées pendant le glissement, refus des autres zones et des destinations incompatibles.
- [x] Tester déplacement contenu, conservation de l’ordre, insertions valides/invalides, split imbriqué, redimensionnement et saisie des fréquences.

## 4. Livraison vérifiable

- [x] Style, tests moteur, contrôles Node et tests Qt appropriés.
- [x] Captures de la carte avec une chaîne longue et un split ; comparer aux exigences de conteneur, pas uniquement au nombre de tests.
- [x] Commits séparés du lot de correctifs 4d638ba, puis branche poussée et PR avec preuves : [PR #45](https://github.com/timox/SCMixer/pull/45), moteur 24cd88e, interface 0a19a6b.
- [x] Ne pas annoncer la carte livrée tant que les nœuds audio indépendants et les parcours souris ne sont pas validés.

## Ledger

- Premier lot de stabilisation enregistré : 4d638ba. Il ne prétend pas réaliser la carte libre.
- Sept échecs de la suite Qt complète se reproduisent à l’identique sur origin/main avec le même banc local ; détail dans docs/design/verification-refonte-2026-12-11.md.
- Ruling: le placement libre est borné au propriétaire, pas un graphe global sans règles — exigence explicite de l’utilisateur — déplacer une carte entre bandes par simple glissement serait une régression.

## Regles de conception SuperCollider

Sources verifiees : [ordre d’execution](https://doc.sccode.org/Guides/Order-of-execution.html), [Bus](https://doc.sccode.org/Classes/Bus.html), [In](https://doc.sccode.org/Classes/In.html), [Out](https://doc.sccode.org/Classes/Out.html).

- Un consommateur audio doit s’executer apres son producteur dans le meme cycle ; un Group definit un ordre, pas un calcul parallele implicite.
- L’allocation reserve des indices adjacents ; SCMixer doit verifier la largeur reelle des entrees/sorties. SC ne protege pas automatiquement les bornes d’un Bus.
- Un traitement ne choisit pas arbitrairement un bus global : le plan alloue les bus et conserve leurs ressources jusqu’a la fin des consommateurs.
- Split -> sous-couloirs -> somme obligatoire est le contrat de SCMixer, avec un nœud de sommation execute apres chaque branche.
- Les cartes SC et VST sont soumises aux memes regles de proprietaire, de compatibilite de canaux et de dependance ; leurs emplacements graphiques ne sont pas l’ordre d’execution.
- L’acquisition et l’ecrivain de destination restent les bornes du flux ; les traitements ordinaires ne sont pas bloques par l’ancien ordre fixe de SCMixer.


### Vérification finale

- Moteur : 497 cas, 495 réussis et 2 ignorés avant revue. Revue indépendante : un défaut de déplacement natif en tête identifié, reproduit puis corrigé ; les 12 tests API de couloirs passent après correction.
- Interface : 309 tests Qt Quick réussis avec les polices réelles, plus le nouveau scénario de dépôt bibliothèque valide/invalide ; 22 gardes Node réussies.
- La capture couloirs-libres montre les ports des deux bandes et leur retour à la somme. Tests souris : déplacement contenu sans mutation audio, ordre via point autorisé, refus et annulation.
- Ruling: les sept échecs du premier banc Qt sans polices ne se reproduisent plus avec SCMIXER_TEST_FONTS ; aucun échec connu n’est déduit de cet ancien banc.
- Pas d’installation ni d’essai interactif des VST3 du poste. Les validations SC utilisent des serveurs isolés.

- Vérification après revue : moteur complet 498 cas, 496 réussis et 2 ignorés, aucun échec ; contrôle C++ tst_resources réussi. Commit moteur : 24cd88e.
