# Sources définies par paires d'entrées nommées · instructions

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12, moteur Node + SuperCollider). Les lots de restructuration sont faits (thème en rôles, style « SCMixer », couche de ressources). Référence visuelle fournie avec cette consigne : `maquette-6-source-paires.png` et `maquette-6-source-paires.html` (HTML autonome). Point de départ : le dialogue « Modifier src-10 » (capture du 4 décembre 2026, 00 h 29) et `desktop/qml/panels/SourceDialog.qml`.

## Le besoin

Aujourd'hui une source est un bloc **contigu** d'entrées : `firstChannel` + `width` (« premier canal 9, largeur 2 » = entrées 9 et 10). L'utilisateur veut désigner **explicitement des paires stéréo**, en ajouter autant qu'il veut (9–10, 11–12, 13–14…, contiguës ou non) et **nommer chaque paire** (« Master », « Batterie », « Basse »).

**Décision de l'utilisateur** : une source à plusieurs paires reste **une seule tranche et une seule chaîne de traitement** sur l'ensemble de ses canaux. Les noms de paires servent à repérer les entrées (dialogue, vumètres, routage, graphe audio) ; ils ne créent ni tranche ni traitement séparé.

## Ce que tu ne fais pas

- Pas de tranche ni de chaîne par paire.
- Pas de changement des traitements eux-mêmes : la source garde sa chaîne, qui reçoit simplement ses canaux dans l'ordre des paires.
- Rien au-delà de ce qui est listé ; les décisions marquées « à confirmer » ne se tranchent pas sans l'utilisateur.
- Pas de push. Branche `feat/sources-paires`, commits en français à l'impératif.

## 1 · Contrat (moteur, à faire valider avant le code)

Une source porte une liste ordonnée d'entrées :

```json
{
  "id": "src-10",
  "name": "renoise910",
  "inputs": [
    { "id": "src-10.in1", "first": 9,  "width": 2, "name": "Master" },
    { "id": "src-10.in2", "first": 11, "width": 2, "name": "Batterie" },
    { "id": "src-10.in3", "first": 13, "width": 2 }
  ]
}
```

- `inputs` : 1 entrée au moins ; `width` vaut 2 (paire stéréo) ; `name` facultatif, 1 à 40 caractères. L'ordre de la liste est l'ordre des canaux dans la chaîne (canaux 1–2 de la source = première paire, etc.).
- **Identifiant interne `id`** : c'est lui, et lui seul, qui garantit l'absence de doublon. Attribué par le moteur à la création de la paire (« *identifiant de la source*.in*n* », *n* croissant, jamais réutilisé dans la source), **unique dans toute la session**, **stable** : il ne change ni quand la paire change de canaux, ni quand elle est renommée ou réordonnée, ni au rechargement de la session. Toute référence à une paire (vumètres, graphe audio, routage, publication TimoxVasio, sélection dans l'interface) passe par cet identifiant, jamais par le nom ni par les canaux. Le client ne le fabrique pas : une paire ajoutée dans le dialogue est envoyée sans `id` et le reçoit dans la réponse.
- `width` de la source = somme des `width` de ses entrées, en lecture seule. `firstChannel` disparaît (ou reste en lecture seule le temps de la migration, voir § 4).
- Création, modification : `POST /api/sources` et `PATCH /api/sources/{id}` acceptent `inputs` ; mettre à jour `SourceCreate`, `SourcePatch`, `Source` dans `engine/openapi.yaml` et les schémas Zod.
- **Partage d'entrées entre sources : permis, mais à éviter.** Décision de l'utilisateur : deux sources peuvent lire la même paire, mais on l'évite pour mieux s'y retrouver. Le contrôle existant (`CHANNEL_OVERLAP` dans `session-model.js`, qui refuse aujourd'hui) devient un **avertissement** : la création ou la modification réussit, et la réponse porte la liste des paires partagées avec la source concernée (`warnings: [{ code: "INPUT_SHARED", input: "13–14", with: "src-7", text }]`). Dans une **même** source, une paire en double reste refusée (erreur de saisie).
- **Entrées disponibles** : le moteur publie le nombre d'entrées du périphérique (`inputChannelCount`, aujourd'hui celles de TimoxVasio) et la règle d'alignement des paires (`pairAlignment` : `"odd"` = 1–2, 3–4… ; `"any"` = n'importe quel premier canal). Le QML n'en code aucune.
- **Recâblage** : modifier `inputs` suit la règle déjà documentée pour `firstChannel` / `width` (fondu enchaîné de l'ancienne chaîne vers la nouvelle, vumètre de l'ancienne coupé pendant le chevauchement).

