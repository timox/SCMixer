# Visualisation de l’onde pré et post effets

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
