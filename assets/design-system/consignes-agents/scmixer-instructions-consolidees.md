# SCMixer · instructions consolidées pour la restructuration et la refonte graphique

Document unique qui rassemble, dans l'ordre d'exécution, les dernières instructions pour les agents de code et pour les personnes qui les relisent. Il reprend le contenu des sept fichiers d'origine sans le modifier (titres décalés d'un niveau).

État du dépôt au moment de la consolidation : `main@57c4af2` (3 décembre 2026). `desktop/` et `engine/` y sont identiques au commit d'analyse `0bfcde7` ; la restructuration est en cours sur une copie locale, aucune branche `restructuration/*` n'est publiée.

## Vue d'ensemble

| Ordre | Partie | Fichier d'origine | Statut | Condition de départ |
|---|---|---|---|---|
| 1 | Restructuration, lots 0 à 6 | `restructuration-gui-agent.md` | en cours | — |
| 2 | Restructuration, lot 7 (graphe audio) | `restructuration-graphe-audio-agent.md` | à faire | lots 1 et 2 relus et fusionnés ; code du graphe (lot 2 VST3) sur la branche de travail |
| 3 | Vérification | `verification-restructuration-agent.md` | à faire | lots 0 à 7 terminés |
| 4 | Refonte graphique, étapes A à G | `refonte-graphique-agent.md` | à faire | verdict GO de la vérification pour chaque étape |
| 4 bis | Direction graphique cible (8 déc.), lots 1 à 6 : amende A, B, C, D | `direction-cible-agent.md` | à faire, **prioritaire sur les valeurs de A à D** | mêmes prérequis que la partie 4 ; Étape 0 de la consigne faite |
| 5 | Graphe audio : rendu et rails emboîtés | `rendu-graphe-audio-agent.md` | à faire | lot 7 fait ; peut précéder ou accompagner l'étape G |
| 6 | Graphe audio : déplacement des blocs | `deplacement-blocs-agent.md` | **bloqué** | décisions de l'utilisateur côté moteur ; partie 5 faite |
| 7 | Référence du système de design | `systeme-de-design-scmixer.md` | permanente | — |

```
Lots 0-6 ──► Lot 7 ──► Vérification ──► Refonte A ─► B ─► C ─► D ─► E ─► F ─► G
                  └──► Rendu du graphe (partie 5) ──────────────────────────┘
                                         Déplacement des blocs (partie 6) : après décisions moteur
      Référence du système de design : consultée tout au long, mise à jour à la fin
```

## Règles communes à toutes les parties

- `AGENTS.md` et `desktop/README.md` priment sur ce document.
- **Le traitement du son est hors périmètre** : aucune modification de `engine/sc/`, des SynthDefs, des valeurs par défaut, des mesures ni du routage audio. Une donnée absente se signale, elle ne s'invente pas. Seule exception encadrée : la partie 6, dont le côté moteur est spécifié par l'utilisateur et non par l'agent.
- L'interface affiche l'état confirmé par l'API ; aucun état optimiste.
- Rien d'écrit en dur : couleurs, tailles, rayons, polices passent par le thème ; plages et défauts viennent de `GET /api/parameters`.
- Naviguer (sélection, repli, zoom, niveau de détail) n'envoie aucune mutation. **Déplacer un bloc du graphe audio n'est pas naviguer** : c'est une mutation du traitement SuperCollider, confirmée avant envoi.
- **Graphe audio : aucune adhérence, rien de figé.** La structure (groupes, ordre d'exécution, nœuds, bus, sommes) est imposée par SuperCollider ; l'interface la représente à partir de la topologie relue dans scsynth, sans liste d'étapes, de types, de sorties ou de SynthDef, sans nombre fixe de colonnes, rangées ou rails, sans position manuelle, et reste juste sans les indices d'affichage facultatifs du moteur.
- Une branche par lot ou par étape, commits en français à l'impératif, **aucun push ni fusion** sans l'utilisateur.
- Build et tests : `cmake --preset mingw`, `cmake --build build\mingw`, `ctest --preset mingw` ; `npm test` dans `engine/` ; fixtures régénérées par `node engine/tools/export-fixtures.mjs` après tout changement de contrat ; captures par `scmixer.exe --capture <dossier>`.

## Décisions en attente (toutes parties confondues)

| Sujet | Question | Bloque |
|---|---|---|
| Courbes (lot 4) | Ajouter une route de réponse au moteur ? | lot 4, facultatif |
| Déplacement des blocs | Mouvements permis, conséquences et leur gravité, comportement audio pendant la bascule, enregistrement dans la session, confirmation systématique ou seulement sur avertissement ? | partie 6 |
| Arbre SuperCollider | Ouvert ou fermé par défaut dans le graphe audio ? | refonte G |
| Commandes moteur | Déplacer Démarrer / Arrêter / Redémarrer vers Diagnostic ? | refonte B |
| Marque | Aligner le logo SCMix sur Ardoise et sur le nom SCMixer ? | aucune étape, à trancher avant F |
| Police | Embarquer une police plutôt que Segoe UI / Consolas système ? | aucune étape, à trancher avant F |

## Livrables attendus

| Partie | Livrable |
|---|---|
| 1, 2 | branches `restructuration/lot-N-…`, `desktop/docs/restructuration.md` à jour |
| 3 | `desktop/docs/verification-restructuration.md` avec les verdicts GO / NO-GO, branche `restructuration/corrections` si besoin |
| 4 | branches `refonte/etape-X-…`, nouvelles captures de référence, archive `desktop/docs/captures` remplacée |
| 5 | branche `graphe/rendu`, captures avant / après à la taille de la capture du 3 décembre 21 h 42 |
| 6 | geste développé contre un faux serveur, désactivé par drapeau tant que le moteur n'est pas prêt |
| 7 | `systeme-de-design-scmixer.md` et design system mis à jour après la refonte |


---

# Partie 1 · Restructuration, lots 0 à 6

Fichier d'origine : `restructuration-gui-agent.md`. **Statut : en cours.** Ne relance pas un lot déjà terminé ; reprends au premier lot dont la sortie n'est pas atteinte.

## Restructuration de l'interface Qt de SCMixer, avant la refonte graphique

Consigne pour un agent de code qui travaille dans `timox/SCMixer`. Référence d'analyse : commit `0bfcde7`.

### Ta mission

Restructurer `desktop/` pour que les maquettes de la direction Ardoise puissent ensuite être réalisées sans toucher à la logique. Cette mission **ne change pas le rendu**. Chaque lot laisse l'interface identique au pixel près, sauf les deux exceptions annoncées (lot 1, champs de saisie ; lot 5, emplacement de Panic et de l'arrêt de prise).

Les maquettes et le système graphique sont dans le design system « SCMixer » (artefact Claude, sections *Propositions* et *Adhérence code ↔ GUI*). Tu n'as pas besoin d'y accéder : tout ce qu'il te faut est dans ce fichier.

### Hors périmètre, sans exception

- **Le traitement du son.** Aucune modification de `engine/sc/`, des SynthDefs, des graphes de traitement, des valeurs par défaut, des mesures ni du routage audio. Pas de nouvelle mesure, pas de solo, pas de changement de comportement de l'envoi Cue.
- La refonte visuelle elle-même : nouvelles couleurs, nouvelles mises en page, nouveaux composants visibles.
- Le pilote TimoxVasio et `TimoxVasioClient.cpp`.
- Pousser, fusionner, publier. Tu prépares des commits sur une branche, l'utilisateur relit.

Si un lot semble exiger un changement côté son, arrête-toi et décris le besoin au lieu de le faire.

### Règles du dépôt à respecter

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

### État de départ (mesuré au commit `0bfcde7`)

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

### Ordre des lots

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

### Lot 0 · Filets de sécurité

**But.** Pouvoir prouver que les lots suivants ne changent rien.

1. Build et `ctest` au vert sur la branche de départ ; note le nombre de suites.
2. Captures de référence : `scmixer.exe --capture captures/reference` contre un moteur démarré avec les fixtures.
3. Script de comparaison d'images (`desktop/tools/compare-captures.py` ou équivalent) qui sort la liste des captures différentes au-delà d'un seuil de 0,1 % de pixels.
4. Inventaire en tête de la branche, dans `desktop/docs/restructuration.md` : les chiffres du tableau « État de départ », recomptés par commande.

**Sortie.** Captures et script versionnés, inventaire recompté, `ctest` au vert.

### Lot 1 · Thème en rôles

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

### Lot 2 · Couche de ressources entre QML et `ApiClient`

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

### Lot 3 · Registre d'étages piloté par le contrat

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

### Lot 4 · Courbes : une seule vérité

**But.** La connaissance des réponses de filtre vit à un seul endroit.

À faire **seulement après accord explicite de l'utilisateur**, car le lot ajoute une route au moteur. Il ne modifie aucun SynthDef ni aucun traitement : il calcule pour l'affichage ce que `CurveMath` calcule déjà.

1. Route `GET …/processing-graph/response?stage=…&points=…` côté Node, qui calcule la réponse depuis le catalogue (les formules de `CurveMath.cpp`, portées telles quelles) ; tests de non-régression qui comparent aux 12 courbes de `tst_curvemath.cpp`.
2. `CurveMath` devient un évaluateur générique piloté par le descripteur `response`, réservé à l'aperçu pendant un glissement.
3. Écart toléré entre route et aperçu : 0,1 dB sur les fixtures.

**Sortie.** Les 9 fonctions spécialisées de `CurveMath` remplacées par un évaluateur ; `tst_curvemath` étendu, au vert ; graphes identiques sur les captures.

### Lot 5 · Actions globales

**But.** Panic et l'arrêt de prise atteignables partout, préalable aux maquettes 1 et 3.

1. Singleton C++ `GlobalActions` : `panic()`, `stopRecording()`, `pauseRecording()`, branchés sur les opérations existantes ; état de prise lu dans `Engine.recording`.
2. Raccourcis clavier (Panic : `Ctrl+Échap` ; arrêt de prise : `Ctrl+Maj+R`) valables dans toutes les fenêtres, satellites compris.
3. Un composant `RecordStatus` (durée, format, bouton Arrêter) placé dans la barre commune ; `RecordBar` dans Session l'utilise aussi. **Changement visible autorisé** : ce composant apparaît dans la barre commune pendant une prise.
4. Test QML : à 355 px de large, le bouton Arrêter reste visible et cliquable.

**Sortie.** Panic et arrêt de prise joignables au clavier depuis les cinq espaces et depuis une fenêtre détachée.

### Lot 6 · Composants préparés (API seulement)

**But.** Les composants que les maquettes réutilisent ont leur interface définitive ; leur apparence ne change pas encore.

1. **`ScaleAxis`** : graduation partagée, qui reçoit une fonction de position (valeur → fraction) et une liste de repères. Utilisée par le vumètre et les graphes ; le fader l'utilisera à la refonte.
2. **`Fader`** : propriété `display` lue dans le descripteur. Ajoute au contrat d'affichage `display.kind: "db"` pour le volume (conversion `20·log10(v)`, v = 0 → −∞), comme `linexp` et `bipolar`. Le fader garde son affichage actuel tant que la refonte n'est pas faite ; seule la conversion est prête et testée.
3. **`MeterModel`** : une instance par source ou sortie, adressée par clé, alimentée par les mesures crête/RMS existantes ; `Meter` s'y branche au lieu de lire les tableaux directement. Ajoute le maintien de crête en propriété désactivée par défaut.
4. **`ChainStage`** : propriété `bypassable` et signal `bypassToggled(on)` reliés à `SourceProcessing.setEnabled` ; interrupteur masqué tant que la refonte n'est pas faite.
5. Règle du dépôt : extraire un composant commun dès deux usages, pas avant.

**Sortie.** Tests QML de `ScaleAxis`, de la conversion `db` et de `MeterModel` ; captures identiques.

---

### Fin de mission

- `ctest` et `npm test` au vert, fixtures régénérées si le contrat a changé.
- Captures comparées au lot 0 : identiques, sauf les champs de saisie (lot 1) et l'état de prise dans la barre commune (lot 5).
- `desktop/docs/restructuration.md` mis à jour : pour chaque lot, ce qui a été fait, les chiffres avant/après, ce qui reste.
- Rapport final à l'utilisateur : branches prêtes, lots non faits et pourquoi, tout point où un besoin côté son est apparu (décrit, pas traité).

---

# Partie 2 · Restructuration, lot 7 (graphe audio)

Fichier d'origine : `restructuration-graphe-audio-agent.md`. **Statut : à faire** après la relecture des lots 1 et 2.

