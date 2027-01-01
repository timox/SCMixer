# Atelier des circuits : maquettes reliées à l'API

Ces maquettes montrent comment construire un circuit, un composant et sa présentation **uniquement par l'API Circuit** (PR #387). Elles ne simulent rien : chaque commande part vers un vrai moteur, et l'écran ne change qu'avec sa réponse ou son événement.

« Maquette » désigne ici ces écrans d'étude. Le document de mise en page enregistré par `PUT /api/models/{id}/layout` est appelé **disposition**.

## Lancer

Depuis la racine du dépôt, après `npm ci` dans `engine/` :

```
node docs/maquettes/circuit-api/serveur.mjs
```

Ouvrir ensuite http://127.0.0.1:3200. Sans argument, le moteur d'essai n'a pas d'audio et ses données sont temporaires. Pour utiliser un moteur déjà lancé, ajouter son adresse (`http://127.0.0.1:3100`) : ses circuits sont alors réellement modifiés.

## Écrans

| Écran | Capture |
|---|---|
| Accueil : créer ou rouvrir un circuit | [0](captures/0-accueil.png) |
| Circuit vide, avec son point d'insertion | [1](captures/1-circuit-vide.png) |
| Composition Faust en brouillon, puis refusée pour une boucle | [2](captures/2-composition-brouillon.png), [3](captures/3-composition-refusee.png) |
| Insertion sur un port du graphe | [4](captures/4-insertion.png) |
| Exercice « quatre bandes » terminé | [5](captures/5-quatre-bandes.png) |
| Opérations affichées sur les commandes, journal des échanges | [6](captures/6-operations-journal.png) |
| Valeur refusée, version périmée | [7](captures/7-valeur-refusee.png), [11](captures/11-version-perimee.png) |
| Disposition du panneau, puis publication | [8](captures/8-presentation.png), [9](captures/9-presentation-publiee.png) |
| Retrait d'un répartiteur avec ses conséquences | [10](captures/10-retrait.png) |

## Comment le passage par l'API est imposé

- `api.js` est le seul fichier qui parle au moteur. Il reçoit un nom d'opération et prend l'adresse et la méthode dans le contrat servi par `/api/openapi.json`. Une opération absente du contrat ne peut pas partir.
- Un bouton ou un champ doit déclarer une opération (`data-operation`) ou une saisie locale (`data-vue`). Sinon, sa construction échoue.
- Les documents reçus sont figés en mémoire : l'écran ne peut pas les modifier.
- Chaque commande joint la dernière version confirmée. Une valeur demandée reste distincte de la valeur confirmée. Un refus s'affiche tel quel, sans nouvel essai.
- Moteur coupé : toutes les commandes sont bloquées.
- `node docs/maquettes/circuit-api/verifier.mjs` contrôle l'accès unique et compare les opérations citées au contrat.

Trois choses restent locales et sont signalées comme telles : la navigation, la saisie en cours, et les brouillons de composition ou de disposition avant leur envoi.

| Ce qui s'affiche | Autorité |
|---|---|
| Graphe, réglages, contournement, version | document du circuit (`PresetStore`, par `CircuitSupervisor`) |
| Plages, unités, aide, liste des composants | `getParameters`, `listFaustPrimitives`, `listFaustCompositions` et définitions du circuit |
| Panneau | disposition enregistrée, avec sa propre version |
| Position des blocs à l'écran | calculée, jamais enregistrée |

## Ce que l'API ne permet pas encore

Constats faits en branchant ces écrans sur le moteur du 1er janvier 2027.

| Manque | Conséquence dans l'interface |
|---|---|
| Un circuit créé sans `draft: true` n'a aucun nœud de passage, donc aucun point d'insertion. | Impasse : rien ne peut y être inséré par l'API Circuit. La maquette crée toujours un brouillon. |
| Un brouillon non enregistré n'apparaît pas dans `GET /api/models`, et rien n'indique qu'il reste des changements à enregistrer. | Impossible d'avertir avant de quitter. |
| 17 opérations n'ont pas d'`operationId`, dont la liste, l'ouverture et l'enregistrement des circuits, l'écoute, l'export et la compilation. | Elles sont désignées par leur adresse, ce qui fragilise les clients générés. |
| Les coupures d'un répartiteur ne sont plus modifiables après insertion. | Il faut le retirer, avec tout le contenu de ses branches. |
| Retirer un répartiteur retire aussi ses branches, sans que la réponse ou la documentation le dise. | La maquette calcule et annonce la liste avant de confirmer. |
| Aucune opération pour déplacer ou renommer un composant, renommer un circuit, ou annuler. | Ces commandes n'existent pas dans la maquette. |
| Le dosage Wet/Dry est réglable, mais sa définition publie `parameters: []`. | Sa plage est lue dans le schéma d'insertion. |
| Une valeur hors plage renvoie « DSP Faust natif ou profil invalide », sans le réglage ni les bornes. | La maquette ajoute la plage publiée sous le champ. |
| L'exemple Micro-silences publie des plages jusqu'à 5 592 404 ms. | Un curseur y est inutilisable : le champ numérique reste seul. |
| `constants` fige un réglage ; rien ne permet de le masquer sans le figer. | Une seule case, libellée selon son effet réel. |
| Un panneau est commun à toutes les instances d'une même définition. | L'écran indique le nombre d'instances concernées. |
| `models.changed` annonce un changement sans donner le circuit. | Un changement venu d'une autre fenêtre impose une lecture. Nos propres commandes n'en déclenchent pas. |

La publication d'un sous-circuit, l'éjection à chaud et la qualification sont décrites dans le contrat mais pas réalisées. Elles n'ont donc aucune commande ici. Écoute, export et compilation existent, mais ne sont pas couverts par ces écrans.

## Essais réalisés

Parcours complet dans Chromium sous Linux, avec le moteur sans audio : création, composition, insertion des quatre bandes et de leurs dosages, réglage, contournement, présentation, enregistrement, réouverture et retrait. Trois refus réels ont été provoqués (boucle, valeur hors plage, version périmée), ainsi qu'un changement depuis une seconde fenêtre et une coupure du moteur. Non essayés : Windows, le rendu audio et un lecteur d’écran.
