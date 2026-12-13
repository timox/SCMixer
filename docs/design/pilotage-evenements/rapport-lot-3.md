# Pilotage par les événements · rapport du lot 3 (événements manquants)

## ⚙ Point à porter côté TimoxVasio (V11)

Le moteur n'annonce `routing.changed` que pour les changements faits par SCMixer (routes Master et Cue, entrées des sources). Un changement fait dans l'interface TimoxVasio ne s'affiche qu'au prochain affichage de l'onglet Routage. Pour qu'il s'annonce aussi, TimoxVasio doit publier sur son WebSocket `/api/v1/ws` un événement de changement de configuration (`configuration.changed { configurationRevision }`, routes, pilotes virtuels, applications). Le moteur l'écoutera alors à la place de son interrogation à 250 ms.

## Fait

- **Presets (V4, V6)** : `presets.changed` ; liste suivie sans relecture après commande ; « Actualiser » retiré (PR #66).
- **Catalogue VST3 (V8)** : `vstCatalog.changed` ; minuteur de 800 ms retiré (PR #66).
- **Routage (V7)** : `GET /api/routing` (`{ processId, state }`) lu par le moteur ; `routing.changed` après chaque mise à jour du routage par SCMixer. L'onglet Routage ne s'adresse plus à TimoxVasio ; « Actualiser » retiré.
- **V9** : seules les variantes DSP peuvent changer sans action dans la vue (autre fiche du même étage, autre client) : `dspVariants.changed` ; la fiche relit la bibliothèque de son étage, sauf pendant sa propre commande. Le journal suit déjà `engineLog` (« Réessayer » n'apparaît qu'en erreur) ; l'aide est statique ; « Recharger les variantes » n'apparaît que sur une liste vide (reprise après erreur) : gardés.
