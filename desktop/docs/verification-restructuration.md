# Vérification avant la refonte Ardoise

## Arbitrage et nouvelle vérification du 5 décembre

L’utilisateur a retenu le moteur actuel et les maquettes du design system pour la comparaison. Les écarts historiques G4/G5 et les captures de restructuration restent des constats du 4 décembre. Le travail de refonte peut désormais être évalué contre les maquettes livrées.

| Contrôle du graphe | Preuve sur la copie actuelle |
|---|---|
| 7.6 | Le test Node des chaînes de longueurs différentes vérifie l’alignement des indices communs, l’absence de titre pour une clé sans libellé et la priorité de l’ordre exécuté si les clés se contredisent. |
| 7.9 | Le test Qt `GraphActivity::test_fontsAtMinimumZoom` mesure la hauteur effective du texte affiché aux trois niveaux. |
| 7.10 | Le test Qt `GraphActivity::test_orphanIsListedButDrawsNoConnection` retrouve la raison du port non résolu dans l’inspecteur et compare les segments aux connexions attestées. |

## État historique examiné le 4 décembre

**Verdict du 4 décembre 2026. Les étapes A à G restent NO-GO selon la partie 3 du design system.** La comparaison demandée englobe les travaux audio et VST antérieurs à cette passe. Reste à valider le périmètre historique et à choisir une référence visuelle tenant compte des évolutions déjà acceptées.

Branche locale `restructuration/diagnostic-dsp-v3`, socle de l’alpha `b15f0e0`, contrat v3 `487ab98` et modifications Qt de travail. Windows 11, Qt 6.12.0, MinGW/GCC 15.1.0, style Basic et polices Windows. Les contrôles statiques incluent les nouveaux fichiers de travail. Les résultats des suites intégrales de fin de passe sont consignés dans le [rapport de la partie 10](verification-diagnostic-dsp-v3.md).

## Contrôles globaux

| N° | Verdict | Preuve |
|---|---|---|
| G1 | OK | `ctest --preset mingw` est passé de 10/12 pendant les modifications à **12/12**. Le journal de 03 h 37, `desktop/build/mingw/Testing/Temporary/LastTest.log`, contient douze résultats « Test Passed ». Le contrôle de génération vérifie 76 opérations OpenAPI. |
| G2 | OK sur l’exécution disponible | Suite Node de la passe, 405 tests, 403 réussites et deux ignorés, zéro échec. Voir partie 10 pour la dernière exécution après intégration. |
| G3 | OK | Le générateur des fixtures a restitué exactement `state.json`, `parameters.json`, `graphs.json` (comparaison du texte avec fins de ligne normalisées). Le diff contre l’alpha pour les sections du dictionnaire est intentionnel. |
| G4 | KO historique, OK sur la passe | `git diff --shortstat 0bfcde7...b15f0e0 -- engine/sc` donne six fichiers, +371/−45. Sont concernés `engine`, `graph`, `source-defs`, `synthdef-graph`, `viz` et `vst-host` en SCD. `git diff b15f0e0 -- engine/sc` est vide, aucun nouveau fichier dans ce répertoire. |
| G5 | KO | Entre `0bfcde7` et l’alpha, 31 fichiers de `engine/src`, +2 120/−114, dont le superviseur VST et le client TimoxVasio. Jusqu’à `487ab98`, 33 fichiers, +2 232/−115. Sur la seule passe v3, les incidents et l’exclusion groupée modifient aussi `runtime/vst-catalog.js` et `runtime/vst-incident.js`. Les données d’aide utilisent `api/schelp-blocks.js`. Ces modifications dépassent les répertoires autorisés par G5. |
| G6 | KO | `node desktop/tools/capture.mjs <temp>` a produit 23 images avec le binaire de développement disponible à la mesure. La référence initiale en a 22. Après alignement sur les 23 images de `desktop/captures/reference-restructuration`, `compare-captures.ps1` dépasse le seuil de 0,1 %, notamment Console 1,3008 %, Lissage 1,2580 %, Égaliseur 14,4613 %. Cette mesure sert au diagnostic, le binaire précédait la fin de la passe v3. |
| G7 | KO partiel | [Inventaire](restructuration.md) présent pour les lots 0 à 6 et section dédiée au graphe. Les chiffres avant/après ne sont pas systématiques pour chaque lot, notamment pour le graphe. |

## Lots 0 à 2