## Complément à la restructuration : graphe audio (lot 7)

Consigne pour l'agent de code qui exécute `restructuration-gui-agent.md`. **Elle ne modifie pas les lots 0 à 6 en cours** : ce lot s'ajoute à la suite. Commence-le seulement quand les lots 1 et 2 sont relus et fusionnés, et quand le code du graphe audio (lot 2 VST3) est sur la branche de travail.

Sources : `main@57c4af2`, archive `docs/audits/SCMixer-GUI-navigation-VST3-2026-12-03.zip` (commit local `641f619`, code dans `code-lot2/` et `premier-dossier/sources/` ; captures `graphe-disposition.png` et `graphe-deplacement.png` : prototype de déplacement, à remplacer par `deplacement-blocs-agent.md`). Les règles, interdits et commandes de `restructuration-gui-agent.md` s'appliquent sans changement : **aucune modification du traitement du son**, pas de push, une branche par lot, rendu identique.

### Principe directeur : aucune adhérence, rien de figé

La logique du graphe (groupes, ordre d'exécution, nœuds, bus, sommes) est **imposée par SuperCollider**. L'interface la représente ; elle ne la reproduit pas et n'en suppose rien. À la fin du lot :

- le rendu travaille sur un **modèle générique** (groupes, nœuds, bus lus et écrits) construit seulement depuis la topologie relue dans scsynth ;
- **aucune connaissance de SCMixer** dans le QML et le JavaScript du graphe : pas de liste d'étapes, de types de nœud ou de sorties ; pas de comparaison avec un identifiant (`"master"`, `"cue"`), un nom d'étape (`vstReturn`) ou un nom de SynthDef (`mx_…`) ;
- **rien de figé** : nombre de groupes, de nœuds, de colonnes, de rangées, de sommes et de dérivations quelconque ; dimensions et écarts lus dans les tokens ; types de pastille extensibles par les tokens ;
- les **indices d'affichage** publiés par le moteur (`kind`, `alignKey`, `instrumented`, libellés, liens) sont des données facultatives : le rendu les applique s'ils sont là et reste juste sans eux.

### État de départ

| Constat | Où |
|---|---|
| Chemins `/api/engine/node-tree` et `/api/signal-graph` dans la vue, filtrage de `responseReceived` | `SignalGraphSnapshot.qml` |
| Chemin `/api/synthdefs/{name}/graph` dans la vue | `DspGraph.qml` |
| Deux relevés lus séparément, sans révision commune ; liens orphelins écartés sans signalement | `SignalGraphSnapshot.qml`, `GraphLayout.js` |
| Noms du moteur dans le rendu : `"master"`, `"cue"`, `stage === "vstReturn"`, `synthDef === "mx_vst3_return_2"` | `GraphLayout.js`, `GraphInspector.qml`, `GraphActivity.qml` |
| Placement qui dépend de ces noms (colonne des sorties, rangée du retour VST3) | `GraphLayout.js` (`project`) |
| Zoom géométrique : `scale: view.zoom` sur toute la feuille, texte réduit avec | `SignalRoutingMap.qml` |
| Dimensions en dur (cartes 88–200 × 50, écart 48, rangée 100) | `SignalRoutingMap.qml` |
| 21 couleurs et 7 glyphes de pastille dans une table fixe | `GraphBadge.qml` |
| Points mesurés codés en dur (entrée des sources, `["master","cue"]`) | `GraphActivity.qml` |

### Étapes

1. **Contrat de topologie** (côté `engine/src/contract` et `engine/src/runtime`, données d'affichage seulement) :
   - **topologie exécutée** : groupes (identité, parent, enfants dans l'ordre d'exécution, libellé) et nœuds (identité, groupe, rang, SynthDef, libellé, **bus lus et bus écrits** avec premier canal et largeur, marque « sortie matérielle » quand le bus écrit est une sortie du serveur) ;
   - **identité stable** par groupe et par nœud, indépendante du numéro scsynth ;
   - **révision** et **horodatage** communs : une route `GET /api/signal-topology` qui renvoie arbre et câblage dans la même réponse, ou les deux routes existantes avec la même révision ;
   - **indices facultatifs**, regroupés dans un objet `hints` par nœud ou par groupe : `label`, `kind` (type de pastille), `alignKey` et `alignLabel` (aujourd'hui l'étape et son libellé), `instrumented`, `settingsLink` (cible et étape des réglages), `sheets` (fiches DSP). Documente dans `openapi.yaml` que ces champs sont facultatifs et purement d'affichage.
   Régénère les fixtures, `npm test` dans `engine/`.
2. **Ressource `SignalTopology`** (C++, sur le modèle des objets du lot 2) : lit la topologie, expose le modèle générique (`groups`, `nodes`, `buses` avec écrivains et lecteurs calculés, `edges`), `revision`, `capturedAt`, `status` (`running`, `unavailable`, `stale`) et `orphans` (liens écartés, avec la raison). Supprime `SignalGraphSnapshot.qml`. `DspGraph.qml` passe par une ressource `SynthDefGraph(name)`.
3. **Mise en page déduite des bus**, dans `GraphLayout.js` réécrit en fonctions pures (entrée : modèle générique + paramètres ; sortie : géométrie) :
   - une rangée par groupe de premier niveau qui contient des nœuds ;
   - **rail horizontal** pour un bus lu et réécrit par des nœuds successifs d'un même groupe ;
   - **rail vertical** pour tout bus à plusieurs écrivains ou qui relie plusieurs groupes, placé après ses écrivains ; ce qui le lit part de son extrémité ;
   - **dérivation** pour un nœud qui lit le bus d'un rail et écrit un bus relu plus loin sur ce rail ;
   - **sortie matérielle** en puce terminale ;
   - **cycle** (un nœud lit un bus écrit après lui dans l'ordre d'exécution) : liaison de retour marquée ;
   - colonnes : par `alignKey` si présent, sinon par rang d'exécution ;
   - aucune constante de placement : largeur de puce, écarts, hauteur de rangée sont des paramètres venant du thème.
   `GraphInspector.qml` construit *Écrit par* / *Lu par* depuis `buses` ; `GraphActivity.qml` lit `instrumented` (sans indice : tout est « non mesuré »).
4. **Pastilles extensibles.** `GraphBadge.qml` lit son type dans `hints.kind` et cherche les tokens `node<Kind>`, `node<Kind>Bg`, `node<Kind>Line` et un glyphe déclaré à côté ; type absent ou inconnu → pastille générique. Les 21 couleurs actuelles deviennent ces tokens dans `desktop/design/tokens.json` (valeurs actuelles). `tst_notheme` couvre `qml/panels/`.
5. **Zoom par niveau de détail préparé.** Propriété `detailLevel` (`groups`, `nodes`, `detail`) lue par les délégués ; `nodes` reproduit l'affichage actuel. Déplace l'échelle vers la géométrie : positions et tailles multipliées par `zoom`, polices inchangées. Au zoom 1, rendu identique ; le texte ne rétrécit plus.
6. **Déplacement des blocs : ne pas implémenter ici.** Déplacer un bloc modifie le traitement SuperCollider (ordre d'exécution, rattachement à un groupe) : c'est une mutation, traitée par `deplacement-blocs-agent.md`. Dans ce lot, **supprime** les positions locales, « Réorganiser » et le décalage anti-chevauchement du prototype : la carte est toujours la projection de la topologie confirmée. Garde seulement l'identité stable des blocs, dont le déplacement aura besoin.
7. **Navigation clavier et sélection.** Conserve `navigate(kind, id)` en identités stables ; la sélection survit à un redémarrage du moteur.

### Tests

Les fixtures de topologie se fabriquent sans scsynth (JSON) :

- **Sans aucun indice** : la topologie de l'archive, `hints` supprimés, se dessine correctement (rails, sommes, dérivation, sorties).
- **Indices inconnus** : `kind: "inconnu"`, `alignKey` sans libellé → pastille générique, colonne sans en-tête, aucune erreur.
- **Variété** : 1 source ; 20 sources ; 3 sommes ; 2 dérivations sur la même rangée ; un départ parallèle ; un cycle ; une somme sans lecteur ; un groupe vide.
- **Révisions divergentes** : état `stale` affiché, aucun mélange.
- **Lien orphelin** : présent dans `orphans`, absent du dessin, signalé dans l'inspecteur.
- **Redémarrage simulé** (nouveaux numéros scsynth) : sélection rétablie par identité stable.
- **Zéro mutation** pour sélection, repli, zoom, niveau de détail.
- **Plus de position locale** : aucune position de bloc enregistrée hors de la topologie ; « Réorganiser » supprimé.
- **Recherche** dans `desktop/qml/panels/Graph*` et `Signal*` : aucun `"master"`, `"cue"`, `vstReturn`, `mx_`, nom d'étape, chemin `/api/`, ni nombre de colonnes ou de rangées en dur.

### Sortie

Captures du graphe identiques au zoom 1 (Q20 à Q26, 01 à 07 de l'archive rejoués), tests ci-dessus au vert, `ctest` et `npm test` au vert, section « lot 7 » ajoutée à `desktop/docs/restructuration.md`.

---

# Partie 3 · Vérification avant la refonte

Fichier d'origine : `verification-restructuration-agent.md`. **Statut : à faire** quand les lots 0 à 7 sont terminés.

## Vérification de la restructuration avant la refonte graphique

Consigne pour un agent de code qui travaille dans `timox/SCMixer`. Elle vient **après** l'exécution de `restructuration-gui-agent.md` (lots 0 à 6) et de son complément `restructuration-graphe-audio-agent.md` (lot 7), **avant** `refonte-graphique-agent.md`.

État de référence : `main@57c4af2` (3 décembre 2026, 20 h 12). À cette date, aucune branche `restructuration/*` n'est publiée sur GitHub et `desktop/` comme `engine/` sont identiques au commit d'analyse `0bfcde7`. La vérification porte donc sur ta copie de travail, ou sur les branches que l'utilisateur te désigne.

### Ta mission

1. **Vérifier**, critère par critère, que chaque lot de la restructuration a atteint sa sortie.
2. **Corriger** seulement les écarts mécaniques listés plus bas, sur une branche `restructuration/corrections`.
3. **Rendre un rapport** qui dit, pour chaque étape A à G de la refonte, si elle peut commencer (GO) ou non (NO-GO), et pourquoi.

Tu ne commences pas la refonte. Tu ne modifies pas le traitement du son. Tu ne pousses rien.

### Règles

- `AGENTS.md`, `desktop/README.md`, puis les deux consignes de restructuration font foi pour les critères.
- Chaque verdict cite sa **preuve** : la commande lancée et sa sortie (tronquée à 20 lignes), ou le chemin du test et son résultat. « Semble fait » n'est pas un verdict.
- Les commandes ci-dessous utilisent `git grep`, qui fonctionne de la même façon sous Windows et sous Linux. Lance-les depuis la racine du dépôt, sur la branche à vérifier. Dans les tableaux, `\|` est l'échappement Markdown du caractère `|` : tape `|` dans la commande.
- Un critère sans objet (lot 4 non fait, par exemple) est noté **S.O.** avec la raison, jamais OK.

### Contrôles globaux

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| G1 | Build et tests Qt | `cmake --preset mingw`, `cmake --build build\mingw`, `ctest --preset mingw` | toutes les suites au vert ; noter leur nombre (6 au départ, plus celles ajoutées) |
| G2 | Tests du moteur | `npm test` dans `engine/` | au vert |
| G3 | Fixtures à jour | `node engine/tools/export-fixtures.mjs` puis `git status --porcelain desktop/tests/fixtures` | aucune différence |
| G4 | Son intact | `git diff --stat 0bfcde7...HEAD -- engine/sc` | vide |
| G5 | Moteur limité aux données d'affichage | `git diff --stat 0bfcde7...HEAD -- engine/src` puis lecture du diff | seuls `contract/` (descripteurs, `ui`, `display`, topologie), `api/routes/` et `openapi.yaml` ; aucune valeur par défaut, aucun SynthDef, aucun routage modifiés |
| G6 | Rendu inchangé | script du lot 0 entre `captures/reference` et une capture de la branche | différences limitées aux champs de saisie (lot 1) et à l'état de prise dans la barre commune (lot 5) |
| G7 | Inventaire tenu à jour | `desktop/docs/restructuration.md` | une section par lot, chiffres avant / après |

### Contrôles par lot

#### Lot 0 · Filets

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 0.1 | Captures de référence | `git ls-files captures/reference \| head` | présentes |
| 0.2 | Script de comparaison | `git ls-files desktop/tools \| findstr /i compare` (ou `grep -i compare`) | présent, documenté |

#### Lot 1 · Thème en rôles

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

#### Lot 2 · Couche de ressources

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

#### Lot 3 · Registre d'étages

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 3.1 | Bloc `ui` publié | `git grep -n "\"ui\"" -- desktop/tests/fixtures/parameters.json \| head` | présent pour chaque étage, `page` parmi les 7 types |
| 3.2 | `switch` supprimé | `git grep -nE "case \"(input\|smoothing\|inputCompressor\|eq\|hp\|lp\|filters\|pitch\|bandCompressor\|mix\|infraHpf\|sideHpf\|clipper\|compressor\|limiter)\"" -- desktop/qml` | vide |
| 3.3 | Libellés d'étage hors du QML | `git grep -nE "signal latéral\|sorties 1/2" -- desktop/qml` | vide |
| 3.4 | Registre et repli | `StagePageRegistry` ; test avec un étage fictif `page: "compact"` | s'affiche et se règle sans code QML |
| 3.5 | Capture qui suit la chaîne | `--capture` | une capture par étage servi, `smoothing` compris |

#### Lot 4 · Courbes (facultatif)

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 4.1 | Accord de l'utilisateur | trace dans `restructuration.md` | présente, sinon S.O. |
| 4.2 | Route de réponse et évaluateur générique | `tst_curvemath` étendu | écart < 0,1 dB sur les fixtures |

#### Lot 5 · Actions globales

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 5.1 | `GlobalActions` et raccourcis | test QML | Panic et arrêt de prise joignables au clavier depuis les cinq espaces et une fenêtre détachée |
| 5.2 | `RecordStatus` | test QML à 355 px | bouton Arrêter entièrement visible |

#### Lot 6 · Composants préparés

| # | Contrôle | Commande ou preuve | Attendu |
|---|---|---|---|
| 6.1 | `display.kind: "db"` | `git grep -n "\"db\"" -- engine/src/contract desktop/tests/fixtures/parameters.json` | publié pour le volume ; conversion testée (0 → −∞) |
| 6.2 | `ScaleAxis`, `MeterModel` | tests QML | présents et au vert |
| 6.3 | `ChainStage.bypassable` | test QML | signal relié à `setEnabled`, interrupteur masqué |
| 6.4 | Rendu inchangé | G6 | oui |

#### Lot 7 · Graphe audio : aucune adhérence, rien de figé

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

### Point nouveau : le déplacement des blocs modifie le traitement SuperCollider

Le prototype de l'archive (commit `57c4af2`, `graphe-deplacement.png`) déplace un bloc comme une simple disposition. L'utilisateur a précisé que **déplacer un bloc impacte le traitement SC** (ordre d'exécution, rattachement à un groupe) : c'est une mutation, spécifiée par `deplacement-blocs-agent.md` et soumise à des décisions côté moteur qui ne sont pas encore prises.

Vérifie donc l'inverse de ce que fait le prototype :

- aucune position de bloc n'est conservée à côté de la topologie ; la carte est recalculée depuis la topologie confirmée ;
- « Réorganiser » et le décalage anti-chevauchement ont disparu ;
- si un geste de déplacement existe, il est désactivé derrière un drapeau tant que les routes du moteur n'existent pas, et il n'envoie rien sans « Appliquer ».

### Corrections que tu peux faire toi-même

Sur `restructuration/corrections`, un commit par correction, uniquement pour :

- un littéral de couleur, de taille, de rayon ou de police oublié (1.4 à 1.7, 7.4) : le remplacer par le token existant de valeur identique ;
- un chemin `/api/` ou un appel de transport oublié dans une vue (2.1, 2.2) quand l'intention existe déjà sur l'objet de ressource ;
- un nom du moteur ou une dimension oubliés dans le rendu du graphe (7.3, 7.4) quand la donnée générique ou le token existe déjà ;
- des fixtures non régénérées (G3) ;
- un test manquant pour un comportement déjà en place (2.7, 2.8, 5.2, 7.7, 7.8).

Tout le reste (lot incomplet, changement de contrat, décision d'ergonomie, échec de G4 ou G5) va dans le rapport, sans correction.

### Rapport attendu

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

### Décisions à demander à l'utilisateur, sans les trancher

- **Déplacement des blocs** : mouvements permis, conséquences, comportement audio pendant la bascule, enregistrement dans la session (voir `deplacement-blocs-agent.md`).
- Tout écart au critère G5 (le moteur a changé au-delà des données d'affichage) : à valider avant la refonte.

---

# Partie 4 · Refonte graphique, étapes A à G

Fichier d'origine : `refonte-graphique-agent.md`. **Statut : à faire** après un rapport de vérification favorable, étape par étape selon les verdicts GO.

## Refonte graphique de l'interface Qt de SCMixer

Consigne pour un agent de code qui travaille dans `timox/SCMixer`, **après** la restructuration décrite dans `restructuration-gui-agent.md` et son complément `restructuration-graphe-audio-agent.md` (lot 7). Référence d'analyse : commit `0bfcde7`.

### Ta mission

Réaliser dans le QML les quatre maquettes de la direction Ardoise (console, traitements, master, graphe audio) et les ajustements de palette qui les accompagnent. Le travail est visuel et ergonomique : il s'appuie sur le thème en rôles, les objets de ressource, le registre d'étages, les actions globales et les composants préparés par la restructuration.

Les maquettes sont dans le design system « SCMixer » (artefact Claude, groupe *Propositions* : `MaquetteConsole`, `MaquetteChaine`, `MaquetteMaster`, `MaquetteGraphe` ; section *Graphe audio*). Si l'utilisateur te les fournit en PNG ou en HTML, sers-t'en comme référence visuelle. Les cotes ci-dessous font foi.

### Prérequis à vérifier avant de commencer

Ne commence pas si l'un de ces points manque. Signale-le et arrête-toi.

| Prérequis | Vérification |
|---|---|
| Thème généré depuis `desktop/design/tokens.json`, rôles présents, `Theme.js` supprimé | `qml/theme/Theme.qml` existe, `tst_notheme` au vert |
| Style Qt Quick Controls « SCMixer » en place | champs de saisie à au moins 4,5:1 |
| Aucun chemin `/api/` dans `qml/`, objets `SourceProcessing`, `OutputProcessing`, `Recording` disponibles | recherche + `tst_resources` |
| `StagePageRegistry` et bloc `ui` des étages dans `GET /api/parameters` | plus de `switch` dans `ProcessingWorkspace.qml` |
| `GlobalActions` et `RecordStatus` | raccourcis Panic et arrêt de prise actifs |
| `ScaleAxis`, `MeterModel`, `ChainStage.bypassable`, `display.kind: "db"` | tests QML du lot 6 au vert |
| Route de réponse des étages (lot 4) | **facultatif** : sans elle, les vignettes de réponse (étapes D et E) utilisent `CurveMath` |
| `SignalTopology` (topologie exécutée, identités stables, révision, indices facultatifs), rendu sans vocabulaire du moteur, `detailLevel`, tokens `node*` | lot 7 relu ; **nécessaire pour l'étape G seulement** |
| Captures de référence de fin de restructuration | `captures/reference-restructuration/` |

### Hors périmètre, sans exception

- **Le traitement du son.** Aucune modification de `engine/sc/`, des SynthDefs, des valeurs par défaut, des mesures ni du routage. Les maquettes n'affichent que des données que l'interface reçoit déjà : état des sources et sorties, graphe de traitement, catalogue des paramètres, mesures crête/RMS, analyseur Master, état d'enregistrement. Si un élément semble demander une donnée absente, n'invente ni mesure ni champ : laisse l'emplacement vide, note-le dans le rapport.
- La marque (logo SCMix, `brandBlue`, `brandNavy`) : voir « Décisions à demander ».
- Pousser, fusionner, publier. Une branche par étape (`refonte/etape-X-…`), l'utilisateur relit.

### Règles

- `AGENTS.md` et `desktop/README.md` priment sur ce fichier.
- **Aucune couleur, taille, rayon ou police écrits en dur.** Tout passe par le thème ; un besoin nouveau devient un token dans `tokens.json`, puis `gen-theme.mjs`. `tst_notheme` reste au vert à chaque commit.
- **Les composants lisent des rôles**, jamais des teintes : `controlBorder`, pas `line` ; `stateDanger`, pas `mute`.
- L'affichage suit l'état confirmé par l'API ; une saisie en cours se signale en `accent`, un refus en `stateDanger`.
- Les valeurs chiffrées qui changent en continu (dB, crête, RMS, durée) s'affichent en `fontMono` (Consolas), pour qu'elles ne bougent pas latéralement en défilant.
- Chaque élément interactif a un focus clavier visible (`focusRing`, 2 px) et un `Accessible.name`.
- Les deux formats de référence sont 1280 × 800 et 1440 × 900 ; une colonne étroite descend à 355 px.

---

### Étape A · Palette et rôles

**But.** Corriger les contrastes insuffisants mesurés sur Ardoise, sans changer l'identité.

1. Dans `desktop/design/tokens.json`, donne aux rôles leurs valeurs définitives :

   | Rôle | Valeur | Avant | Raison |
   |---|---|---|---|
   | `controlBorder` | `#7a8c9b` | `line` `#43525f` (1,79:1 sur `panel`) | 4,1:1 sur `panel`, 3,2:1 sur `panel2` : contour de bouton, toggle, champ, piste |
   | `stateDangerText` (nouveau) | `#e8766b` | `mute` `#d9645a` (4,05:1) | 4,95:1 sur `panel` : texte d'alerte |
   | `recActive` | alias `mute` | — | prise en cours, distinct de la coupure |
   | `signalPre` | alias `dim` | — | second tracé d'un graphe, toujours en pointillé |
   | `signalPost` | alias `accent` | — | tracé principal, trait plein |
   | `focusRing` | alias `accent` | — | 2 px |

   `line` reste pour les filets et les séparateurs, plus jamais pour délimiter un contrôle.
2. Régénère le thème. Remplace dans les composants : contours de `ActionButton`, `Toggle`, `ConfirmButton`, champs → `controlBorder` ; textes rouges (saisie invalide, erreurs, « REC ») → `stateDangerText`.
3. Les statuts d'étage inactifs ne sont plus rendus par opacité (65 % donnait 4,06:1) : couleur `textSecondary` pleine.
4. Ajoute `tests/tst_contrast.cpp` : lit `tokens.json` et vérifie texte ≥ 4,5:1 et contours ≥ 3:1 pour chaque couple déclaré dans une table (`text`/`panel`, `textSecondary`/`panel2`, `controlBorder`/`panel`, `stateDangerText`/`panel`, `bg`/`accent`, `onAccent`/`accent`…).

**Sortie.** `tst_contrast` au vert ; captures : seuls les contours, les textes rouges et les statuts inactifs changent.

### Étape B · Barre commune

**But.** L'en-tête porte l'état du système, la prise et Panic dans les cinq espaces et les fenêtres détachées.

Disposition de gauche à droite, hauteur 42 px, fond `surfaceBase`, filet bas `line`, marges 6 × 10 px, écart 16 px :

1. **Onglets d'espace** : inchangés (fond `accent` et texte `bg` pour l'actif, `radiusMd`).
2. **Contexte** (Traitements et Mesures seulement) : « Source **Voix** · src-1 · canal 1 › **Égaliseur** », `fontNormal`, cible et étage en `textPrimary`, reste en `textSecondary`.
3. **Pastilles d'état** : remplacent la phrase de `EngineBar`. Trois pastilles de 24 px de haut, rayon 12, fond `surfacePanel`, texte `fontSmall` `textSecondary`, voyant de 8 px (`stateOk`, `stateWarn` en attente, `stateDanger` en échec) : « Qt », « API », « scsynth · 48 kHz · 3,1 % CPU » (valeurs lues dans l'état existant ; si le CPU n'est pas publié, ne l'affiche pas). Infobulle : la phrase complète d'aujourd'hui. Le bandeau rouge ou jaune d'échec reste, sous la barre, comme aujourd'hui.
4. **`RecordStatus`**, aligné à droite, seulement pendant une prise : hauteur 30, fond `dangerBg`, rayon `radiusXl`, voyant `recActive` 8 px avec halo de 3 px `dangerBg`, « REC » `fontSmall` gras `stateDangerText` espacé de 0,06 em, durée `fontMono` 13, format en `textSecondary`, bouton « ■ Arrêter » (24 px, contour `controlBorder`).
5. **PANIC**, isolé à droite : 30 × ~70 px, fond transparent, texte `stateDangerText` gras 12 espacé de 0,08 em, contour 2 px `mute`, `radiusSm`. Infobulle avec le raccourci de `GlobalActions`.

Les commandes Démarrer / Arrêter / Redémarrer / Tout réinitialiser quittent la barre pour le panneau Moteur de l'espace Diagnostic.

**Sortie.** Test QML : à 1280 px et à 355 px, Panic et Arrêter la prise visibles et activables au clavier dans les cinq espaces et dans une fenêtre satellite.

### Étape C · Console (maquette 1)

**But.** Lire niveaux et réglages d'une tranche d'un coup d'œil.

**Tranche source** (`SourceStrip.qml`) : largeur 150, fond `sourceStrip`, rayon `radiusXl`, marge 10, écart vertical 8. De haut en bas :

1. Nom `fontTab` gras ; dessous « src-1 · canal 1 » `fontSmall` `textSecondary`.
2. **Carte de chaîne** : neuf pastilles égales de 14 px de haut, écart 3, dans un cadre `bg` de 6 px de marge, rayon `radiusSm`. Pastille pleine `stateOk` si l'étage est actif, creuse (contour 1,5 px `textSecondary`) sinon, pleine `stateWarn` si modèle chargé ≠ demandé. Ordre et état lus dans `SourceProcessing(sourceId).graph`, partagé avec Traitements. Sous la carte, « Entrée » à gauche et « Mix » à droite, `fontCaption`. Clic sur une pastille : ouvre l'étage dans Traitements. Infobulle : nom et statut de l'étage.
3. **Fader et vumètre sur une même `ScaleAxis`**, qui occupe la hauteur restante :
   - graduation à gauche, 22 px, `fontGraph` `textSecondary`, repères `0`, `−6`, `−12`, `−24`, `−48`, `−∞` ; `0` en `textPrimary` gras ;
   - fonction de position (fraction depuis le haut), linéaire par morceaux : 0 dB → 0 ; −6 → 0,18 ; −12 → 0,36 ; −24 → 0,60 ; −60 → 1. Le volume du schéma est borné à 1, soit 0 dB : rien au-dessus ;
   - fader 30 px : piste 4 px `line`, trait de repère 0 dB `controlBorder` sur toute la largeur, poignée 28 × 16 `surfaceRaised`, contour `accent`, rayon `radiusSm`, trait central 2 px `textPrimary` ;
   - vumètres de 8 px, un par canal (un en mono, deux en stéréo), écart 3, positionnés par la **même** fonction : le haut de la barre RMS et le trait de crête tombent sur la graduation.
4. **Lecture** : volume « −3,2 dB » `fontMono` 15, éditable comme le `Knob` (Entrée valide, Échap annule, hors bornes en `stateDangerText`), conversion via `display.kind: "db"` ; à droite « pic −8,4 » `fontMono` 12 `textSecondary`, `stateDangerText` au-dessus de −1 dB, « — » sous −60.
5. **Balance** : mini-curseur, libellés « G » et « D », piste 4 px `line`, index 2 × 12 `accent`, valeur en clair à droite (« Centre », « G 30 % »).
6. **Envoi Cue** : même mini-curseur, valeur en pourcentage du champ `mix.cue` existant. Il remplace le knob du groupe replié.
7. Deux boutons sur une grille 1fr/1fr, 24 px : **Coupure** (`Toggle`, plein `mute` texte `onAccent` quand actif) et **Traitements**.

Le groupe replié « Gain et transposition / Égaliseur » de la tranche compacte disparaît : ces réglages vivent dans Traitements, la carte de chaîne y mène.

**Tranches Master et Cue** (`OutputStrip.qml`) : largeur 190, fond `outputStrip`. Nom et « sorties 1/2 » (lu dans l'état), même `ScaleAxis` avec deux vumètres, volume en dB, puis grille 2 × 2 `fontCaption` : Crête G, Crête D, RMS G, RMS D, valeurs `fontMono` 13. Carte de chaîne de la sortie (7 pastilles). Cue seulement : « Copier Master → Cue ». Puis « Traitements… ».

**Zone libre** : après la dernière source, une **tranche fantôme** de 150 px, contour 1 px pointillé `controlBorder`, « + » 28 px `accent` et « Ajouter une source » ; elle ouvre l'ajout existant.

**Sortie.** Test QML : pour un volume de 0,5, la poignée et le haut d'une barre RMS de −6 dB sont à la même ordonnée (± 1 px). Captures console à 1280 et 1440.

### Étape D · Traitements (maquette 2)

**But.** Voir toute la chaîne, régler un étage avec son graphe sous les yeux, lire le code DSP sans quitter la page.

Disposition : liste des cibles (180) · zone de travail (reste) · fiche DSP (300). Écarts 10, marges 10.

1. **Liste des cibles** : fond `surfacePanel`. Titres de groupe « SOURCES », « SORTIES » `fontCaption` semi-gras, capitales, espacés de 0,08 em. Ligne : nom `fontNormal`, identifiant `fontCaption` `textSecondary`, mini-vumètre 6 × 26 à droite (`MeterModel`). Sélection : fond `surfaceRaised`, contour 1 px `accent`.
2. **Chaîne en grille** : autant de colonnes égales que d'étages servis (9 pour une source, 7 pour une sortie), écart 4, dans un cadre `surfacePanel` de 8 px de marge. Bloc `ChainStage` de 66 px :
   - nom `fontSmall` semi-gras, élidé ; statut `fontCaption` `textSecondary` (modèle chargé et réglage principal) ;
   - **écart de modèle écrit en clair** dans le statut, en `stateWarn` : « RHPF ≠ BHiPass » (fin de la pastille seule) ;
   - vignette de réponse 40 × 16 en bas à gauche, trait 1,5 px `accent` (route de réponse si présente, sinon `CurveMath`) ;
   - interrupteur de contournement 24 × 12 en bas à droite (`bypassable: true`) : fond `stateOk`, bouton `onAccent` à droite quand l'étage est actif ; fond `line`, bouton `textSecondary` à gauche sinon. Il agit par `setEnabled` ;
   - sélection : fond `surfaceRaised`, contour 2 px `accent` ; focus clavier : contour 2 px `focusRing` ; flèches gauche/droite conservées ;
   - le bandeau ne défile plus. Sous 1100 px de large, la grille passe sur deux rangées.
3. **Éditeur** (page donnée par `StagePageRegistry`) : graphe en **pleine largeur**, hauteur 340 à 1280 × 800, fond `meterBg`. Pour l'égaliseur et les filtres :
   - courbe de chaque bande en pointillé 1,5 px dans sa couleur (`bandLow`, `bandMid`, `bandHigh`), **somme en trait plein 2,5 px `textPrimary`** : la lecture tient en niveaux de gris ;
   - poignée par bande : disque de 9 px de rayon dans la couleur de bande, contour 2 px `meterBg`, lettre G / M / A `fontGraph` gras `onAccent` ; glisser modifie fréquence (horizontal) et gain (vertical) par les intentions de `SourceProcessing` ;
   - légende en tête : pastilles de bande et « Somme », modèles utilisés en `textSecondary`.
4. **Colonnes de bande** sous le graphe, grille 3 × 1fr, écart 10, fond `surfaceBase`, rayon `radiusXl`. En-tête : disque 10 px de la couleur de bande, nom semi-gras, à droite le `Toggle` « Solo » du champ existant (`lowSolo`, `midSolo`, `highSolo`). Knobs denses (`cellWidthDense`).
5. Les pages compactes (Entrée, Transposition, Mix) gardent cette structure : graphe ou indicateur en tête s'il existe, réglages dessous ; plus de grande zone vide.
6. **Fiche DSP en volet latéral** (300 px, repliable), à la place de la fenêtre séparée : titre « Fiche DSP » `fontPanelTitle` ; onglets existants **Paramètres, Code, Notes, Variantes, Aide** ; ligne « Modèle `BPeakEQ` chargé ✓ » (`stateOk`) ou l'écart en `stateWarn` ; code `fontMono` 11,5 / 1,5 sur `surfaceBase` avec les quatre couleurs `code*` ; argument survolé surligné (`dspHighlightBg`, contour `dspHighlight`) ; carte de correspondance « `freq` de BPeakEQ ← champ `midFreq` » à contour `dspHighlight`. Le survol reste réciproque : knob survolé → ligne surlignée, ligne survolée → anneau `dspHighlight` sur le knob. La fenêtre séparée reste disponible par « ↗ » pour un second écran.
7. **Réglages avancés** : liste à deux colonnes (nom, valeur `fontMono`) avec un champ de filtre, dans le volet. Le libellé dit le nombre : « Réglages avancés · 17 ».

**Sortie.** Captures des neuf pages source et des sept pages Master ; test QML : contourner un étage depuis la grille envoie un seul `setEnabled` et l'interrupteur suit la réponse.

### Étape E · Master dans Mesures (maquette 3)

**But.** Une page qui montre la chaîne Master, ce qu'elle fait au spectre et l'état de la prise.

Disposition : colonne principale (reste) · colonne latérale 330. Cartes `surfacePanel`, rayon `radiusLg`, marge 10, titre `fontTab` semi-gras `textTitle` suivi d'une précision `fontSmall` `textSecondary`.

1. **Chaîne Master** : les étages servis par `OutputProcessing("master").graph`, sur une rangée, écart 6. Carte d'étage `surfaceBase`, rayon `radiusXl`, marge 8 : nom, réglage principal, vignette de réponse 60 × 28, voyant et « Actif » / « Inactif ». Clic : ouvre l'étage dans Traitements. Sélection : contour `accent`, fond `surfaceRaised`.
2. **Analyseur Master** pleine largeur, 262 px à 1280 × 800 : données `Engine.masterSpectrum` existantes ; spectre en trait plein 2 px `signalPost`, crête maintenue en pointillé 1,5 px `signalPre` **si l'analyseur la fournit** (sinon une seule courbe, sans légende pour la seconde) ; graduations 20 Hz–20 kHz et 0 à −90 dB, `fontGraph`. L'ancien partage 1065 × 79 / 355 × 697 disparaît.
3. **Courbes** sur une grille 2 × 1fr, 140 px : écrêteur et limiteur superposés (limiteur trait plein `dynamics`, écrêteur pointillé `textPrimary`) ; transfert du compresseur avec la diagonale de référence en pointillé `line` et le seuil annoté. Courbes de `CurveMath` ou de la route de réponse, rien de nouveau.
4. **Colonne latérale** :
   - **Sorties** : vumètres 8 × 120 de Master et Cue (`MeterModel`), grille 2 × 2 Crête/RMS G/D en `fontMono` 15, crête au-dessus de −3 dB en `stateWarn` ;
   - **Prise** : carte `dangerBg` à contour `mute` pendant une prise (`surfacePanel` sinon). Titre « Prise » et état (« ● En cours » en `stateDangerText`). Durée `fontMono` 30 semi-gras. Source et format, chemin du fichier, espace disque (barre 6 px) s'ils sont publiés par `Recording`. Boutons de 32 px : **« ■ Arrêter la prise »** plein `mute` texte `onAccent` gras 13, puis Pause et Repère **seulement si** l'API les propose.
5. **Colonne étroite (355 px)** : l'état et « Arrêter la prise » restent sur la première ligne de la carte ; format, chemin et disque passent dessous ; les deux colonnes s'empilent sous 900 px.

**Sortie.** Captures Mesures à 1280, 1440 et en colonne de 355 px ; test QML : à 355 px, « Arrêter la prise » est entièrement visible.

### Étape F · Finitions

1. **Mode dense** : une propriété unique dans le thème (`Theme.density`), lue par `Knob`, `ChainStage`, tranches ; supprime les propriétés `dense` locales.
2. **Fenêtres satellites** : vérifie barre commune, Panic et focus dans une fenêtre détachée.
3. **Clavier** : ordre de tabulation logique dans chaque espace ; Échap ferme le volet DSP.
4. **Archive de captures** : `desktop/docs/captures` montre une palette abandonnée depuis deux versions. Remplace-la par les nouvelles captures (`--capture`) et mets à jour `desktop/README.md`.
5. **Documentation** : `docs/maquettes/directions` reçoit une note « réalisée » ; `desktop/docs/restructuration.md` reçoit la section refonte (ce qui a changé, captures avant/après).

### Étape G · Graphe audio (maquette 4)

**But.** Rendre la carte lisible à toute taille et faire de l'inspecteur le point d'entrée vers les réglages, **sans aucune adhérence au code de SCMixer et sans rien figer** de la structure imposée par SuperCollider. Ne commence que si le lot 7 est fusionné. Sélectionner, replier ou changer de niveau de détail n'envoient **aucune** mutation. Pour le rendu (antialiasing, couches, pastilles, cadres, rails emboîtés), applique `rendu-graphe-audio-agent.md` et la maquette 4 bis.

**Règle de l'étape.** Tout ce qui suit s'exprime en concepts SuperCollider (groupe, nœud, bus, écrivain, lecteur, ordre d'exécution) et en indices facultatifs publiés par le moteur. La maquette 4 montre une topologie parmi d'autres : n'en recopie ni le nombre de rangées, ni les colonnes, ni les noms. Le QML et le JavaScript du graphe ne contiennent aucun nom d'étape, de type, de sortie ou de SynthDef, ni aucun nombre fixe de colonnes, de rangées ou de rails.

1. **En-tête unique**, sous la barre commune : sélecteur segmenté `Réglages | Graphe audio` (remplace « Retour » et le titre « Graphe audio »), sélecteur de niveau de détail, `Toggle` « Circuits actifs » (fin de la `CheckBox` Basic), horodatage « Relevé hh:mm:ss » lu dans `capturedAt` (« Moteur arrêté », « Déconnecté » ou « Relevé ancien » selon `status`), bouton Actualiser. Supprime les titres « Arbre SuperCollider » et « Cheminement du signal » au-dessus des panneaux.
2. **Arbre en tiroir** : bande de 34 px à gauche (`surfacePanel`, libellé vertical « Arbre SC »), largeur ouverte 260 px ; sélection toujours synchronisée. État par défaut : réglage de la vue (décision en attente).
3. **Carte en rails** (`SignalRoutingMap`, fond `surfaceDeep`), dessinée depuis la géométrie que produit `GraphLayout.js` :
   - une rangée par groupe de premier niveau qui contient des nœuds : pastille `GraphBadge` (type = `hints.kind`, repli générique), libellé (`hints.label`, sinon nom du groupe) `fontNormal` semi-gras élidé, plage et largeur du bus dessous en `fontCaption` `textSecondary` ;
   - **rail horizontal** = bus lu et réécrit par des nœuds successifs ; puces (`surfaceRaised`, contour `controlBorder`, rayon `radiusLg`, libellé `fontSmall` court ou élidé) posées dessus ; pas de pastille de bus entre deux puces d'un même rail, une pastille au début du rail pour le sélectionner ;
   - **colonnes** par `alignKey` quand il est publié, en-têtes = `alignLabel` en `fontCaption`, en quinconce s'ils se touchent ; sinon rang d'exécution, sans en-tête ;
   - **rail vertical** pour chaque bus à plusieurs écrivains ou reliant plusieurs groupes, autant qu'il y en a ; envois en traits **orthogonaux** avec un point de connexion par écrivain ; aucune courbe de Bézier ; ce qui lit la somme part de l'extrémité du rail ;
   - **dérivation** (nœud qui lit le rail et écrit un bus privé relu plus loin) sous le rail, retour en pointillé ; couleurs de sa pastille selon `hints.kind` ;
   - **sortie matérielle** en puce terminale ; **cycle** en liaison de retour pointillée avec une marque ;
   - toutes les dimensions (puce, écarts, rangée, écart entre rails) viennent de tokens à créer dans `tokens.json` (`graphNodeWidth`, `graphNodeHeight`, `graphRowGap`, `graphRailGap`…), jamais de constantes.
4. **Activité** (si « Circuits actifs » est activé) : son détecté → trait 3 px `stateOk` ; silence mesuré → trait 2 px `controlBorder` ; non mesuré (hors `instrumented`, ou indice absent) → pointillé 2 px `controlBorder`. Sélection → trait 3 px `accent` sur le chemin sélectionné. **Légende générée** à partir des styles et types effectivement présents.
5. **Niveaux de détail** (`detailLevel`) : *Groupes* (une ligne de pastilles par rangée, une par nœud), *Nœuds* (puces), *Détail* (SynthDef, numéro de nœud, plages de bus en `fontMono` 11). Les libellés affichés peuvent venir d'indices (« Sources · Chaînes · Détail ») ; sinon libellés génériques. **Aucun texte sous 11 px** ; si la carte déborde, elle défile. Supprime les boutons « − / + » et le zoom géométrique.
6. **Inspecteur** (290 px, `surfacePanel`) construit depuis le modèle : en-tête avec `GraphBadge` 28 px, libellé `fontTitle`, détail `fontSmall` ; *Écrit par · ordre d'exécution* (liste numérotée, groupe et SynthDef en `fontCaption`, niveau `son` / `silence` / `?`), *Lu par*, *Aller à* (seulement les liens que publie `settingsLink` / `sheets`). Pied : « Sélectionner ne modifie jamais le câblage » et les raccourcis. Liens orphelins sous « Liaisons non rapprochées » en `stateWarn`.
7. **Déplacement des blocs** : hors de cette étape. Déplacer un bloc modifie le traitement SuperCollider ; c'est l'objet de `deplacement-blocs-agent.md`, à mettre en œuvre quand l'utilisateur aura spécifié le côté moteur. Ici, aucune position manuelle, pas de « Réorganiser ».
8. **Panneau d'insert VST3** (`SourceInserts.qml`) : contours `controlBorder`, état de l'instance en clair avec voyant, tel que publié par le moteur (aujourd'hui : `Ouverture demandée`, `Actif`, `Sans réponse`, `Panne`, `Module introuvable`, `Éjecté`, `Direct confirmé`) ; un état inconnu s'affiche avec son libellé brut et un voyant neutre. Raison de panne en `stateDangerText` ; Éjecter et Retirer séparés (Retirer en `ConfirmButton`).
9. **Colonne étroite (355 px)** : liste ordonnée par bus (sélecteur de groupe en tête, puis les nœuds dans l'ordre d'exécution, détail sous la ligne) ; inspecteur sous la liste.

**Sortie.** Captures à 1280 × 800, 1500 × 920 et 355 px sur les fixtures du lot 7 (1, 4 et 20 sources, 3 sommes, 2 dérivations, un cycle, sans indice, indices inconnus) ; tests : aucun texte de la carte sous 11 px à chaque niveau ; zéro mutation pour les gestes de navigation ; recherche dans `Graph*` / `Signal*` sans nom d'étape, de type, de sortie, de SynthDef ni constante de dimension.

### Validation de fin

- `ctest` et `npm test` au vert ; `tst_notheme`, `tst_contrast` et `tst_noranges` compris.
- Nouvelles captures de référence à 1280 × 800 et 1440 × 900, comparées aux maquettes : même structure, mêmes rôles de couleur, mêmes hiérarchies ; écarts justifiés dans le rapport.
- Aucun texte sous 4,5:1, aucun contour de contrôle sous 3:1, sur toutes les captures.
- Aucune donnée affichée qui n'existe pas dans l'API : la liste des emplacements laissés vides figure dans le rapport.
- Rapport final : étapes faites, branches, captures avant/après, écarts aux maquettes, décisions en attente.

### Décisions à demander à l'utilisateur, sans les trancher

- **Marque** : le logo (bleu `#2563eb` sur navy `#0e1a2e`, mot « SCMix ») ne partage rien avec Ardoise, et l'application s'appelle SCMixer. Faut-il aligner l'un sur l'autre ?
- **Police** : Segoe UI et Consolas sont des polices système Windows. Faut-il embarquer une police (fichiers dans le dépôt) pour un rendu identique sur toutes les machines ?
- **Commandes moteur** : leur déplacement vers Diagnostic (étape B) change une habitude ; à confirmer avant la fusion.
- **Arbre SuperCollider** : fermé ou ouvert par défaut dans le graphe audio (étape G) ?
- **Déplacement des blocs** : côté moteur à spécifier (mouvements permis, conséquences, bascule audio, session), voir `deplacement-blocs-agent.md`.

---

# Partie 5 · Graphe audio : rendu et rails emboîtés

Fichier d'origine : `rendu-graphe-audio-agent.md`. **Statut : à faire** après le lot 7.

## Graphe audio : corriger le rendu et appliquer la disposition en rails emboîtés

Consigne pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12), sur la vue **Traitements › Graphe audio**. Elle part de l'état visible sur la capture du 3 décembre 2026 à 21 h 42 et du code du lot 2 VST3 (`SignalRoutingMap.qml`, `GraphBadge.qml`, `GraphLayout.js`). La cible est la maquette « 4 bis · Graphe audio au niveau Groupes » du design system SCMixer.

### Hors périmètre, sans exception

- **Le traitement du son** : rien dans `engine/sc/`, aucun changement d'ordre d'exécution, de bus ou de routage. Le graphe se contente de représenter ce que relit scsynth.
- **Aucune adhérence au code de SCMixer** : le rendu ne connaît ni `"master"`, ni `"cue"`, ni nom d'étape ou de SynthDef, ni nombre fixe de sources, de sommes ou de colonnes. Il travaille sur des groupes, des nœuds et des bus.
- Le **déplacement des blocs** : il modifie le traitement SuperCollider et relève de `deplacement-blocs-agent.md`. Ici, supprime les positions manuelles du prototype : la carte projette toujours la topologie confirmée.
- Pas de push, une branche `graphe/rendu`, commits en français.

### 1 · Défauts de rendu et leurs causes

| Défaut visible | Cause dans le code | Correction |
|---|---|---|
| **Lignes aliasées** (escaliers, traits fins qui scintillent) | `Shape` avec le moteur par défaut (`GeometryRenderer`) sans antialiasing ; traits de 1,35 px ; feuille entière agrandie par `scale: view.zoom` | `preferredRendererType: Shape.CurveRenderer` sur les `Shape` du graphe (antialiasing analytique, Qt ≥ 6.6) ; épaisseurs 2 et 3 px ; plus de `scale` sur la feuille (le zoom recalcule les coordonnées) ; traits orthogonaux calés sur la grille de pixels (coordonnée entière + 0,5 pour une épaisseur impaire) |
| **Icônes écrasées** | `GraphBadge` dessine un glyphe prévu pour 24 × 24 avec `scale: min(width, height) / 32` (75 % de la taille voulue) ; pastilles de 18 px dans un `RowLayout` qui peut les rendre non carrées ; le `scale` de la feuille s'ajoute | glyphe dans une boîte carrée explicite : `scale: size / 24`, `size` unique pour largeur et hauteur ; dans un layout, `Layout.preferredWidth` = `Layout.preferredHeight` = `Layout.maximumWidth` ; tailles de pastille tirées des tokens (`graphBadgeSize`, `graphBadgeSizeSmall`) ; jamais sous 18 px |
| **Icônes recouvertes par les lignes** | chaque liaison est une `Shape` pleine feuille qui porte **sa propre** pastille de bus ; `z` variable (0 ou 1) selon l'activité ; une liaison déclarée plus tard ou plus active passe sur la pastille d'une autre ; deux liaisons vers le même bus posent leurs pastilles au même endroit | **couches séparées** (voir § 2) : toutes les liaisons sous toutes les pastilles et cartes ; une seule pastille par bus, portée par le rail, pas par chaque liaison ; pastille opaque avec un anneau de 2 px couleur `surfaceDeep` qui détache proprement le trait |
| **Blocs translucides mal placés** | cadres de groupe en `Qt.rgba(…, 0.055)` dessinés **sous** les liaisons, qui les traversent ; position calculée sur des indices de grille (`left`, `top`, `-8`, `-28`), pas sur la géométrie réelle des cartes | cadres **sans remplissage** (contour `line`, titre `fontCaption` `textSecondary` posé dans le contour) ; bornes calculées depuis la géométrie effective de leurs enfants plus une marge en token (`graphFramePadding`) ; recalcul à chaque nouvelle topologie |
| **Faisceaux de courbes** qui convergent et se croisent | `PathCubic` de chaque écrivain vers chaque lecteur, avec une pastille au milieu | liaisons **orthogonales** sur rails (§ 3) ; aucune courbe entre groupes |
| **Une `Shape` par liaison, de la taille de la feuille** | délégué `Shape` `width: sheet.width; height: sheet.height` | une seule `Shape` pour toutes les liaisons (un `ShapePath` par trait, regroupés par style), une seconde pour la sélection |

### 2 · Couches, de bas en haut

| z | Couche | Contenu | Remplissage |
|---|---|---|---|
| 0 | Fond | `surfaceDeep` | opaque |
| 1 | Cadres de groupe | contour seul + titre | **aucun** |
| 2 | Liaisons et rails | une `Shape`, `CurveRenderer` | — |
| 3 | Liaisons sélectionnées | une `Shape`, au-dessus des autres traits | — |
| 4 | Cartes et puces | `surfacePanel`, contour `line` (`accent` si sélectionnée) | **opaque** |
| 5 | Pastilles (bus, types) et points de connexion | opaques, anneau `surfaceDeep` 2 px | **opaque** |
| 6 | Focus clavier, infobulles | `focusRing` 2 px | — |

Aucun élément ne change de couche selon son état (activité, survol) : seul son style change. Aucune transparence sur un élément qui en recouvre un autre.

### 3 · Disposition en rails emboîtés

Tout se déduit du modèle générique (groupes de premier niveau, nœuds, bus lus et écrits), par une fonction pure dans `GraphLayout.js` : entrée = modèle + paramètres (tokens), sortie = géométrie (cartes, rails, segments, points, cadres).

1. **Cartes** : une carte par groupe de premier niveau qui contient des nœuds, empilées dans l'ordre d'exécution, à gauche. Contenu au niveau *Groupes* : pastille de type, libellé, « groupe #id · bus premier–dernier · n can. », une rangée de petites pastilles (une par nœud, état publié), « n nœuds ».
2. **Rails** : un rail vertical par bus qui a **plusieurs écrivains** ou qui relie plusieurs groupes, avec sa pastille de bus (libellé « 264–265 ») en tête. Nombre quelconque.
3. **Envois** : depuis le bord droit de chaque carte, un trait horizontal à la hauteur de la carte, jusqu'au rail le plus éloigné qu'elle alimente ; un **point** (rayon 5) sur chaque rail qu'elle écrit. Un passage sur un rail non écrit reste sans point (et, dans ce cas seulement, le trait s'interrompt sur 6 px de part et d'autre du rail).
4. **Ordre des rails et des lecteurs** (règle des **L emboîtés**, sans aucun croisement) : rails rangés de gauche à droite ; le lecteur du rail *i* est placé sous les cartes, d'autant plus **haut** que le rail est à **droite**. Chaque rail descend jusqu'à son lecteur et tourne à droite vers lui. Aucun retour ne coupe un autre rail.
5. **Lecteurs** : cartes à droite, dans leur cadre de groupe si elles partagent un groupe ; sous-titre « lit 264–265 · écrit 268–269 » ; une puce terminale « sortie » quand le bus écrit est une sortie du serveur.
6. **Sélection** : le bus sélectionné, ses envois et son retour passent en `accent` 3 px (couche 3) ; carte lectrice en contour `accent`. Le reste ne bouge pas.
7. **Espace** : la carte occupe la hauteur utile ; les paramètres d'espacement (rangée, écart entre rails, marge) viennent des tokens `graphRowGap`, `graphRailGap`, `graphFramePadding`, `graphNodeWidth`, `graphNodeHeight`. Aucune constante dans le QML.

Aux niveaux *Nœuds* et *Détail*, la même règle s'applique à l'intérieur des groupes (rail horizontal pour un bus traversé par des nœuds successifs, dérivation pour un bus privé relu plus loin), comme décrit à l'étape G de `refonte-graphique-agent.md`.

### 4 · En-tête et inspecteur (rappel de la maquette)

- Une seule ligne : `Réglages | Graphe audio` (remplace « Retour »), `Groupes · Nœuds · Détail` (remplace « Vue d'ensemble », « − », « + »), `Toggle` « Circuits actifs » (remplace la case noire), « Relevé hh:mm:ss · n groupes · n sommes », Actualiser. Plus de titres « Arbre SuperCollider » ni « Cheminement du signal ».
- Arbre en tiroir de 34 px à gauche, synchronisé.
- Inspecteur d'un bus : « Bus 264–265 », « stéréo · 4 écrivains · 1 lecteur », *Écrit par · ordre d'exécution* (liste numérotée), *Lu par*, *Aller à*. Inspecteur de la session : liste des groupes avec leur nombre de nœuds, au lieu d'une liste vide très espacée.

### 5 · Tests

- **Rendu** : capture à 1280 × 800 et à 1920 × 1080 ; agrandissement ×4 d'une diagonale et d'un trait horizontal : bords antialiasés, pas d'escalier.
- **Couches** : sur chaque capture, aucune pastille ni carte traversée par un trait (test QML : pour chaque pastille, `z` > `z` de la couche des liaisons, et son rectangle ne contient aucun pixel de trait après rendu).
- **Icônes** : chaque `GraphBadge` a `width === height` et un glyphe à l'échelle `size / 24`.
- **Cadres** : aucun cadre rempli ; chaque cadre contient entièrement ses cartes, y compris après un changement de topologie.
- **Croisements** : sur les fixtures (1, 4 et 20 groupes ; 1, 2 et 3 sommes ; une somme sans lecteur ; un groupe qui n'écrit qu'une somme), aucun segment de retour ne coupe un rail ; aucun point de connexion sur un rail non écrit.
- **Généricité** : recherche dans `Graph*` / `Signal*` sans `"master"`, `"cue"`, nom d'étape, nom de SynthDef ni dimension en dur ; mêmes rendus corrects sans indices d'affichage.
- **Zéro mutation** pour sélection, repli, niveau de détail, zoom.

### Sortie

Captures avant / après à la même taille que la capture de 21 h 42, tests au vert, note dans `desktop/docs/restructuration.md` (section graphe audio) listant les défauts corrigés.

---

# Partie 6 · Graphe audio : déplacement des blocs

Fichier d'origine : `deplacement-blocs-agent.md`. **Statut : bloqué** par les décisions côté moteur listées en fin de partie.

## Graphe audio : déplacer un bloc, c'est modifier le traitement SuperCollider

Consigne pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12), sur la vue **Traitements › Graphe audio**. Elle remplace tout ce qui a été écrit avant sur un déplacement « purement visuel » ou « position locale jamais envoyée au moteur » : **déplacer un bloc change l'ordre d'exécution ou le rattachement d'un nœud dans scsynth, donc le son.**

Prérequis : le lot 7 (topologie générique, identités stables, révision) et la consigne `rendu-graphe-audio-agent.md` (couches, rails emboîtés) sont faits.

### Ce qui relève de cette consigne, et ce qui n'en relève pas

| Côté interface (cette consigne) | Côté moteur et SuperCollider (hors de cette consigne) |
|---|---|
| le geste, ses indicateurs, l'aperçu, la confirmation, l'état « demandé », l'annulation, le clavier | **quels** déplacements sont permis, **comment** sclang les applique (`moveBefore`, `moveAfter`, `moveToHead`, `moveToTail`, changement de groupe), transitions sans clic, enregistrement de l'ordre dans la session |
| l'affichage de ce que le moteur répond : cibles permises, conséquences, refus | les règles qui produisent ces réponses (bus lu avant d'être écrit, cycles, contraintes des inserts) |
| des tests contre des fixtures et un faux serveur | l'implémentation des routes |

Le côté moteur est à **spécifier par l'utilisateur** : n'invente aucune règle de légalité, aucune conséquence audio, aucun ordre « correct ». Tant que les routes n'existent pas, développe et teste contre une fixture et un faux serveur, et laisse le geste désactivé dans l'application (drapeau).

### Principes

1. **Pas de position manuelle.** La carte est toujours la projection de la topologie confirmée. Un bloc n'a pas de position « déplacée » qui survit à côté de la topologie : après un déplacement confirmé, le moteur renvoie une nouvelle topologie et la carte se recalcule. Les positions locales, « Réorganiser » et le décalage automatique anti-chevauchement de l'archive disparaissent.
2. **Une mutation explicite, jamais un effet de bord.** Glisser propose ; seul « Appliquer » (ou Entrée) envoie. Sélectionner, survoler, faire défiler, changer de niveau de détail n'envoient toujours rien.
3. **État confirmé.** Après l'envoi, le bloc reste à sa place avec l'état « Déplacement demandé » jusqu'à la réponse ; il ne saute pas à la nouvelle place avant confirmation.
4. **Le moteur décide.** Les cibles permises et les conséquences viennent du moteur. Le QML ne contient aucune règle SuperCollider, aucun nom de nœud, de groupe ou de SynthDef, aucune liste de mouvements autorisés.
5. **Rien de figé.** Types de mouvement, codes de conséquence et libellés sont des données ; un type ou un code inconnu s'affiche avec son libellé brut, sans erreur.

### Contrat attendu (à faire valider par l'utilisateur)

Trois opérations, sur la révision affichée :

| Opération | Entrée | Réponse |
|---|---|---|
| **Cibles** d'un bloc | `revision`, identité stable du nœud ou du groupe | liste de cibles : `{ kind: "before" \| "after" \| "into" \| …, anchor: <identité>, label }` ; vide = bloc non déplaçable, avec une raison |
| **Aperçu** d'un mouvement | `revision`, bloc, cible | topologie résultante (ou différence d'ordre), liste de conséquences `{ code, severity: "info" \| "warning" \| "blocking", text }`, mouvement inverse |
| **Application** | `revision`, bloc, cible | nouvelle topologie et nouvelle `revision`, mouvement inverse ; refus avec raison ; **conflit** si la révision a changé |

Un exemple de conséquence que le moteur pourrait rendre (texte fourni par lui, pas par Qt) : « Le nœud lira le bus 274–281 avant qu'il soit écrit : un bloc de retard. » Le QML affiche `text` et colore selon `severity`, sans interpréter `code`.

### Interaction

#### À la souris

1. **Saisie.** Poignée de déplacement (six points, `textSecondary`) qui apparaît au survol de l'en-tête d'une carte de groupe (niveau *Groupes*) ou d'une puce (niveau *Nœuds*). Au niveau *Détail*, même poignée. Curseur « main fermée » pendant le glisser.
2. **Cibles.** Dès le début du glisser, l'interface demande les cibles. Seules les cibles permises reçoivent un indicateur : une **barre d'insertion** de 3 px `accent` entre deux puces d'un rail ou entre deux cartes, ou un **cadre** `accent` en pointillé pour « dans ce groupe ». Ailleurs, rien. Le bloc d'origine reste en place, en contour pointillé `textSecondary` ; un fantôme du bloc (même rendu, opaque, ombré par un contour `accent`) suit le pointeur.
3. **Aperçu.** Au survol d'une cible plus de 250 ms, l'interface demande l'aperçu et affiche, dans un panneau flottant ancré à la cible (`surfaceRaised`, contour `controlBorder`, `radiusLg`) :
   - la phrase du mouvement (« Placer **Égaliseur** après **Passe-bas** dans **mixxx** ») ;
   - les conséquences, une par ligne, `info` en `textSecondary`, `warning` en `stateWarn` avec voyant, `blocking` en `stateDangerText` ;
   - sur la carte, l'ordre résultant dessiné en `signalPre` pointillé par-dessus l'ordre actuel.
4. **Lâcher.** Sur une cible sans conséquence `blocking`, une **barre de confirmation** apparaît en bas de la carte : la phrase du mouvement, le nombre d'avertissements, **Appliquer** (bouton principal) et **Annuler**. Entrée applique, Échap annule. Lâcher ailleurs, ou sur une cible `blocking`, annule sans rien envoyer.
5. **Envoi.** « Appliquer » envoie l'opération d'application avec la révision. Le bloc d'origine porte « Déplacement demandé… » (voyant `stateWarn`), les autres gestes de déplacement sont suspendus.
6. **Résultat.**
   - Succès : la carte se recalcule depuis la nouvelle topologie ; un message éphémère « Égaliseur déplacé · **Annuler** » reste 10 s. « Annuler » applique le mouvement inverse fourni par le moteur, avec le même cycle (état demandé, puis confirmation).
   - Refus : message en `stateDangerText` avec la raison du moteur ; rien ne bouge.
   - Conflit de révision : « La topologie a changé pendant le déplacement » ; la carte se recharge ; rien n'est appliqué.
   - Moteur arrêté ou déconnecté pendant le geste : le geste s'annule, la poignée est désactivée avec une infobulle.

#### Au clavier

Bloc sélectionné : `Ctrl+Maj+Flèche` (ou menu contextuel « Déplacer… ») parcourt les cibles permises, dans l'ordre que renvoie le moteur ; chaque cible montre son indicateur et l'aperçu ; Entrée ouvre la barre de confirmation, Échap annule. Le lecteur d'écran annonce la phrase du mouvement et le nombre d'avertissements.

#### En colonne étroite (355 px)

Dans la liste ordonnée par bus, chaque ligne porte un menu « Déplacer… » qui liste les cibles permises en clair ; l'aperçu et la confirmation s'affichent sous la ligne.

### Rendu

- Barre d'insertion, cadre de cible et fantôme vivent dans une couche au-dessus des cartes (z 6), sans transparence sur le contenu.
- Aucun texte sous 11 px dans le panneau d'aperçu et la barre de confirmation.
- Dimensions, délais (250 ms, 10 s) et couleurs viennent des tokens (`graphDropBar`, `graphPreviewDelay`, `toastDuration`…).

### Ce que le reste du dépôt doit oublier

- `restructuration-graphe-audio-agent.md` étape 6 et tests associés, `verification-restructuration-agent.md` contrôles 7.11, 7.12 et « Point nouveau », `refonte-graphique-agent.md` étape G point 7, `systeme-de-design-scmixer.md` principe 6 et § 7 : la position locale, « Réorganiser » et le décalage anti-chevauchement sont **supprimés** au profit de cette consigne. Le principe « naviguer ne modifie rien » reste vrai ; déplacer un bloc n'est pas naviguer.

### Tests

Contre une fixture et un faux serveur qui implémente les trois opérations :

- Aucune requête d'application sans clic sur « Appliquer » ou Entrée ; aucune requête du tout pour sélection, survol, défilement, niveau de détail.
- Cibles : seules celles renvoyées reçoivent un indicateur ; liste vide → poignée désactivée avec la raison.
- Aperçu : conséquences affichées avec leur couleur selon `severity` ; code et `kind` inconnus affichés sans erreur.
- Application : le bloc ne change pas de place avant la réponse ; après succès, la carte est recalculée depuis la topologie renvoyée.
- Refus, conflit de révision, déconnexion pendant le geste : rien n'est appliqué, message attendu.
- Annuler dans les 10 s : le mouvement inverse est envoyé tel que fourni par le moteur.
- Clavier : parcours des cibles, confirmation, annulation, annonces accessibles.
- Généricité : aucune règle SuperCollider, aucun nom de nœud, de groupe ou de SynthDef dans le QML et le JavaScript du graphe.

### Décisions à prendre par l'utilisateur avant d'activer le geste

- La liste des mouvements permis et leurs règles (ordre dans un groupe, changement de groupe, déplacement d'un groupe entier, inserts).
- Les conséquences que le moteur calcule et leur gravité.
- Le comportement audio pendant la bascule (coupure, fondu, aucun traitement).
- L'enregistrement du nouvel ordre dans la session et le comportement au rechargement.
- Une confirmation est-elle exigée même sans avertissement, ou seulement à partir d'un `warning` ?

---

# Partie 7 · Référence du système de design

Fichier d'origine : `systeme-de-design-scmixer.md`. **Statut : référence permanente.** À consulter pendant toutes les parties ; à tenir à jour après la refonte.

## Système de design SCMixer · référence d'utilisation

Ce document fixe le cadre graphique et ergonomique de l'interface Qt de SCMixer. Il sert de référence commune aux personnes et aux agents qui conçoivent, codent ou relisent un écran. En cas de doute sur une couleur, une taille, un composant ou un comportement, c'est ici qu'on tranche ; ce qui n'y figure pas se décide puis s'ajoute ici.

| Source | Contenu |
|---|---|
| Design system « SCMixer » (artefact Claude) | tokens, composants avec aperçu, quatre maquettes, sections *Propositions*, *Adhérence code ↔ GUI*, *Graphe audio* |
| `desktop/design/tokens.json` | les tokens, source unique une fois le lot 1 de la restructuration fait |
| `desktop/qml/theme/Theme.qml` | le thème généré depuis `tokens.json` ; **ne jamais l'éditer à la main** |
| `restructuration-gui-agent.md`, `restructuration-graphe-audio-agent.md` | la restructuration qui met le code en état d'appliquer ce cadre |
| `refonte-graphique-agent.md` | la mise en œuvre des maquettes |
| `AGENTS.md`, `desktop/README.md` | les règles du dépôt ; elles priment sur ce document |

> **Deux états coexistent pendant la transition.** Tant que la restructuration n'est pas fusionnée, le code lit `Theme.js` avec les noms historiques (`Theme.bg`, `Theme.dim`…). Après le lot 1, il lit le singleton `Theme` avec les **rôles** décrits ici. Écris du code neuf avec les rôles dès qu'ils existent ; la table « Rôles » donne la correspondance.

---

### 1 · Principes

1. **L'écran montre l'état confirmé.** Aucun contrôle n'affiche une valeur que l'API n'a pas confirmée. Pendant une saisie : `accent`. Refus ou erreur : `stateDanger` / `stateDangerText`. Jamais d'état optimiste.
2. **Un accent, un seul rôle.** `accent` dit « actif, sélectionné, focalisé » : onglet courant, arc de knob, étage ouvert, focus. Il n'est jamais une couleur de signal ni de statut.
3. **Les couleurs de signal parlent du son.** `stateOk` / `stateWarn` / `stateDanger` pour niveaux et états ; `bandLow` / `bandMid` / `bandHigh` pour les bandes ; `dynamics` pour les courbes de compression ; `dspHighlight` pour le lien réglage ↔ code DSP. On n'en détourne aucune pour décorer.
4. **La couleur ne porte jamais seule une information.** Un état se lit aussi par une forme (voyant plein / creux), un style de trait (plein / pointillé), un glyphe ou un mot.
5. **Rien n'est écrit en dur.** Couleur, taille, rayon, espacement, police : tout passe par le thème. Plages, pas, bornes et défauts viennent de `GET /api/parameters`. Un besoin nouveau devient un token, pas un littéral.
6. **Naviguer ne modifie rien.** Sélectionner, replier, zoomer, changer de niveau de détail : états d'interface locaux, aucune requête de modification. Toute mutation est un geste explicite et nommé, confirmé avant envoi quand elle touche au traitement (déplacer un bloc du graphe audio en est une).
7. **Le traitement du son n'est pas l'affaire de l'interface.** L'interface affiche ce que le moteur publie ; elle n'invente ni mesure, ni champ, ni comportement audio. Une donnée absente laisse un emplacement vide et se signale.

### 2 · Couleurs

#### 2.1 Rôles

Utilise les rôles dans le code. La colonne « Aujourd'hui » donne la valeur actuelle (direction Ardoise) ; « Cible » donne la valeur après l'étape A de la refonte quand elle change.

| Rôle | Nom historique | Aujourd'hui | Cible | Emploi |
|---|---|---|---|---|
| `surfaceDeep`* | `meterBg` | `#0f1114` | — | fond des vumètres, graphes, cartes de routage |
| `surfaceBase` | `bg` | `#171e25` | — | fenêtre, barre commune, intérieur des cartes de bande |
| `surfacePanel` | `panel` | `#212b35` | — | panneaux, blocs inactifs |
| `surfaceRaised` | `panel2` | `#303e4b` | — | élément sélectionné ou enfoncé, poignée, infobulle |
| `surfaceSource`* | `sourceStrip` | `#26333e` | — | tranche source |
| `surfaceOutput`* | `outputStrip` | `#293741` | — | tranches Master et Cue |
| `line` | `line` | `#43525f` | — | filets et séparateurs **uniquement** |
| `controlBorder` | (`line`) | `#43525f` | `#7a8c9b` | contour de bouton, toggle, champ, piste, rail de graphe |
| `focusRing` | (`accent`) | `#99c3cb` | — | anneau de focus clavier, 2 px |
| `selection` | (`accent`) | `#99c3cb` | — | cadre de sélection |
| `accent` | `accent` | `#99c3cb` | — | onglet actif (fond), arc actif, saisie en cours |
| `onAccent` | littéral | `#101215` | — | texte sur `accent`, sur un toggle coché, sur un bouton plein |
| `textPrimary` | `text` | `#d3dee6` | — | texte courant, valeurs |
| `textSecondary` | `dim` | `#a4b2be` | — | légendes, métadonnées, statuts |
| `textTitle` | `title` | `#c3d0db` | — | titres de panneau et de carte |
| `stateOk` | `ok` | `#6cc08b` | — | actif, connecté, son détecté |
| `stateWarn` | `warn` | `#e0b354` | — | attente, écart modèle demandé / chargé, crête haute |
| `stateDanger` | `mute` | `#d9645a` | — | coupure, panne, crête > −1 dB (fond, trait, voyant) |
| `stateDangerText` | — | — | `#e8766b` | **texte** d'alerte (saisie invalide, erreur, « REC ») |
| `recActive` | — | — | alias `stateDanger` | prise en cours |
| `dangerBg` | littéral | `#3a1f1f` | — | bandeau d'erreur, carte de prise en cours |
| `cautionBg` | littéral | `#33301f` | — | bandeau d'attente |
| `signalPost` | — | — | alias `accent` | tracé principal d'un graphe, trait plein |
| `signalPre` | — | — | alias `textSecondary` | tracé secondaire, **toujours en pointillé** |

\* Rôles absents de la liste du lot 1 de la restructuration : les ajouter comme alias des noms historiques à la prochaine génération du thème. `stateDangerText` arrive à l'étape A de la refonte.

#### 2.2 Couleurs de domaine

| Groupe | Tokens | Emploi |
|---|---|---|
| Bandes | `bandLow` `#d9845a`, `bandMid` `#6cc08b`, `bandHigh` `#5aa9e6` | courbes, poignées et en-têtes de bande ; doubler par le libellé (G / M / A) |
| Dynamique | `dynamics` (alias `stateWarn`) | courbes de transfert |
| Lien DSP | `dspHighlight` `#ffc46b`, `dspHighlightBg` `#392e20` | anneau du knob survolé, ligne de code surlignée |
| Vumètre | `meterLow` `#2f7a4c` → `stateOk` → `stateWarn` (→ `stateDanger` au-dessus de −3 dB) | dégradé de la barre RMS |
| Familles de panneaux | `familyMixage`, `familyTraitements`, `familyMesures`, `familySession`, `familyDiagnostic` | repère au-dessus du titre d'un panneau flottant ; jamais en fond |
| Code | `codeComment`, `codeString`, `codeNumber`, `codeIdent` | coloration SuperCollider, fiche DSP |
| Graphe audio | `node{Source,Output,Synth,Vst,Merge,Group,Bus}` + `…Bg` + `…Line` | pastilles `GraphBadge` ; le glyphe porte le type, la couleur l'accompagne |
| Aperçu | `preview` `#ffffff` | courbe fantôme pendant un glissement, rien d'autre |
| Marque | `brandNavy`, `brandNavy2`, `brandBlue` | icône et lockup uniquement ; **jamais dans l'interface** (décision d'alignement en attente) |

#### 2.3 Contraste (minimums vérifiés par `tst_contrast`)

| Élément | Minimum | Exemple de couple |
|---|---|---|
| Texte courant et valeurs | 4,5:1 | `textPrimary` / `surfacePanel` 10,5:1 ; `textSecondary` / `surfaceRaised` 5,1:1 |
| Texte ≥ 24 px ou gras ≥ 19 px | 3:1 | |
| Contour d'un contrôle, piste, focus, icône | 3:1 | `controlBorder` cible / `surfacePanel` 4,1:1 |
| Texte d'alerte | 4,5:1 | `stateDangerText` / `surfacePanel` 4,95:1 (pas `stateDanger` : 4,05:1) |

Interdits : texte de statut rendu par opacité (65 % de `textSecondary` tombe à 4,06:1) ; `line` comme contour de contrôle (1,79:1) ; champ de saisie sur le fond blanc du style Basic.

### 3 · Typographie

Segoe UI pour l'interface, Consolas pour le code et les valeurs qui changent en continu. (Embarquer une police est une décision en attente.)

| Rôle | Taille / graisse | Emploi |
|---|---|---|
| `fontPanelTitle` | 17 px, DemiBold | titre de panneau, en `textTitle` |
| `fontTitle` | 15 px, gras | titre de cible (« Source mono — src-1 · canal 1 »), en-tête d'inspecteur |
| `fontTab` | 14 px | onglets d'espace, nom de tranche (gras) |
| `fontNormal` | 13 px | texte courant, valeur de knob, nom d'étage |
| `fontSmall` | 12 px | légendes, statuts, boutons, métadonnées |
| `fontCaption` | 11 px | titres de section en capitales espacées de 0,08 em, unités, graduations secondaires |
| `fontGraph` | 10 px | graduations de graphe seulement |
| `fontMono` | Consolas 11–15 px | code, journal, valeurs vivantes (dB, crête, RMS, durée), noms de SynthDef |

Règles : **aucun texte sous 10 px**, aucun texte de carte ou de liste sous 11 px ; un zoom change le niveau de détail, jamais la taille du texte. Une légende qui ne tient pas s'élide (avec infobulle) ou passe sur deux lignes ; on ne réduit pas la police pour la faire tenir.

### 4 · Espacement, rayons, tailles

| Espacement | Valeur | Emploi |
|---|---|---|
| `space-1` | 2 px | légende ↔ valeur sous un knob |
| `space-2` | 4 px | boutons d'une même barre, puces d'une chaîne |
| `space-3` | 6 px | marge interne d'un bloc, écart entre étapes Master |
| `space-4` | 8 px | **pas par défaut** : écart entre tranches, padding de section |
| `space-5` | 10 px | marges de panneau, écart entre panneaux |
| `space-6` | 12 px | écart entre groupes de réglages |
| `space-7` | 16 px | séparation de zones, en-tête de barre commune |

| Rayon | Valeur | Emploi |
|---|---|---|
| `radiusXs` | 2 px | vumètre, piste |
| `radiusSm` | 3 px | bouton, toggle, champ, poignée, bouton de section |
| `radiusMd` | 4 px | onglet actif, ligne d'arbre |
| `radiusLg` | 5 px | panneau, carte, bloc de chaîne, puce de graphe |
| `radiusXl` | 6 px | tranche de console, carte de bande, carte d'étape Master, prise |
| pilule | moitié de la hauteur | pastilles d'état, interrupteurs |

| Taille | Valeur | Emploi |
|---|---|---|
| `cellWidth` / `dialSize` | 108 / 52 px | knob ; dense : 96 / 44 |
| `controlHeight` | 24 px | bouton d'action ; toggle 22 ; bouton de section 28 ; bouton principal 32 |
| `chainBlockHeight` | 54 px (66 en grille) | bloc d'étage |
| `meterWidth` | 8 px | vumètre (6 px en mini-vumètre de liste) |
| Barre commune | 42 px | |
| Tranche source / sortie | 150 / 190 px | console |
| Volet DSP, inspecteur | 300 / 290 px | Traitements, Graphe audio |
| Colonne étroite | 355 px | toute vue doit rester utilisable à cette largeur |

Formats de référence : 1280 × 800 et 1440 × 900 ; 355 px pour une colonne détachée.

### 5 · Structure de l'application

- **Cinq espaces par activité** : Mixage, Traitements, Mesures, Session, Diagnostic, plus les espaces personnels. Onglet actif : fond `accent`, texte `surfaceBase`.
- **Barre commune** (tous les espaces, toutes les fenêtres détachées), de gauche à droite : onglets · contexte (« Source **Voix** › **Égaliseur** ») · trois pastilles d'état (Qt, API, scsynth) · état de prise pendant un enregistrement · **PANIC** isolé à droite. Les commandes Démarrer / Arrêter / Redémarrer vivent dans Diagnostic (décision à confirmer).
- **Panneaux** (`Panel`) : fond `surfacePanel`, contour `line`, rayon `radiusLg`, en-tête repliable, titre `fontPanelTitle`, détachables en fenêtre satellite sans perdre leur état.
- **Hiérarchie** : un titre par niveau, pas plus. Un écran n'empile pas « panneau › vue › sous-vue › zone » en quatre titres : le contexte va dans la barre commune, les modes dans un sélecteur segmenté.
- **Bandeaux** : erreur en `dangerBg`, attente en `cautionBg`, sous la barre commune.

### 6 · Composants

| Composant | Quand l'employer | Règles clés |
|---|---|---|
| `Knob` | réglage continu publié par le catalogue | arc 270° (`controlBorder` / `accent`) ; valeur éditable (Entrée valide, Échap annule, hors bornes en `stateDangerText`) ; anneau `dspHighlight` au survol d'un argument DSP |
| `Fader` + `Meter` sur une `ScaleAxis` | volume d'une tranche | **même graduation en dB** pour les deux (0, −6, −12, −24, −48, −∞ ; 0 en haut, le volume est borné à 1) ; valeur en dB en `fontMono`, éditable |
| `Meter` / `MeterModel` | toute mesure crête / RMS | dégradé du vumètre, trait de crête 2 px ; jamais de niveau inventé pour un point non mesuré |
| `Toggle` | booléen (coupure, solo de bande, contournement) | 22 px, coché en `accent` (ou `stateDanger` pour une coupure) avec texte `onAccent` |
| `ActionButton` | action secondaire | 24 px, contour `controlBorder` ; action destructive : `ConfirmButton` qui dit sa portée |
| Bouton principal | l'action attendue d'une carte (« Arrêter la prise ») | 32 px, plein, texte `onAccent` gras ; un seul par zone |
| PANIC | arrêt d'urgence | contour 2 px `stateDanger`, texte `stateDangerText` gras espacé, isolé, raccourci clavier |
| Sélecteur segmenté | modes exclusifs (« Réglages \| Graphe audio », niveau de détail) | contour `controlBorder`, segment actif `surfaceRaised` en gras |
| `SectionButton` | groupe repliable de réglages | « Réglages avancés · 17 » : le libellé dit le nombre |
| `ChainStage` | étage d'une chaîne | voyant plein / creux, statut en clair, écart de modèle écrit (« RHPF ≠ BHiPass ») en `stateWarn`, interrupteur de contournement si `bypassable` |
| Carte de chaîne | résumé d'une chaîne dans une tranche | une pastille par étage dans l'ordre du moteur ; pleine = actif, creuse = inactif, `stateWarn` = écart de modèle ; clic → l'étage dans Traitements |
| Pastille d'état | état d'un service | pilule 24 px, voyant 8 px, libellé court ; la phrase complète en infobulle |
| `GraphBadge` | type d'un nœud du graphe | type lu dans l'indice `kind`, repli générique ; glyphe + couleur `node*` ; ajouter un type = ajouter des tokens, sans toucher au rendu |
| `RecordStatus` | prise en cours | voyant `recActive`, « REC », durée `fontMono`, bouton Arrêter ; présent dans la barre commune et dans Session |

Créer un composant commun dès qu'un motif sert **deux fois**, pas avant. Un composant lit des rôles, émet des intentions (`moved`, `toggled`, `bypassToggled`) et n'appelle jamais l'API lui-même.

### 7 · Graphes et visualisations

- Fond `surfaceDeep`, quadrillage `line`, graduations `fontGraph` `textSecondary`, 0 dB en trait plus épais.
- Plusieurs tracés : distingués par **le style de trait** autant que par la couleur (somme en trait plein 2,5 px `textPrimary`, bandes en pointillé dans leur couleur ; avant / après en `signalPre` pointillé / `signalPost` plein).
- Poignées : disque de 9 px de rayon dans la couleur de la bande, lettre en `onAccent`.
- **Graphe audio : le rendu ne sait rien de SCMixer.** La structure (groupes, ordre d'exécution, nœuds, bus, sommes) est imposée par SuperCollider ; l'interface la représente sans en figer quoi que ce soit. Le dessin se déduit des bus lus et écrits : bus suivi par des nœuds successifs d'un groupe = rail horizontal ; bus à plusieurs écrivains = rail vertical relié par des traits orthogonaux, un point par connexion ; bus privé relu plus loin = dérivation ; écriture sur une sortie du serveur = puce terminale ; cycle = retour pointillé marqué.
- Aucun nom d'étape, de type, de sortie ou de SynthDef dans le code du graphe ; aucun nombre fixe de colonnes, rangées ou rails ; dimensions en tokens. Les indices publiés par le moteur (`kind`, `alignKey`, `instrumented`, libellés, liens) améliorent la lecture mais restent facultatifs : sans eux, le graphe reste juste.
- Activité : son détecté = trait plein 3 px `stateOk` ; silence mesuré = trait plein 2 px `controlBorder` ; non mesuré = pointillé. Niveaux de détail *Groupes · Nœuds · Détail* ; le texte ne rétrécit jamais. Légende générée à partir de ce qui est affiché.
- **Déplacer un bloc modifie le traitement SuperCollider** (ordre d'exécution, groupe). La carte n'a donc aucune position manuelle : elle projette la topologie confirmée. Le geste suit le cycle cibles permises (données par le moteur) → aperçu des conséquences (données par le moteur) → confirmation → état « Déplacement demandé » → topologie recalculée, avec annulation par le mouvement inverse. Détail : `deplacement-blocs-agent.md`.

### 8 · États et retours

| Situation | Rendu |
|---|---|
| Saisie en cours | valeur ou poignée en `accent` |
| Valeur refusée par l'API | valeur précédente rétablie, message court en `stateDangerText` près du contrôle |
| Écart demandé / chargé | `stateWarn`, écrit en clair, infobulle explicative |
| Donnée absente ou non mesurée | emplacement vide ou « — », style « non mesuré » ; jamais une valeur par défaut affichée comme réelle |
| Moteur arrêté, déconnecté, relevé ancien | dit en toutes lettres, avec l'heure du dernier relevé |
| Action longue (ouverture d'un plug-in) | état intermédiaire nommé (« Ouverture demandée ») jusqu'à la confirmation |
| Désactivé | 50 % d'opacité sur le contrôle entier, jamais sur un texte de statut |

### 9 · Interaction et accessibilité

- Tout élément interactif : focus clavier visible (`focusRing` 2 px) et `Accessible.name`.
- Clavier : Tab dans un ordre logique ; flèches pour passer d'un étage, d'une bande ou d'un nœud au voisin ; Entrée pour ouvrir ; Échap pour annuler une saisie ou fermer un volet.
- Raccourcis globaux : Panic et arrêt de prise, valables dans toutes les fenêtres.
- Une seule action principale par zone ; une action destructive se confirme et dit ce qu'elle touche.
- À 355 px : les commandes d'urgence et d'arrêt restent sur la première ligne, le reste passe dessous ou en liste.

### 10 · Textes

- Français, phrases courtes, vocabulaire de studio : « Coupure », « Contournement », « Envoi Cue », « Copier Master → Cue ».
- Boutons : verbe à l'infinitif (« Arrêter la prise », « Réinitialiser la source »).
- Valeurs : unité toujours affichée, virgule décimale (« −3,2 dB », « 1,00 kHz »), signe moins typographique.
- Identifiants techniques (`mx_eq_8`, numéros de nœud et de bus) : en `fontMono`, au niveau *Détail* ou dans l'inspecteur, jamais comme titre.
- Le nom de l'application est **SCMixer**.

### 11 · Faire évoluer le système

1. **Un besoin nouveau** (couleur, taille, rôle) : l'ajouter à `desktop/design/tokens.json` avec une note d'usage, régénérer le thème (`node desktop/tools/gen-theme.mjs`), mettre à jour le design system et ce document.
2. **Un composant nouveau** : vérifier qu'il sert deux fois, l'écrire avec des rôles et des intentions, ajouter son aperçu et ses consignes au design system, l'inscrire au tableau du § 6.
3. **Une exception** (un écran qui ne peut pas suivre une règle) : la noter dans la PR avec la raison et la règle concernée ; si elle se répète, c'est la règle qui change, ici.
4. **Un changement de valeur** : il se fait sur le rôle, jamais composant par composant.

### 12 · Liste de contrôle d'une modification d'interface

- [ ] Aucune couleur, taille, rayon, police ni plage écrits en dur (`tst_notheme`, `tst_noranges` au vert).
- [ ] Les composants lisent des rôles, pas des teintes.
- [ ] Contrastes : texte ≥ 4,5:1, contours ≥ 3:1 (`tst_contrast` au vert).
- [ ] Aucune information portée par la couleur seule.
- [ ] L'affichage suit l'état confirmé ; refus et données absentes sont visibles.
- [ ] Aucune requête de modification pour un geste de navigation.
- [ ] Focus visible, nom accessible, utilisable au clavier.
- [ ] Rendu vérifié à 1280 × 800, 1440 × 900 et 355 px (`--capture`).
- [ ] Aucun changement du traitement du son.
- [ ] Design system et ce document mis à jour si un token, un composant ou une règle a changé.

### Décisions en attente

| Sujet | Question |
|---|---|
| Marque | Aligner le logo (bleu sur navy, « SCMix ») sur Ardoise et sur le nom SCMixer ? |
| Police | Embarquer une police dans le dépôt plutôt que Segoe UI / Consolas système ? |
| Commandes moteur | Déplacer Démarrer / Arrêter / Redémarrer vers Diagnostic ? |
| Graphe audio | Arbre SuperCollider ouvert ou fermé par défaut ? Déplacement des blocs : mouvements permis, conséquences, bascule audio, enregistrement dans la session (côté moteur) ? |