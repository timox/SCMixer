# Vérification de la restructuration avant la refonte graphique

Consigne pour un agent de code qui travaille dans `timox/SCMixer`. Elle vient **après** l'exécution de `restructuration-gui-agent.md` (lots 0 à 6) et de son complément `restructuration-graphe-audio-agent.md` (lot 7), **avant** `refonte-graphique-agent.md`.

État de référence : `main@57c4af2` (3 décembre 2026, 20 h 12). À cette date, aucune branche `restructuration/*` n'est publiée sur GitHub et `desktop/` comme `engine/` sont identiques au commit d'analyse `0bfcde7`. La vérification porte donc sur ta copie de travail, ou sur les branches que l'utilisateur te désigne.

## Ta mission

1. **Vérifier**, critère par critère, que chaque lot de la restructuration a atteint sa sortie.
2. **Corriger** seulement les écarts mécaniques listés plus bas, sur une branche `restructuration/corrections`.
3. **Rendre un rapport** qui dit, pour chaque étape A à G de la refonte, si elle peut commencer (GO) ou non (NO-GO), et pourquoi.

Tu ne commences pas la refonte. Tu ne modifies pas le traitement du son. Tu ne pousses rien.

## Règles

- `AGENTS.md`, `desktop/README.md`, puis les deux consignes de restructuration font foi pour les critères.
- Chaque verdict cite sa **preuve** : la commande lancée et sa sortie (tronquée à 20 lignes), ou le chemin du test et son résultat. « Semble fait » n'est pas un verdict.
- Les commandes ci-dessous utilisent `git grep`, qui fonctionne de la même façon sous Windows et sous Linux. Lance-les depuis la racine du dépôt, sur la branche à vérifier. Dans les tableaux, `\|` est l'échappement Markdown du caractère `|` : tape `|` dans la commande.
- Un critère sans objet (lot 4 non fait, par exemple) est noté **S.O.** avec la raison, jamais OK.

## Contrôles globaux

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| G1 | Build et tests Qt | `cmake --preset mingw`, `cmake --build build\mingw`, `ctest --preset mingw` | toutes les suites au vert ; noter leur nombre (6 au départ, plus celles ajoutées) |
| G2 | Tests du moteur | `npm test` dans `engine/` | au vert |
| G3 | Fixtures à jour | `node engine/tools/export-fixtures.mjs` puis `git status --porcelain desktop/tests/fixtures` | aucune différence |
| G4 | Son intact | `git diff --stat 0bfcde7...HEAD -- engine/sc` | vide |
| G5 | Moteur limité aux données d'affichage | `git diff --stat 0bfcde7...HEAD -- engine/src` puis lecture du diff | seuls `contract/` (descripteurs, `ui`, `display`, topologie), `api/routes/` et `openapi.yaml` ; aucune valeur par défaut, aucun SynthDef, aucun routage modifiés |
| G6 | Rendu inchangé | script du lot 0 entre `captures/reference` et une capture de la branche | différences limitées aux champs de saisie (lot 1) et à l'état de prise dans la barre commune (lot 5) |
| G7 | Inventaire tenu à jour | `desktop/docs/restructuration.md` | une section par lot, chiffres avant / après |

## Contrôles par lot

### Lot 0 · Filets

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 0.1 | Captures de référence | `git ls-files captures/reference \| head` | présentes |
| 0.2 | Script de comparaison | `git ls-files desktop/tools \| findstr /i compare` (ou `grep -i compare`) | présent, documenté |

### Lot 1 · Thème en rôles

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 1.1 | `Theme.js` supprimé | `git ls-files "*Theme.js"` | vide |
| 1.2 | Thème généré | `git ls-files desktop/design/tokens.json desktop/qml/theme/Theme.qml desktop/tools/gen-theme.mjs` | les trois présents ; ligne 1 de `Theme.qml` : `// Généré depuis design/tokens.json — ne pas éditer` |
| 1.3 | Génération reproductible | `node desktop/tools/gen-theme.mjs` puis `git diff --exit-code desktop/qml/theme` | code 0 |
| 1.4 | Plus de couleur en dur | `git grep -nE "#[0-9a-fA-F]{3,8}\b" -- "desktop/qml/*.qml" "desktop/qml/*.js" ":!desktop/qml/theme/*"` | vide |
| 1.5 | Plus de taille de police en dur | `git grep -nE "pixelSize:\s*[0-9]" -- desktop/qml` | vide |
| 1.6 | Plus de rayon en dur | `git grep -nE "radius:\s*[0-9]" -- desktop/qml ":!desktop/qml/theme/*"` | vide |
| 1.7 | Polices Canvas | `git grep -nE "\"[0-9]+px " -- desktop/qml` | vide |
| 1.8 | Rôles déclarés | lecture de `Theme.qml` | `surfaceBase`, `surfacePanel`, `surfaceRaised`, `textPrimary`, `textSecondary`, `textTitle`, `controlBorder`, `focusRing`, `selection`, `stateOk`, `stateWarn`, `stateDanger`, `signalPre`, `signalPost`, `recActive` ; plus `dangerBg`, `cautionBg`, `onAccent`, `meterLow`, `code*`, `fontGraph`, `fontCaption`, `radiusXs…radiusXl` |
| 1.9 | Valeurs inchangées | comparer `tokens.json` aux valeurs Ardoise d'origine | identiques (les nouvelles valeurs arrivent à l'étape A de la refonte) |
| 1.10 | Style Qt Quick Controls | dossier du style « SCMixer », chargé au démarrage | présent ; capture d'un champ de saisie ≥ 4,5:1 |
| 1.11 | Garde-fou | `tests/tst_notheme.cpp` dans `CMakeLists.txt` et au vert | oui |

