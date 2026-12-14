# VST3 · Contrat moteur, session et presets proposés

## Première tranche implémentée

Plusieurs effets peuvent coexister sur la même source. Le couloir conserve leur référence de classe, leur position, leur contournement, le programme VST3 natif et les valeurs des paramètres. Le moteur restaure les inserts au démarrage et au rappel de preset. La propriété `sources[].inserts` publie l’état actuel de chaque instance. Un module absent garde sa place en chemin direct. Les sections de proposition ci-dessous décrivent également des évolutions au-delà des sources.

| Opération | Résultat dans cette tranche |
|---|---|
| `GET /api/plugins` | `available` indique si le moteur fonctionne avec l’extension. |
| `PUT /api/sources/{id}/inserts/{uuid}` | `pluginPath` désigne un module sous une racine du catalogue. `beforeStage: "mix"` indique la position par défaut. `beforeStep` permet de viser une étape de source. L’hôte vérifie la largeur avant d’activer l’effet. Réutiliser l’identité d’un insert manquant conserve sa position. |
| `DELETE /api/sources/{id}/inserts/{uuid}` | Retire le traitement du couloir et de la session. Si le retrait dans scsynth reste à confirmer, l’API conserve la fiche et permet un nouvel essai. |

`unresponsive` signale un retard répété du serveur audio, dont l’origine reste inconnue ; scsynth ne traite alors plus aucune commande et seul le redémarrage du moteur le débloque, sans attendre de réponse du serveur. Désactiver un insert règle le contournement dur de VSTPlugin : le plug-in n’est plus appelé. `failed` indique un échec d’ouverture ou la mort du processus isolé, signalée par VSTPlugin (`pluginCrashed`) et relayée au moteur par sclang (`/mx/vst-crash`). Aucun processus de surveillance n’est lancé par le moteur. Le champ séparé `directConfirmed` passe à vrai lorsque scsynth confirme le rétablissement du chemin direct. Une fiche d’instance en panne reste consultable jusqu’au retrait.

## Trois identités

| Objet | Identité et durée de vie | Propriétaire |
|---|---|---|
| Classe d’effet installée | `pluginId` stable, dérivé de l’identité de classe VST3 vérifiée lors du scan. Plusieurs classes peuvent partager un module. Un déplacement du module conserve cet identifiant. Deux installations ambiguës sont signalées. | Inventaire local du moteur, avec nom, éditeur, version, entrées/sorties, disponibilité de l’éditeur et emplacement résolu. |
| Instance insérée | `instanceId`, UUID indépendant du nom, de la position et de la classe. Deux insertions de Fuse Compressor ont leurs propres états. | Source de la session et copie complète de cette source dans chaque preset. |
| Objet ouvert | Identité de l’instance associée au contrôleur VST et au nœud SC de la génération courante du moteur. | Runtime uniquement. Un redémarrage réattribue ces objets. |

Point de validation du prototype : retrouver la même classe après un nouveau scan, un renommage de dossier et dans un module à plusieurs classes. Le choix du format public de `pluginId` dépend de l’identifiant réellement accessible avec la version de l’extension distribuée.

## Session et état de l’éditeur

Le couloir de source enregistre chaque insert dans `steps`, à la position où scsynth l’exécute. Le champ `id` identifie l’instance, `bypass` son contournement et `plugin` sa classe, son nom, son chemin, son programme natif encodé en base64 et ses paramètres normalisés. Les anciennes sessions sans étape VST3 conservent leur chemin audio. Les états du processus auxiliaire et les générations sont propres au démarrage en cours.

La mutation d’un paramètre et la fermeture de l’éditeur déclenchent une capture. La création d’un preset relit les instances actives dans la file des mutations. À l’arrêt normal, le moteur tente une dernière capture et journalise tout échec en conservant la dernière version enregistrée. Après un arrêt brutal, les modifications de l’éditeur intervenues depuis cette capture peuvent être perdues.

À la réouverture, le moteur résout le module dans le catalogue et vérifie la classe. L’hôte charge le programme natif puis rétablit les paramètres normalisés dont la valeur diffère, avant de commuter le retour. Le chemin du signal reste direct pour un module manquant. Sa carte permet de choisir un remplacement ou de retirer l’étape. Le banc de rappel kHs Gain est documenté dans la [qualification de l’hôte](qualification-hote.md).

Les variantes SCMixer restent des formules SC révisables, validées par le compilateur de variantes. Les instances VST3 référencent la classe externe et son état propriétaire. La fiche DSP décrit la SynthDef hôte et son câblage dans `GET /api/parameters`, puis présente les contrôles VST effectivement découverts. La disponibilité d’une unité, d’une valeur textuelle et d’un identifiant de paramètre stable se vérifie auprès de l’hôte. La formule interne du fabricant demeure opaque. Les notes personnelles continuent d’appartenir à Qt.

## Ressources proposées

