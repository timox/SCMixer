# Architecture proposée pour les effets VST3

Point de départ : SCMixer 0.1.34, commit `0bfcde7`. Cette proposition prépare une expérimentation sous Windows. La première mesure à réaliser est le passage du signal à travers un effet stéréo, avec rappel de son état après fermeture. La présence d’un fichier VST3 sur disque établit uniquement que le fichier existe.

## Parcours de référence

Depuis **Traitements**, sélectionner Renoise, ajouter **Fuse Compressor** avant **Mix**, ouvrir sa fenêtre, modifier un réglage puis comparer les deux ondes dans **Mesures**. Sauvegarder un preset, fermer, rappeler le preset et vérifier le réglage ainsi que l’effet sur le signal. L’onglet **Plug-ins** permet de découvrir les effets disponibles et de retrouver chaque instance dans sa chaîne. Le traitement continue quand on change d’onglet.

## Responsabilités

| Partie | Responsabilité | Vérification |
|---|---|---|
| SuperCollider et son extension hôte | Instancier l’effet sur le bus de la source, ouvrir l’éditeur, lire et restaurer l’état, signaler perte de l’instance ou latence | Nœud présent au bon endroit, ouverture confirmée par le contrôleur, réponse audio mesurée |
| Service Node | Publier le catalogue de cette machine, orchestrer les mutations de chaîne, conserver le dernier état confirmé et les données de rappel | Réponses API, ordre du graphe et relecture après redémarrage |
| Qt | Parcourir le catalogue, choisir source et emplacement, afficher l’état et ouvrir l’éditeur via l’API | Même instance sélectionnée depuis l’onglet et depuis la chaîne, y compris si l’effet est utilisé deux fois |

Une installation du plug-in correspond à un modèle disponible sur la machine. Chaque insertion crée une instance avec ses propres réglages. La fiche DSP décrit le nœud hôte commun. La fiche de l’instance ajoute les paramètres effectivement publiés par le plug-in et indique les informations que l’éditeur ne fournit pas. Cette organisation évite un adaptateur et un panneau spécifiques à chaque marque.

## Contraintes imposées par le graphe actuel

- L’API présente neuf étages sur une source. Entrée, Lissage et Compresseur d’entrée s’exécutent dans le même Synth. Le moteur doit annoncer les positions accessibles. Un interstice dessiné entre deux libellés ne garantit pas une position d’insertion audio. [Ordre publié](../../engine/src/contract/chains.js) · [SynthDefs](../../engine/sc/source-defs.scd)
- Pour l’essai, placer l’instance dans le groupe de la source entre le compresseur multibande et Mix. La sonde post lit déjà le bus privé après ce groupe. Faire varier le gain de l’effet doit modifier le tracé post ; faire varier le fader doit le laisser identique. Pour plusieurs instances, conserver l’ordre explicite dans chaque intervalle, y compris après retrait ou remplacement d’un filtre natif. [Graphe](../../engine/sc/graph.scd) · [Sondes](../../engine/sc/viz.scd)
- Un accusé de réception de commande et la présence du Synth hôte ne prouvent pas que le plug-in a ouvert son état. Attendre la confirmation du contrôleur pour annoncer le succès. Si l’opération échoue, garder la chaîne précédente et associer l’erreur à l’instance concernée. La découverte des plug-ins ne doit pas immobiliser la file qui pilote la console. [File de commandes](../../engine/src/runtime/command-queue.js)

## Passage du prototype à l’intégration

### Ouvrir des points d’insertion dans l’entrée

La fusion des trois étages est un choix de la version 0.1.34. Pour permettre un VST entre le lissage et le compresseur, la cible proposée est de scinder ce Synth. Conserver l’ordre exact :

1. Acquisition matérielle par `SoundIn` avec `input.mul` et `input.add`, puis écriture sur le bus privé.
2. Lissage seul, à la largeur de la source.
3. Compression d’entrée avec la même détection liée entre les canaux, puis application de `input.gain` et émission du vumètre source au point actuel.

Les trois nœuds restent ordonnés dans le même groupe. La séparation ouvre deux positions supplémentaires. Garder les clés des sessions, des presets et des commandes Qt : un changement de la section Entrée qui porte à la fois sur `mul/add` et `gain` doit mettre à jour les deux nœuds concernés dans le même bundle. Décrire ce partage dans le dictionnaire et conserver un seul émetteur de vumètre pendant le remplacement d’une source.

Avant d’activer ces positions dans l’API, comparer les sorties des graphes fusionné et séparé pour le même signal en mono, stéréo et multicanal. Inclure un gain différent de l’unité et un compresseur actif, vérifier le vumètre, le retard, le rappel de preset, la consommation de nœuds et la charge par source. Cette comparaison doit fonctionner indépendamment de la présence d’un VST.

### Étapes de validation

1. **Banc isolé.** Charger l’extension avec le SuperCollider distribué. Utiliser un signal connu et un effet de test reproductible, puis essayer Fuse Compressor sur cette machine. Relever versions, largeur, fréquence, taille de bloc et latence mesurée. Tester ouverture, fermeture et arrêt inopiné de l’instance.
2. **Chaîne et rappel.** Ajouter deux instances du même effet avec des réglages différents. Vérifier leur ordre avec deux traitements dont le résultat dépend de l’ordre. Tester bypass, retrait, rappel, plug-in absent et reprise après erreur. Comparer les anciennes sessions et les anciennes installations sans extension.
3. **Interface.** Raccorder le catalogue, les cibles et les points d’insertion fournis par l’API. Vérifier le parcours clavier, les panneaux détachés et l’ouverture de l’éditeur depuis les deux vues. Un espace personnel déjà nommé « Plug-ins » doit retrouver son contenu.
4. **Distribution.** Vérifier l’installation sur une machine propre, les binaires nécessaires à l’isolation, les licences et la mise à jour depuis la 0.1.34. L’utilisateur conserve ses propres plug-ins et licences.

L’essai stéréo n’impose aucune conversion à une source multicanal. Avant d’étendre le périmètre, décider du routage des paires, du sidechain et de la compensation de latence entre sources à partir des mesures. Les instruments VST3 demanderaient aussi un contrat MIDI. Ces choix restent ouverts.

## Études détaillées

- [Hôte audio et déploiement](hote.md)
- [Essais Windows de gel, d’éjection et de rappel](qualification-hote.md)
- [Contrat API et persistance](contrat.md)
- [Interface Qt](interface.md)
- [Maquette de la vue du graphe dans Traitements](maquette-graphe.md)
- [Routage proposé pour alterner deux chaînes](alternance-chaines.md)