### Lot 2 · Couche de ressources

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 2.1 | Plus de chemin d'API dans le QML | `git grep -n "/api/" -- desktop/qml` | vide |
| 2.2 | Plus d'appel de transport dans le QML | `git grep -nE "Api\.(get\|post\|put\|patch\|patchStage\|del)\(" -- desktop/qml` | vide |
| 2.3 | Diffusion générale supprimée | `git grep -n "responseReceived" -- desktop` | vide (ou seulement dans un test de non-régression) |
| 2.4 | Routes générées | `desktop/tools/gen-routes.mjs` puis `git diff --exit-code desktop/src/ApiRoutes.h` | code 0 |
| 2.5 | Objets de ressource | lecture de `desktop/src` | `SourceProcessing`, `OutputProcessing`, `Presets`, `Benches`, `Analyzer`, `EngineLog`, `NodeTree`, `Recording` ; une instance partagée par `sourceId` |
| 2.6 | Identité explicite | `git grep -n "replace(" -- desktop/qml/controls/DspImplementation.qml` | plus d'extraction de cible par expression régulière |
| 2.7 | Regroupement et état confirmé | test de rafale de knob dans `tst_resources` | un seul PATCH par fenêtre, affichage qui suit la réponse |
| 2.8 | Réponse à son demandeur | test « deux vues, même chemin » | chacune reçoit sa réponse |

### Lot 3 · Registre d'étages

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 3.1 | Bloc `ui` publié | `git grep -n "\"ui\"" -- desktop/tests/fixtures/parameters.json \| head` | présent pour chaque étage, `page` parmi les 7 types |
| 3.2 | `switch` supprimé | `git grep -nE "case \"(input\|smoothing\|inputCompressor\|eq\|hp\|lp\|filters\|pitch\|bandCompressor\|mix\|infraHpf\|sideHpf\|clipper\|compressor\|limiter)\"" -- desktop/qml` | vide |
| 3.3 | Libellés d'étage hors du QML | `git grep -nE "signal latéral\|sorties 1/2" -- desktop/qml` | vide |
| 3.4 | Registre et repli | `StagePageRegistry` ; test avec un étage fictif `page: "compact"` | s'affiche et se règle sans code QML |
| 3.5 | Capture qui suit la chaîne | `--capture` | une capture par étage servi, `smoothing` compris |

### Lot 4 · Courbes (facultatif)

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 4.1 | Accord de l'utilisateur | trace dans `restructuration.md` | présente, sinon S.O. |
| 4.2 | Route de réponse et évaluateur générique | `tst_curvemath` étendu | écart < 0,1 dB sur les fixtures |

### Lot 5 · Actions globales

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 5.1 | `GlobalActions` et raccourcis | test QML | Panic et arrêt de prise joignables au clavier depuis les cinq espaces et une fenêtre détachée |
| 5.2 | `RecordStatus` | test QML à 355 px | bouton Arrêter entièrement visible |

### Lot 6 · Composants préparés

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 6.1 | `display.kind: "db"` | `git grep -n "\"db\"" -- engine/src/contract desktop/tests/fixtures/parameters.json` | publié pour le volume ; conversion testée (0 → −∞) |
| 6.2 | `ScaleAxis`, `MeterModel` | tests QML | présents et au vert |
| 6.3 | `ChainStage.bypassable` | test QML | signal relié à `setEnabled`, interrupteur masqué |
| 6.4 | Rendu inchangé | G6 | oui |