| Requête | Résultat et règle |
|---|---|
| `GET /api/plugins` | Capacité de l’hôte et inventaire confirmé. Un inventaire vide et une extension indisponible sont distinguables. Un scan explicite rafraîchit l’inventaire via `POST /api/plugins/scan`. |
| `GET /api/sources/{id}/processing-graph` | Renvoie les étages natifs et les instances dans l’ordre du signal. Publie les points d’insertion compatibles via une extension additive du contrat (la route renvoie aujourd’hui un tableau de lignes). L’aperçu général utilise le même constructeur. |
| `PUT /api/sources/{id}/inserts/{instanceId}` | Crée ou actualise la configuration complète d’un insert. Corps public avec `pluginId`, `beforeStage`, `bypass` et, pour ordonner, un UUID du même intervalle devant lequel placer l’instance. Le client conserve son UUID en cas de nouvelle tentative. Collision de classe ou cible invalide refusée. Réponse 201 à la création, 200 à la mise à jour après confirmation. |
| `DELETE /api/sources/{id}/inserts/{instanceId}` | Retrait de l’instance et libération de son contrôleur. La réponse confirme la disparition. La suppression de la source nettoie aussi toutes ses instances. |
| `POST /api/sources/{id}/inserts/{instanceId}/eject` (proposé) | Demande au superviseur d’éjecter la génération d’instance affichée, même si la file audio est bloquée. Conserve la configuration de l’insert. Réessayer la même demande doit laisser intacte toute instance rechargée depuis. Le retour décrit séparément la terminaison du processus et la confirmation du trajet direct ; la GUI peut afficher « Processus éjecté · reprise audio en attente ». |

L’accès à l’éditeur natif est une commande transitoire adressée à l’instance. Le runtime confirme l’ouverture ou communique l’erreur. Le moteur résout lui-même le module depuis son inventaire. Les clients manipulent les identifiants. Le premier scan se limite aux répertoires annoncés par l’hôte et configurés pour le poste. Une source hors du périmètre stéréo reçoit un refus explicite. Avant l’ajout de contrôles Qt pour des paramètres VST, vérifier les identifiants et les garanties de retour offertes par l’hôte, notamment après changement de version.

## Acquittement et restauration

Pour chaque instance, le graphe sépare la classe demandée, la classe ouverte et l’état du signal (traité, contourné ou inconnu). Les motifs « module absent », « hôte indisponible » et « échec de restauration » guident la récupération. Le moteur arrêté publie une classe ouverte nulle et un signal inconnu. Un contournement demandé reste distinct d’un passage direct de secours. La présence de la SynthDef hôte dans scsynth confirme uniquement son câblage. Pour annoncer l’effet actif, attendre l’ouverture de la classe, le rappel de son état et la confirmation de la position du nœud.

Réutiliser `EngineProcess.mutate` et la file de commandes de la cible. La commande SC de création doit attendre la fin de l’ouverture VST avant de retourner l’acquittement. Relire le contexte moteur après chaque attente. Le succès HTTP et `stateChanged` suivent l’écriture atomique. Une panne spontanée du plug-in invalide le graphe via le WebSocket d’état existant, avec relecture à la reconnexion. L’API garde l’enveloppe d’erreur actuelle `{error:{code,message}}`. Documenter les incompatibilités en 409 et les échecs de commande hôte en 502 dans le catalogue d’erreurs et dans OpenAPI.

- **Démarrage d’une session existante.** Si un module manque, conserver son emplacement, ses octets et son intention de bypass. Continuer avec le chemin direct vérifié et indiquer l’instance manquante. Permettre de retenter explicitement après un scan.
- **Rappel volontaire de preset.** Avant de modifier le graphe courant, valider classes, canaux et états du preset. Si une dépendance manque, refuser le rappel et préserver la session active. Si l’ouverture échoue en cours d’application, rétablir l’ancien graphe et ses états dans la logique existante de rollback. Si le rétablissement échoue, publier l’échec moteur.
- **Édition concurrente.** Calculer les changements sur la session courante dans la file. Une requête répétée avec le même UUID garde une seule instance. Ignorer une réponse d’un ancien contrôleur après suppression ou redémarrage.

## Vérification de l’implémentation

1. **Schémas et fichiers.** Étendre `contract/schemas.js`, `session-model.js`, `SessionStore`, `PresetStore` et les tests associés. Relire une session v3 sans inserts, un ancien preset et une session avec deux instances de la même classe. Capturer, sauvegarder et restaurer leur état opaque indépendamment.
2. **API et événements.** Enregistrer les routes dans `api/server.js`, documenter dans `engine/openapi.yaml` et régénérer les fixtures Qt. Vérifier un seul acquittement logique lors d’un retry, aucune fuite de blobs dans `/api/state` ou `/api/ws`, et la conservation des mutations concurrentes de deux instances.
3. **Transactions.** Avec le harnais API et un hôte simulé, injecter un refus d’ouverture, une incompatibilité de largeur, un délai expiré, une erreur disque, un crash en cours de capture et une suppression suivie d’une réponse retardée. Vérifier la session enregistrée et l’ordre effectivement publié après chaque scénario.
4. **Rappel réel.** Sur un serveur de test, changer un réglage dans l’éditeur natif, enregistrer un preset, redémarrer puis comparer le réglage restitué et le signal mesuré. Démontrer la récupération d’un module absent. Cette preuve conditionne la promesse de rappel fidèle.

La présente proposition couvre le contrat et la persistance. Le prototype devra mesurer la taille des états et vérifier les notifications de l’éditeur sur au moins un effet VST3 réel.
