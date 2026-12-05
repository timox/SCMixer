# Restructuration de l'interface Qt de SCMixer, avant la refonte graphique

Consigne pour un agent de code qui travaille dans `timox/SCMixer`. Référence d'analyse : commit `0bfcde7`.

## Ta mission

Restructurer `desktop/` pour que les maquettes de la direction Ardoise puissent ensuite être réalisées sans toucher à la logique. Cette mission **ne change pas le rendu**. Chaque lot laisse l'interface identique au pixel près, sauf les deux exceptions annoncées (lot 1, champs de saisie ; lot 5, emplacement de Panic et de l'arrêt de prise).

Les maquettes et le système graphique sont dans le design system « SCMixer » (artefact Claude, sections *Propositions* et *Adhérence code ↔ GUI*). Tu n'as pas besoin d'y accéder : tout ce qu'il te faut est dans ce fichier.

## Hors périmètre, sans exception

- **Le traitement du son.** Aucune modification de `engine/sc/`, des SynthDefs, des graphes de traitement, des valeurs par défaut, des mesures ni du routage audio. Pas de nouvelle mesure, pas de solo, pas de changement de comportement de l'envoi Cue.
- La refonte visuelle elle-même : nouvelles couleurs, nouvelles mises en page, nouveaux composants visibles.
- Le pilote TimoxVasio et `TimoxVasioClient.cpp`.
- Pousser, fusionner, publier. Tu prépares des commits sur une branche, l'utilisateur relit.

Si un lot semble exiger un changement côté son, arrête-toi et décris le besoin au lieu de le faire.

## Règles du dépôt à respecter

- Lis `AGENTS.md` et `desktop/README.md` avant de commencer. Ils priment sur ce fichier en cas de conflit.
- L'interface affiche l'**état confirmé** par l'API : pas d'état optimiste, n'en introduis pas.
- Aucune plage, pas, borne ou valeur par défaut en dur dans `qml/` ou `src/` (`tests/tst_noranges.cpp`).
- Après tout changement du contrat de l'API : `node engine/tools/export-fixtures.mjs` depuis la racine, puis `npm test` dans `engine/`.
- Build et tests Qt :

  ```
  cmake --preset mingw
  cmake --build build\mingw
  ctest --preset mingw
  ```

- Vérification visuelle : `scmixer.exe --capture <dossier>` enregistre chaque onglet et chaque page d'étage. Fais une capture de référence **avant** le lot 1 et compare après chaque lot.
- Un commit par étape cohérente, message en français, à l'impératif. Une branche par lot (`restructuration/lot-N-…`).

## État de départ (mesuré au commit `0bfcde7`)

| Constat | Où |
|---|---|
| `Theme.js` (`.pragma library`) importé par 52 fichiers ; il donne des valeurs, pas des rôles | `qml/controls/Theme.js`, `MixerPalette.qml` |
| 12 couleurs en dur hors thème, dans 7 fichiers | `ErrorBanner`, `Toggle`, `ModelSelector`, `Meter`, `DspImplementation`, `EngineBar`, `RecordBar` |
| 10 tailles de police en dur (10, 11, 14, 15 px) dans 9 fichiers ; `"10px sans-serif"` dans un Canvas | dont `graphs/TransferGraph.qml` |
| 56 rayons littéraux, six valeurs de 1 à 6 px | tout `qml/` |
| Champs, listes et menus sur le style Basic de Qt (champ blanc à 1,61:1) | contrôles Qt Quick Controls non stylés |
| 40 appels `Api.get/post/put/patch/patchStage/del` et environ 60 chemins `/api/…` écrits dans 19 fichiers QML et JS | `PresetsTab` (×9), `BenchPanel` (×8), `ProcessingWorkspace`, `OutputStrip`… |
| `responseReceived(method, path, body)` diffusé à toutes les vues ; 10 vues filtrent par `path === …` | `ApiClient.h`, vues QML |
| Graphe de traitement, presets, bancs, analyseur, journal, arbre des nœuds : caches locaux aux vues, hors `StateStore` | vues QML |
| Cible retrouvée depuis l'URL par expression régulière | `controls/DspImplementation.qml` |
| Choix de la page d'étage par `switch` sur 13 clés, règle « HP + LP = filters » en dur | `panels/ProcessingWorkspace.qml` |
| Libellés propres à un étage côté Qt (« sur le signal latéral (S) », indicateurs `stereo` / `pitch`, « sorties 1/2 » avec repli 1 et 3) | `ProcessingWorkspace.qml`, pages |
| 9 fonctions de courbe qui réimplémentent les UGens (`eqResponse`, `crossoverResponse`, `compressorCurve`…) | `src/CurveMath.cpp` (362 lignes) |
| Parcours de capture qui réénumère les pages et oublie `smoothing` | `src/main.cpp`, `captureTabs` |