| N° | Verdict | Preuve |
|---|---|---|
| 0.1 | OK | 22 images dans `desktop/captures/reference`, 23 dans `desktop/captures/reference-restructuration`. |
| 0.2 | OK | `desktop/tools/compare-captures.ps1` documenté au lot 0, réexécuté en G6. |
| 1.1 | OK | `git ls-files '*Theme.js'` vide. |
| 1.2 | OK | `git ls-files` retrouve tokens JSON, générateur et singleton QML. L’en-tête du singleton désigne le fichier de tokens. |
| 1.3 | OK | Comparaison en mémoire de la sortie de `desktop/tools/gen-theme.mjs` avec `Theme.qml`, contenu identique. |
| 1.4 | OK | Zéro littéral hexadécimal QML/JS hors thème. |
| 1.5 | OK | Zéro affectation numérique littérale de `pixelSize`. |
| 1.6 | OK | Zéro rayon numérique littéral hors thème. |
| 1.7 | OK | Zéro police Canvas sous la forme littérale `"NNpx …"`. |
| 1.8 | OK | Tous les rôles nommés par le contrôle sont déclarés dans `qml/theme/Theme.qml`, luminosité, focus, états, signaux, code, typographie et rayons inclus. |
| 1.9 | OK pour la palette d’origine | Les 20 couleurs simples extraites de `0bfcde7:desktop/qml/controls/Theme.js` sont identiques dans le singleton. Les nouveaux rôles n’ont pas de valeur antérieure à comparer. |
| 1.10 | OK pour le composant, preuve visuelle partielle | `Ardoise::test_textFieldContrast` vérifie le texte, le placeholder et la sélection rendus par le champ (≥ 4,5:1). Sept paires de tokens vérifiées par `contrast.test.mjs`. La mesure n’échantillonne pas les pixels du texte dans chaque boîte de dialogue. |
| 1.11 | OK | `tst_notheme.exe` enregistré et relancé, code 0. |
| 2.1 | KO littéral, OK exécutable | Trois occurrences de `/api/`, toutes dans les commentaires de `Contract.js`, `ParameterControl.qml` et `RangeControl.qml`. Aucune construction de route dans la vue. |
| 2.2 | OK | Recherche de `Api.get/post/put/patch/patchStage/del` dans le QML, zéro appel. |
| 2.3 | OK | `git grep responseReceived -- desktop/src desktop/qml` vide. Les occurrences dans `desktop/tests` et dans le scénario de capture VST appartiennent aux doubles de test. |
| 2.4 | OK | `node desktop/tools/gen-routes.mjs --check`, 76 opérations OpenAPI, code 0. |
| 2.5 | OK | `ProcessingResources` partage une cible par source ou sortie. `main.cpp` crée les ressources du journal, des préréglages, des bancs, de la prise, de l’analyse et de l’arbre. L’arbre utilise `ScGraphResource::NodeTree`. |
| 2.6 | OK | La fiche monolithique a été remplacée. Recherche de `noteScope.match` dans `qml/dsp`, zéro résultat. |
| 2.7 | OK | `tst_apiclient::scopedStageWritesCoalesceByFieldAndReportOnlyToTheirOwners` et `tst_resources::processingTargetsShareIdentityAndUseConfirmedGraphs`. Les deux exécutables sont passés. |
| 2.8 | OK | `tst_apiclient::scopedRequestsReplyOnlyToTheirOwner` et `tst_resources::twoVariantEditorsReceiveOnlyTheirOwnCopy`. |

## Lots 3 à 6

| N° | Verdict | Preuve |
|---|---|---|
| 3.1 | OK | Dans la fixture régénérée, les 9 étages source et les 7 étages sortie ont une page parmi compact, dynamics, eq, filters, multiband, highpass et limiter. |
| 3.2 | OK | Zéro branche `case` sur les identifiants d’étage énumérés dans la consigne. |
| 3.3 | OK | Zéro occurrence de « signal latéral » et « sorties 1/2 » dans le QML. |
| 3.4 | OK | `Traitements::test_catalogPage` exerce une page compacte et une famille inconnue dans `tst_processing.qml`. |
| 3.5 | OK sur le parcours testé | `desktop/tools/capture.mjs` vérifie l’ensemble attendu à partir des graphes de la fixture. 23 images produites, dont la page de lissage source. |
| 4.1 | OK | Accord de l’utilisateur après la validation technique du lot 3 consigné dans [l’inventaire](restructuration.md). |
| 4.2 | OK | `engine/tests/curve-response.test.js` compare chaque point au relevé Qt pré-portage, tolérance < 10⁻⁶. `tst_curvemath` passe aussi. |
| 5.1 | OK sur les scénarios | `ParcoursErgonomie::test_raccourcisDansChaqueFamilleEtSatellite` et `test_arretGlobalEtPanicDansChaqueFamille` couvrent les commandes et la fenêtre détachée. |
| 5.2 | OK | `ParcoursErgonomie::test_barreCommuneEtroite` et `test_arretVisiblePendantPrise`. |
| 6.1 | OK | Le volume publie `display.kind = db`. `tst_console.qml` vérifie que le volume nul donne `-Infinity`. |
| 6.2 | OK | `tst_scaleaxis.qml`, `tst_metermodel.qml`, dont `test_sharedPeakHold`, dans la suite QML. |
| 6.3 | OK | `Traitements::test_chainBypassUsesConfirmedStage` passe. |
| 6.4 | KO | G6 dépasse le seuil même pour des vues du lot 6. |

