# VST3 · Contrat moteur, session et presets proposés

## Première tranche implémentée

L’API accepte un effet stéréo par requête sur une source stéréo, avant Mix. Plusieurs instances peuvent coexister. Chaque insert est temporaire et son état est publié sous `sources[].inserts` par HTTP et par `stateChanged`. Appliquer un preset, supprimer la source, changer sa plage de canaux ou arrêter le moteur libère les instances concernées. Les sections suivantes décrivent les évolutions envisagées.

| Opération | Résultat dans cette tranche |
|---|---|
| `GET /api/plugins` | `available` indique si le moteur fonctionne avec l’extension. |
| `PUT /api/sources/{id}/inserts/{uuid}` | `pluginPath` est le chemin absolu d’un module local sous le dossier Windows Common Files/VST3. `beforeStage` vaut `mix`. L’ouverture doit être confirmée par scsynth et le superviseur Windows. |
| `POST /api/sources/{id}/inserts/{uuid}/eject` | La génération affichée dans la fiche est obligatoire. L’éjection du processus Windows identifié est traitée indépendamment de la file de commandes scsynth. La fiche conserve le chemin, le motif et l’état de l’instance. |
| `DELETE /api/sources/{id}/inserts/{uuid}` | Retire le traitement et sa fiche temporaire. Si le retrait dans scsynth reste à confirmer, l’API conserve la fiche et permet un nouvel essai. |

`unresponsive` signale un retard répété du serveur audio, dont l’origine reste inconnue. `failed` indique un échec d’ouverture ou une panne remontée par le superviseur. `ejected` confirme la terminaison ciblée. Le champ séparé `directConfirmed` passe à vrai lorsque scsynth confirme le rétablissement du chemin direct. Une fiche d’instance éjectée ou en panne reste consultable jusqu’au retrait.

## Trois identités

| Objet | Identité et durée de vie | Propriétaire |
|---|---|---|
| Classe d’effet installée | `pluginId` stable, dérivé de l’identité de classe VST3 vérifiée lors du scan. Plusieurs classes peuvent partager un module. Un déplacement du module conserve cet identifiant. Deux installations ambiguës sont signalées. | Inventaire local du moteur, avec nom, éditeur, version, entrées/sorties, disponibilité de l’éditeur et emplacement résolu. |
| Instance insérée | `instanceId`, UUID indépendant du nom, de la position et de la classe. Deux insertions de Fuse Compressor ont leurs propres états. | Source de la session et copie complète de cette source dans chaque preset. |
| Objet ouvert | Identité de l’instance associée au contrôleur VST et au nœud SC de la génération courante du moteur. | Runtime uniquement. Un redémarrage réattribue ces objets. |

Point de validation du prototype : retrouver la même classe après un nouveau scan, un renommage de dossier et dans un module à plusieurs classes. Le choix du format public de `pluginId` dépend de l’identifiant réellement accessible avec la version de l’extension distribuée.

## Session et état de l’éditeur

Ajouter à `Source` un tableau facultatif `inserts`, interprété comme vide à la lecture des sessions v3 et des anciens presets. Chaque entrée porte `instanceId`, `pluginId`, le dernier libellé connu, `beforeStage`, `bypass` et le dernier état opaque confirmé du plug-in. L’ordre du tableau départage les instances qui précèdent le même étage. Le premier essai utilise une source stéréo et l’ancre `mix`. L’API publie les ancres réellement disponibles. Entrée, Lissage et Compresseur d’entrée partagent un nœud SC. Les positions supplémentaires et les configurations de canaux demandent une validation audio avant exposition.

Pour le prototype, conserver les octets du preset VST3 en base64 dans le document de session ou de preset. La sauvegarde atomique existante rend le document autonome et évite les fichiers d’état orphelins. Les représentations HTTP de la source, du graphe et les événements WebSocket transmettent uniquement les métadonnées. Prévoir une projection publique explicite dans `sourcePayload`, qui étend aujourd’hui la source. Mesurer la taille des états, la mémoire et le coût de la réécriture de `session.json` lors d’un mouvement de fader. Si ce coût est excessif, transférer les états dans des fichiers immuables sous empreinte avant de livrer. Valider taille décodée et cumul avant allocation, documenter toute limite mesurée. Les données binaires transitent entre Node et l’hôte via un fichier temporaire privé choisi par le moteur, libéré sur succès, échec et arrêt.

La capture est asynchrone. Au moment d’enregistrer un preset, sérialiser la capture des instances ouvertes avec les mutations en vol, attendre les réponses de l’hôte, puis écrire le preset complet. Le chemin actuel `presets.create(name, engine.session())` doit donc évoluer. Pour la session courante, regrouper les notifications d’édition avant capture, et forcer une capture avant fermeture de l’éditeur et arrêt normal. En cas d’échec de capture, garder les derniers octets valides et signaler l’échec. Après un arrêt brutal, seul le dernier état effectivement enregistré peut être restauré. Tester séparément les options modifiées dans l’éditeur natif qui n’émettent aucune notification de paramètre. [État de programme et éditeur dans VSTPluginController](https://github.com/Spacechild1/vstplugin/blob/master/sc/HelpSource/Classes/VSTPluginController.schelp)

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
