# Adhérence code ↔ GUI

Évaluation du couplage entre l'interface Qt et le reste de SCMixer, au commit `0bfcde7` (le graphe audio d'après l'archive VST3 du 3 décembre, voir la section **Graphe audio**), puis plan de remédiation qui rend possibles les trois maquettes. Lecture du code uniquement : rien n'a été exécuté ni modifié dans le dépôt. Les audits du dépôt (`docs/audits/interface-onglets`, `docs/audit-architecture-modulaire.md`) traitent déjà la perte d'édition concurrente, la reconnexion et le stockage des espaces ; ils ne sont pas répétés ici.

## Verdict

| Frontière | Adhérence | En bref |
|---|---|---|
| GUI ↔ système graphique | **Moyenne** | `Theme.js` est bien central (plus de 450 références), mais il donne des valeurs, pas des rôles. Littéraux, tailles et rayons s'échappent, et le style Basic de Qt fournit ce que le thème ne couvre pas. |
| GUI ↔ API du moteur | **Forte** | 40 appels de transport et environ 60 chemins REST écrits dans 19 fichiers QML et JS. 10 vues écoutent toutes les réponses et les trient par égalité de chaîne. |
| GUI ↔ traitements DSP | **Moyenne à forte** | Les champs viennent bien du catalogue (`GET /api/parameters`). Le choix des pages, certains libellés et le calcul des courbes restent écrits étage par étage côté Qt. |
| GUI ↔ télémétrie | **Faible** (bien) | Mesures séparées des réglages, flux d'onde partagé avec abonnement à la visibilité. |
| GUI ↔ topologie SC (graphe audio, en cours) | **Moyenne** | Composants déjà branchés sur le thème et une sélection commune ; mais deux relevés sans révision commune, vocabulaire du moteur (`master`, `cue`, `vstReturn`, `mx_vst3_return_2`) dans la mise en page, zoom géométrique. |
| GUI ↔ pilote TimoxVasio | **Exception** | Lecture directe de l'API du pilote par `TimoxVasioClient.cpp`, déjà relevée par l'audit du dépôt. |

## 1 · GUI ↔ système graphique

**Ce qui tient.** Une palette (`Theme.js`) branchée sur la `Palette` Qt (`MixerPalette.qml`) ; des échelles nommées pour les polices (`fontSmall` ×65, `fontNormal` ×13…) et les cellules de knob ; une direction documentée (comparateur `docs/maquettes/directions`).

**Ce qui fuit.**
- **12 couleurs hors thème** dans 7 fichiers : fonds d'erreur et d'attente (`#3a1f1f` ×3, `#33301f` ×2), texte sur accent (`#101215` ×2), bas de vumètre, coloration du code.
- **10 tailles de police en dur** (10, 11, 14, 15) dans 9 fichiers ; `TransferGraph.qml` dessine en `"10px sans-serif"`, indépendamment de Segoe UI.
- **Rayons non nommés** : 56 occurrences sur six valeurs de 1 à 6 px.
- **Pas de rôles** : le thème dit `line`, pas « bordure de contrôle » ni « focus ». D'où `line` utilisé comme contour de bouton à 1,79:1, et les champs de saisie qui retombent sur le blanc du style Basic (1,61:1, constat de l'audit).
- **Non réactif** : `.pragma library` est figé au chargement ; le mode dense passe par des propriétés `dense` composant par composant.
- **Palettes au moment de l’audit** : les captures de `d90ef42:desktop/docs/captures` sont deux générations derrière le code, la documentation visuelle ne suit pas.

## 2 · GUI ↔ API du moteur

**Ce qui tient.** Un seul client (`ApiClient`, exposé `Api`), un magasin d'état confirmé (`StateStore`, exposé `Engine`), un `patchStage` qui regroupe les champs en attente, un contrat OpenAPI (`engine/openapi.yaml`, 49 chemins, 59 opérations).

