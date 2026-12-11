# Vérification de la refonte et du panneau VST · 11 décembre 2026

Base examinée : main de SCMixer après la livraison 0.2.3. Vérification du code et des références ; aucun verdict de conformité visuelle de l’application installée.

## Travaux retrouvés

| Travail | Commit | Présent dans main |
|---|---|---|
| Direction cible, études et maquettes | 39b4db8 | Oui |
| Cartes des couloirs, fond pointillé, contournement | 8b96330 | Oui |
| Intégration de la direction cible | 96faa27 | Oui |
| Colonne Spectre inspirée de SIDbase | 3baaeca | Oui |

La branche design/systeme-v3 n’est pas un ancêtre direct de main. Une comparaison des chemins sous assets/design-system ne trouve toutefois aucun fichier de cette branche absent de main. Ne pas confondre absence d’ascendance directe et perte des fichiers.

18 planches PNG avec leurs 18 sources HTML sont conservées dans assets/design-system/maquettes, en plus des quatre maquettes de direction cible. Le [catalogue](projets-inspiration.md) donne les liens. Aucun élément supprimé n’a été retrouvé par la recherche des suppressions dans l’historique disponible de ces dossiers.

## Écart de parcours avec la maquette des couloirs

La maquette 02-couloirs présente plusieurs chaînes en cartes simultanément. Le code courant ouvre une liste de couloirs ; ouvrir une entrée affiche ensuite sa chaîne et ses bandes. Le filtre detailRows limite les rangées à cette racine. Le parcours liste/détail existe depuis la base 303fb34 ; la refonte graphique ne l’a pas remplacé par la composition globale de la maquette.

Les cartes à trois zones, le fond pointillé et les fils de contournement sont présents dans LaneRow.qml et LaneView.qml. Le Spectre est facultatif. Leur présence ne suffit pas à valider la lisibilité ou la conformité du rendu installé. L’écart liste/détail doit être traité comme un écart d’intégration de la maquette, sans annoncer une PR perdue sur cette seule base.

## Référence de source périmée dans VST

Le libellé du catalogue dépend de VstSourcePanel.sourceName, lui-même copié du modèle des sources. Aucun nom concret de source n’est écrit dans les composants VST examinés. Le panneau ignorait les changements de données lorsqu’il était masqué, alors que le catalogue continuait à lire sa sélection.

Un test avec le vrai StateStore reproduit le défaut : après renommage à panneau masqué, le catalogue conserve l’ancien nom. Le panneau écoute désormais configurationChanged, signal du modèle émis après les changements de configuration, y compris renommage et suppression. Les mesures seules ne déclenchent pas cette synchronisation.

Test Qt avant correction : ancien nom conservé, échec attendu. Après correction : les 16 cas du fichier tst_vstinserts.qml passent, dont renommage masqué et suppression de la dernière source. Cela démontre le défaut du code ; le nom exact vu par l’utilisateur reste à confirmer pour rattacher son observation à ce cas.

## Préalables et limites

- Références de conception consultées : direction cible, CibleCouloirs, règles de l’audit des onglets. GO pour le correctif de synchronisation ; aucune refonte graphique supplémentaire effectuée.
- Aucun changement des traitements, limites audio, sessions ou routages.
- Les maquettes sont indexées avec leurs sources ; aucune nouvelle proposition graphique ne remplace les décisions existantes.
- La comparaison visuelle de l’application installée et les essais audio restent à faire.

## Correctifs sur cette branche

- Traitements ouvre maintenant les couloirs ; la vue globale affiche les racines et leurs bandes ensemble. La liste et le détail d’un couloir restent accessibles, avec retour explicite à Tous les couloirs.
- Les faders utilisent la hauteur disponible avant de déclencher un défilement. Les zones de mixage et de sorties se basent sur la hauteur minimale réelle de leurs commandes.
- La fermeture attend la confirmation de la commande d’arrêt du moteur. Pendant un démarrage ou un arrêt en cours, elle attend la fin de la transition. Un refus garde la fenêtre ouverte et affiche l’erreur.
- Le relevé du graphe audio accepte l’absence de l’hôte VST3 : sa table facultative n’est plus parcourue lorsqu’elle vaut nil. Le défaut keysValuesDo a été reproduit avec le vrai sclang, puis corrigé et testé avec et sans hôte.

Ces changements ne sont pas encore installés sur le poste. Les tests utilisent des états simulés pour l’interface et une instance sclang isolée pour le relevé ; ils ne changent pas la session audio en cours.
## Vérifications du premier lot de corrections