## Ordre des lots

```
Lot 0  Filets de sécurité
Lot 1  Thème en rôles            ─┐
Lot 5  Actions globales           │ indépendants, petits
Lot 2  Couche de ressources      ─┤
Lot 3  Registre d'étages          │ dépend du lot 2
Lot 4  Courbes : une seule vérité │ dépend du lot 3
Lot 6  Composants préparés       ─┘ dépend des lots 1 et 2
```

Commence par les lots 0, 1 et 5. Ne commence pas le lot 3 avant que le lot 2 soit relu.

---

## Lot 0 · Filets de sécurité

**But.** Pouvoir prouver que les lots suivants ne changent rien.

1. Build et `ctest` au vert sur la branche de départ ; note le nombre de suites.
2. Captures de référence : `scmixer.exe --capture captures/reference` contre un moteur démarré avec les fixtures.
3. Script de comparaison d'images (`desktop/tools/compare-captures.py` ou équivalent) qui sort la liste des captures différentes au-delà d'un seuil de 0,1 % de pixels.
4. Inventaire en tête de la branche, dans `desktop/docs/restructuration.md` : les chiffres du tableau « État de départ », recomptés par commande.

**Sortie.** Captures et script versionnés, inventaire recompté, `ctest` au vert.

## Lot 1 · Thème en rôles

**But.** Une seule source pour l'apparence, adressée par rôle, prête à recevoir la palette des maquettes.

1. **Source des tokens.** Ajoute `desktop/design/tokens.json`, exporté du design system (format : familles `color`, `type`, `spacing`, `radius`, `size`, chacune une liste `{name, value, usage}`). Valeurs actuelles d'Ardoise, sans changement.
2. **Générateur.** `desktop/tools/gen-theme.mjs` (Node, déjà présent dans le dépôt) produit `qml/theme/Theme.qml` : `pragma Singleton`, `QtObject`, propriétés en lecture seule. Le fichier généré porte en ligne 1 `// Généré depuis design/tokens.json — ne pas éditer`.
3. **Compatibilité d'abord.** Le singleton expose **les mêmes noms** que `Theme.js` (`Theme.bg`, `Theme.fontSmall`, `Theme.cellWidth`…). Remplace les 52 `import "…/Theme.js" as Theme` par l'import du module (`import SCMixer.Theme`) : diff mécanique, rendu identique. Déclare le singleton dans `qt_add_qml_module` (`QT_QML_SINGLETON_TYPE TRUE`).
4. **Rapatrier les littéraux** sous un nom, valeur inchangée :

   | Nom | Valeur | Remplace |
   |---|---|---|
   | `dangerBg` | `#3a1f1f` | ErrorBanner, EngineBar, RecordBar |
   | `cautionBg` | `#33301f` | EngineBar, RecordBar |
   | `onAccent` | `#101215` | Toggle, ModelSelector |
   | `meterLow` | `#2f7a4c` | Meter |
   | `codeComment` / `codeString` / `codeNumber` / `codeIdent` | `#8996a8` / `#a3d8a4` / `#efc889` / `#79c4f8` | DspImplementation |
   | `fontGraph` | `10` | graduations Canvas |
   | `fontCaption` | `11` | légendes 11 px |
   | `radiusXs` … `radiusXl` | `2` `3` `4` `5` `6` | rayons littéraux (1 px : garder un `radiusHair` ou passer à 2 si le rendu ne bouge pas) |

   Les Canvas lisent leur police depuis le thème (`Theme.fontGraph + "px " + Theme.fontFamily`).
5. **Ajouter les rôles**, comme alias des valeurs existantes, sans rien recolorer : `surfaceBase`, `surfacePanel`, `surfaceRaised`, `textPrimary`, `textSecondary`, `textTitle`, `controlBorder`, `focusRing`, `selection`, `stateOk`, `stateWarn`, `stateDanger`, `signalPre`, `signalPost`, `recActive`. Aujourd'hui `controlBorder` vaut `line`, `signalPre` vaut `dim`, `signalPost` vaut `accent`, `recActive` vaut `mute`. La refonte changera la valeur des rôles, pas les composants.
6. **Style Qt Quick Controls « SCMixer ».** Un dossier de style pour `TextField`, `ComboBox`, `Menu`, `ScrollBar`, `ToolTip` qui lit le thème. **Seul changement visible autorisé du lot** : les champs de saisie quittent le blanc du style Basic et passent à au moins 4,5:1.
7. **Test** `tests/tst_notheme.cpp`, sur le modèle de `tst_noranges.cpp` : refuse dans `qml/` (hors `qml/theme/`) toute couleur `#rgb`/`#rrggbb`, toute `pixelSize: <nombre>`, tout `radius: <nombre>` et toute police Canvas littérale.