**Ce qui adhère.**
- **Les vues fabriquent les URL.** `"/api/sources/" + target + "/processing/"`, `"/api/outputs/cue/copy-master"` (écrit dans deux fichiers), `"/api/presets/"` ×9 dans `PresetsTab.qml`, `"/api/benches/…"` ×8 dans `BenchPanel.qml`. Un renommage de route touche le QML.
- **Diffusion générale des réponses.** `responseReceived(method, path, body)` part vers toutes les vues ; 10 d'entre elles le filtrent par `path === ws.graphPath`. Une réponse n'a pas de destinataire : deux vues qui demandent le même chemin reçoivent chacune la réponse de l'autre.
- **Caches locaux hors du magasin.** Graphe de traitement, vue d'ensemble, presets, bancs d'essai, analyseur, journal, arbre des nœuds : chaque vue fait son `GET` et garde le résultat. La carte de chaîne par tranche (maquette 1) aurait besoin du graphe de chaque source, que seul `ProcessingWorkspace` charge aujourd'hui, pour une seule cible.
- **Identité reconstruite depuis l'URL.** `DspImplementation.qml` extrait la cible d'un chemin par expression régulière (`"/api/$1/"`).

## 3 · GUI ↔ traitements DSP

**Ce qui tient.** Le catalogue publie champs, bornes, conversions d'affichage (`linexp`, `bipolar`), applicabilité par largeur et par modèle ; `Contract.js` et `StageControls` en font des contrôles sans connaître l'étage. Sept pages sur sept composent `StageControls`. Le couple modèle demandé / modèle chargé remonte jusqu'au bloc de chaîne.

**Ce qui adhère.**
- **Choix de la page par `switch`** dans `ProcessingWorkspace.qml` : 13 clés d'étage réparties sur 7 pages, `null` pour un étage inconnu. Règle « HP + LP = filters » écrite en dur.
- **Libellés et indicateurs propres à un étage côté Qt** : « sur le signal latéral (S) » pour `sideHpf`, indicateur `stereo` pour `mix` ou `pitch` pour `pitch`, en-têtes « sorties 1/2 » avec des valeurs de repli 1 et 3.
- **Connaissance DSP en double.** `CurveMath.cpp` (362 lignes, 9 fonctions dont `eqResponse`, `crossoverResponse`, `compressorCurve`, `limiterCurve`, `clipperCurve`) réimplémente les UGens de SuperCollider ; le catalogue ne publie que `response.kind` et le nombre de sections. Un nouveau modèle de filtre doit être appris au moteur, au catalogue et au C++.
- **Inventaire répété** : le parcours de capture de `main.cpp` réénumère les pages et oublie `smoothing`.

Ajouter un étage aujourd'hui : SynthDef, catalogue, descripteurs, ordre de graphe côté moteur, **puis** `switch` QML, page éventuelle, `main.cpp`, `CurveMath` si l'étage a une courbe.

## 4 · GUI ↔ télémétrie

Les mesures arrivent hors de l'état des réglages (`sourceMeter`, `outputMeter`), l'onde passe par `WaveformStream` avec abonnement des seules vues visibles. Rien à reprendre pour les maquettes : elles consomment ces flux tels quels, via un `MeterModel` partagé (R6).

## Plan de remédiation

Dans l'ordre où les maquettes en ont besoin. Chaque étape se livre seule, avec son test, sans changer le rendu tant que la maquette n'est pas adoptée.