- Moteur : 491 tests, 489 réussis et 2 cas spécialisés ignorés.
- Traitements : 66 tests Qt Quick réussis, dont les six saisies de coupures.
- Console : 19 tests réussis ; inserts VST : 16 réussis ; fermeture : trois scénarios réussis.
- Gardes Node de l’interface : 22 tests réussis ; Prettier et ESLint réussis.
- Suite Qt Quick complète : 299 réussites et 7 échecs. Les mêmes 7 échecs se reproduisent sur une archive inchangée de origin/main avec le même banc Qt : deux cas de barre d’enregistrement étroite, deux de Diagnostic étroit, deux de paires de source et un de liste noire VST. Ils ne sont pas déclarés corrigés par ce lot.

Le placement libre, la représentation des branches et la séparation des nœuds Master font l’objet de la suite du travail ; la vue globale seule ne les réalise pas.

## Deuxième lot : couloirs et nœuds indépendants

La carte remplace le parcours d’arbre. Les cartes ordinaires sont déplaçables visuellement dans leur propriétaire ; les bandes sont des conteneurs imbriqués. Leurs ports d’entrée et de sortie relient explicitement répartiteur, branches et somme. Les positions sont locales à l’interface et ne changent pas les plans audio. Les insertions et changements d’ordre utilisent les points autorisés publiés par le moteur, pour SC comme VST3.

Les sorties utilisent un lecteur, cinq traitements indépendants et un écrivain ; les formules existantes sont conservées. Les dictionnaires, ports compilés, sondes de réponse et estimations de ressources suivent cette séparation. Un test scsynth vérifie l’ordre réel avec un split avant volume, deux bandes et leur somme ; les rendus NRT vérifient les réponses mesurées.

Validation : moteur 497 cas, 495 réussis et 2 ignorés ; Traitements 63 réussis ; gardes interface 22 réussis ; formatage et lint réussis. Une régression supplémentaire vérifie le déplacement natif en tête de sortie et son annulation (12 tests API de couloirs réussis). La revue indépendante a identifié ce défaut avant livraison ; il est corrigé.

La compilation Qt Windows réussit. La capture hors écran contrôle les cadres de bandes et les connexions ; aucune installation ni modification de la session audio active n’a été effectuée. La validation audio interactive avec les VST3 installés reste à faire.


La suite Qt complète du second lot, exécutée avec SCMIXER_TEST_FONTS pointant vers desktop/resources/fonts, passe : 309 cas, aucun échec. Les sept défauts observés lors du premier passage sans les polices réelles ne se reproduisent pas avec ce banc correctement configuré ; ils ne sont donc pas comptés comme défauts résiduels du produit. Le test supplémentaire de dépôt bibliothèque sur connexion passe aussi, avec refus du dépôt au centre d’une carte.


![Carte de test avec deux bandes et somme](../images/scmixer-couloirs-libres.png)

Le contrôle C++ des ressources passe également, dont la sérialisation de after:null lors d’un déplacement en tête de sortie.

Après correction de revue : suite moteur complète 498 cas, 496 réussis, 2 ignorés, aucun échec.


## Suivi : panneaux communs et zoom

La bibliothèque et l’inspecteur reprennent Zone et Panneau de l’ancienne présentation : séparateurs redimensionnables, repli, onglets latéraux et détachement. Le modèle d’arbre n’est pas réintroduit. La carte centrale reçoit le zoom − / + / 100 % et Ctrl + molette ; son échelle ne change ni les positions logiques ni l’ordre audio. Les transformations de coordonnées restent prises en charge par mapToItem/mapFromItem pour les dépôts.

Préalables : branche fix/canvas-zoom-panels issue de main 1353157 ; thème généré et direction cible existants. Réutiliser les panneaux communs est la demande explicite de l’utilisateur, confirmée par sa capture de l’ancien écran. Aucun nouveau choix de routage ou limite audio.

Diagnostic de l’installation consultée le 11 décembre : components.xml et engine/release.txt annoncent encore 0.2.3 ; scmixer.exe lancé vient de Program Files/SCMixer et date du 10 décembre à 23:54. Cette installation précède la PR #45 et la prérelease 0.2.4. L’API du moteur actif publie également src-1, nom renoise : ce nom n’est pas uniquement une copie périmée du panneau. Aucune source du poste n’a été supprimée durant le diagnostic.

Le test de sélection VST couvre maintenant aussi la suppression de la source sélectionnée avec une autre source restante, à panneau masqué. Le test souris des panneaux couvre séparateurs, repli, détachement, zoom par boutons et Ctrl-molette, sans mutation audio.

![Panneaux communs autour de la carte](../images/scmixer-couloirs-panneaux.png)

Validation du suivi : 311 tests Qt Quick réussis, 22 gardes Node réussies et compilation Windows réussie. La revue indépendante n’a relevé aucun défaut important ; le test Ctrl-molette a ensuite reproduit une interception par le viewport, corrigée en plaçant son gestionnaire sur la carte elle-même.

Avant push du suivi : suite moteur complète 498 cas, 496 réussis et 2 ignorés, aucun échec.
