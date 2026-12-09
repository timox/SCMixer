# Consigne agent · Espace Mesures : adhérence du code et corrections préalables

À faire **avant** `mesures-agent.md` (maquette 9). Même méthode que les autres vérifications : tu mesures, tu corriges ce qui empêche la refonte, tu rends un verdict GO / NO-GO.

État mesuré sur `main@b8114b4` (4 décembre 2026). `feat/viz-onde` y est entièrement fusionnée.

## Ce que tu ne fais pas

- Aucune modification de la mesure elle-même : SynthDefs d'analyse, flux `/api/ws/viz`, calcul du spectre, mètres.
- Pas de changement visuel dans cette passe ; pas de push ni de merge sans accord.

## 1 · Constats

| Fichier | Constat | Conséquence |
|---|---|---|
| `panels/ProcessingWorkspace.qml` | l'onde (`waveSection`) et la réponse (`ChainResponseGraph`) sont créées par l'atelier Traitements puis **accrochées** dans les panneaux de Mesures par `parent: ws.waveformHost` / `ws.responseHost` | Mesures n'a pas de cible propre : il montre ce que Traitements a sélectionné ; impossible de regarder la réponse de vlc pendant qu'on règle Master ; les ancrages conditionnels (`anchors.left: parent === … ? … : undefined`) sont fragiles |
| `MixerWindow.qml` | `hauteurCompacte` du panneau d'onde calculée à partir d'une propriété de l'atelier Traitements (`hauteurOndeRepliee`) ; titre construit avec `traitements.source` | adhérence entre deux espaces |
| `ProcessingWorkspace.qml` (onde) | onde cachée derrière un `Toggle` ; hauteur fixe 144 px ; source seulement (pas de Master ni Cue) ; erreur reconnue par comparaison de la route (`path === ws.vizPath`) ; libellé de cible construit en dur (« Master — sorties … », valeurs de repli 1 et 3) | bandeau vide tant qu'on ne clique pas ; textes et repli à revoir |
| `graphs/ChainResponseGraph.qml` | `topDb: 6`, `bottomDb: -60` fixes ; deux courbes (repère 0 dB et chaîne) confondues quand la chaîne est neutre ; aucune indication « chaîne neutre » ; 7 tailles en px | 90 % de la hauteur vide pour une courbe plate ; bosses au-delà de +6 dB coupées |
| `graphs/ChainResponse.js` (77 lignes) | la réponse de la chaîne est **calculée dans le client** à partir des réglages et de formules recopiées des UGens | double vérité avec SuperCollider (formules de `CurveMath.cpp`) ; RHPF et RLPF approchés ; les variantes ne sont pas dessinées |
| `panels/AnalyzerPanel.qml` | replié par défaut (`expanded: false`) et déplié seulement au démarrage ; réponses reconnues par `path.startsWith("/api/analyzer/")` ; 4 routes en dur | colonne vide ; logique réseau dans la vue |
| `graphs/FrequencyGraph.qml`, `SpectrumGraph.qml` | échelles passées en propriétés fixes ; graduation qui démarre à `floor(topDb / gridDb)` : le haut de l'échelle n'est pas toujours libellé | le +6 n'apparaît pas sur la capture |

## 2 · Corrections préalables

| Id | Correction | Pour |
|---|---|---|
| M1 | **Sortir l'onde et la réponse de l'atelier Traitements** : `measures/WaveformPanel.qml` et `measures/ResponsePanel.qml` autonomes, qui reçoivent une cible (`{scope, id}`) ; plus aucun `parent:` vers un autre espace ; Traitements peut instancier les mêmes composants pour son usage en ligne | cible propre de Mesures |
| M2 | **Cible de l'espace Mesures** : `MeasuresContext` (modèle) avec `target` et `followProcessing` (suivre la sélection de Traitements, désactivé par défaut) ; la liste des cibles vient du store (sources, Master, Cue) | sélecteur de cible |
| M3 | **Réponse mesurée par SuperCollider, à faire maintenant** (décision du 5 décembre) : voir `reponse-sc-agent.md`. Le client ne calcule plus aucune réponse ; `ChainResponse.js` et les fonctions de réponse de `CurveMath` sont supprimés après les tests de parité | réponse fiable, variantes dessinées, fin de la double vérité |
| M4 | **Échelle calculée** : fonction pure `ResponseScale.js` (testée) : haut = max(+6, multiple de 6 au-dessus du maximum + 3 dB) ; bas = min(−12, multiple de 6 sous le minimum − 3 dB), borné à −60 ; échelles fixes au choix (±12, ±24, +6 / −60). Graduation qui libelle toujours le haut et le bas | réponse lisible |
| M5 | **Analyse et onde par le client** : `client.analyzer.start/stop/state`, `client.viz.set(target, enabled)` ; plus de comparaison de chemin dans les vues ; erreurs remontées par une promesse ou un signal typé | panneaux sans logique réseau |
| M6 | **Résumé de la chaîne** : le moteur (ou `processing-graph`) donne pour la cible la liste des étages qui modifient la réponse (actifs, non neutres) avec un résumé court (« Passe-haut 80 Hz », « Égaliseur 3 bandes ») ; le QML ne déduit pas la neutralité des valeurs | ligne de contexte, état « chaîne neutre » |
| M7 | **Tokens** : tailles des graphes (marges, épaisseurs : chaîne 2,5 px, onde après 1,8 px, avant 1,2 px pointillé) dans le thème ; plus de px en dur dans `ChainResponseGraph.qml` | refonte |

## 3 · Contrôles

| Id | Contrôle | Attendu |
|---|---|---|
| V1 | `git grep -n "waveformHost\|responseHost\|hauteurOndeRepliee" desktop/qml` | aucun résultat |
| V2 | `git grep -n "topDb: \|bottomDb: " desktop/qml` | aucune échelle de réponse fixée dans une vue (le spectre garde 0 / −96 en propriété du composant) |
| V3 | `git grep -n "startsWith(\"/api\|path === ws.vizPath" desktop/qml` | aucun résultat |
| V4 | Mesures et Traitements peuvent afficher deux cibles différentes en même temps | OK |
| V5 | Tests : `ResponseScale` (courbe plate → +6 / −12 ; HP 80 Hz + bosse +4 → +12 / −30 ; bosse +14 → +18), `MeasuresContext` (suivre / ne pas suivre), parité de la mesure SC avec `CurveMath` relevée avant suppression (voir `reponse-sc-agent.md` § 4) | verts |

## 4 · Verdict

| Étape | Dépend de | Verdict |
|---|---|---|
| Cible et ligne de contexte | M1, M2, M6 | |
| Onde avant / après | M1, M5, M7 | |
| Réponse en fréquence | M1, M3 (`reponse-sc-agent.md`), M4, M7 | |
| Spectre Master et sorties | M5 | |

M3 est à faire maintenant : la réponse en fréquence de la refonte s'appuie directement sur la route du moteur.
