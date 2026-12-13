# Pilotage par les événements · rapport du lot 2 (mises à jour ciblées)

## Fait

- **Moteur** : `sources.changed` et `outputs.changed` `{ id, revision }` (révision = génération de session, `removed` à la suppression d'une source), au catalogue et dans l'OpenAPI.
- **V1** : `StateStore::applyState` ne réannonce que les parties qui ont changé (moteur, sorties, enregistrement, analyseur). Les sources étaient déjà mises à jour ligne par ligne.
- **V7, effet de bord** : l'onglet Routage ne réinterroge plus TimoxVasio à chaque changement de session, puisque `engineChanged` n'est plus émis à chaque instantané. Le passage complet du routage au moteur reste au lot 3.
- **V10** : l'onglet Traitements suit `configurationChanged`, plus `dataChanged` : les mesures ne le recalculent plus.
- `ProcessingOverview` suit désormais les sorties et la configuration des sources : il comptait sur l'ancien `engineChanged` systématique.
- **Couloirs** (V2, V3) : déjà sur `lanes.changed` ; rien à refaire.
- **Commandes** (V3 à V5) : le lot 0 a infirmé V4 et V5 pour le succès ; V3 relève de la carte.

## Tests

- `tst_statestore` `identicalSnapshotAnnouncesNothing` : un instantané identique n'émet aucun signal ; une sortie modifiée n'émet que `outputsChanged`.
- `events-catalog.test.js` : création puis suppression d'une source par l'API annoncent `sources.changed`, révision croissante.
