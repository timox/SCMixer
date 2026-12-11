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