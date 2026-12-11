# Vérification du système de design v3

Ce rapport conserve les verdicts de la passe v3. La [vérification du 5 décembre](verification-maquettes-v5.md) décrit les livraisons ultérieures du graphe compilé P11 et de la réanalyse ciblée P10.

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
| 8 quater · Graphe compilé | **NO-GO pour la nouvelle maquette.** La route retourne les indices compilés, les opérateurs, les taux, les entrées nommées lorsque la classe les décrit, le nombre de sorties et les contrôles avec leur défaut et le champ SCMixer associé. Le catalogue et le graphe exposent les lignes des régions documentées. | Pour une SynthDef composite, scsynth ne conserve pas l’appartenance des UGens aux étages SCMixer. La plage vaut `null`. Les régions source peuvent inclure un constructeur commun. La vue actuelle est conservée. |
| 5 bis · Incidents | Les incidents proviennent de la sonde, avec texte brut, cause, dossier et identifiant. Le test du catalogue couvre les anciens rapports. L’exclusion groupée utilise une opération atomique. | La réanalyse ciblée demande une opération supplémentaire. |

## Corrections des préalables

- **P2 et P7.** À 355 px, le journal coupe au mot et laisse un identifiant sans espace se poursuivre sur la ligne suivante. Le test Qt Quick conserve les espaces initiaux et vérifie aussi un mot de 200 caractères. Les erreurs utilisent le rôle de texte d’alerte `stateDangerText`.
- **P11.** Un test sclang hors serveur compile une entrée stéréo, inverse ses canaux, applique un gain et relit sa définition. Il vérifie les noms des ports, leur ordre inversé, les opérateurs de multiplication, les nombres de sorties et le contrôle de gain. Un test du catalogue vérifie les plages d’un filtre indépendant et le lien de réglage d’une copie appliquée. Les indices d’UGen commencent à zéro et les lignes de fichier à un.
- **V1 à V9.** La seule occurrence de `"Consolas"` dans le QML est la définition de `fontMono` dans le thème généré. Les vues examinées ne contiennent aucune couleur hexadécimale, route API ou requête XHR. Aucun `WrapAnywhere`, aucune analyse de `noteScope`, aucun découpage du message brut VST3 pour en déduire une cause. La fiche est intégrable et chaque fichier de `qml/dsp/` respecte la limite de 250 lignes. L’onglet API et le dictionnaire ont des vues distinctes. Le graphe consomme la route compilée.

## Périmètre du contrôle audio

La comparaison historique demandée par G4, `git diff --stat 0bfcde7...b15f0e0 -- engine/sc`, montre six fichiers modifiés avant cette passe. G5 inclut également les travaux antérieurs sur les entrées par paires et l’hôte VST3. Ces deux critères ne permettent pas de certifier la branche historique entière comme une refonte exclusivement graphique. Pour la passe v3, comparer à `b15f0e0`. Dans `engine/sc`, la passe de corrections modifie le lecteur de graphe `synthdef-graph.scd`. Les définitions de traitement audio sont identiques à celles d’avant cette passe.

## Résultats et captures

Après les corrections, la suite moteur et installeur compte 404 réussites et deux tests VST3 ignorés, faute de module de test configuré. Le lancement direct de Qt Quick avec `QT_QPA_FONTDIR=C:\Windows\Fonts` compte 232 réussites. Les douze suites CTest ont réussi avec Qt 6.12 sous Windows. Les scénarios Qt utilisent des fixtures ; les images décrivent la branche de travail.

| Étape | Verdict de la partie 10 | Capture |
|---|---|---|
| 7 | GO | [Moteur et journal](diagnostic-dsp/diagnostic-moteur-journal.png) |
| 7 bis | GO | [API](diagnostic-dsp/diagnostic-api.png) |
| 8 | GO | [Dictionnaire](diagnostic-dsp/dictionnaire-dsp.png) · [Paramètres](diagnostic-dsp/fiche-parametres.png) · [Code](diagnostic-dsp/fiche-code.png) |
| 8 bis | GO | [Aide structurée](diagnostic-dsp/fiche-aide.png) |
| 8 ter | GO | [Variantes](diagnostic-dsp/fiche-variantes.png) |
| 8 quater | NO-GO pour la refonte | [État actuel](diagnostic-dsp/fiche-graphe-actuel.png) |
| 5 bis | GO pour le catalogue et les exclusions | [Incidents VST3](effets-vst3/incidents-5bis.png) |

Les flux stdout des deux processus SC arrivent ensemble. Le filtre « Sortie SC » conserve cette information. Le scan actuel parcourt toutes les racines. Proposition P10 pour une réanalyse ciblée : `POST /api/plugins/incidents/{id}/rescan` reprendrait le fichier de l’incident connu, vérifierait les racines et les exclusions courantes, puis actualiserait cet incident et l’entrée correspondante du catalogue. Ce point de terminaison reste une proposition. Le [rapport de restructuration](verification-restructuration.md) examine séparément l’écart entre l’ancienne référence graphique et l’alpha.

Lors de la passe v3, la carte Moteur recevait uniquement le pilote et l’horloge structurés. La passe du 5 décembre ajoute les canaux attendus et les deux champs de latence physique. La carte affiche « Indisponible » quand le pilote ne fournit pas une latence. [Capture du diagnostic courant](diagnostic-dsp/diagnostic-moteur-journal.png)