## 1 bis · Nommage par défaut

Une paire ou une source sans nom saisi reçoit un **nom par défaut**, calculé par le moteur et publié avec la source (`displayName`), pour que l'interface, les vumètres, le graphe audio et TimoxVasio affichent tous le même nom. Le QML n'en calcule aucun.

| Élément | Nom par défaut | Exemple |
|---|---|---|
| Paire, source à une seule paire | le nom de la source | « renoise910 » |
| Paire, source à plusieurs paires | « Entrées *premier*–*dernier* » | « Entrées 13–14 » |
| Nouvelle source | nom de l'application que TimoxVasio relie déjà à la première paire, **si** le moteur le lit dans l'état TimoxVasio (`configuredRoutes`) ; sinon « Source *n* » (*n* = premier numéro libre) | « Renoise », « Source 4 » |
| Entrée publiée à TimoxVasio | « *nom de la source* · *nom de la paire* » ; pour une source à une paire, le nom de la source seul | « renoise910 · Entrées 13–14 » |

Règles :

- le nom par défaut **n'est pas enregistré** : `name` reste absent dans la session ; il suit donc les changements (source renommée, paire déplacée vers 15–16) sans rien laisser de périmé ;
- dès que l'utilisateur saisit un nom, celui-ci remplace le défaut et est enregistré ; vider le champ revient au défaut ;
- les **noms ne servent qu'à l'affichage** et peuvent se répéter : l'unicité repose sur l'identifiant interne. Mais **un nom répété doit toujours être signalé**, qu'il soit dans la même source ou dans deux sources différentes : deux paires « Batterie », l'une sur renoise910 et l'autre sur mixxx, ne doivent jamais pouvoir être confondues. Le moteur publie pour chaque entrée la liste des autres paires qui portent le même nom affiché (`sameNameAs: [<id>…]`) ; l'interface s'en sert, sans recalculer :
  - **dans le dialogue**, sous le champ du nom : « Aussi utilisé par mixxx · 19–20 » (voyant `stateWarn`), sans bloquer l'enregistrement ;
  - **hors du contexte de la source** (routage, graphe audio, listes de vumètres, journal, TimoxVasio), une paire est **toujours** nommée avec sa source : « renoise910 · Batterie », jamais « Batterie » seul ; dans la tranche de la source elle-même, le nom court suffit ;
  - quand deux paires de même nom apparaissent côte à côte (routage, inspecteur du graphe), elles portent en plus un voyant `stateWarn` « nom en double » avec, en infobulle, leurs identifiants internes et leurs canaux ;
- contrat : chaque entrée de `inputs` porte `id` (interne, stable, unique), `name` (facultatif, saisi) et `displayName` (toujours présent, en lecture seule) ; la source porte de même `id`, `name` et `displayName`.

## 2 · SuperCollider et session (moteur)

- La SynthDef d'entrée lit les canaux **dans l'ordre des paires**, contigus ou non, et les présente à la chaîne comme une source de `width` canaux ; les SynthDefs de traitement ne changent pas.
- Les sessions et presets enregistrent `inputs`. Les tests sclang et `npm test` couvrent : une paire, trois paires contiguës, deux paires non contiguës, ordre inversé (13–14 puis 9–10), recâblage avec fondu.
- Les inserts VST3 restent réservés aux sources de deux canaux (une seule paire) : une source à plusieurs paires affiche la raison existante.

## 2 bis · Présenter les paires à TimoxVasio (requête existante)

Les paires doivent apparaître **nommées dans TimoxVasio**, pour qu'on y relie chaque sortie d'application à la bonne paire. Cela passe par la requête déjà utilisée par le moteur : la commande `client.routing.publish` sur le WebSocket de l'API TimoxVasio (`/api/v1/ws`), envoyée par `publishInputs` dans `engine/src/runtime/timoxvasio-client.js`. **Aucune évolution de l'API TimoxVasio n'est nécessaire** ; seul le contenu envoyé par SCMixer change.

