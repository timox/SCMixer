# Suppression des sources : confirmation et synchronisation

## Constat

Une source signalée supprimée par l’utilisateur figurait encore dans GET /api/state et dans session.json du moteur actif. La chaîne affichée par le panneau VST venait de ces données ; aucune occurrence du nom concerné n’était codée en dur dans les sources de production examinées.

Après sauvegarde locale de la session, DELETE /api/sources/src-1 a renvoyé 204. L’identifiant a disparu de l’API et du fichier enregistré ; une lecture ultérieure le confirme. Aucun contrôle de l’interface n’a été effectué. La sauvegarde reste locale et n’est pas incluse dans le dépôt.

La suppression isolée, avec des bandes, sauvegarde puis redémarrage, ne reproduit pas l’origine historique de cette entrée persistante. Cette origine n’est pas déclarée identifiée.

## Correctif du parcours d’interface

Sources::remove validait la suppression dès la réponse DELETE. La fenêtre pouvait ainsi se fermer sans vérifier le nouvel état ni resynchroniser les vues si la notification WebSocket manquait.

Le parcours relit désormais /api/state, vérifie la présence d’une liste de sources et l’absence de l’identifiant supprimé. Seul cet état confirmé est transmis au StateStore, commun au mixeur et au panneau VST. Si la source existe encore, la suppression n’est pas annoncée comme réussie.

Une réponse HTTP retardée ne doit pas écraser un événement stateChanged plus récent. La ressource mémorise la révision WebSocket, l’ordre des relectures HTTP et le dernier état confirmé ; si un état plus récent est déjà arrivé, elle le vérifie et ne réapplique pas l’ancienne réponse HTTP. Deux suppressions rapprochées restent correctement ordonnées même sans notification WebSocket.

## Vérification

- Test C++ de validation prématurée : échec avant correction.
- Test C++ sans notification WebSocket : le modèle est effectivement vidé après confirmation.
- Test C++ de réponse HTTP retardée contenant une autre source déjà supprimée : échec avant protection, réussite après ; aucune source réintroduite.
- Deux suppressions rapprochées sans WebSocket : les deux ordres d’arrivée des réponses sont testés.
- Suite C++ tst_resources et compilation Windows réussies.
- API : suppression des bandes avec leur source, session persistée vide et redémarrage sans réapparition.
- Moteur : 499 tests, 497 réussis, deux ignorés ; gardes interface : 22 réussies ; formatage et lint réussis.

Le correctif n’est pas installé par cette intervention. L’absence de cause historique reproductible reste une limite du diagnostic ; les contrôles ajoutés empêchent de déclarer une suppression confirmée sans état correspondant.