## Lot 7

Les contrôles de calcul ont été rejoués avec `node --test desktop/tests/graph-layout.test.mjs desktop/tests/contrast.test.mjs engine/tests/curve-response.test.js` (33/33), puis `node --test engine/tests/signal-topology.test.js` (4/4).

| N° | Verdict | Preuve |
|---|---|---|
| 7.1 | OK | `git ls-files '*SignalGraphSnapshot*'` vide. `ScGraphResource::SignalTopology` reçoit le document, y compris révision, horodatage, statut et orphelins. Voir `tst_resources::topologyRetainsItsLastConfirmedRevision`. |
| 7.2 | OK | `signal-topology.test.js` vérifie ordre physique, remplacement, somme, plages mono/stéréo et cohérence entre deux lectures. Fixture `signal-topology.json`. |
| 7.3 | OK | Zéro occurrence des identifiants moteur ciblés dans `panels/Graph*` et `panels/Signal*`. |
| 7.4 | OK | Zéro affectation numérique directe des dimensions de la consigne dans ces composants. |
| 7.5 | OK | La topologie sans indices et ses connexions sont testées côté moteur et dans le calcul de disposition. |
| 7.6 | KO partiel | `GraphBadge::test_fallback` passe pour un type absent ou inconnu. Aucun test identifié pour un `alignKey` sans libellé. |
| 7.7 | OK | Fixtures de 1, 4 et 20 sources, 1 à 3 rails, profondeurs 1 à 5. Tests supplémentaires de retour temporel, dérivation sur une nouvelle révision, groupe vide et somme sans lecteur. |
| 7.8 | OK | `GraphBadge.qml` lit le descripteur de thème, aucune couleur ni table de types locale. Les glyphes et le repli générique sont testés. |
| 7.9 | KO de preuve | Le zoom dans `SignalRoutingMap.qml` agit sur la géométrie, les fontes viennent du thème. Aucun test mesurant la taille effective du texte au zoom minimum pour chacun des trois niveaux n’a été identifié. |
| 7.10 | KO partiel | L’arbre divergent donne `stale`, un port non résolu produit un orphelin et `GraphInspector.qml` liste les orphelins. Aucun test spécifique du rendu réunissant « listé et absent de la carte » n’a été identifié. |
| 7.11 | OK | `Traitements::test_signalGraphReadOnlyAndFailure` vérifie que les appels restent en GET après les gestes exercés. Le calcul du plan vérifie aussi l’immuabilité de sa topologie d’entrée. |
| 7.12 | OK | Aucune commande « Réorganiser » trouvée. La sélection est restaurée par identifiant stable et `test_signalGraphReadOnlyAndFailure` vérifie `canMoveBlocks === false`. |

## Décision pour chaque étape

| Étape | Dépendances | Verdict et motif |
|---|---|---|
| A · Palette et rôles | 1 | NO-GO. G4 et G5 requièrent un arbitrage sur l’historique. |
| B · Barre commune | 1, 5 | NO-GO. Même blocage global. Le maintien des commandes dans la barre est documenté en partie 10. |
| C · Console | 1, 2, 6 | NO-GO. Blocage global et référence visuelle hors tolérance. |
| D · Traitements | 1, 2, 3, 6 ; 4 facultatif | NO-GO. Blocage global et écarts de référence sur les traitements. Les courbes numériques passent. |
| E · Master dans Mesures | 1, 2, 5, 6 | NO-GO. Blocage global et référence visuelle à recaler. |
| F · Finitions | A à E | NO-GO. Les étapes préalables restent en attente. |
| G · Graphe audio | 1, 2, 7 | NO-GO. Blocage global et preuves manquantes pour 7.6, 7.9 et 7.10. |

**Corrections de cette vérification.** Relevé documentaire uniquement. Les corrections de la partie 10 sont répertoriées séparément. Les deux verdicts portent sur des périmètres différents.

**Arbitrages à obtenir.** Accepter ou isoler les changements historiques G4/G5, ainsi que l’évolution de catalogue demandée par P10 ; désigner les vues de référence visuelle à conserver. Pour déplacer un bloc et modifier l’audio, préciser les mouvements autorisés, la bascule, la confirmation et la persistance dans la session avant d’activer ce geste.
