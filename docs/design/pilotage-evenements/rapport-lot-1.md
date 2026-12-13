# Pilotage par les événements · rapport du lot 1 (catalogue)

## ⚙ Décisions de l'utilisateur appliquées

- Conventions `<objet>.changed` et `{ id, revision }` ; `stateChanged` gardé pour la connexion.
- Routage lu par le moteur (V7) et retrait des boutons « Actualiser » : validés, à faire au lot 3.

## Fait

- `engine/src/contract/events.js` : catalogue (nature, champs d'identité et de révision, émetteur, abonnés) et règle de convention.
- `engine/tests/events-catalog.test.js` : concordance avec `server.js`, le relais de mesures, l'OpenAPI et les abonnés Qt ; convention vérifiée pour chaque événement d'objet.
- `evenements.md` : catalogue lisible, événements proposés pour les lots 2 et 3.

## Suite

Le lot 2 peut commencer : découper `stateChanged` en `sources.changed` et `outputs.changed`, mettre à jour une seule ligne du modèle, et filtrer les rôles de mesure dans Traitements (V10).
