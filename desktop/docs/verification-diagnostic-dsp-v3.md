# Vérification du système de design v3

La livraison Ardoise du 4 décembre 2026 est conservée sur la branche locale `design/systeme-v3`, commit `4711b07`. Ses 175 fichiers ont été comparés octet par octet au ZIP reçu. L’application examinée part de `b15f0e0`, la source de l’alpha installée 0.1.42. La branche de travail est `restructuration/diagnostic-dsp-v3`.

## Décisions de présentation

- Le Dictionnaire DSP se place immédiatement après Traitements.
- Démarrer, Arrêter et Redémarrer restent disponibles dans Diagnostic et dans la barre du haut.
- Les notes de fiche restent locales au poste. Le champ Note d’une variante continue d’appartenir à la variante.

## Contrôles de la partie 10

| Maquette | Préalables et preuve à relire | Limite |
|---|---|---|
| 7 · Diagnostic moteur et journal | Modèle d’état partagé, journal des erreurs d’action, test de redémarrage du journal dans `tst_resources` | La réception d’erreurs distantes dépend de la connexion au moteur. |
| 7 bis · Diagnostic API | Client de ressources, séparation du dictionnaire et du contrat OpenAPI | Vérifier les opérations réellement renvoyées dans chaque version du moteur. |
| 8 · Dictionnaire | Sections du catalogue, fiche intégrable, identité d’étage et notes locales | Un modèle incomplet doit rester identifiable comme tel. |
| 8 bis · Aide | La route d’aide existante accepte `?format=json`. Elle découpe le fichier schelp local en résumé, description, méthodes, arguments, avertissements et exemples. Le format HTML reste accessible. Test moteur dans `api-parameters.test.js`. | Les classes dépourvues de fichier d’aide renvoient 404. |
| 8 ter · Variantes | Le client utilise les opérations de variantes existantes du moteur | Toute modification du son reste soumise au validateur du moteur. |
| 8 quater · Graphe compilé | **NO-GO pour la nouvelle maquette.** La route existante retourne des nœuds, leur taux et leurs connexions. | Les noms de ports, le lien contrôle/réglage et les plages de lignes par étage manquent. La vue actuelle du graphe compilé est conservée. |
| 5 bis · Incidents | Les incidents proviennent de la sonde, avec texte brut, cause, dossier et identifiant. Le test du catalogue couvre les anciens rapports. L’exclusion groupée utilise une opération atomique. | La réanalyse ciblée demande une opération supplémentaire. |

## Périmètre du contrôle audio

La comparaison historique demandée par G4, `git diff --stat 0bfcde7...b15f0e0 -- engine/sc`, montre six fichiers modifiés avant cette passe. G5 inclut également les travaux antérieurs sur les entrées par paires et l’hôte VST3. Ces deux critères ne permettent pas de certifier la branche historique entière comme une refonte exclusivement graphique. Pour la passe v3, comparer à `b15f0e0`. La comparaison sur `engine/sc` est vide.

## Résultats et captures

Les tests du moteur et de l’installeur ont donné 403 réussites, deux tests ignorés et zéro échec. La vérification ciblée du contrat, de l’aide et des incidents a ensuite donné 36 réussites. Les douze suites CTest ont réussi avec Qt 6.12 sous Windows. Les scénarios Qt utilisent des fixtures ; les images décrivent la branche de travail.

| Étape | Verdict de la partie 10 | Capture |
|---|---|---|
| 7 | GO | [Moteur et journal](diagnostic-dsp/diagnostic-moteur-journal.png) |
| 7 bis | GO | [API](diagnostic-dsp/diagnostic-api.png) |
| 8 | GO | [Dictionnaire](diagnostic-dsp/dictionnaire-dsp.png) · [Paramètres](diagnostic-dsp/fiche-parametres.png) · [Code](diagnostic-dsp/fiche-code.png) |
| 8 bis | GO | [Aide structurée](diagnostic-dsp/fiche-aide.png) |
| 8 ter | GO | [Variantes](diagnostic-dsp/fiche-variantes.png) |
| 8 quater | NO-GO pour la refonte | [État actuel](diagnostic-dsp/fiche-graphe-actuel.png) |
| 5 bis | GO pour le catalogue et les exclusions | [Incidents VST3](effets-vst3/incidents-5bis.png) |

Les flux stdout des deux processus SC arrivent ensemble. Le filtre « Sortie SC » conserve cette information. La réanalyse ciblée d’un seul fichier VST3 reste à spécifier. Le [rapport de restructuration](verification-restructuration.md) examine séparément l’écart entre l’ancienne référence graphique et l’alpha.

La carte Moteur présente les données confirmées par le service. Les latences séparées d’entrée et de sortie et la liste des canaux attendus ne sont pas publiées sous forme de champs structurés. Les captures ne les extrapolent pas à partir du texte du journal.
