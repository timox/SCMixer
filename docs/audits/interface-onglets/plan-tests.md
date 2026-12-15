# Plan de non-régression de la GUI

> **Référence de conception de décembre 2026.** Les constats et résultats de tests concernent la révision examinée. Pour utiliser la version publiée, consultez le [guide de démarrage](../../guide-demarrage.md).

Les sept cibles CTest de SCMixer passent dans le build de référence. Leurs scénarios couvrent déjà, entre autres, l’édition de paramètres, les commandes du transport, les limites de redimensionnement, l’isolation des onglets et la décharge de la vue d’onde. Les cas ci-dessous portent sur les défauts qui échappent à ces tests et sur les interactions entre composants.

## Premier lot à intégrer avec les corrections

| Cas | Suite à étendre | Situation et geste réel | Assertion qui distingue la correction |
|---|---|---|---|
| Navigation clavier | `desktop/tests/qml/tst_espace.qml` | Mettre le focus sur Mixage, appuyer sur →, puis ←. Refaire avec un onglet personnel. | Le bouton Qt sélectionné, l’index du modèle et la famille des panneaux visibles concordent après chaque activation. Le focus rejoint le contenu avec Tab. Zéro POST, PUT, PATCH ou DELETE. |
| Panic | `desktop/tests/qml/tst_controls.qml`, puis fenêtre complète dans `tst_espace.qml` | Faire Tab jusqu’à Panic au format compact, presser Espace, différer la confirmation, confirmer, puis rétablir. | Nom/role accessibles, focus visible, bouton entièrement contenu. Une seule commande par activation. Le libellé et l’état correspondent à la confirmation. |
| Arrêt d’une prise | `tst_recording.qml` et `tst_espace.qml` | Publier l’état « recording » par le store, conserver la colonne de 355 px, aller dans Mixage puis arrêter la prise avec le pointeur et au clavier dans deux essais. | Arrêt entièrement visible et atteignable sans défilement, exactement un POST d’arrêt. Un changement d’onglet seul n’envoie aucune mutation. À l’état arrêté, le raccourci de prise en cours disparaît. |
| Lisibilité des champs | `tst_api.qml` et `tst_presets_engine.qml` | Créer les vrais champs dans la palette de la fenêtre. Saisir une chaîne et mesurer premier plan/fond dans le style livré. Répéter vide et sélectionné avec les rôles correspondants. | Pour du texte actif normal, rapport ≥ 4,5:1. L’oracle accepte toute paire de couleurs lisible. Actuellement **1,61:1** sur les deux champs remplis. [Sonde exécutable](tst_lisibilite.qml) |
| Éditions rapides | `tst_apiclient.cpp`, `tst_processing.qml` et harnais HTTP Node | Depuis un même état confirmé, modifier volume puis coupure avant la première réponse. Dans une seconde passe, refuser le premier changement. | En succès, les deux valeurs subsistent dans la ressource et les deux vues. En refus, le deuxième changement ne réintroduit pas le premier. Un simple décompte de réponses HTTP 200 ne suffit pas. |

## Deuxième lot par fonctionnalité

| Parcours et emplacement | Données et action | Résultat à contrôler |
|---|---|---|
| Edition de variante · `tst_processing.qml` | Deux copies du même filtre. Modifier la formule de A, aller sur B, revenir sur A. Simuler échec de syntaxe puis suppression refusée. | Brouillon récupérable ou abandon explicitement choisi. Chaque erreur reste associée à sa variante. Aucune application avant validation. |
| Espaces locaux · `tst_espace.qml` | Utiliser un fichier de paramètres temporaire commun à deux fenêtres. Créer A dans la première, B dans la seconde, relire dans une troisième. Charger aussi un ancien fichier et une disposition incomplète. | A et B restent disponibles. Une entrée invalide a un repli explicite. Aucun changement de preset ni requête DSP. |
| Réseau · `tst_apiclient.cpp` et `tst_statestore.cpp` | Retarder le GET d’état complet, injecter un événement plus récent et une réponse d’avant reconnexion. Observer le même champ dans deux panneaux. | La valeur confirmée la plus récente reste affichée. Une erreur/confirmation ancienne ne se rattache pas à une nouvelle opération ou à une autre source. |
| Journal et état déconnecté · Qt Quick Test | Remplir le journal, remonter de dix lignes, injecter trois événements, couper puis rétablir la connexion. Descendre ensuite en fin de journal. | Position conservée pendant la lecture. Indication des nouvelles lignes, copie disponible hors connexion, reprise du suivi au choix. Bouton et titre restent disjoints en colonne étroite. |
| Catalogue · `tst_processing.qml` et tests de contrat Node | Ajouter à la fixture un étage simple sans page spécialisée. L’ouvrir depuis un espace personnel, renommer la source puis ouvrir la fiche. | Éditeur générique ou indisponibilité explicite. Unités et cible issues du descripteur. La commande conserve l’ID après renommage. |
| Télémétrie · `tst_waveform.cpp`, `tst_espace.qml`, tests Node/SC de visualisation | Flux actif par source, vue ancrée puis flottante, changement d’onglet, fermeture de la dernière vue, suppression de la source. Injecter aussi un bloc de zéros. | Abonnements et libération conformes à chaque niveau. Le silence est identifiable comme un signal reçu. Seule la commande d’acquisition pilote les sondes du moteur. |
| Disposition et rendu · Qt Quick Test | Rejouer les cinq familles à 1280 × 800 et à la taille minimale, un espace personnel et la fiche flottante. Ajouter une source au nom long et activer les réglages avancés du multibande. | Tests géométriques sur boutons et légendes prioritaires. Capture des seules zones d’intérêt en cas de régression. Le défilement attendu doit rendre le dernier réglage atteignable. |

## Exécution et intégration

1. Utiliser le build Qt de test avec le style Basic et les fixtures de l’API du dépôt. Les tests de commande doivent disposer de leur propre transport simulé et de leurs propres paramètres temporaires.
2. Pour les captures, épingler Qt, la police, la taille et le facteur d’échelle. Figer les mesures, l’heure et les données de session. Évaluer les contrastes et les limites géométriques par assertion. Comparer les images sur des régions stables avec une tolérance d’anticrénelage. Conserver l’image attendue, l’image obtenue et la différence en cas d’échec.
3. Mettre les parcours courts dans la suite Qt existante à chaque modification. Rejouer la matrice de captures lors d’un changement de thème, d’un composant partagé ou d’une disposition. Faire valider les nouvelles références visuelles avant de les remplacer.
4. Les sondes rouges d’audit restent hors de la suite de livraison jusqu’au correctif correspondant. Promouvoir alors leurs assertions dans les suites indiquées et vérifier qu’elles passent sur le correctif et échouent sur la version auditée. Garder les suites classiques de l’application actives pendant cette transition.

Pour la recette Windows, compléter l’automatisation par un passage Narrateur, le déplacement d’une fenêtre entre deux écrans à échelles différentes et une prise réelle arrêtée depuis Mixage. Le rendu hors écran ne permet pas de confirmer le confort du texte à distance de travail ni la continuité d’une prise.