**Sortie.** `Theme.js` supprimé, `tst_notheme` au vert, captures identiques hors champs de saisie, `gen-theme.mjs` reproductible (régénérer ne crée aucun diff).

**Piège.** Un singleton QML est réactif : ne lie pas une valeur du thème dans une boucle de rendu Canvas sans `requestPaint()` sur changement, sinon le prochain changement de palette ne redessinera pas.

## Lot 2 · Couche de ressources entre QML et `ApiClient`

**But.** Le QML exprime des intentions ; il ne connaît plus ni chemins ni format de transport.

1. **Routes générées.** `desktop/tools/gen-routes.mjs` lit `engine/openapi.yaml` (49 chemins, 59 opérations) et produit `src/ApiRoutes.h` : une fonction par opération, paramètres de chemin typés (`ApiRoutes::sourceProcessingStage(sourceId, stage)`).
2. **Réponse à son demandeur.** `ApiClient` rend un identifiant de requête ou accepte un rappel (`QJSValue`) ; la réponse revient à l'appelant seul. Garde `responseReceived` le temps de la migration, marqué obsolète, puis supprime-le.
3. **Objets de ressource** en C++, exposés à QML, chacun propriétaire de son chemin, de son rafraîchissement et de ses événements d'état :

   | Objet | Remplace | Intentions exposées |
   |---|---|---|
   | `SourceProcessing(sourceId)` | GET/PATCH dans `ProcessingWorkspace`, `StageControls` | `graph`, `setField(stage, key, value)`, `setEnabled(stage, on)`, `resetStage(stage)` |
   | `OutputProcessing(outputId)` | idem pour Master et Cue | idem + `copyMasterToCue()` |
   | `Presets` | 9 chemins de `PresetsTab` | `list`, `save(name)`, `load(id)`, `remove(id)` |
   | `Benches` | 8 chemins de `BenchPanel` | selon les opérations existantes |
   | `Analyzer`, `EngineLog`, `NodeTree`, `Recording` | caches locaux | lecture, rafraîchissement, commandes existantes |

   `setEnabled` passe par le `patchStage` existant sur le champ `enabled` déjà présent : aucun nouveau champ.
4. **Graphe de chaque source disponible à la demande** : `SourceProcessing` est instanciable par source et partagé (une instance par `sourceId`), pour que la console puisse plus tard afficher une carte de chaîne par tranche.
5. **Identité explicite.** `DspImplementation` reçoit la cible en propriété ; supprime l'extraction par expression régulière.
6. Migre **une vue par commit**, en commençant par la plus isolée (`BenchPanel`), en finissant par `ProcessingWorkspace`.
7. **Tests.** `tst_resources.cpp` contre les fixtures ; test qui échoue si une chaîne `"/api/` apparaît dans `qml/` ; test que chaque intention correspond à une opération d'`openapi.yaml` ; test que deux vues ouvertes sur le même chemin reçoivent chacune leur réponse.

**Sortie.** Aucun `"/api/` ni `Api.get/post/…` dans `qml/`, `responseReceived` supprimé, captures identiques, `ctest` au vert.

**Piège.** Le regroupement des champs en attente de `patchStage` et l'absence d'état optimiste doivent survivre à la migration. Teste une rafale de déplacements de knob : un seul PATCH par fenêtre de regroupement, affichage qui suit la réponse.

## Lot 3 · Registre d'étages piloté par le contrat

**But.** Ajouter ou renommer un étage ne demande plus de toucher au QML.

1. **Contrat d'affichage** (côté `engine/src/contract`, **sans toucher au son**) : chaque étage du catalogue publie un bloc `ui` dans `GET /api/parameters` :

   ```json
   "ui": { "page": "eq", "context": "sur le signal latéral (S)", "indicator": "stereo", "graph": "eqResponse" }
   ```

   `page` ∈ `compact`, `eq`, `filters`, `dynamics`, `multiband`, `highpass`, `limiter` (les 7 pages existantes). La règle « HP + LP = filters » devient `"page": "filters"` sur les deux étages, avec un `group` commun. Les en-têtes « sorties 1/2 » se lisent dans l'état des sorties, sans valeur de repli en dur.