| # | Action | Débloque | Effort | Critère de sortie |
|---|---|---|---|---|
| R1 | **Thème en rôles.** Remplacer `Theme.js` par un singleton QML `Theme` (rôles `surface.*`, `text.*`, `control.border`, `focus`, `signal.*`, `state.*`, échelles `type`, `space`, `radius`), **généré depuis le `tokens.json` de ce système**. Rapatrier les 12 littéraux et les 10 tailles. Ajouter un style Qt Quick Controls « SCMixer » pour les champs, listes et menus au lieu de Basic. | Les trois maquettes (`controlBorder`, `muteText`, `recActive`, `signalPre/Post`) | M | Une vérification CI échoue sur `#rrggbb` ou `pixelSize: <nombre>` hors du thème ; tous les champs de saisie mesurent ≥ 4,5:1. |
| R2 | **Couche de ressources entre QML et `ApiClient`.** Objets C++ par ressource (`SourceProcessing(target)`, `OutputProcessing`, `Presets`, `Analyzer`, `Recording`…) qui possèdent leur chemin, leur rafraîchissement et leurs événements, et exposent des **intentions** (`setField(stage, key, value)`, `setBypass(stage, on)`, `copyMasterToCue()`). Constantes de routes générées depuis `openapi.yaml`. Réponse rendue à son demandeur (identifiant de requête ou rappel), fin du filtrage par chaîne. | Maquette 1 (carte de chaîne par tranche), maquette 2 (contournement dans le bloc) | L | Aucune chaîne `"/api/` dans `desktop/qml` ; un test vérifie que chaque intention correspond à une opération OpenAPI ; deux vues sur le même chemin reçoivent chacune leur réponse. |
| R3 | **Registre d'étages piloté par le contrat.** Le catalogue publie pour chaque étage un `ui` : type de page (`compact`, `eq`, `filters`, `dynamics`, `multiband`, `highpass`, `limiter`), libellé de contexte, graphe associé. Côté Qt, un registre type → composant avec repli sur la page compacte, et un parcours de capture qui suit la chaîne servie. | Maquette 2 (grille à vignettes, éditeur générique) | M | Un étage ajouté en mémoire dans une fixture s'affiche et se règle sans toucher au QML ; la capture couvre `smoothing`. |
| R4 | **Une seule vérité pour les courbes.** Publier la réponse depuis le moteur (`GET …/processing-graph/response?points=`) calculée à partir du même catalogue que SuperCollider ; garder dans Qt un évaluateur biquad **générique**, piloté par le descripteur `response`, pour l'aperçu de glissement seulement. | Maquette 2 (vignettes, poignées), maquette 3 (vignettes et courbes Master) | M | Les 9 fonctions de `CurveMath` deviennent un évaluateur ; écart < 0,1 dB entre la réponse moteur et l'aperçu sur les fixtures. |
| R7 | **Topologie en ressource, rendu générique.** Un objet C++ `SignalTopology` remplace `SignalGraphSnapshot` : instantané unique (révision, horodatage, identités stables, liens orphelins signalés) de la topologie telle que scsynth l'exécute (groupes, nœuds dans l'ordre, bus lus et écrits). Indices d'affichage facultatifs (`kind`, `alignKey`, `instrumented`, libellés). Le rendu déduit rails, sommes et dérivations des bus ; il ne contient aucune liste d'étapes, de types ou de sorties et fonctionne sans les indices. | Maquette 4 | M | Aucun `"master"`, `"cue"`, nom d'étape ni nom de SynthDef dans `qml/panels/Graph*` et `Signal*` ; mêmes rendus corrects pour des topologies à 1, 4 et 20 sources, 3 sorties, 2 inserts, un cycle, et sans aucun indice. |
| R5 | **Actions globales.** Singleton `GlobalActions` : Panic et arrêt de prise avec raccourcis, état de prise lu dans `Engine.recording` et affiché dans la barre commune. | Maquettes 1 et 3 | S | Panic et « Arrêter la prise » joignables au clavier depuis tout espace et à 355 px de large. |
| R6 | **Composants révisés.** `Fader` en dB via un `display.kind: "db"` publié par le catalogue, `Meter` gradué avec maintien de crête et un `MeterModel` partagé, `ChainStage` avec interrupteur, une `ScaleAxis` partagée par fader, vumètre et graphes. Extraire un composant commun dès deux usages, règle déjà posée par l'audit du dépôt. | Les trois maquettes | M | Fader et vumètre d'une tranche s'alignent au pixel sur la même graduation ; mêmes tests de saisie que le `Knob`. |

**Ordre conseillé.** R1 et R5 d'abord (petits, visibles, sans toucher au moteur). R2 avant R3 : le registre d'étages consomme les ressources. R3 et R4 ajoutent des données d'affichage au contrat du moteur, sans changer le traitement du son. R6 au fil des maquettes adoptées.

**Hors périmètre.** Le traitement du son lui-même (SynthDefs, nouvelles mesures, comportements audio) n'est pas concerné : le plan ne touche que l'interface, son thème et la façon dont elle consomme l'API.
