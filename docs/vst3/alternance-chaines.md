# Alterner deux chaînes sur une source

Proposition pour une évolution de Traitements. Exemple : comparer EQ → compresseur à compresseur → EQ sur Mixxx. Les deux chaînes reçoivent la même acquisition. Chacune peut réutiliser son bus entre ses effets série. Le fader et les départs Master/Cue restent communs en aval du sélecteur.

```text
Acquisition ──→ bus d’entrée commun, lu par A et B
                       │
                       ├─→ Groupe A · EQ → Compresseur ──→ bus A ──┐
                       │                                          ├─→ Sélecteur A/B → Mix → Master et Cue
                       └─→ Groupe B · Compresseur → EQ ──→ bus B ──┘
```

Le premier Synth de chaque branche lit l’entrée commune et écrit sur le bus de sa branche. Les Synths suivants traitent ce bus sur place. Si les deux groupes tournaient sur le même bus avec `ReplaceOut`, le second recevrait le résultat du premier : on obtiendrait deux chaînes en série. Les sorties privées rendent possible une commutation, ou ultérieurement un fondu, sans perdre les signaux distincts.

## Ce que la GUI peut imposer

- **Une seule description du graphe** pour construire le trajet audio et l’afficher. Chaque groupe possède des nœuds ordonnés ; chaque connexion précise le bus, le sens et la largeur. L’API vérifie les largeurs, la présence de la chaîne cible, l’ordre producteur/lecteur et l’absence de cycle pour ce mode de routage.
- **Un choix de chaîne distinct de la sélection visuelle**. Examiner ou modifier B dans l’inspecteur ne change pas la chaîne entendue. Une commande « Écouter B » demande le basculement ; le voyant de sortie suit la route confirmée. Un refus laisse A audible et présente l’erreur près de B.
- **Un seul Mix par source**. Les deux groupes se rejoignent avant le fader, la balance et les départs. La sonde post peut ainsi rester sur le signal sélectionné avant Mix ; les vumètres propres aux branches seraient des sondes supplémentaires.

## Choix audio à valider

Le sélecteur de sortie permet de garder les deux chaînes en fonctionnement, avec leur historique et leur coût CPU. Suspendre la chaîne inactive économise du calcul, mais son compresseur, ses délais ou sa réverbération peuvent avoir besoin de temps pour retrouver leur état. Une bascule immédiate peut produire un clic ; un fondu entre chaînes de latences différentes peut provoquer un filtrage temporaire. Décider du mode de transition et de la politique de veille après écoute, sans les figer dans la maquette.

Le premier essai devra identifier un signal différent sur A et B, vérifier que les deux branches lisent la même entrée, qu’une seule alimente Mix en régime établi et qu’un échec d’ouverture de B préserve A. Le routage A/B reste à implémenter.