### Lot 7 · Graphe audio : aucune adhérence, rien de figé

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 7.1 | Ressource unique | `git ls-files "*SignalGraphSnapshot*"` ; lecture de `SignalTopology` | fichier supprimé ; modèle générique (`groups`, `nodes`, `buses`, `edges`), `revision`, `capturedAt`, `status`, `orphans` |
| 7.2 | Topologie exécutée | fixture de topologie | groupes et nœuds dans l'ordre d'exécution, bus lus et écrits avec plage de canaux, identités stables ; indices regroupés dans `hints` et documentés comme facultatifs |
| 7.3 | Aucun vocabulaire de SCMixer | `git grep -nE "\"master\"\|\"cue\"\|vstReturn\|mx_\|inputCompressor\|bandCompressor\|\"eq\"\|\"mix\"" -- "desktop/qml/panels/Graph*" "desktop/qml/panels/Signal*"` | vide |
| 7.4 | Aucune dimension figée | `git grep -nE "(width\|height\|gap\|step\|rowHeight\|cardWidth\|cardHeight)\s*:\s*[0-9]" -- "desktop/qml/panels/Graph*" "desktop/qml/panels/Signal*"` | vide (tout vient du thème) |
| 7.5 | Rendu sans indice | fixture de l'archive sans `hints` | rails, sommes, dérivation et sorties corrects |
| 7.6 | Indices inconnus | `kind` inconnu, `alignKey` sans libellé | pastille générique, aucune erreur |
| 7.7 | Variété de topologies | fixtures 1 / 20 sources, 3 sommes, 2 dérivations, départ parallèle, cycle, somme sans lecteur, groupe vide | toutes dessinées sans code spécifique |
| 7.8 | Pastilles extensibles | `git grep -nE "#[0-9a-fA-F]{6}" -- desktop/qml/panels/GraphBadge.qml` ; lecture du composant | vide ; type lu dans `hints.kind`, tokens `node*` ; aucune table de types figée |
| 7.9 | Texte non réduit | test QML au zoom minimal et à chaque `detailLevel` | polices ≥ taille de base |
| 7.10 | Révisions divergentes, orphelins | fixtures | état `stale` ; orphelins listés, non dessinés |
| 7.11 | Zéro mutation | test : sélection, repli, niveau de détail, zoom | aucune requête de modification |
| 7.12 | Plus de position locale | lecture du code ; recherche `Réorganiser` dans `qml/` | aucune position de bloc hors topologie, « Réorganiser » supprimé, geste de déplacement absent ou désactivé (voir plus bas) |

## Point nouveau : le déplacement des blocs modifie le traitement SuperCollider

Le prototype de l'archive (commit `57c4af2`, `graphe-deplacement.png`) déplace un bloc comme une simple disposition. L'utilisateur a précisé que **déplacer un bloc impacte le traitement SC** (ordre d'exécution, rattachement à un groupe) : c'est une mutation, spécifiée par `deplacement-blocs-agent.md` et soumise à des décisions côté moteur qui ne sont pas encore prises.

Vérifie donc l'inverse de ce que fait le prototype :

- aucune position de bloc n'est conservée à côté de la topologie ; la carte est recalculée depuis la topologie confirmée ;
- « Réorganiser » et le décalage anti-chevauchement ont disparu ;
- si un geste de déplacement existe, il est désactivé derrière un drapeau tant que les routes du moteur n'existent pas, et il n'envoie rien sans « Appliquer ».

## Corrections que tu peux faire toi-même

Sur `restructuration/corrections`, un commit par correction, uniquement pour :

- un littéral de couleur, de taille, de rayon ou de police oublié (1.4 à 1.7, 7.4) : le remplacer par le token existant de valeur identique ;
- un chemin `/api/` ou un appel de transport oublié dans une vue (2.1, 2.2) quand l'intention existe déjà sur l'objet de ressource ;
- un nom du moteur ou une dimension oubliés dans le rendu du graphe (7.3, 7.4) quand la donnée générique ou le token existe déjà ;
- des fixtures non régénérées (G3) ;
- un test manquant pour un comportement déjà en place (2.7, 2.8, 5.2, 7.7, 7.8).

Tout le reste (lot incomplet, changement de contrat, décision d'ergonomie, échec de G4 ou G5) va dans le rapport, sans correction.

## Rapport attendu

Fichier `desktop/docs/verification-restructuration.md`, et le même contenu dans ta réponse finale :

1. Branche et commit vérifiés, date, environnement (Qt, compilateur).
2. Tableau de tous les contrôles : numéro, verdict (OK / KO / S.O.), preuve.
3. Corrections faites : commit, contrôle concerné.
4. **Feu vert de la refonte** :

   | Étape de la refonte | Dépend de | Verdict |
   |---|---|---|
   | A · Palette et rôles | lot 1 | GO / NO-GO |
   | B · Barre commune | lots 1, 5 | |
   | C · Console | lots 1, 2, 6 | |
   | D · Traitements | lots 1, 2, 3, 6 (lot 4 facultatif) | |
   | E · Master dans Mesures | lots 1, 2, 5, 6 | |
   | F · Finitions | A à E | |
   | G · Graphe audio | lots 1, 2, 7 (contrôles 7.1 à 7.12) ; le déplacement des blocs a sa propre consigne | |

   G1 à G5 en échec bloquent toutes les étapes.
5. Décisions à demander à l'utilisateur.

## Décisions à demander à l'utilisateur, sans les trancher

- **Déplacement des blocs** : mouvements permis, conséquences, comportement audio pendant la bascule, enregistrement dans la session (voir `deplacement-blocs-agent.md`).
- Tout écart au critère G5 (le moteur a changé au-delà des données d'affichage) : à valider avant la refonte.
