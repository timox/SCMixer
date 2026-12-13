# Pilotage par les événements · rapport du lot 4 (côté moteur)

- **V12** : `recordingChanged` n'est émis par le tick que si un champ affiché change (état, durée à la seconde, Mo à 0,1 près). La vérification de taille et d'espace disque reste périodique : elle surveille une ressource extérieure.
- **V13** : surveillance du PID de scsynth gardée et documentée sur la ligne : scsynth est lancé par sclang, il n'est pas un enfant de Node, aucun événement de fin n'est disponible.
- **V11** : dépend de TimoxVasio (voir rapport du lot 3).
