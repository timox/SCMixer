# Visualisation de l’onde pré et post effets

## Comparer une source avant et après les effets

[![Onde réelle de Renoise avant et après les effets, avec le spectre Master en mode M/S](images/scmixer-mesures-cible-ms.png)](images/scmixer-mesures-cible-ms.png)

*La boucle Renoise alimente réellement les deux tracés. Le spectre reste celui du Master ; l’onde suit la cible Renoise. Le manifeste de l’installation photographiée déclare SCMixer 0.2.13. [Provenance](captures.md).*

Ouvrez **Mesures → Mesures par cible** et choisissez une source dans **Cible**. Désactivez **Suivre la sélection de Traitements** pour garder cette source à l’écran quand vous changez de couloir.

Dans **Onde avant / après**, cliquez sur **Afficher l’onde** si la collecte est arrêtée. Choisissez **4 /s** pour actualiser le tracé quatre fois par seconde ou **flux** pour suivre la cadence du flux. Lancez la lecture d’un passage court puis cliquez sur **Figer l’image**. Le tracé en pointillés représente l’entrée de la source et le trait continu le signal après les effets. Le fader et la balance interviennent ensuite. Vous pouvez donc baisser le fader sans modifier ces deux tracés.

## Lire le spectre du Master

Même si vous choisissez Renoise comme cible, seul le panneau **Onde avant / après** suit cette source. **Spectre Master** continue d’afficher le mix principal. Pour isoler une bande ou un effet de la source, [placez une sonde dans son couloir](guide-couloirs.md#3-mesurer-une-bande).

[![Spectre réel par tiers d’octave en mode M/S avec un repère de passe-haut latéral à 423 Hz](images/scmixer-mesures-cible-ms.png)](images/scmixer-mesures-cible-ms.png)

Dans cette session réelle, les niveaux proviennent de la boucle Renoise. En **M/S**, les barres représentent le centre et la courbe bleue les côtés. Les petits traits blancs indiquent les crêtes maintenues. La ligne orange marque la fréquence du passe-haut latéral, réglée ici à 423 Hz. Passez en **G/D** pour comparer les canaux gauche et droit.

[![Spectre Master en mode G/D avec les crêtes maintenues et l’onde de Renoise](images/scmixer-mesures-cible-gd.png)](images/scmixer-mesures-cible-gd.png)

*Les barres représentent le canal gauche et la courbe bleue le canal droit. Changer ce mode d’affichage ne modifie pas le mix ni les traitements.*

[![Onde Renoise figée avant et après les effets pendant que le spectre Master reste actif](images/scmixer-onde-avant-apres-figee.png)](images/scmixer-onde-avant-apres-figee.png)

*Figer l’image arrête l’actualisation de ce tracé, pas la lecture audio. Cliquez sur **Reprendre le direct** pour retrouver l’onde animée. Les tracés montrent un instant réel ; un décalage temporel ou un changement d’amplitude ne mesure pas à lui seul la qualité du traitement.*

Pour vérifier quels traitements sont actifs sur la sortie principale, ouvrez **Mesures → Vue Master** et consultez les voyants de la chaîne au-dessus de l’analyseur.

## Activer la sonde par API

`PUT /api/sources/{id}/viz` reçoit `{"enabled":true}` ou `{"enabled":false}`. La réponse et les événements `stateChanged` publient l’état confirmé dans `vizEnabled`. `vizIndex` identifie une activation sur le canal binaire. Il vaut `null` lorsqu’elle est désactivée. Le choix est propre à l’exécution du moteur et la collecte s’arrête au redémarrage, à la suppression de la source ou à la désactivation explicite.

La sonde pré lit les entrées de la source avant son groupe. La sonde post lit son bus privé après les effets, avant fader, balance et sommation Master/Cue. Chaque sonde moyenne les canaux de la source, y compris les sources mono et multicanales.

## Canal binaire

Le WebSocket en lecture seule `/api/ws/viz` transmet la télémétrie. Chaque message est une fenêtre indépendante, sans garantie de livraison. Seul le canal d’état JSON `/api/ws` confirme les réglages. L’interface ne déduit jamais l’activation de l’arrivée d’une trame. Le canal binaire accepte les clients locaux natifs et refuse les origines web externes.

| Octets | Type little-endian | Contenu |
|---|---|---|
| 0–1 | uint16 | `vizIndex`, publié dans l’état de la source |
| 2 | uint8 | Position, 0 avant et 1 après |
| 3 | uint8 | Réservé, zéro pour ce format |
| 4–5 | uint16 | Nombre de paires |
| 6… | float32 | Minimum puis maximum pour chaque colonne, de la plus ancienne à la plus récente |

Une trame contient 512 paires et occupe 4 102 octets. Les deux positions sont relevées à 12 Hz dans une fenêtre de 2 048 échantillons. scsynth renvoie deux lectures `/b_getn` de 1 024 échantillons par buffer pour garder chaque réponse sous 8 Kio. Les lectures et la lecture des deux curseurs sont groupées sur le même bloc du serveur. Le service parcourt le buffer à partir du curseur et réduit chaque groupe de quatre échantillons à ses extrema.

Le service n’encode et ne diffuse aucune trame sans client prêt. Il saute les fenêtres qui arriveraient derrière une écriture en attente. Côté Qt, seul un panneau visible s’abonne à son index. Côté SuperCollider, désactiver la collecte supprime les deux sondes, les deux buffers, le bus de contrôle et la routine associés à la source.
