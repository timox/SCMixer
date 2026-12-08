# Vérification du design system v4 · 5 décembre 2026

Le tableau ci-dessous décrit la révision initiale. La [recette v5](verification-maquettes-v5.md#vue-mesures-9) reprend les sept préalables après intégration, avec la cible indépendante, les mesures du moteur et les captures de la maquette 9.

Code Qt examiné à `1b8225e`, Windows, Qt 6.12, préréglage MinGW. Les 182 fichiers de référence copiés depuis la livraison v4 correspondent à l’archive par SHA-256. [Grille de vérification](../../assets/design-system/consignes-agents/verification-mesures-agent.md)

| Préalable | Verdict | Constat sur cette branche |
|---|---|---|
| M1 · Panneaux autonomes | Écart | Dans `MixerWindow.qml` et `ProcessingWorkspace.qml`, l’atelier Traitements possède encore les panneaux et change leur parent pour les afficher dans Mesures. |
| M2 · Cible indépendante | Écart | La sélection appartient à Traitements. Le sélecteur indépendant et le suivi facultatif manquent. |
| M3 · Réponse par cible | Partiel | `StageResponse.qml` lit la réponse confirmée par `target.readCurve`. La route moteur utilise les réglages et variantes. L’aperçu reste calculé côté client. Le contrôle ne démontre pas l’identité du modèle chargé dans scsynth. |
| M4 · Échelle | Écart | `ChainResponseGraph.qml` impose +6 et −60 dB. Les trois cas de test de l’échelle adaptative manquent. |
| M5 · Client de mesure | Acquis pour les commandes actuelles | L’analyseur appelle sa ressource et l’onde appelle `dspTarget.setVizEnabled`. Les motifs de comparaison d’URL de V3 sont absents du QML. L’onde reste limitée à une source. |
| M6 · Résumé de chaîne | Écart | La réponse de chaîne expose ses points. La vue ne reçoit ni la liste des étages actifs non neutres ni un état de chaîne neutre. |
| M7 · Dimensions du thème | Écart | La marge du graphe, les dimensions de légende et les épaisseurs des courbes restent numériques dans `ChainResponseGraph.qml`. |

Selon les dépendances de la grille, la cible, l’onde et la réponse restent **NO-GO**. Le spectre Master et les sorties passent le préalable M5. Leur conformité graphique à la maquette 9 reste à établir. Pour V1 à V5, les recherches V1 et V2 détectent des écarts, V3 passe, V4 est empêché par la sélection commune et V5 reste incomplet.

## Vérifications antérieures à Mesures

La suite moteur et installeur compte 406 réussites, deux tests ignorés et zéro échec. Le script de capture inclut désormais le dictionnaire DSP dans son inventaire attendu. Une nouvelle exécution dans un dossier vide a produit et validé 23 images.

La compilation est à jour et les douze suites CTest passent. La comparaison des captures Qt sur fixtures à la référence de restructuration dépasse le seuil de 0,1 % sur la console (1,8095 %), Traitements (0,4608 %) et le journal (10,4790 %). La série actuelle comprend le dictionnaire et regroupe les coupures avec l’égaliseur, ce qui décale également des noms de captures. Ces différences demandent une comparaison par vue avant toute actualisation de la référence. Le contrôle historique G4 trouve sept fichiers modifiés dans `engine/sc` depuis `0bfcde7`.

Les autres réserves historiques et les verdicts de la passe Diagnostic figurent dans les [contrôles de restructuration](verification-restructuration.md) et le [rapport Diagnostic](verification-diagnostic-dsp-v3.md). Les captures de cette passe utilisent un serveur de test et un rendu hors écran. Elles ne couvrent ni le pilote audio réel ni le lecteur d’écran.