Contrat TimoxVasio (dépôt `timox/TimoxVasio`, `api/schemas/api-v1.json`, définition `clientRoutingReport` ; `docs/API.md`, « Publication du routage interne d'un client ») :

- `sources` : 64 entrées au plus ; chacune `{ id (1–128), name (1–128), inputChannels (1 à 256 canaux uniques, numérotés à partir de 1), gain (0–16), mute }`, aucune autre clé ;
- identifiants uniques (une source, une sortie ou une route en double est refusée avec `INVALID_CLIENT_ROUTING`) ; **deux entrées peuvent lister les mêmes canaux** : une paire partagée passe ;
- `revision` augmente à chaque instantané complet ; la publication n'est acceptée que si le processus scsynth désigné est connecté à TimoxVasio.

Ce que `publishInputs` doit envoyer :

1. **Une entrée par paire et par source**, au lieu de l'entrée unique `scmixer-inputs` :
   ```json
   { "id": "src-10.in1", "name": "renoise910 · Master", "inputChannels": [9, 10], "gain": 1, "mute": false }
   ```
   - `id` : l'**identifiant interne** de la paire (« src-10.in3 ») ; il reste le même quand la paire change de canaux ou de nom, ce qui évite à TimoxVasio de voir disparaître une entrée et en apparaître une autre ;
   - `name` : le `displayName` de l'entrée publiée défini au § 1 bis (« renoise910 · Master », « renoise910 · Entrées 13–14 », ou le nom de la source seul pour une source à une paire) ; tronqué à 128 caractères ;
   - une paire partagée par deux sources donne deux entrées (une par source, chacune avec son identifiant interne), avec les mêmes canaux ; le `name` publié contient toujours le nom de la source (« renoise910 · Batterie », « mixxx · Batterie »), donc deux paires homonymes restent distinguables dans TimoxVasio, qui ne contrôle que les identifiants.
2. **`outputs`** : inchangé (Master et Cue).
3. **`routes`** : aujourd'hui vide ; à laisser vide sauf décision contraire (le contrat permet de relier chaque entrée à Master et Cue avec un gain).
4. **Limite** : au-delà de 64 entrées, refuser l'enregistrement de la source côté SCMixer avec un message clair (« TimoxVasio accepte 64 paires au plus pour SCMixer »), plutôt que de laisser échouer la publication.
5. **Republier à chaque changement de paires ou de noms**, pas seulement quand le nombre de canaux change : la condition `portsChanged` de `engine-process.js` (aujourd'hui sur `sourceInputCount` et les sorties) doit aussi comparer la liste des entrées publiées (identifiants, noms, canaux).
6. **Attente d'activation** : `#waitForInputs` vérifie aujourd'hui les canaux de `payload.sources[0]` ; elle doit vérifier l'**union** des canaux de toutes les entrées publiées.
7. Le calcul du nombre d'entrées (`sourceInputCount`, `Math.max(firstChannel + width − 1)`) devient le plus grand canal de toutes les paires.

Tests (`engine/tests`, faux serveur WebSocket TimoxVasio) : une entrée par paire avec `id` et `name` attendus ; paire sans nom ; paire partagée entre deux sources (deux entrées, mêmes canaux, publication acceptée) ; `id` TimoxVasio = identifiant interne, inchangé quand la paire change de canaux ; renommage d'une paire → nouvelle `revision`, même `id` ; 65 paires → refus côté SCMixer ; attente d'activation sur l'union des canaux ; refus `INVALID_CLIENT_ROUTING` remonté dans le journal.

Côté interface, le dialogue peut afficher sous la carte des entrées l'état de la présentation : « Présentées à TimoxVasio » (`stateOk`) ou « En attente de TimoxVasio » (`stateWarn`), d'après l'état que le moteur publie déjà pour l'activation des entrées.

## 3 · Interface : le dialogue « Modifier la source »

Remplace « Premier canal » et « Largeur (canaux) » par :

1. **Nom de la source** (inchangé).
2. **Paires d'entrée**, une ligne par paire, dans l'ordre de traitement :
   - poignée de réordonnancement (glisser, ou `Alt+↑/↓` au clavier) ;
   - position dans la source (« 1–2 », « 3–4 »… en `fontMono` 11 `textSecondary`) ; l'identifiant interne (« src-10.in3 ») en infobulle et au niveau *Détail* du graphe audio, jamais comme libellé principal ; une paire pas encore enregistrée affiche « nouvelle » à la place ;
   - sélecteur « Entrées 9–10 » (`ComboBox` du style « SCMixer », police `fontMono`) qui ne propose que les paires conformes à `pairAlignment` : **les paires libres d'abord**, puis, sous un séparateur « Déjà utilisées », celles des autres sources avec leur nom (sélectionnables) ; une paire partagée passe le sélecteur en contour `stateWarn` ;
   - champ « Nom de la paire » (facultatif) ; vide, il affiche le nom par défaut en texte d'aide (`textSecondary`, ex. « Entrées 13–14 · nom par défaut ») ; une croix discrète « revenir au nom par défaut » apparaît quand un nom est saisi ;
   - bouton « × » Retirer la paire (désactivé s'il ne reste qu'une paire).
3. **« + Ajouter une paire »** : ajoute la prochaine paire **libre** (indiquée à côté du bouton) ; s'il n'en reste aucune, propose la paire la moins partagée et le dit.
4. **Carte des entrées** — *remplacé par `carte-entrees-agent.md` (carte canal par canal, révision du 4 décembre ; maquette 6 révisée). Le texte ci-dessous est conservé pour mémoire.* : toutes les paires du périphérique (`inputChannelCount`), en grille de 8 colonnes de largeur égale ; chaque case : numéros en `fontMono`, puis le nom de la paire ou de la source qui l'occupe. Elle sert d'abord à **trouver une paire libre** : c'est le choix que l'interface met en avant partout.

   | État | Rendu |
   |---|---|
   | cette source | fond `selectionZone3`, contour `accent`, nom de la paire |
   | libre | contour pointillé `controlBorder`, « libre » ; clic = ajouter la paire |
   | prise par une autre source | fond `surfaceBase`, nom de la source en `textSecondary` ; un clic l'ajoute quand même, en état « partagée » |
   | partagée (choisie ici, utilisée aussi ailleurs) | fond `cautionBg`, contour `stateWarn`, « nom · partagée » ; infobulle avec la ou les autres sources |

   Légende sous la carte. La carte se calcule depuis la liste des sources déjà connue de l'interface et `inputChannelCount`.
5. **Résumé** : « *n* paires · *2n* canaux traités comme une seule source (une tranche, une chaîne de traitements). Enregistrer recâble la source avec un fondu enchaîné. »
6. **Avertissement de partage**, avant l'envoi, dans un encadré `cautionBg` avec voyant `stateWarn` : « Les entrées 13–14 seront partagées avec firefoxwasapi. C'est possible, mais plus difficile à suivre : la paire libre la plus proche est 15–16. » et un bouton « Utiliser 15–16 » qui remplace la paire en un clic. Il ne bloque pas l'enregistrement.
   **Nom en double** (dans la source ou ailleurs) : avertissement sous le champ du nom, « Aussi utilisé par *source* · *canaux* », non bloquant.
   **Erreurs** en `stateDangerText` (celles-là bloquent) : même paire de canaux deux fois dans la même source, refus du moteur (message renvoyé).
7. **Pied** : « Supprimer la source… » (bouton de danger à gauche, confirmation qui nomme la source), « Annuler », « Enregistrer » (bouton principal, désactivé seulement par une **erreur** ; un partage ne le bloque pas). État confirmé : le dialogue se ferme sur la réponse du moteur, pas avant ; les avertissements renvoyés par le moteur restent visibles dans la tranche (voir § 4).

Création d'une source : même dialogue, titre « Nouvelle source », une première paire proposée sur la prochaine paire libre, et le champ « Nom de la source » pré-affiché avec le nom par défaut (§ 1 bis) en texte d'aide ; « Enregistrer » est possible sans rien saisir.

## 4 · Partout où une source affiche ses canaux

Aujourd'hui ces vues calculent « canaux *first*–*first + width − 1* » ; elles lisent désormais `inputs` :

| Fichier | Affichage attendu |
|---|---|
| `panels/SourceStrip.qml` | sous le nom : « 9–10 Master · 11–12 Batterie · 13–14 Basse », élidé avec infobulle complète ; vumètres groupés par paire, nom de la paire en infobulle ; une paire partagée est marquée d'un voyant `stateWarn` avec, en infobulle, les autres sources qui la lisent |
| `panels/ProcessingWorkspace.qml`, `tabs/ProcessingTab.qml`, `panels/ProcessingOverview.qml` | « src-10 · 3 paires · entrées 9–14 » (ou la liste si non contiguës) |
| `tabs/RoutingTab.qml` | une ligne par paire, nommée avec sa source (« renoise910 · Batterie ») ; les paires partagées regroupées et signalées en `stateWarn` ; les noms en double marqués « nom en double » |
| Graphe audio | libellé de l'entrée de la source avec ses paires, chacune qualifiée par sa source hors du cadre du groupe (indice `label` publié par le moteur) ; nom en double signalé dans l'inspecteur |

Une seule fonction d'affichage (« résumé des entrées d'une source ») partagée par toutes ces vues, pas un calcul recopié.

**Migration** (à confirmer) : une source existante `{firstChannel, width}` devient une liste de paires `{first, 2}` sans nom, donc avec les noms par défaut du § 1 bis, et chaque paire reçoit son identifiant interne à la migration ; une largeur impaire laisse un dernier canal seul (`width: 1`) si l'utilisateur garde les sources mono.

## 5 · Tests

- Moteur : identifiant interne attribué à la création, unique dans la session, jamais réutilisé, inchangé après changement de canaux, renommage, réordonnancement et rechargement ; paire envoyée sans `id` → `id` renvoyé ; noms identiques acceptés mais signalés (`sameNameAs`) dans la même source et entre sources ; libellés hors contexte toujours qualifiés par la source ; noms par défaut (source à une paire, à plusieurs paires, nouvelle source avec et sans application reliée dans TimoxVasio) ; défaut non enregistré et recalculé après renommage de la source ou déplacement d'une paire ; nom saisi puis vidé → retour au défaut ; schémas ; partage d'une paire entre deux sources accepté avec avertissement `INPUT_SHARED` (paire et source citées) ; paire en double dans une même source refusée ; paires non contiguës ; ordre inversé ; nom en double accepté (avertissement dans la source) ; migration d'une session ancienne ; recâblage avec fondu.
- Interface : nom en double dans la même source et entre deux sources → avertissement « Aussi utilisé par… » dans le dialogue, libellés qualifiés par la source dans le routage, le graphe et les vumètres ; dialogue (ajout qui choisit une paire libre, retrait, réordonnancement, paires libres proposées avant les paires prises, choix d'une paire prise → état « partagée » et avertissement non bloquant, « Utiliser 15–16 », erreurs qui bloquent « Enregistrer »), carte des entrées sur 8, 16 et 32 entrées, affichage des paires dans la tranche, le routage et les en-têtes ; captures à 1280 × 800 et en fenêtre étroite.
- `tst_noranges` : aucune borne (nombre d'entrées, alignement) codée dans le QML.

## Décisions

**Confirmé par Johnny (4 décembre 2026)** : identifiant interne au format « *source*.in*n* » ; nom par défaut « Entrées 13–14 » pour une source à plusieurs paires ; reprise du nom de l'application reliée dans TimoxVasio pour une nouvelle source (« Source *n* » sinon).
 à confirmer par l'utilisateur

- Alignement des paires : sur les canaux impairs (1–2, 3–4…) ou libre ?
- Sources mono : garder la possibilité d'un canal seul (`width: 1`) dans la liste des entrées ?
- Migration des sessions existantes : paires sans nom saisi, affichées avec les noms par défaut (proposition).

- Nombre d'entrées affiché : celui que publie TimoxVasio, ou une valeur réglable ?
- Routes TimoxVasio : continuer à publier `routes: []`, ou décrire les envois de chaque paire vers Master et Cue ?
