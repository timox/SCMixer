# Audit des frontières entre traitements natifs

Relecture statique de la version 0.1.34 pour préparer les inserts VST3. Un **Synth** est une instance dans l’arbre de scsynth. Une **SynthDef** en décrit le calcul. Plusieurs instances indépendantes peuvent utiliser la même définition, notamment sur Master et Cue.

| Trajet | Constat dans le moteur | Décision proposée |
|---|---|---|
| Entrée de source | Un seul nœud acquiert, lisse, compresse, applique le gain puis émet le niveau. | Première séparation : acquisition, lissage et compression. Garder le gain et le point de mesure en aval de la compression. Si le gain doit lui aussi devenir déplaçable, l’exposer comme un étage à cet emplacement avec une migration explicite de la fiche Entrée. |
| Traitements de source | EQ, passe-haut, passe-bas et transposition ont déjà leurs propres nœuds lorsqu’ils sont présents. Les filtres facultatifs utilisent un prédécesseur natif pour s’insérer. | Réutiliser ces nœuds. Calculer l’ordre des inserts à partir de la chaîne complète ; réinsérer le passe-bas doit préserver la position des instances VST voisines. |
| EQ des sources et sorties | Les trois bandes principales partagent les chemins série et d’isolation pour solo/mute. Les bandes additionnelles en cloche ou coupe-bande sont ensuite appliquées en série. | Garder la recombinaison des bandes principales ensemble. Les bandes additionnelles sont candidates à des instances d’une même SynthDef si l’on veut déplacer ou intercaler un effet entre elles. Vérifier la réponse lors d’une insertion et la continuité d’identité après suppression. |
| Compresseur multibande | Le répartiteur alimente plusieurs branches ; quand toutes les bandes sont contournées, le nœud renvoie le signal direct. | Conserver un étage de chaîne. Pour ouvrir des inserts par bande, définir un groupe avec répartiteur, branches sur bus séparés et sommateur avec chemin direct. Une simple succession de trois compresseurs pleine bande changerait le traitement. |
| Mixage de source | Le fader et le mute alimentent la spatialisation adaptée à la largeur, puis les départs Master et Cue. Le fondu de retrait est ici. | Garder cette extrémité de routage identifiable. Un insert avant Mix doit conserver le point de mesure pré-fader et affecter les deux départs. Un insert sur un seul départ demanderait une branche distincte. |
| Master et Cue | Pour chaque sortie, `mx_output_base` réunit filtre infragrave, filtre latéral, EQ, volume et clipper. Compresseur, limiteur et écrivain matériel sont déjà distincts. | Deuxième séparation : un nœud par étage de la base, mêmes définitions réutilisées sur les deux sorties. Préserver la reconstruction stéréo dans le filtre latéral, le volume avant le clipper et le routage du bus de sommation vers le bus de traitement. Garder un seul écrivain matériel par sortie. |
| Mesures et enregistrement | Les sondes pré/post observent les bus ; l’enregistrement Master et l’analyse ont leur propre cycle de vie. | Conserver des observateurs à des points explicites. Leur activation ou leur retrait ne doit pas reconstruire la chaîne d’effets. |

[SynthDefs de source et fonction EQ commune](../../engine/sc/source-defs.scd) · [Construction, remplacements et sorties](../../engine/sc/graph.scd) · [Graphe publié](../../engine/src/contract/chains.js) · [Sondes](../../engine/sc/viz.scd)

## Règle pour les futurs traitements

Un traitement série auquel on veut pouvoir accéder séparément pour le déplacer, le remplacer ou insérer un effet voisin dispose d’une identité d’étage et d’un nœud indépendant. Un traitement à branches parallèles décrit ses entrées, ses sorties et son point de recombinaison. Le catalogue associe les paramètres au nœud qui les applique, y compris lorsqu’un panneau commande plusieurs nœuds. Le moteur publie les positions disponibles à l’interface et confirme les identités actives dans scsynth.

## Validation avant migration

1. Construire les graphes de référence et candidat sur des bus de test. Comparer les échantillons, le retard et les vumètres après stabilisation puis pendant une modification. Utiliser une impulsion par canal, un signal dépassant le seuil du compresseur et un signal stéréo comportant une composante latérale. Couvrir mute/solo de bande, bypass global, gain, fader et les deux sorties.
2. Relire anciennes sessions et presets. Vérifier que les mêmes commandes API et les fiches DSP ciblent les bons contrôles. Inspecter le véritable ordre des nœuds lors d’un remplacement, lors du rappel et après une erreur. Vérifier l’absence de nœuds et de bus orphelins après suppression.
3. Recalculer le dimensionnement. Le budget actuel compte un groupe et sept Synths par source complètement équipée. La première séparation ajoute deux Synths par source ; scinder la base en cinq ajoute quatre Synths par sortie. Mesurer aussi les pics pendant la coexistence des anciens et nouveaux graphes, les bus parallèles éventuels, la mémoire RT, le CPU et les xruns. [Dimensionnement existant](../../engine/src/runtime/server-options.js)

La comparaison audio et les mesures de charge restent à réaliser. Ce rapport définit les frontières à tester avant de les proposer dans l’interface.