2. Régénère les fixtures, `npm test` dans `engine/`.
3. **Registre QML** `StagePageRegistry` : `page` → composant, repli sur la page compacte pour un type inconnu (aujourd'hui `null`). Supprime le `switch` de `ProcessingWorkspace.qml`.
4. **Parcours de capture** de `main.cpp` : suit la chaîne servie par `processing-graph` au lieu d'une liste en dur ; `smoothing` est capturé.
5. **Test** : une fixture avec un étage fictif (`"page": "compact"`) s'affiche et se règle sans aucun changement de code QML.

**Sortie.** Plus de clé d'étage ni de libellé d'étage dans `qml/` (vérifié par recherche), captures identiques plus la capture de `smoothing`.

## Lot 4 · Courbes : une seule vérité

**But.** La connaissance des réponses de filtre vit à un seul endroit.

À faire **seulement après accord explicite de l'utilisateur**, car le lot ajoute une route au moteur. Il ne modifie aucun SynthDef ni aucun traitement : il calcule pour l'affichage ce que `CurveMath` calcule déjà.

1. Route `GET …/processing-graph/response?stage=…&points=…` côté Node, qui calcule la réponse depuis le catalogue (les formules de `CurveMath.cpp`, portées telles quelles) ; tests de non-régression qui comparent aux 12 courbes de `tst_curvemath.cpp`.
2. `CurveMath` devient un évaluateur générique piloté par le descripteur `response`, réservé à l'aperçu pendant un glissement.
3. Écart toléré entre route et aperçu : 0,1 dB sur les fixtures.

**Sortie.** Les 9 fonctions spécialisées de `CurveMath` remplacées par un évaluateur ; `tst_curvemath` étendu, au vert ; graphes identiques sur les captures.

## Lot 5 · Actions globales

**But.** Panic et l'arrêt de prise atteignables partout, préalable aux maquettes 1 et 3.

1. Singleton C++ `GlobalActions` : `panic()`, `stopRecording()`, `pauseRecording()`, branchés sur les opérations existantes ; état de prise lu dans `Engine.recording`.
2. Raccourcis clavier (Panic : `Ctrl+Échap` ; arrêt de prise : `Ctrl+Maj+R`) valables dans toutes les fenêtres, satellites compris.
3. Un composant `RecordStatus` (durée, format, bouton Arrêter) placé dans la barre commune ; `RecordBar` dans Session l'utilise aussi. **Changement visible autorisé** : ce composant apparaît dans la barre commune pendant une prise.
4. Test QML : à 355 px de large, le bouton Arrêter reste visible et cliquable.

**Sortie.** Panic et arrêt de prise joignables au clavier depuis les cinq espaces et depuis une fenêtre détachée.

## Lot 6 · Composants préparés (API seulement)

**But.** Les composants que les maquettes réutilisent ont leur interface définitive ; leur apparence ne change pas encore.

1. **`ScaleAxis`** : graduation partagée, qui reçoit une fonction de position (valeur → fraction) et une liste de repères. Utilisée par le vumètre et les graphes ; le fader l'utilisera à la refonte.
2. **`Fader`** : propriété `display` lue dans le descripteur. Ajoute au contrat d'affichage `display.kind: "db"` pour le volume (conversion `20·log10(v)`, v = 0 → −∞), comme `linexp` et `bipolar`. Le fader garde son affichage actuel tant que la refonte n'est pas faite ; seule la conversion est prête et testée.
3. **`MeterModel`** : une instance par source ou sortie, adressée par clé, alimentée par les mesures crête/RMS existantes ; `Meter` s'y branche au lieu de lire les tableaux directement. Ajoute le maintien de crête en propriété désactivée par défaut.
4. **`ChainStage`** : propriété `bypassable` et signal `bypassToggled(on)` reliés à `SourceProcessing.setEnabled` ; interrupteur masqué tant que la refonte n'est pas faite.
5. Règle du dépôt : extraire un composant commun dès deux usages, pas avant.

**Sortie.** Tests QML de `ScaleAxis`, de la conversion `db` et de `MeterModel` ; captures identiques.

---

## Fin de mission

- `ctest` et `npm test` au vert, fixtures régénérées si le contrat a changé.
- Captures comparées au lot 0 : identiques, sauf les champs de saisie (lot 1) et l'état de prise dans la barre commune (lot 5).
- `desktop/docs/restructuration.md` mis à jour : pour chaque lot, ce qui a été fait, les chiffres avant/après, ce qui reste.
- Rapport final à l'utilisateur : branches prêtes, lots non faits et pourquoi, tout point où un besoin côté son est apparu (décrit, pas traité).
