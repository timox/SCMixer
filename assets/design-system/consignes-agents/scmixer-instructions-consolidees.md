# SCMixer · instructions consolidées pour la restructuration et la refonte graphique

Document unique qui rassemble, dans l'ordre d'exécution, les dernières instructions pour les agents de code et pour les personnes qui les relisent. Il reprend le contenu des 18 fichiers d'origine sans le modifier (titres décalés d'un niveau).

État du dépôt au moment de la consolidation : `main@b8114b4` (4 décembre 2026). Le catalogue VST3 et l'onglet Graphe de la fiche DSP ne sont pas encore poussés.

## Vue d'ensemble

| Ordre | Partie | Fichier d'origine | Statut | Condition de départ |
|---|---|---|---|---|
| 1 | Restructuration, lots 0 à 6 | `restructuration-gui-agent.md` | en cours | — |
| 2 | Restructuration, lot 7 (graphe audio) | `restructuration-graphe-audio-agent.md` | fait (selon l'utilisateur) | lots 1 et 2 |
| 3 | Vérification avant la refonte | `verification-restructuration-agent.md` | à faire | lots 0 à 7 |
| 4 | Refonte graphique, étapes A à G | `refonte-graphique-agent.md` | à faire | GO de la partie 3 |
| 4 bis | Direction graphique cible (8 déc.), lots 1 à 6 : amende A, B, C, D | `direction-cible-agent.md` | à faire, **prioritaire sur les valeurs de A à D** | mêmes prérequis que la partie 4 ; Étape 0 de la consigne faite |
| 5 | Graphe audio : rendu et rails emboîtés | `rendu-graphe-audio-agent.md` | à faire | lot 7 |
| 6 | Graphe audio : déplacement des blocs | `deplacement-blocs-agent.md` | **bloqué** | décisions moteur ; partie 5 |
| 7 | Vue Graphe audio (ensembles, sélection, inspecteur) | `vue-graphe-audio-agent.md` | à faire | lots faits ; maquettes 4 bis et 4 ter |
| 8 | Panneau Effets VST3 | `panneau-vst3-agent.md` | à faire | maquette 5 |
| 9 | Sources par paires stéréo | `sources-paires-agent.md` | à faire | décisions confirmées le 4 décembre ; maquette 6 |
| 10 | Carte des entrées canal par canal (remplace le § 3.4 de la partie précédente) | `carte-entrees-agent.md` | à faire | partie précédente ; maquette 6 révisée |
| 11 | Vérification : Diagnostic, Dictionnaire DSP, fiche DSP, incidents VST3 | `verification-diagnostic-dsp-agent.md` | à faire | — |
| 12 | Incidents VST3 et panneau des inserts | `incidents-vst3-agent.md` | à faire | GO de la partie 11 ; maquette 5 bis |
| 13 | Diagnostic, Dictionnaire DSP et fiche DSP | `diagnostic-dictionnaire-dsp-agent.md` | à faire | GO de la partie 11 ; maquettes 7 à 8 quater |
| 14 | Vérification : espace Mesures | `verification-mesures-agent.md` | à faire | — |
| 15 | Réponse en fréquence mesurée par SuperCollider | `reponse-sc-agent.md` | **à faire maintenant** | — |
| 16 | Espace Mesures | `mesures-agent.md` | à faire | GO de la partie 14 ; partie 15 ; maquette 9 |
| 17 | Vue Couloirs (mastering multipiste) | `couloirs-agent.md` | à faire | section Couloirs du design system ; partie 15 pour la mesure de la somme ; maquette 10 |
| 18 | Référence du système de design | `systeme-de-design-scmixer.md` | permanente | — |

```
Lots 0-6 ─► Lot 7 ─► Vérification (3) ─► Refonte A…G (4)
                └─► Rendu du graphe (5) ─► Vue Graphe audio (7)      Déplacement des blocs (6) : après décisions moteur
Effets VST3 (8)   Sources par paires (9) ─► Carte des entrées (10)
Vérification Diagnostic / DSP (11) ─► Incidents VST3 (12)
                                   └─► Diagnostic, Dictionnaire DSP, fiche DSP (13)
Vérification Mesures (14) ─► Réponse mesurée par SC (15) ─► Espace Mesures (16)
Vue Couloirs (17), d'après la section Couloirs du design system
Référence du système de design (18) : consultée tout au long, mise à jour à la fin
```

## Règles communes à toutes les parties

- `AGENTS.md` et `desktop/README.md` priment sur ce document.
- **Le traitement du son est hors périmètre** : aucune modification de `engine/sc/`, des SynthDefs, des valeurs par défaut, des mesures ni du routage audio. Une donnée absente se signale, elle ne s'invente pas. Exceptions encadrées, demandées par l'utilisateur : la partie 6 (côté moteur spécifié par l'utilisateur), la partie 9 (paires d'entrées présentées à TimoxVasio) et la partie 15 (réponse en fréquence mesurée par SuperCollider, sans modifier le son de la chaîne).
- L'interface affiche l'état confirmé par l'API ; aucun état optimiste.
- Rien d'écrit en dur : couleurs, tailles, rayons, polices passent par le thème ; plages et défauts viennent de `GET /api/parameters`.
- Naviguer (sélection, repli, zoom, niveau de détail) n'envoie aucune mutation. **Déplacer un bloc du graphe audio n'est pas naviguer** : c'est une mutation du traitement SuperCollider, confirmée avant envoi.
- **Graphe audio : aucune adhérence, rien de figé.** La structure (groupes, ordre d'exécution, nœuds, bus, sommes) est imposée par SuperCollider ; l'interface la représente à partir de la topologie relue dans scsynth, sans liste d'étapes, de types, de sorties ou de SynthDef, sans nombre fixe de colonnes, rangées ou rails, sans position manuelle, et reste juste sans les indices d'affichage facultatifs du moteur.
- Une branche par lot ou par étape, commits en français à l'impératif, **aucun push ni fusion** sans l'utilisateur.
- Build et tests : `cmake --preset mingw`, `cmake --build build\mingw`, `ctest --preset mingw` ; `npm test` dans `engine/` ; fixtures régénérées par `node engine/tools/export-fixtures.mjs` après tout changement de contrat ; captures par `scmixer.exe --capture <dossier>`.

## Décisions en attente (toutes parties confondues)

| Sujet | Question | Bloque |
|---|---|---|
| Déplacement des blocs | Mouvements permis, conséquences, comportement audio pendant la bascule, enregistrement, confirmation | partie 6 |
| Arbre SuperCollider | Ouvert ou fermé par défaut dans le graphe audio ? | refonte G |
| Commandes moteur | Démarrer / Arrêter / Redémarrer seulement dans le Diagnostic ? | refonte B, partie 13 |
| Sources par paires | Alignement des paires, sources mono, nombre d'entrées affichées, routes TimoxVasio | partie 9 |
| Incidents VST3 | Clés de cause initiales ; routes du catalogue à inscrire au contrat ; réanalyse ciblée (inconnue) | parties 11 et 12 |
| Dictionnaire DSP | Place de l'onglet (après Traitements, proposé) | partie 13 |
| Moteur | Plage de lignes par étage, aide schelp découpée (P12), graphe compilé (P11) | parties 11 et 13 |
| Mesures | Onde de Master et Cue (aujourd'hui sources seulement) ; méthode de mesure NRT ou temps réel (essai) | parties 15 et 16 |
| Vue Couloirs | Rien en attente. Décidé : 6 bandes, LR4, redécoupage (2 niveaux), destinations multiples, couloirs de bus, VST3 multicanal, inserts enregistrés dans la session, Master et Cue en couloirs de sortie | — |
| Marque, police | Aligner le logo sur Ardoise ; embarquer une police | avant F |

## Livrables attendus

| Partie | Livrable |
|---|---|
| 1, 2 | branches `restructuration/lot-N-…`, `desktop/docs/restructuration.md` à jour |
| 3, 11 | rapports de vérification avec verdicts GO / NO-GO, branche de corrections si besoin |
| 4, 7, 8, 12, 13 | branches `refonte/…`, captures comparées aux maquettes |
| 5 | branche `graphe/rendu`, captures avant / après |
| 6 | geste développé contre un faux serveur, désactivé par drapeau |
| 9, 10 | contrat, moteur, dialogue, carte des entrées et tests des paires |
| 14, 15, 16 | rapport de vérification, rapport de mesure SC (méthode, temps, parité), branche `refonte/mesures`, captures comparées à la maquette 9 |
| 17 | branches `couloirs/lot-N-…`, rapport du lot 0, migration testée, captures comparées à la maquette 10 |
| 18 | `systeme-de-design-scmixer.md` et design system mis à jour après la refonte |


---

# Partie 1 · Restructuration, lots 0 à 6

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

## Complément à la restructuration : graphe audio (lot 7)

Consigne pour l'agent de code qui exécute `restructuration-gui-agent.md`. **Elle ne modifie pas les lots 0 à 6 en cours** : ce lot s'ajoute à la suite. Commence-le seulement quand les lots 1 et 2 sont relus et fusionnés, et quand le code du graphe audio (lot 2 VST3) est sur la branche de travail.

Sources : `main@57c4af2`, archive `d90ef42:docs/audits/SCMixer-GUI-navigation-VST3-2026-12-03.zip` (commit local `641f619`, code dans `code-lot2/` et `premier-dossier/sources/` ; captures `graphe-disposition.png` et `graphe-deplacement.png` : prototype de déplacement, à remplacer par `deplacement-blocs-agent.md`). Les règles, interdits et commandes de `restructuration-gui-agent.md` s'appliquent sans changement : **aucune modification du traitement du son**, pas de push, une branche par lot, rendu identique.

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
4. **Lecture** : volume « −3.2 dB » `fontMono` 15, éditable comme le `Knob` (Entrée valide, Échap annule, hors bornes en `stateDangerText`), conversion via `display.kind: "db"` ; à droite « pic −8,4 » `fontMono` 12 `textSecondary`, `stateDangerText` au-dessus de −1 dB, « — » sous −60.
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
4. **Captures** — Vérifie la galerie `docs/captures.md` et mets à jour les images concernées dans `docs/images/` en indiquant la version photographiée.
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

# Partie 7 · Vue Graphe audio (ensembles, sélection, inspecteur)

## Vue Traitements › Graphe audio · instructions de mise en œuvre

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12) **sur cette vue uniquement**. Les lots de restructuration sont faits : thème en rôles généré depuis `desktop/design/tokens.json`, couche de ressources, `SignalTopology` (topologie exécutée, identités stables, révision, indices facultatifs), `detailLevel`, tokens `node*`. Cette consigne remplace, pour cette vue, `rendu-graphe-audio-agent.md` et l'étape G de `refonte-graphique-agent.md`.

Références visuelles, fournies à côté de cette consigne (PNG pour voir, HTML autonome à ouvrir dans un navigateur, tokens Ardoise intégrés) :

| Fichier | Contenu |
|---|---|
| `maquette-4bis-graphe-niveau-groupes.png` / `.html` | niveau *Groupes*, rails emboîtés, aucun croisement |
| `maquette-4ter-graphe-niveau-noeuds.png` / `.html` | niveau *Nœuds*, groupes et bus en ensembles, sélection par zones translucides, inspecteur |
| `graphbadge-v2-planche.png` / `.html` | jeu de pastilles, en couleur et en niveaux de gris |

Les mêmes maquettes sont dans le design system SCMixer (groupe *Propositions*). Elles montrent une topologie parmi d'autres : reprends leurs règles, pas leurs nombres ni leurs noms. Point de départ : les captures du 3 décembre 2026 (21 h 42) et le code du lot 2 VST3.

### Ce que tu ne fais pas

- **Aucune modification du traitement du son** : rien dans `engine/sc/`, aucun changement de bus, d'ordre d'exécution ou de routage depuis ta propre initiative.
- **Aucune adhérence au code de SCMixer.** La structure est imposée par SuperCollider (serveur, groupes, nœuds, bus). Le QML et le JavaScript de la vue ne contiennent aucun nom d'étape, de sortie (`"master"`, `"cue"`), de SynthDef (`mx_…`), aucune liste de types figée, aucun nombre fixe de groupes, de nœuds, de bus, de colonnes ou de rails, aucune dimension en dur.
- Pas de push. Branche `vue/graphe-audio`, commits en français à l'impératif.

### 1 · Modèle affiché

Tout vient de `SignalTopology` :

| Élément SC | Donnée | Notes |
|---|---|---|
| Serveur | racine de l'arbre | niveau 0 de la sélection |
| Groupe | identité stable, parent, enfants ordonnés, libellé | imbrication quelconque |
| Nœud | identité stable, groupe, rang, SynthDef, bus lus et écrits (premier canal, largeur), libellé | |
| Bus | premier canal, largeur, écrivains, lecteurs | **un bus peut apparaître à tout moment** (par exemple créé pour un insert) : il se dessine comme les autres |
| Indices facultatifs | `kind`, `alignKey` / `alignLabel`, `instrumented`, `settingsLink`, `sheets` | le rendu reste juste sans eux |

**Type d'un nœud** (`hints.kind`), avec repli générique si absent ou inconnu :

| Type | Rôle dans SC | Pastille |
|---|---|---|
| `input` · entrée | nœud qui lit une entrée du serveur | **cercle**, flèche qui entre dans une barre, couleurs `nodeSource*` |
| `synth` · traitement | nœud qui lit et réécrit un bus | **carré arrondi**, onde, `nodeSynth*` (repli par défaut) |
| `selector` · sélecteur | nœud qui choisit entre deux bus (interrupteur direct / effet) | **losange**, aiguillage deux entrées → une sortie, `nodeMerge*` |
| `vst` · plugin | nœud hébergeant un plugin | **hexagone**, prise, `nodeVst*` |
| `output` · sortie son | nœud qui écrit une sortie du serveur | **cercle**, haut-parleur, `nodeOutput*` |
| bus | — | **gélule**, deux traits, `nodeBus*` |
| groupe | — | **cadre en pointillé**, coins, `nodeGroup*` |

Entrée et sortie partagent le cercle : elles se distinguent par le glyphe (flèche entrante contre haut-parleur) et par leur position (début contre fin de rail). Les cinq autres formes sont toutes différentes.

### 2 · Pastilles (`GraphBadge`)

- Table `kind` → { forme, glyphe, famille de tokens } déclarée **en données** (un fichier JSON ou un objet unique), jamais en branches de code. Ajouter un type = ajouter une entrée et trois tokens.
- Formes et glyphes en `Shape` avec `preferredRendererType: Shape.CurveRenderer` ; glyphe dessiné dans une boîte de 24 unités, mis à l'échelle `size / 24` ; pastille toujours carrée (`width === height`), même dans un layout.
- Tailles : 28 px (inspecteur), 16 px (nœud), 12 à 14 px (groupe, bus, légende). Jamais en dessous de 12 px.
- **Vérification obligatoire** : capture de la planche des pastilles en couleur **et en niveaux de gris** à 28, 20 et 16 px ; chaque type doit se reconnaître sans la couleur.

### 3 · Ensembles : groupes et bus

**Groupes.** Chaque groupe est un **cadre emboîté** : contour 1 px `line`, rayon `radiusLg` (le groupe de premier niveau du serveur en pointillé), **aucun remplissage hors sélection**, étiquette à l'intérieur en haut à gauche (pastille groupe 12 px + « Groupe #id · libellé » en `fontCaption` `textSecondary`). Marge intérieure `graphFramePadding`. Un groupe replié devient une ligne : `▸`, étiquette, pastille du bus, une petite pastille par nœud (état publié), « n nœuds, replié ». Un groupe vide reste visible avec « vide ».

**Bus.** Chaque bus est identifiable comme un ensemble :
- **rail horizontal** quand il traverse des nœuds successifs d'un même groupe, avec sa pastille et son libellé (« 274–281 · 8 can. ») à côté de l'étiquette du groupe ;
- **couloir** (`busLane`, translucide, sous les rails) le long du rail quand le bus est sélectionné ou survolé ;
- **rail vertical** pour un bus à plusieurs écrivains ou reliant plusieurs groupes, pastille et libellé en tête, envois orthogonaux avec un point par connexion ;
- **bus privé relu plus loin** (cas de l'insert) : **dérivation** sous le rail, couloir du bus créé visible en permanence, pastille du bus avec sa plage, mention « bus créé » si le moteur la publie ; retour en pointillé `nodeBusLine` vers le sélecteur ;
- lecteurs des rails verticaux placés en **L emboîtés** : plus un rail est à droite, plus son lecteur est haut ; aucun retour ne coupe un rail.

### 4 · Sélection : des zones translucides qui disent où l'on est dans SC

La sélection montre **tous les niveaux** qui contiennent l'élément choisi, du serveur jusqu'à lui, par des **zones translucides emboîtées**, plus soutenues à chaque niveau :

| Niveau | Token | Valeur proposée |
|---|---|---|
| groupe du serveur | `selectionZone1` | `rgba(153,195,203,.05)` |
| groupe intermédiaire | `selectionZone2` | `rgba(153,195,203,.08)` |
| groupe qui contient l'élément | `selectionZone3` | `rgba(153,195,203,.13)` + contour 1,5 px `accent` |
| élément sélectionné (nœud) | `selectionZone4` | `rgba(153,195,203,.24)` + contour 1,5 px `accent` |
| bus sélectionné | `busLane` | `rgba(246,221,166,.10)` le long de tout son trajet, rails en `accent` 3 px |

Au-delà de quatre niveaux d'imbrication, les niveaux supérieurs restent à `selectionZone1`. Les valeurs sont dans `tokens.json`, pas dans le QML.

- Les zones se dessinent **sous** les cadres, les rails et les nœuds : elles teintent le fond, elles ne recouvrent rien.
- **Fil d'Ariane** sous l'en-tête : « Serveur SC › Groupe #1 › Groupe #1006 › Groupe #1049 · mixxx › Nœud #1052 · Égaliseur », chaque segment teinté avec la même zone que sur la carte ; cliquer un segment sélectionne ce niveau.
- Sélectionner un groupe : zones jusqu'à ce groupe. Sélectionner un bus : couloir et rails en `accent`, écrivains et lecteurs entourés d'un contour `accent`.
- La sélection survit à un redémarrage du moteur (identité stable). Elle n'envoie **aucune** requête.

### 5 · Couches, de bas en haut

| z | Contenu | Remplissage |
|---|---|---|
| 0 | fond de la carte `surfaceDeep` | opaque |
| 1 | zones de sélection, couloirs de bus | **translucide**, sous tout le reste |
| 2 | cadres de groupe | contour seul |
| 3 | rails et liaisons (une seule `Shape`, `CurveRenderer`) | — |
| 4 | rails et liaisons sélectionnés | — |
| 5 | nœuds | opaques (`surfacePanel`) |
| 6 | pastilles, points de connexion (anneau 2 px `surfaceDeep`) | opaques |
| 7 | focus clavier, indicateurs de geste, infobulles | — |

Aucun élément ne change de couche selon son état. Traits de 2 et 3 px, antialiasés ; traits orthogonaux calés sur la grille de pixels. Plus de `scale` sur la feuille : le zoom recalcule les coordonnées.

### 6 · Niveaux de détail

| Niveau | Contenu |
|---|---|
| *Groupes* | une carte par groupe de premier niveau, une pastille par nœud, rails verticaux des bus partagés (maquette 4 bis) |
| *Nœuds* | cadres emboîtés, nœuds avec pastille et libellé court (élidé, infobulle), rails, dérivations (maquette 4 ter) |
| *Détail* | en plus : SynthDef, numéro de nœud, plages de bus lues et écrites, en `fontMono` 11 |

Les groupes peuvent être repliés individuellement à tout niveau. **Aucun texte sous 11 px**, à aucun niveau ; si la carte déborde, elle défile.

### 7 · Inspecteur (280 px)

Construit depuis le modèle, selon l'élément sélectionné :

- **En-tête** : pastille 28 px, libellé `fontTitle`, « nœud #id · SynthDef · type » en `fontCaption`.
- **Position dans SuperCollider** : chemin de groupes et rang (« rang 2 sur 7 dans son groupe »), dans un encadré teinté `selectionZone3`.
- **Bus** : lus et écrits, en `fontMono`. Pour un bus : *Écrit par · ordre d'exécution* (liste numérotée), *Lu par*. Pour un groupe : enfants dans l'ordre, nombre de nœuds.
- **Détail du traitement · outils SC** (nœud uniquement) : onglets *Graphe UGen*, *Contrôles*, *Valeurs*. **Pas encore implémenté côté moteur** : affiche l'état « Pas encore disponible » avec la liste des sources prévues, sans données inventées. Contrat à attendre du moteur (à valider par l'utilisateur) :
  - *Contrôles* : noms, valeurs par défaut, plages, depuis `SynthDescLib` / `SynthDesc` ;
  - *Graphe UGen* : UGens, entrées et sorties, depuis la SynthDef (équivalent de `SynthDef.dumpUGens`, ou la route `GET /api/synthdefs/{name}/graph` déjà prévue) ;
  - *Valeurs* : valeurs courantes du nœud, depuis `/n_query` ou `Node.trace` (`/n_trace`).
  Prévois les trois états : *indisponible* (route absente), *chargement*, *erreur avec raison* ; le rendu du graphe UGen réutilise `GraphBadge` et les mêmes règles de couches.
- **Aller à** : uniquement les liens publiés (`settingsLink`, `sheets`, position dans l'arbre).
- Liens orphelins de la topologie : « Liaisons non rapprochées » en `stateWarn`.

### 8 · En-tête, tiroir, légende, états

- En-tête sur une ligne : `Réglages | Graphe audio`, `Groupes · Nœuds · Détail`, `Toggle` « Circuits actifs », « Relevé hh:mm:ss · n groupes · n bus », Actualiser. Supprime « Retour », « Vue d'ensemble », « − », « + », la case noire et les titres « Arbre SuperCollider » / « Cheminement du signal ».
- Arbre SC en tiroir de 34 px à gauche, synchronisé avec la sélection (même fil d'Ariane, mêmes zones).
- **Légende générée** à partir des types, styles et zones présents à l'écran.
- Activité (si « Circuits actifs ») : son détecté = trait 3 px `stateOk`, silence mesuré = 2 px `controlBorder`, non mesuré = pointillé. Points mesurés lus dans `instrumented`.
- États de la vue : moteur arrêté, déconnecté, relevé ancien (`status`) dits en toutes lettres à la place de l'horodatage ; la carte reste affichée en grisé avec l'heure du dernier relevé.
- Colonne étroite (355 px) : liste ordonnée par bus avec le fil d'Ariane en tête ; inspecteur sous la liste.

### 9 · Déplacement des blocs

Déplacer un bloc **modifie le traitement SuperCollider**. Ce geste suit `deplacement-blocs-agent.md` et reste **désactivé par un drapeau** tant que le côté moteur n'est pas spécifié. Dans cette vue : aucune position manuelle, pas de « Réorganiser », la carte projette toujours la topologie confirmée ; la couche 7 est réservée aux indicateurs du geste.

### 10 · Tokens à ajouter

Dans `desktop/design/tokens.json`, puis `node desktop/tools/gen-theme.mjs` : `selectionZone1` à `selectionZone4`, `busLane`, `graphNodeWidth` (66), `graphNodeHeight` (34), `graphRowGap`, `graphRailGap` (60), `graphFramePadding` (12), `graphBadgeSize` (16), `graphBadgeSizeSmall` (12), `graphBadgeSizeLarge` (28). Valeurs entre parenthèses : celles de la maquette, à ajuster.

### 11 · Tests

Fixtures de topologie en JSON, sans scsynth :

- **Variété** : 1, 4 et 20 groupes ; groupes imbriqués sur 5 niveaux ; 1, 2 et 3 bus partagés ; un insert qui **crée un bus** en cours de session (nouvelle révision) ; deux inserts sur un groupe ; un sélecteur ; un cycle ; un groupe vide ; un bus sans lecteur.
- **Sans indices** et **indices inconnus** : rendu juste, pastille générique.
- **Pastilles** : planche en couleur et en niveaux de gris ; carrées ; échelle `size / 24`.
- **Zones** : pour une sélection à chaque niveau (serveur, groupe, nœud, bus), les zones attendues sont présentes, sous les nœuds et les rails ; le fil d'Ariane correspond.
- **Couches** : aucune pastille ni nœud traversé par un trait ; aucun cadre rempli hors sélection.
- **Croisements** : aucun retour de rail vertical ne coupe un autre rail.
- **Texte** : rien sous 11 px à aucun niveau de détail.
- **Inspecteur** : états *indisponible*, *chargement*, *erreur* de la section « outils SC » ; aucune donnée inventée.
- **Zéro mutation** : sélection, repli, niveau de détail, défilement, zoom.
- **Généricité** : recherche dans `desktop/qml/panels/Graph*` et `Signal*` sans `"master"`, `"cue"`, `mx_`, nom d'étape, type codé en branche, chemin `/api/` ni dimension en dur.

### Sortie

Captures à 1280 × 800, 1920 × 1080 et 355 px, comparées aux maquettes 4 bis et 4 ter ; planche des pastilles en couleur et en niveaux de gris ; tests au vert ; note dans `desktop/docs/restructuration.md` (section graphe audio).

### Décisions à demander à l'utilisateur

- Arbre SC ouvert ou fermé par défaut.
- Valeurs des zones translucides après essai sur écran réel.
- Contrat des trois onglets « outils SC » de l'inspecteur (côté moteur).
- Déplacement des blocs : voir `deplacement-blocs-agent.md`.

---

# Partie 8 · Panneau Effets VST3

## Espace Effets VST3 · instructions de refonte

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12) **sur l'espace « Effets VST3 » uniquement** : panneaux *Catalogue des effets* et *Inserts par source*. Les lots de restructuration sont faits (thème en rôles généré depuis `desktop/design/tokens.json`, style Qt Quick Controls « SCMixer », couche de ressources, actions globales).

Références visuelles fournies avec cette consigne : `maquette-5-effets-vst3.png` et `maquette-5-effets-vst3.html` (HTML autonome, tokens Ardoise intégrés). Point de départ : la capture du 4 décembre 2026 (00 h 12). La maquette montre des données d'exemple : reprends ses règles, pas ses noms d'effets ni ses nombres.

### Ce que tu ne fais pas

- **Aucune modification du traitement du son** ni de l'hôte VST3 : pas de changement de règles d'insertion, de position dans la chaîne, de confinement des processus ou d'analyse des dossiers.
- **Aucune donnée inventée.** Dossiers, effets, états, raisons d'incident, position d'insertion (« avant Mix ») viennent du moteur. Aucun nom d'éditeur, d'effet ou de dossier dans le QML. Une action que l'API ne propose pas n'apparaît pas.
- Pas de push. Branche `vue/effets-vst3`, commits en français à l'impératif.

### 1 · Ce qui rend le panneau illisible aujourd'hui

| Constat (capture du 4 décembre) | Correction |
|---|---|
| Aucune marge : textes et listes collés au bord gauche du panneau | marges de panneau `space-5`, colonnes alignées |
| Chaque effet occupe deux lignes de poids voisin ; le chemin complet en couleur d'accent attire plus l'œil que le nom | une ligne par effet : nom en `fontNormal` `textPrimary`, chemin abrégé en `fontMono` 11,5 `textSecondary` dans sa colonne, chemin complet en infobulle |
| Deux boutons « Choisir » et « Exclure » répétés sur chaque ligne (plus de 280 boutons pour 142 effets), mal alignés avec leur ligne | actions affichées seulement sur la ligne survolée ou sélectionnée : une action principale « Insérer dans *source* » et un menu « ⋯ » (Exclure…, ouvrir le dossier si le moteur le permet) |
| « Choisir » ne dit pas ce qu'il fait ; il faut ensuite aller à droite et cliquer « Insérer » | sélectionner une ligne la choisit ; l'action dit sa cible (« Insérer dans vlc ») ; le panneau de droite reprend le choix dans « Ajouter un insert » |
| Aucune séparation entre lignes, aucun regroupement : 142 entrées en vrac | filets `line` entre lignes de 40 px ; regroupement par dossier (premier niveau sous la racine analysée), repliable, avec le nombre d'effets |
| Onglets « Effets / Dossiers / Liste noire / Incidents » dessinés comme des boutons isolés | sélecteur segmenté avec le nombre d'éléments de chaque vue ; le compteur des incidents en `stateWarn` quand il n'est pas nul |
| Champ de recherche en bloc noir sans icône | champ du style « SCMixer » : icône loupe, contour `controlBorder`, pleine largeur, filtre immédiat sur nom, dossier et chemin |
| Listes déroulantes du style Basic (flèches doubles) | `ComboBox` du style « SCMixer », chevron unique, sous-titre (largeur de la source, identifiant) |
| Panneau de droite : « Inserts VST3 ☐ », « Retour vers Mix ☐ », « Avant Mix · effet de cette session moteur » : libellés techniques, icônes de fiche sans légende, aucune vue des inserts existants ni de leur état | sections nommées : position dans la chaîne, liste des inserts avec état, ajout, avertissement « temporaire » ; l'accès à la fiche DSP devient un lien nommé |
| Grand vide sous les contrôles de droite | la liste des inserts et la zone d'ajout occupent la hauteur ; l'avertissement se place en pied |

### 2 · Panneau « Catalogue des effets »

**En-tête** : titre `fontPanelTitle`, puis « *n* effets · analysé le *date* à *heure* » en `fontSmall` `textSecondary` (valeurs publiées), bouton secondaire « Analyser les dossiers » à droite (pendant l'analyse : « Analyse en cours… », désactivé, avec progression si le moteur la publie).

**Barre d'outils**, deux lignes :
1. sélecteur segmenté `Effets n · Dossiers n · Liste noire n · Incidents n` ; à droite, `Toggle` « Regrouper par dossier » ;
2. champ de recherche pleine largeur.

**Liste « Effets »** — tableau à quatre colonnes, en-têtes en `fontCaption` capitales espacées :

| Colonne | Contenu |
|---|---|
| Effet | pastille `GraphBadge` *vst* 16 px, nom (élidé, infobulle) |
| Emplacement | chemin relatif à la racine analysée, abrégé au début (« …\Plugin Alliance\bx_boom.vst3 »), `fontMono` 11,5 `textSecondary` ; chemin complet en infobulle |
| État | voyant 8 px et libellé publié (« Prêt », « Incident à l'analyse »…) ; état inconnu : libellé brut, voyant neutre |
| Actions | visibles au survol et sur la ligne sélectionnée : « Insérer dans *source* » (bouton principal, `accent` plein, texte `onAccent`) et « ⋯ » |

- **En-têtes de groupe** (si regroupement actif) : fond `surfaceBase`, `▾` / `▸`, nom du dossier en `fontSmall` semi-gras `textTitle`, « · *n* » en `textSecondary` ; les effets à la racine sous « Racine du dossier VST3 ». Le regroupement se déduit des chemins publiés, jamais d'une liste d'éditeurs.
- **Sélection** : ligne teintée `selectionZone3` avec un liseré de 3 px `accent` à gauche ; elle alimente « Ajouter un insert » à droite.
- **« Insérer dans *source* »** désactivé, avec la raison en infobulle, si : moteur arrêté, hôte VST3 indisponible, source non stéréo, insertion en cours, état de l'effet différent de « prêt ».
- **Exclure** (menu « ⋯ ») : confirmation qui dit la conséquence (« bx_boom passera dans la liste noire et ne sera plus proposé ») ; l'effet quitte la liste et apparaît dans *Liste noire*.
- **Pied** : rappel de la sélection et des raccourcis.
- Liste virtualisée (`ListView`) : 142 effets ou 2 000, même fluidité.

**Autres vues** (même tableau, colonnes adaptées, uniquement les données et actions que publie le moteur) :
- *Dossiers* : racines analysées, nombre d'effets trouvés, date d'analyse ;
- *Liste noire* : effets exclus, date, action « Réintégrer » si l'API la propose ;
- *Incidents* : effet, étape (analyse, chargement), raison en `stateDangerText`, date ; action « Exclure » ; « Réessayer » seulement si l'API la propose.

**États vides** : aucun dossier analysé → « Aucun effet analysé » + « Analyser les dossiers » ; recherche sans résultat → « Aucun effet ne correspond à « *texte* » ».

### 3 · Panneau « Inserts par source »

1. **Source** : `ComboBox` « vlc · stéréo · src-1 ». Une source non stéréo reste listée mais désactivée, avec « L'insertion VST3 requiert une source stéréo ».
2. **Position dans la chaîne** (encadré `surfaceBase`, `radiusXl`) : « … *étage précédent* → **Inserts VST3 · n** → *étage suivant* », libellés et position lus dans le contrat (aujourd'hui `beforeStage: mix`) ; dessous, « Placés avant Mix, dans l'ordre ci-dessous » et le lien **Fiche DSP du retour vers Mix** (remplace l'icône sans légende).
3. **Inserts existants**, une carte par instance, dans l'ordre :
   - pastille *vst* 18 px, numéro d'ordre, nom en `fontNormal` semi-gras, « instance *8 premiers caractères* » en `fontMono` 11 ;
   - **état** à droite, voyant + libellé, d'après la table ci-dessous ;
   - raison et confirmation du chemin direct sur une ligne dessous, en `stateDangerText` pour une panne ;
   - actions « Éjecter » et « Retirer… » (`ConfirmButton`), désactivées selon l'état et pendant une demande ;
   - carte en panne : fond `dangerBg`, contour `stateDanger`.

   | État publié | Libellé | Voyant |
   |---|---|---|
   | `opening` | Ouverture… | `stateWarn` |
   | `active` | Actif | `stateOk` |
   | `unresponsive` | Chaîne sans réponse | `stateWarn` |
   | `failed` | En panne | `stateDanger` |
   | `missing` | Introuvable | `stateDanger` |
   | `ejected` | Éjecté | `textSecondary` |
   | autre | libellé brut | neutre |

   La table est une **donnée** (fichier ou objet unique), pas une suite de conditions.
4. **Ajouter un insert** (cadre pointillé `controlBorder`) : l'effet sélectionné dans le catalogue (pastille, nom, chemin abrégé) et le bouton principal « Insérer avant Mix » (libellé construit depuis la position publiée). Sans sélection : « Choisissez un effet dans le catalogue, ou glissez-le ici ». Glisser une ligne du catalogue sur cette zone équivaut à la sélectionner. « Parcourir… » (sélecteur de fichier) reste disponible en lien secondaire pour un effet hors catalogue, si le moteur l'accepte.
5. **Messages** : moteur arrêté (« Démarrer le moteur pour insérer un effet »), hôte indisponible, erreur d'une demande (raison du moteur) : sous l'en-tête, en `stateWarn` ou `stateDangerText`.
6. **Avertissement** en pied, fond `cautionBg` : « **Inserts temporaires.** Ni la session ni les presets ne les mémorisent : ils ne valent que pour cette session du moteur. »

**État confirmé** : après « Insérer », la carte apparaît en « Ouverture… » seulement quand le moteur l'a créée ; « Éjecter » et « Retirer » attendent la réponse avant de changer l'affichage.

### 4 · Règles générales

- Toutes les valeurs (couleurs, tailles, espacements, hauteurs de ligne 40 px, d'en-tête de groupe 30 px, largeur du panneau de droite 420 px) passent par les tokens ; ajoute ce qui manque à `tokens.json` (`listRowHeight`, `listGroupHeight`, `sidePanelWidth`).
- Contrastes : texte ≥ 4,5:1, contours ≥ 3:1 ; aucun texte d'information en couleur d'accent.
- Clavier : flèches dans la liste, Entrée = « Insérer dans *source* », Suppr = Exclure (avec confirmation), `Ctrl+F` = recherche, Tab entre les deux panneaux.
- Colonne étroite (355 px) : la colonne *Emplacement* disparaît (infobulle seulement), les actions passent dans « ⋯ » ; le panneau de droite s'empile sous le catalogue.
- Panneaux détachables comme les autres ; la sélection du catalogue suit dans la fenêtre détachée.

### 5 · Tests

- Planche de captures à 1280 × 800, 1423 × 881 (taille de la capture d'origine) et 355 px, comparée à la maquette.
- Aucune action répétée sur des lignes non survolées ni sélectionnées.
- Regroupement : déduit des chemins d'une fixture contenant des dossiers jamais vus ; effets à la racine regroupés à part.
- Recherche : filtre sur nom, dossier et chemin ; état vide.
- « Insérer dans *source* » : désactivé avec raison pour source mono, moteur arrêté, hôte indisponible, effet non prêt.
- États des inserts : les six états publiés et un état inconnu ; carte en panne mise en évidence.
- Exclure : confirmation, passage dans *Liste noire*.
- Aucune donnée ni action inventée : chaque bouton correspond à une opération de l'API.
- `tst_notheme` et `tst_contrast` au vert.

### Sortie

Captures avant / après à la taille de la capture du 4 décembre, tests au vert, note dans `desktop/docs/restructuration.md` (section Effets VST3).

### Évolution décidée le 5 décembre 2026

Avec la vue Couloirs (`couloirs-agent.md`, lot 4), les inserts VST3 seront **enregistrés dans la session** et utilisables **sur toute largeur de canaux**. Jusqu'à ce lot, les règles ci-dessus (temporaires, stéréo) restent en vigueur ; quand il est livré, le bandeau « Inserts temporaires » disparaît et les états de rechargement (`missing`) s'appliquent.

---

# Partie 9 · Sources par paires stéréo

## Sources définies par paires d'entrées nommées · instructions

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12, moteur Node + SuperCollider). Les lots de restructuration sont faits (thème en rôles, style « SCMixer », couche de ressources). Référence visuelle fournie avec cette consigne : `maquette-6-source-paires.png` et `maquette-6-source-paires.html` (HTML autonome). Point de départ : le dialogue « Modifier src-10 » (capture du 4 décembre 2026, 00 h 29) et `desktop/qml/panels/SourceDialog.qml`.

### Le besoin

Aujourd'hui une source est un bloc **contigu** d'entrées : `firstChannel` + `width` (« premier canal 9, largeur 2 » = entrées 9 et 10). L'utilisateur veut désigner **explicitement des paires stéréo**, en ajouter autant qu'il veut (9–10, 11–12, 13–14…, contiguës ou non) et **nommer chaque paire** (« Master », « Batterie », « Basse »).

**Décision de l'utilisateur** : une source à plusieurs paires reste **une seule tranche et une seule chaîne de traitement** sur l'ensemble de ses canaux. Les noms de paires servent à repérer les entrées (dialogue, vumètres, routage, graphe audio) ; ils ne créent ni tranche ni traitement séparé.

### Ce que tu ne fais pas

- Pas de tranche ni de chaîne par paire.
- Pas de changement des traitements eux-mêmes : la source garde sa chaîne, qui reçoit simplement ses canaux dans l'ordre des paires.
- Rien au-delà de ce qui est listé ; les décisions marquées « à confirmer » ne se tranchent pas sans l'utilisateur.
- Pas de push. Branche `feat/sources-paires`, commits en français à l'impératif.

### 1 · Contrat (moteur, à faire valider avant le code)

Une source porte une liste ordonnée d'entrées :

```json
{
  "id": "src-10",
  "name": "renoise910",
  "inputs": [
    { "id": "src-10.in1", "first": 9,  "width": 2, "name": "Master" },
    { "id": "src-10.in2", "first": 11, "width": 2, "name": "Batterie" },
    { "id": "src-10.in3", "first": 13, "width": 2 }
  ]
}
```

- `inputs` : 1 entrée au moins ; `width` vaut 2 (paire stéréo) ; `name` facultatif, 1 à 40 caractères. L'ordre de la liste est l'ordre des canaux dans la chaîne (canaux 1–2 de la source = première paire, etc.).
- **Identifiant interne `id`** : c'est lui, et lui seul, qui garantit l'absence de doublon. Attribué par le moteur à la création de la paire (« *identifiant de la source*.in*n* », *n* croissant, jamais réutilisé dans la source), **unique dans toute la session**, **stable** : il ne change ni quand la paire change de canaux, ni quand elle est renommée ou réordonnée, ni au rechargement de la session. Toute référence à une paire (vumètres, graphe audio, routage, publication TimoxVasio, sélection dans l'interface) passe par cet identifiant, jamais par le nom ni par les canaux. Le client ne le fabrique pas : une paire ajoutée dans le dialogue est envoyée sans `id` et le reçoit dans la réponse.
- `width` de la source = somme des `width` de ses entrées, en lecture seule. `firstChannel` disparaît (ou reste en lecture seule le temps de la migration, voir § 4).
- Création, modification : `POST /api/sources` et `PATCH /api/sources/{id}` acceptent `inputs` ; mettre à jour `SourceCreate`, `SourcePatch`, `Source` dans `engine/openapi.yaml` et les schémas Zod.
- **Partage d'entrées entre sources : permis, mais à éviter.** Décision de l'utilisateur : deux sources peuvent lire la même paire, mais on l'évite pour mieux s'y retrouver. Le contrôle existant (`CHANNEL_OVERLAP` dans `session-model.js`, qui refuse aujourd'hui) devient un **avertissement** : la création ou la modification réussit, et la réponse porte la liste des paires partagées avec la source concernée (`warnings: [{ code: "INPUT_SHARED", input: "13–14", with: "src-7", text }]`). Dans une **même** source, une paire en double reste refusée (erreur de saisie).
- **Entrées disponibles** : le moteur publie le nombre d'entrées du périphérique (`inputChannelCount`, aujourd'hui celles de TimoxVasio) et la règle d'alignement des paires (`pairAlignment` : `"odd"` = 1–2, 3–4… ; `"any"` = n'importe quel premier canal). Le QML n'en code aucune.
- **Recâblage** : modifier `inputs` suit la règle déjà documentée pour `firstChannel` / `width` (fondu enchaîné de l'ancienne chaîne vers la nouvelle, vumètre de l'ancienne coupé pendant le chevauchement).

### 1 bis · Nommage par défaut

Une paire ou une source sans nom saisi reçoit un **nom par défaut**, calculé par le moteur et publié avec la source (`displayName`), pour que l'interface, les vumètres, le graphe audio et TimoxVasio affichent tous le même nom. Le QML n'en calcule aucun.

| Élément | Nom par défaut | Exemple |
|---|---|---|
| Paire, source à une seule paire | le nom de la source | « renoise910 » |
| Paire, source à plusieurs paires | « Entrées *premier*–*dernier* » | « Entrées 13–14 » |
| Nouvelle source | nom de l'application que TimoxVasio relie déjà à la première paire, **si** le moteur le lit dans l'état TimoxVasio (`configuredRoutes`) ; sinon « Source *n* » (*n* = premier numéro libre) | « Renoise », « Source 4 » |
| Entrée publiée à TimoxVasio | « *nom de la source* · *nom de la paire* » ; pour une source à une paire, le nom de la source seul | « renoise910 · Entrées 13–14 » |

Règles :

- le nom par défaut **n'est pas enregistré** : `name` reste absent dans la session ; il suit donc les changements (source renommée, paire déplacée vers 15–16) sans rien laisser de périmé ;
- dès que l'utilisateur saisit un nom, celui-ci remplace le défaut et est enregistré ; vider le champ revient au défaut ;
- les **noms ne servent qu'à l'affichage** et peuvent se répéter : l'unicité repose sur l'identifiant interne. Mais **un nom répété doit toujours être signalé**, qu'il soit dans la même source ou dans deux sources différentes : deux paires « Batterie », l'une sur renoise910 et l'autre sur mixxx, ne doivent jamais pouvoir être confondues. Le moteur publie pour chaque entrée la liste des autres paires qui portent le même nom affiché (`sameNameAs: [<id>…]`) ; l'interface s'en sert, sans recalculer :
  - **dans le dialogue**, sous le champ du nom : « Aussi utilisé par mixxx · 19–20 » (voyant `stateWarn`), sans bloquer l'enregistrement ;
  - **hors du contexte de la source** (routage, graphe audio, listes de vumètres, journal, TimoxVasio), une paire est **toujours** nommée avec sa source : « renoise910 · Batterie », jamais « Batterie » seul ; dans la tranche de la source elle-même, le nom court suffit ;
  - quand deux paires de même nom apparaissent côte à côte (routage, inspecteur du graphe), elles portent en plus un voyant `stateWarn` « nom en double » avec, en infobulle, leurs identifiants internes et leurs canaux ;
- contrat : chaque entrée de `inputs` porte `id` (interne, stable, unique), `name` (facultatif, saisi) et `displayName` (toujours présent, en lecture seule) ; la source porte de même `id`, `name` et `displayName`.

### 2 · SuperCollider et session (moteur)

- La SynthDef d'entrée lit les canaux **dans l'ordre des paires**, contigus ou non, et les présente à la chaîne comme une source de `width` canaux ; les SynthDefs de traitement ne changent pas.
- Les sessions et presets enregistrent `inputs`. Les tests sclang et `npm test` couvrent : une paire, trois paires contiguës, deux paires non contiguës, ordre inversé (13–14 puis 9–10), recâblage avec fondu.
- Les inserts VST3 restent réservés aux sources de deux canaux (une seule paire) : une source à plusieurs paires affiche la raison existante.

### 2 bis · Présenter les paires à TimoxVasio (requête existante)

Les paires doivent apparaître **nommées dans TimoxVasio**, pour qu'on y relie chaque sortie d'application à la bonne paire. Cela passe par la requête déjà utilisée par le moteur : la commande `client.routing.publish` sur le WebSocket de l'API TimoxVasio (`/api/v1/ws`), envoyée par `publishInputs` dans `engine/src/runtime/timoxvasio-client.js`. **Aucune évolution de l'API TimoxVasio n'est nécessaire** ; seul le contenu envoyé par SCMixer change.

Contrat TimoxVasio (dépôt `timox/TimoxVasio`, `api/schemas/api-v1.json`, définition `clientRoutingReport` ; `docs/API.md`, « Publication du routage interne d'un client ») :

- `sources` : 64 entrées au plus ; chacune `{ id (1–128), name (1–128), inputChannels (1 à 256 canaux uniques, numérotés à partir de 1), gain (0–16), mute }`, aucune autre clé ;
- identifiants uniques (une source, une sortie ou une route en double est refusée avec `INVALID_CLIENT_ROUTING`) ; **deux entrées peuvent lister les mêmes canaux** : une paire partagée passe ;
- `revision` augmente à chaque instantané complet ; la publication n'est acceptée que si le processus scsynth désigné est connecté à TimoxVasio.

Ce que `publishInputs` doit envoyer :

1. **Une entrée par paire et par source**, au lieu de l'entrée unique `scmixer-inputs` :
   ```json
   { "id": "src-10.in1", "name": "renoise910 · Master", "inputChannels": [9, 10], "gain": 1, "mute": false }
   ```
   - `id` : l'**identifiant interne** de la paire (« src-10.in3 ») ; il reste le même quand la paire change de canaux ou de nom, ce qui évite à TimoxVasio de voir disparaître une entrée et en apparaître une autre ;
   - `name` : le `displayName` de l'entrée publiée défini au § 1 bis (« renoise910 · Master », « renoise910 · Entrées 13–14 », ou le nom de la source seul pour une source à une paire) ; tronqué à 128 caractères ;
   - une paire partagée par deux sources donne deux entrées (une par source, chacune avec son identifiant interne), avec les mêmes canaux ; le `name` publié contient toujours le nom de la source (« renoise910 · Batterie », « mixxx · Batterie »), donc deux paires homonymes restent distinguables dans TimoxVasio, qui ne contrôle que les identifiants.
2. **`outputs`** : inchangé (Master et Cue).
3. **`routes`** : aujourd'hui vide ; à laisser vide sauf décision contraire (le contrat permet de relier chaque entrée à Master et Cue avec un gain).
4. **Limite** : au-delà de 64 entrées, refuser l'enregistrement de la source côté SCMixer avec un message clair (« TimoxVasio accepte 64 paires au plus pour SCMixer »), plutôt que de laisser échouer la publication.
5. **Republier à chaque changement de paires ou de noms**, pas seulement quand le nombre de canaux change : la condition `portsChanged` de `engine-process.js` (aujourd'hui sur `sourceInputCount` et les sorties) doit aussi comparer la liste des entrées publiées (identifiants, noms, canaux).
6. **Attente d'activation** : `#waitForInputs` vérifie aujourd'hui les canaux de `payload.sources[0]` ; elle doit vérifier l'**union** des canaux de toutes les entrées publiées.
7. Le calcul du nombre d'entrées (`sourceInputCount`, `Math.max(firstChannel + width − 1)`) devient le plus grand canal de toutes les paires.

Tests (`engine/tests`, faux serveur WebSocket TimoxVasio) : une entrée par paire avec `id` et `name` attendus ; paire sans nom ; paire partagée entre deux sources (deux entrées, mêmes canaux, publication acceptée) ; `id` TimoxVasio = identifiant interne, inchangé quand la paire change de canaux ; renommage d'une paire → nouvelle `revision`, même `id` ; 65 paires → refus côté SCMixer ; attente d'activation sur l'union des canaux ; refus `INVALID_CLIENT_ROUTING` remonté dans le journal.

Côté interface, le dialogue peut afficher sous la carte des entrées l'état de la présentation : « Présentées à TimoxVasio » (`stateOk`) ou « En attente de TimoxVasio » (`stateWarn`), d'après l'état que le moteur publie déjà pour l'activation des entrées.

### 3 · Interface : le dialogue « Modifier la source »

Remplace « Premier canal » et « Largeur (canaux) » par :

1. **Nom de la source** (inchangé).
2. **Paires d'entrée**, une ligne par paire, dans l'ordre de traitement :
   - poignée de réordonnancement (glisser, ou `Alt+↑/↓` au clavier) ;
   - position dans la source (« 1–2 », « 3–4 »… en `fontMono` 11 `textSecondary`) ; l'identifiant interne (« src-10.in3 ») en infobulle et au niveau *Détail* du graphe audio, jamais comme libellé principal ; une paire pas encore enregistrée affiche « nouvelle » à la place ;
   - sélecteur « Entrées 9–10 » (`ComboBox` du style « SCMixer », police `fontMono`) qui ne propose que les paires conformes à `pairAlignment` : **les paires libres d'abord**, puis, sous un séparateur « Déjà utilisées », celles des autres sources avec leur nom (sélectionnables) ; une paire partagée passe le sélecteur en contour `stateWarn` ;
   - champ « Nom de la paire » (facultatif) ; vide, il affiche le nom par défaut en texte d'aide (`textSecondary`, ex. « Entrées 13–14 · nom par défaut ») ; une croix discrète « revenir au nom par défaut » apparaît quand un nom est saisi ;
   - bouton « × » Retirer la paire (désactivé s'il ne reste qu'une paire).
3. **« + Ajouter une paire »** : ajoute la prochaine paire **libre** (indiquée à côté du bouton) ; s'il n'en reste aucune, propose la paire la moins partagée et le dit.
4. **Carte des entrées** — *remplacé par `carte-entrees-agent.md` (carte canal par canal, révision du 4 décembre ; maquette 6 révisée). Le texte ci-dessous est conservé pour mémoire.* : toutes les paires du périphérique (`inputChannelCount`), en grille de 8 colonnes de largeur égale ; chaque case : numéros en `fontMono`, puis le nom de la paire ou de la source qui l'occupe. Elle sert d'abord à **trouver une paire libre** : c'est le choix que l'interface met en avant partout.

   | État | Rendu |
   |---|---|
   | cette source | fond `selectionZone3`, contour `accent`, nom de la paire |
   | libre | contour pointillé `controlBorder`, « libre » ; clic = ajouter la paire |
   | prise par une autre source | fond `surfaceBase`, nom de la source en `textSecondary` ; un clic l'ajoute quand même, en état « partagée » |
   | partagée (choisie ici, utilisée aussi ailleurs) | fond `cautionBg`, contour `stateWarn`, « nom · partagée » ; infobulle avec la ou les autres sources |

   Légende sous la carte. La carte se calcule depuis la liste des sources déjà connue de l'interface et `inputChannelCount`.
5. **Résumé** : « *n* paires · *2n* canaux traités comme une seule source (une tranche, une chaîne de traitements). Enregistrer recâble la source avec un fondu enchaîné. »
6. **Avertissement de partage**, avant l'envoi, dans un encadré `cautionBg` avec voyant `stateWarn` : « Les entrées 13–14 seront partagées avec firefoxwasapi. C'est possible, mais plus difficile à suivre : la paire libre la plus proche est 15–16. » et un bouton « Utiliser 15–16 » qui remplace la paire en un clic. Il ne bloque pas l'enregistrement.
   **Nom en double** (dans la source ou ailleurs) : avertissement sous le champ du nom, « Aussi utilisé par *source* · *canaux* », non bloquant.
   **Erreurs** en `stateDangerText` (celles-là bloquent) : même paire de canaux deux fois dans la même source, refus du moteur (message renvoyé).
7. **Pied** : « Supprimer la source… » (bouton de danger à gauche, confirmation qui nomme la source), « Annuler », « Enregistrer » (bouton principal, désactivé seulement par une **erreur** ; un partage ne le bloque pas). État confirmé : le dialogue se ferme sur la réponse du moteur, pas avant ; les avertissements renvoyés par le moteur restent visibles dans la tranche (voir § 4).

Création d'une source : même dialogue, titre « Nouvelle source », une première paire proposée sur la prochaine paire libre, et le champ « Nom de la source » pré-affiché avec le nom par défaut (§ 1 bis) en texte d'aide ; « Enregistrer » est possible sans rien saisir.

### 4 · Partout où une source affiche ses canaux

Aujourd'hui ces vues calculent « canaux *first*–*first + width − 1* » ; elles lisent désormais `inputs` :

| Fichier | Affichage attendu |
|---|---|
| `panels/SourceStrip.qml` | sous le nom : « 9–10 Master · 11–12 Batterie · 13–14 Basse », élidé avec infobulle complète ; vumètres groupés par paire, nom de la paire en infobulle ; une paire partagée est marquée d'un voyant `stateWarn` avec, en infobulle, les autres sources qui la lisent |
| `panels/ProcessingWorkspace.qml`, `tabs/ProcessingTab.qml`, `panels/ProcessingOverview.qml` | « src-10 · 3 paires · entrées 9–14 » (ou la liste si non contiguës) |
| `tabs/RoutingTab.qml` | une ligne par paire, nommée avec sa source (« renoise910 · Batterie ») ; les paires partagées regroupées et signalées en `stateWarn` ; les noms en double marqués « nom en double » |
| Graphe audio | libellé de l'entrée de la source avec ses paires, chacune qualifiée par sa source hors du cadre du groupe (indice `label` publié par le moteur) ; nom en double signalé dans l'inspecteur |

Une seule fonction d'affichage (« résumé des entrées d'une source ») partagée par toutes ces vues, pas un calcul recopié.

**Migration** (à confirmer) : une source existante `{firstChannel, width}` devient une liste de paires `{first, 2}` sans nom, donc avec les noms par défaut du § 1 bis, et chaque paire reçoit son identifiant interne à la migration ; une largeur impaire laisse un dernier canal seul (`width: 1`) si l'utilisateur garde les sources mono.

### 5 · Tests

- Moteur : identifiant interne attribué à la création, unique dans la session, jamais réutilisé, inchangé après changement de canaux, renommage, réordonnancement et rechargement ; paire envoyée sans `id` → `id` renvoyé ; noms identiques acceptés mais signalés (`sameNameAs`) dans la même source et entre sources ; libellés hors contexte toujours qualifiés par la source ; noms par défaut (source à une paire, à plusieurs paires, nouvelle source avec et sans application reliée dans TimoxVasio) ; défaut non enregistré et recalculé après renommage de la source ou déplacement d'une paire ; nom saisi puis vidé → retour au défaut ; schémas ; partage d'une paire entre deux sources accepté avec avertissement `INPUT_SHARED` (paire et source citées) ; paire en double dans une même source refusée ; paires non contiguës ; ordre inversé ; nom en double accepté (avertissement dans la source) ; migration d'une session ancienne ; recâblage avec fondu.
- Interface : nom en double dans la même source et entre deux sources → avertissement « Aussi utilisé par… » dans le dialogue, libellés qualifiés par la source dans le routage, le graphe et les vumètres ; dialogue (ajout qui choisit une paire libre, retrait, réordonnancement, paires libres proposées avant les paires prises, choix d'une paire prise → état « partagée » et avertissement non bloquant, « Utiliser 15–16 », erreurs qui bloquent « Enregistrer »), carte des entrées sur 8, 16 et 32 entrées, affichage des paires dans la tranche, le routage et les en-têtes ; captures à 1280 × 800 et en fenêtre étroite.
- `tst_noranges` : aucune borne (nombre d'entrées, alignement) codée dans le QML.

### Décisions

**Confirmé par Johnny (4 décembre 2026)** : identifiant interne au format « *source*.in*n* » ; nom par défaut « Entrées 13–14 » pour une source à plusieurs paires ; reprise du nom de l'application reliée dans TimoxVasio pour une nouvelle source (« Source *n* » sinon).
 à confirmer par l'utilisateur

- Alignement des paires : sur les canaux impairs (1–2, 3–4…) ou libre ?
- Sources mono : garder la possibilité d'un canal seul (`width: 1`) dans la liste des entrées ?
- Migration des sessions existantes : paires sans nom saisi, affichées avec les noms par défaut (proposition).

- Nombre d'entrées affiché : celui que publie TimoxVasio, ou une valeur réglable ?
- Routes TimoxVasio : continuer à publier `routes: []`, ou décrire les envois de chaque paire vers Master et Cue ?

---

# Partie 10 · Carte des entrées canal par canal (remplace le § 3.4 de la partie précédente)

## Carte des entrées canal par canal · instructions

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6, moteur Node + SuperCollider). Elle complète `sources-paires-agent.md` (dialogue « Modifier la source » par paires d'entrées nommées) et **ne remplace que son § 3.4, « Carte des entrées »**. Référence visuelle : maquette 6 révisée le 4 décembre 2026 (`MaquetteSource` dans le système de design SCMixer).

### Le problème constaté

Capture du 4 décembre 2026, source traktor (`src-11`), 256 entrées TimoxVasio :

- La carte affiche 128 cases « 1–2, 3–4… » sur 16 lignes, avec défilement. 118 cases libres identiques (contour pointillé + mot « libre ») noient les cases occupées : on ne voit pas où sont les canaux libres, alors que c'est l'usage principal de la carte.
- La carte suppose des paires alignées sur un canal impair. Une paire qui commence sur un canal pair (traktor : 20–21 et 22–23, ce que `pairAlignment: "any"` permet) chevauche deux cases. La case 21–22 affiche alors « d1, d2 » et on ne voit plus où commence chaque paire.

### Ce que tu ne fais pas

- Rien en dehors de la carte des entrées et de la ligne des libres décrites ici. Le reste du dialogue suit `sources-paires-agent.md`.
- Pas de changement du moteur ni du contrat : la carte se calcule depuis la liste des sources déjà connue de l'interface, `inputChannelCount` et `pairAlignment`.
- Aucune couleur, taille ou police littérale : uniquement les rôles du singleton `Theme` (règle R1, vérifiée en CI).
- Pas de push. Branche `feat/carte-entrees`, commits en français à l'impératif.

### Étape 0 · vérifier avant d'agir

1. Relever l'état actuel de la carte dans `desktop/qml/panels/SourceDialog.qml` (ou le composant qu'il utilise) et la façon dont elle reçoit les occupations.
2. Vérifier dans le singleton `Theme` le nom réel des rôles cités ici (`accent`, `controlBorder`, `textSecondary`, `fontMono`, `meterBg`, `line`, `panel2`, `cautionBg`, `stateWarn`, `stateOk`, zone de sélection). Utiliser les noms existants ; s'il en manque un, l'ajouter dans `tokens.json` puis le générer, sans valeur littérale dans le QML.
3. Noter tout écart avec cette consigne dans le bilan.

### La carte révisée

#### 1 · Ligne « Libres », au-dessus de la carte

- Libellé « Libres » en `text` demi-gras, puis **un bouton par plage libre contiguë**, dans l'ordre des canaux : « 11–14 · 4 canaux », « 19 · mono », « 24–256 · 233 canaux ». Numéros en `fontMono`, nombre de canaux en `textSecondary` ; contour `stateOk`, fond transparent.
- Un clic ajoute **la première paire valide** de la plage (selon `pairAlignment`) à la source éditée, comme « + Ajouter une paire ». Une plage d'un seul canal propose « + Mono » si les entrées mono sont permises, sinon reste désactivée avec une infobulle.
- La ligne finit par « · *n* paires stéréo possibles » en `textSecondary`.
- Les plages sont **calculées en canaux** : un canal est libre s'il n'est lu par aucune source.

#### 2 · Carte canal par canal

- **8 lignes de 32 entrées** pour 256 entrées. En général : `ceil(inputChannelCount / 32)` lignes. Pas de défilement jusqu'à 256 entrées.
- En tête de chaque ligne, le numéro de sa première entrée (1, 33, 65…) en `fontMono` 10 `textSecondary`, aligné à droite. Au-dessus de la première ligne, une règle avec un repère tous les 4 canaux (1, 5, 9…).
- Fond de la carte `meterBg`, rayon `radius-sm`, marge intérieure 8 px.
- **Un canal libre est un vide** : un point de 3 px en `line` au centre de sa colonne, sans contour ni texte. Un léger filet marque chaque canal impair, pour lire les paires.
- **Une occupation est une barre** posée exactement sur ses canaux, quel que soit l'alignement (20–21 commence au canal 20), hauteur de la ligne moins 2 px, rayon 3 px :

  | État | Rendu |
  |---|---|
  | cette source | fond zone de sélection, contour `accent`, nom de la paire en `accent` |
  | autre source | fond `panel2`, contour `line`, nom de la source en `text` ; plusieurs paires contiguës de la même source forment une seule barre, avec un séparateur fin à chaque début de paire |
  | partagée (choisie ici, lue aussi ailleurs) | fond `cautionBg`, contour `stateWarn`, « nom · partagée » en `stateWarn` |

- Le nom tient dans la barre ou se tronque avec « … ». L'infobulle donne toujours les canaux et le nom complet (« 9–10 · renoise910 »). Une barre qui déborde d'une ligne se poursuit au début de la suivante.
- **Survol d'un vide** : un cadre `stateOk` dessine la paire qui serait ajoutée (deux canaux, selon `pairAlignment`), avec l'infobulle « 11–12 libre · clic : ajouter « Entrées 11–12 » à *source* ». Un clic l'ajoute. Si le canal survolé n'a pas de voisin libre, l'infobulle le dit et le clic propose « + Mono » si c'est permis.
- **Clic sur une barre d'une autre source** : l'ajoute quand même, en état partagé, avec l'avertissement non bloquant prévu par `sources-paires-agent.md`.
- **Clavier** : la carte est une grille accessible (`Accessible.role` tableau) ; flèches pour parcourir les canaux, Entrée pour ajouter la paire sous le focus. Le focus est visible (`accent`).

#### 3 · Légende

Sous la carte, sur une ligne : cette source · autre source · partagée (possible, à éviter) · libre (vide, avec le point). À droite : « Survol d'un vide : la paire qui serait ajoutée · clic : l'ajouter ».

### Tests

- Le calcul des plages libres et des barres est une fonction pure, testée sans interface : aucune source ; sources alignées et non alignées (20–21, 22–23) ; plusieurs paires contiguës d'une même source ; paire partagée ; dernière entrée seule (canal 256) ; barre à cheval sur deux lignes (31–34) ; `inputChannelCount` qui n'est pas multiple de 32.
- Test QML : le clic sur une plage libre et sur un vide ajoute la bonne paire ; une paire non alignée s'affiche sur ses canaux exacts.

### À livrer

- Le bilan de l'étape 0.
- Le code et les tests, verts.
- Une capture du dialogue avec la source traktor de la capture d'origine, à comparer à la maquette 6 révisée.

---

# Partie 11 · Vérification : Diagnostic, Dictionnaire DSP, fiche DSP, incidents VST3

## Consigne agent · Vérification de l'adhérence et corrections préalables (Diagnostic, Dictionnaire DSP, fiche DSP, incidents VST3)

À faire **avant** les consignes d'implémentation `diagnostic-dictionnaire-dsp-agent.md` (maquettes 7 à 8 quater) et `incidents-vst3-agent.md` (maquette 5 bis). Même méthode que `verification-restructuration-agent.md` : tu mesures, tu corriges ce qui empêche la refonte, tu rends un verdict GO / NO-GO par étape.

État mesuré sur `main` (b8114b4, 4 décembre 2026). Le catalogue VST3 (onglets Effets, Incidents…) et l'onglet Graphe de la fiche DSP **ne sont sur aucune branche du dépôt**. Pousse-les avant de commencer, ou applique les contrôles V8 et V9 sur ta copie locale.

### Ce que tu ne fais pas

- Pas de changement visuel dans cette passe (sauf effets de bord inévitables, à signaler) : tu déplaces et découpes, la refonte vient après.
- Pas de changement du traitement du son, des SynthDefs ni de la logique des variantes.
- Pas de push ni de merge sans accord.

### 1 · Mesures (relevées ; à refaire après tes corrections)

| Fichier | Lignes | Routes `/api/` en dur | Couleurs en dur | Tailles en px en dur | `"Consolas"` | `WrapAnywhere` | Autre |
|---|---|---|---|---|---|---|---|
| `controls/DspImplementation.qml` (fiche DSP) | 521 | 2 + regex sur les routes | 4 (coloration du code) | 17 | 6 | 3 | fenêtre `ApplicationWindow` créée dans un contrôle ; `XMLHttpRequest` direct pour l'aide ; `Settings` pour les notes ; HTML schelp affiché tel quel (`RichText`) ; libellés « Master » / « Cue » déduits de la route |
| `controls/DspVariants.qml` | 315 | 1 | 0 | 3 | 1 | 1 | |
| `tabs/ApiTab.qml` | 157 | 4 | 0 | 5 | 1 | 1 | deux fonctions dans une vue (API + dictionnaire) ; 5 sections du dictionnaire codées en dur (`dictionaryRows`) ; détail en `JSON.stringify` |
| `tabs/LogTab.qml` | 163 | 2 | 0 | 3 | 1 | 1 | heure découpée par `substring(11, 23)` ; couleur par flux choisie dans la vue |
| `tabs/EngineTab.qml` | 171 | 2 | 0 | 5 | 0 | 0 | 3 textes sans `qsTr` (« État : »…) ; libellés d'état dans la vue |
| `panels/EngineBar.qml` | 97 | 7 | 1 | 1 | 0 | 0 | erreur brute (« Operation timed out ») affichée parmi les boutons |
| `panels/NodeTree.qml` | 67 | 2 | 0 | 4 | 1 | 0 | |

`Theme.js` n'a **pas** de police à chasse fixe : le token `fontMono` du design system n'y est pas encore.

### 2 · Corrections préalables

| Id | Correction | Fichiers | Pourquoi (étape de la refonte qui en dépend) |
|---|---|---|---|
| P1 | Ajouter à `Theme.js` : `fontMono`, et les tokens de coloration du code `codeComment`, `codeString`, `codeNumber`, `codeIdent` (valeurs actuelles de `DspImplementation.qml`, reprises dans `tokens.json`). Remplacer les 11 `"Consolas"` et les 4 couleurs | tous | toutes |
| P2 | Créer **`controls/CodeView.qml`** : numéros de ligne, pas de retour à la ligne, défilement horizontal, coloration par tokens, mise en valeur d'une plage de lignes (`highlight: {from, to}`), « Copier ». Créer **`controls/MonoLine.qml`** pour le journal : coupure aux mots (`Text.Wrap`), espaces de tête conservés. Supprimer tous les `WrapAnywhere` | DspImplementation, DspVariants, LogTab, ApiTab | Code, Variantes, journal, exemples de l'aide |
| P3 | **Découper la fiche DSP** : `dsp/DspSheetModel.js` (données, aucune vue), `dsp/DspSheetView.qml` (intégrable dans un onglet), `dsp/DspSheetWindow.qml` (« Détacher »), et un composant par onglet : `DspParamsTab`, `DspCodeTab`, `DspVariantsTab` (actuel `DspVariants`), `DspNotesTab`, `DspHelpTab`, `DspGraphTab`. Les boutons « Fiche DSP… » existants passent par une seule fonction `openDspSheet(stageRef)` | DspImplementation, appelants | maquettes 8 à 8 quater (fiche intégrée au Dictionnaire) |
| P4 | **Identité d'étage sans regex** : la fiche reçoit `stageRef = {scope, target, stage, model, def}` du modèle (catalogue ou `processing-graph`) ; plus d'analyse de `noteScope` ni de route ; le libellé de cible vient du store (sources, Master, Cue) | DspImplementation | Variantes, Notes |
| P5 | **Réseau hors des vues** : `client.help(name)`, `client.parameters()`, `client.openapi()`, `client.engineLog()`, `client.processingVariants…` dans le client ; plus de `XMLHttpRequest` ni de route en dur dans le QML | DspImplementation, ApiTab, LogTab, EngineTab, EngineBar, NodeTree | toutes ; tests sans réseau |
| P6 | **Séparer le Dictionnaire de l'API** : `tabs/DspDictionaryTab.qml` (nouvel onglet principal) et `tabs/ApiTab.qml` (API seule). Les sections, leur ordre et leurs libellés viennent du catalogue publié par le moteur (`sections` dans `GET /api/parameters`, à ajouter) ; en attendant, la correspondance vit dans `DspSheetModel.js`, pas dans la vue | ApiTab, MixerWindow, moteur | maquettes 7 bis et 8 |
| P7 | **Moteur : modèle partagé** `EngineStatus.js` (libellés d'état, couleurs de flux du journal sous forme de tokens, formatage de l'heure) utilisé par EngineTab, EngineBar, LogTab et le panneau des inserts VST3. Textes avec `qsTr` | EngineTab, EngineBar, LogTab | carte Moteur, message « Le moteur attend TimoxVasio » |
| P8 | **Erreurs** : EngineBar n'affiche plus l'erreur brute ; les échecs d'action vont dans un modèle de notifications lu par la carte Moteur (« Dernière erreur ») et le journal | EngineBar | maquette 7, barre du haut |
| P9 | **Notes** : `NotesStore` (service) à la place de `Settings` dans la vue ; clé = `stageRef` ; stockage **local au poste** (décision du 4 décembre) | DspImplementation | onglet Notes, colonne Notes du Dictionnaire |
| P10 | **Moteur · incidents VST3** : publier pour chaque incident `name`, `folder`, `stage`, `cause.key`, `cause.label`, `cause.code`, `cause.detail`, `raw` (voir `incidents-vst3-agent.md` § 1) ; **inscrire au contrat les routes du catalogue VST3**, absentes aujourd'hui (seul `GET /api/plugins` existe) ; établir si une réanalyse ciblée existe, sinon la proposer ; route d'exclusion d'une liste | moteur | maquette 5 bis |
| P11 | **Moteur · graphe compilé** : l'archive du lot 2 (`d90ef42:docs/audits/SCMixer-GUI-navigation-VST3-2026-12-03.zip`) décrit déjà `GET /api/synthdefs/{name}/graph` pour la fiche UGen : **réutilise-la** si elle existe dans le code, sinon crée-la sous ce nom. Pour chaque UGen : `index` (`synthIndex`), `name`, `operator` pour les `BinaryOpUGen` / `UnaryOpUGen` (lu dans `specialIndex`), `rate` (`ar`/`kr`/`ir`/`dr`), `inputs[]` avec pour chacun le nom d'argument (`argNames` de la classe) et la source (UGen et numéro de sortie, ou constante avec sa valeur), `outputs` (nombre de sorties). Pour chaque contrôle : `name`, `default`, `rate` (`SynthDesc.controls`) et le réglage SCMixer lié. Pour chaque étage : la plage de ses UGens et de ses lignes de code. Lue dans la SynthDef compilée (`SynthDef.children`, comme `dumpUGens`, ou le fichier `.scsyndef`), jamais recopiée côté client. C'est le modèle de données qu'utilisent hsc3-dot et scalacollider-dot. Moteur arrêté : `409` avec un code explicite. Si l'onglet Graphe local s'appuie déjà sur une route, aligne-la sur ce contenu et ajoute-la à `openapi.yaml` | moteur, contrat | maquette 8 quater |
| P12 | **Moteur · aide découpée** : à côté du HTML, `GET /api/supercollider/help/{name}` renvoie (ou une route sœur renvoie) des blocs : `title`, `summary`, `methods`, `arguments[{name, text}]`, `warnings[]`, `examples[]`. Le QML n'analyse pas le HTML | moteur, contrat | maquette 8 bis |

### 3 · Contrôles

| Id | Contrôle | Attendu |
|---|---|---|
| V1 | `git grep -n '"Consolas"\|WrapAnywhere' desktop/qml` | aucun résultat |
| V2 | `git grep -n -E '"#[0-9a-fA-F]{3,8}"' desktop/qml` hors `Theme.js` et `MixerPalette.qml` | aucun résultat dans les fichiers du tableau |
| V3 | `git grep -n "/api/" desktop/qml` dans les fichiers du tableau | aucun résultat (tout passe par le client) |
| V4 | `git grep -n "XMLHttpRequest" desktop/qml` | aucun résultat |
| V5 | `DspImplementation.qml` remplacé par `dsp/*` ; aucun fichier de `dsp/` au-delà de 250 lignes ; `DspSheetView` s'instancie seul dans un test, sans fenêtre | OK |
| V6 | `ApiTab.qml` ne contient plus `dictionary` ; le Dictionnaire est un onglet principal | OK |
| V7 | `noteScope.match` et toute regex sur une route ont disparu | OK |
| V8 | Catalogue VST3 : pas de lecture du texte des messages dans le QML (`indexOf`, `match`, `split` sur `raw` ou `message`) | aucun résultat |
| V9 | Onglet Graphe : données issues d'une route du contrat (P11), pas de construction du graphe à partir du code source | OK |
| V10 | Tests existants verts ; nouveaux tests : `CodeView` (pas de coupure, plage mise en valeur), `MonoLine` (coupure aux mots), `DspSheetModel` (stageRef, sans réseau), `EngineStatus` (libellés et heure) | verts |

### 4 · Verdict

Rends un tableau GO / NO-GO :

| Étape de la refonte | Dépend de | Verdict |
|---|---|---|
| Diagnostic · Moteur et journal (maquette 7) | P1, P2, P5, P7, P8 | |
| Diagnostic · API (maquette 7 bis) | P1, P5, P6 | |
| Dictionnaire DSP et fiche intégrée (maquette 8) | P1 à P6, P9 | |
| Fiche · Aide (8 bis) | P2, P3, P12 | |
| Fiche · Variantes (8 ter) | P2, P3, P4, P5 | |
| Fiche · Graphe (8 quater) | P3, P11 | |
| Incidents VST3 et panneau des inserts (5 bis) | P1, P7, P10 | |

Une étape NO-GO n'est pas commencée ; dis ce qui manque. P11 et P12 (moteur) peuvent arriver après : les onglets Graphe et Aide gardent alors leur état actuel, sans régression.

---

# Partie 12 · Incidents VST3 et panneau des inserts

## Consigne agent · Effets VST3, onglet Incidents et panneau des inserts

Référence visuelle : **maquette 5 bis** (`maquettes/maquette-5bis-incidents-vst3.png` / `.html`, composant `MaquetteVst3Incidents` du design system). Complète `panneau-vst3-agent.md` (maquette 5), qui reste valable pour l'onglet *Effets*.
**Préalable** : `verification-diagnostic-dsp-agent.md` (P1, P7, P10, contrôle V8).
Cadre : `systeme-de-design-scmixer.md` (tokens, composants, règles d'écriture).

### Le besoin

Avec 263 fichiers analysés, l'onglet *Incidents* affiche 61 blocs presque identiques : chemin complet, commande `host.exe probe …` et chemin du fichier temporaire, le tout en rouge, avec un bouton « Exclure… » par bloc. On ne voit ni combien de causes différentes il y a, ni ce qu'il faut faire. Le panneau *Inserts par source* affiche « Démarrer le moteur » alors que le moteur tourne et attend TimoxVasio, tronque la chaîne (« … Compresseur multiban… »), et le bouton « Insérer avant Mix » est désactivé sans dire pourquoi.

### Ce que tu ne fais pas

- Tu ne modifies pas la sonde VST3, `host.exe`, ni la façon dont un plugin est chargé : la cause des échecs n'est pas l'objet de cette consigne.
- **Le QML ne lit jamais le texte d'un message** pour en déduire une cause, un code ou un nom. Tout ce qui sert au regroupement est publié par le moteur.
- Aucun nom d'éditeur, de dossier ou d'effet dans le QML. Une action que l'API ne propose pas n'apparaît pas.

### 1 · Ce que le moteur publie pour un incident

Chaque incident du catalogue porte, en plus de ce qui existe :

| Champ | Contenu | Exemple |
|---|---|---|
| `id` | identifiant stable de l'incident | `inc-3f2a` |
| `file` | chemin complet du fichier | `C:\Program Files\Common Files\VST3\Arturia\Augmented STRINGS.vst3` |
| `name` | nom affiché, tiré du fichier sans extension | `Augmented STRINGS` |
| `folder` | dossier relatif à la racine analysée, vide à la racine | `Arturia` |
| `stage` | `analysis` ou `load` | `analysis` |
| `cause.key` | clé stable de la cause | `dll-init-failed`, `probe-no-output`, `timeout` |
| `cause.label` | libellé français de la cause | « La bibliothèque de l'effet n'a pas pu s'initialiser » |
| `cause.code` | code système s'il existe | `Windows 1114` |
| `cause.detail` | ce que la sonde a dit, en une phrase, sans interprétation | « Une routine d'initialisation d'une bibliothèque de liens dynamiques (DLL) a échoué. » |
| `raw` | message brut complet (commande, sortie) | tel qu'aujourd'hui |
| `at` | date ISO | |

Le moteur calcule `cause.key` à partir de la sortie de la sonde (c'est le seul endroit qui la lit). Cause inconnue : `cause.key = "other"`, `cause.label = "Autre échec"`, rien n'est perdu puisque `raw` reste disponible.
Actions de l'API. Le contrat publié (`main`, `feat/vst3-modulaire`) ne contient **aucune** route de catalogue VST3 : seulement `GET /api/plugins` (disponibilité de l'hôte). Le catalogue, la liste noire et les incidents vivent dans du code non poussé. Avant l'interface :

1. relève les routes que ce code expose réellement et ajoute-les à `openapi.yaml` ;
2. vérifie si une réanalyse existe (le bouton « Analyser les dossiers » en lance une complète ; reste à savoir si elle peut viser des fichiers précis) ;
3. sinon, ajoute ou propose : exclure une liste de fichiers en une requête, et réanalyser une liste de fichiers (proposition : `POST /api/plugins/catalog/rescan` avec `{ files: [...] }`, réponse = incidents mis à jour).

Les boutons « Réessayer » et « Réanalyser les *n* » n'apparaissent que si la route existe dans le contrat.

### 2 · Onglet Incidents (panneau Catalogue)

1. Sélecteur segmenté inchangé ; le compteur *Incidents* en `stateWarn` quand il n'est pas nul. Le compteur *Effets* ne compte que les effets utilisables.
2. **Résumé** sur fond `cautionBg`, voyant `stateWarn` : « *n* fichiers n'ont pas pu être analysés. Ils ne sont pas proposés à l'insertion ; le mixage n'est pas touché. » À droite, « Réanalyser les *n* » si l'API le permet.
3. Recherche (fichier ou dossier) et `Toggle` « Regrouper par cause » (activé par défaut ; désactivé, liste par dossier).
4. **Groupe par cause**, replié ou ouvert, trié par nombre décroissant :
   - ligne d'en-tête sur `bg` : voyant `stateWarn`, `cause.label` en `textTitle` 13 demi-gras, compteur en pastille `panel2`, `cause.code` en `fontMono` 11 `textSecondary` ;
   - en dessous, `cause.detail` précédé de « Message de la sonde : » en `textSecondary` 12. **Aucune hypothèse sur la cause** (type de plugin, licence, dépendance…) : on n'affiche que ce que la sonde a réellement rapporté ;
   - à droite, « Exclure les *n*… » (une seule requête) ;
   - **sous-groupe par dossier** (`Arturia · 58`), repliable ;
   - lignes de 34 px : badge VST (GraphBadge `vst`, 14 px), `name`, `folder` en `textSecondary`, étape (« Analyse », « Chargement »). Actions visibles seulement sur la ligne survolée ou sélectionnée : « Détail » et menu « ⋯ » (Exclure…, Copier le détail, Ouvrir le dossier si l'API le permet) ;
   - au-delà de 6 lignes par sous-groupe : « Afficher les *n* autres ».
5. **Détail** de la ligne sélectionnée, déplié sous elle dans une zone de sélection (`selectionZone3`, filet gauche `accent`) : Étape, Cause, Fichier (`fontMono`), Message brut (`fontMono` 11 `textSecondary`, coupure autorisée partout), Date ; boutons « Copier le détail », « Réessayer » (si l'API), « Exclure… ».
6. **Couleurs** : plus aucun texte en rouge. Le message brut est en `textSecondary`. L'avertissement est porté par les voyants et le compteur (`stateWarn`). `stateDangerText` reste réservé à un échec d'une action que l'utilisateur vient de lancer.
7. Exclure : confirmation qui donne la conséquence (« 58 fichiers passeront dans la liste noire et ne seront plus analysés. Vous pourrez les réintégrer depuis l'onglet Liste noire. »).
8. Clavier : flèches, Entrée = Détail, Suppr = Exclure (avec confirmation), `Ctrl+C` = copier le détail.

### 3 · Panneau Inserts par source

| Constat | Correction |
|---|---|
| « Démarrer le moteur pour insérer un effet » alors que le moteur attend TimoxVasio | message tiré de l'état publié du moteur : « Le moteur attend TimoxVasio. L'insertion sera possible dès qu'il sera prêt. » (fond `cautionBg`, voyant `stateWarn`) ; « Démarrer le moteur… » seulement quand il est arrêté |
| Chaîne tronquée (« … Compresseur multiban… », « … ») | étages voisins en entier (« Compresseur multibande → Inserts VST3 · 0 → Mix »), flèches de largeur fixe ; si la place manque, le libellé passe sur deux lignes, jamais d'ellipse en tête |
| Deux boutons « Fiche DSP… » | deux liens texte `accent` sous la chaîne |
| « Insérer avant Mix » désactivé et illisible | bouton indisponible en bordure pointillée `controlBorder`, texte `textSecondary`, raison écrite à côté (« Indisponible : moteur en attente de TimoxVasio » ; « Choisissez d'abord un effet ») |
| Zone d'ajout vide peu explicite | état vide : « Aucun effet choisi. Choisissez-en un dans l'onglet Effets, glissez-le ici ou parcourez un fichier… » |

Hors de ce panneau mais visible sur la capture : le message « Operation timed out » affiché en rouge parmi les boutons de la barre du haut. Il va dans le journal (et dans la carte Moteur du Diagnostic, voir `diagnostic-dictionnaire-dsp-agent.md`), traduit quand le moteur fournit un libellé ; la barre du haut ne garde que l'état.

### 4 · Tests

- Moteur : `cause.key` pour une sortie 1114, une sonde muette, un dépassement de délai, une sortie inconnue (`other`) ; `name` et `folder` corrects à la racine et dans un sous-dossier ; exclusion d'une liste en une requête.
- QML (Qt Quick Test) : regroupement par cause puis par dossier sans lire `raw` ; compteurs ; « Exclure les *n*… » envoie une seule requête avec *n* fichiers ; détail déplié ; aucun texte en `stateDangerText` dans la liste ; bouton « Réessayer » absent si l'API ne le propose pas.
- Panneau inserts : message selon les états `stopped`, `waitingTimox`, `running` ; chaîne sans ellipse en tête à 420 px ; raison affichée à côté du bouton indisponible.
- Capture comparée à la maquette 5 bis.

### Décisions

- **Confirmé le 4 décembre** : pas d'indication interprétative sur la cause d'un incident ; seul le message réel de la sonde est montré.

À confirmer :

- Clés de cause initiales : `dll-init-failed`, `probe-no-output`, `timeout`, `other`.
- Réanalyse ciblée : à établir au point 2 ci-dessus (inconnu au 4 décembre).

---

# Partie 13 · Diagnostic, Dictionnaire DSP et fiche DSP

## Consigne agent · Diagnostic, Dictionnaire DSP et fiche DSP

Références visuelles (design system, section Propositions ; fichiers autonomes dans `maquettes/`) :

| Maquette | Vue |
|---|---|
| 7 · `MaquetteDiagnostic` | Diagnostic · Moteur et journal |
| 7 bis · `MaquetteDiagnosticApi` | Diagnostic · API |
| 8 · `MaquetteDictionnaireDsp` | Dictionnaire DSP (menu principal), fiche intégrée, onglet Réglages et fonctions, colonne Code de l'étage et Notes |
| 8 bis · `MaquetteFicheDspAide` | fiche DSP, onglet Aide |
| 8 ter · `MaquetteFicheDspVariantes` | fiche DSP, onglet Variantes : modifier l'implémentation dans une variante (traitement personnalisé) |
| 8 quater · `MaquetteFicheDspGraphe` | fiche DSP, onglet Graphe (dernier) : le graphe SuperCollider du traitement |

**Préalable obligatoire** : `verification-diagnostic-dsp-agent.md` (corrections P1 à P12 et verdict GO / NO-GO par étape).
Cadre : `systeme-de-design-scmixer.md`. Fichiers concernés aujourd'hui : `tabs/ApiTab.qml` (API + dictionnaire), `tabs/LogTab.qml`, `tabs/EngineTab.qml`, la fenêtre « Fiche DSP », `MixerWindow.qml` (panneaux et onglets).

### Le besoin

- L'API s'affiche en gros blocs centrés (méthode, route et résumé tassés, résumés coupés), et le détail d'une opération est un JSON brut.
- Le journal coupe les mots au caractère (« Sou ndWire »), mélange toutes les sources sans repère, et n'a ni filtre ni recherche.
- Le panneau Moteur est replié sur un champ vide.
- Le Dictionnaire DSP, qui n'a rien à faire dans le Diagnostic, réutilise la liste de l'API et n'affiche que du JSON.
- La fiche DSP (Paramètres, Code, Notes, Aide, Graphe) est la vraie forme lisible d'un traitement, mais elle s'ouvre dans une fenêtre à part. De plus, ses onglets s'inversent (l'onglet actif est le plus sombre), le code se coupe au milieu des identifiants, l'aide affiche un titre géant pour chaque argument et coupe les exemples, et le graphe montre une liste vide sans explication.
- La fiche doit réunir le détail d'un traitement : ses réglages, son implémentation (le code), la possibilité de **modifier l'implémentation dans une variante (traitement personnalisé)**, ses notes, l'aide locale SuperCollider et, en dernier, **le graphe SC du traitement**.

### Ce que tu ne fais pas

- Tu ne touches pas au traitement du son, aux SynthDefs, ni à la logique des variantes côté moteur : tu utilises les routes qui existent.
- **Rien n'est codé dans le QML** : ni liste d'étages ou de sections, ni liste de tags, ni étages qui acceptent des variantes. Aujourd'hui `ApiTab.qml` code en dur les cinq sections du dictionnaire (`dictionaryRows`) ; cette correspondance doit venir du catalogue (`GET /api/parameters`) ou d'un modèle C++/JS hors de la vue.
- Pas de JSON brut en vue principale : il reste accessible, replié.

### 1 · Navigation

- Le menu principal devient : Mixage · Traitements · **Dictionnaire DSP** · Mesures · Session · Diagnostic · Effets VST3.
- Le Diagnostic n'a plus que deux sous-vues, en sélecteur segmenté : **Moteur et journal** (par défaut) · **API** *n*.
- Les boutons « Fiche DSP… » existants (inserts, chaîne, graphe audio) ouvrent l'étage correspondant dans l'onglet Dictionnaire DSP. « Détacher ↗ » ouvre la même fiche dans une fenêtre, pour qui veut la garder à côté du mixage.

### 2 · Diagnostic · Moteur et journal (maquette 7)

**Carte Moteur** (400 px, toujours ouverte dans cette vue), données de `GET /api/engine` et `/api/engine/runtime` :

1. état en clair sur fond `cautionBg` ou neutre selon l'état (« En attente de TimoxVasio », « En marche », « Arrêté »), sous-titre « SuperCollider prêt · scsynth PID 17948 » ;
2. « Dernière erreur » en `stateDangerText` suivi du message, avec un lien « voir dans le journal » qui fait défiler jusqu'à la ligne ;
3. Démarrer / Arrêter / Redémarrer (boutons `ActionButton`, indisponibles en bordure pointillée selon l'état). Ce sont les commandes qui sont aujourd'hui dans la barre du haut : à confirmer s'ils quittent cette barre (PANIC y reste) ;
4. bloc « Audio » en liste clé / valeur : pilote, fréquence, taille de bloc, latence entrée / sortie, entrées attendues. Le moteur publie ces valeurs (aujourd'hui elles ne sont lisibles que dans le journal) ;
5. bloc « Mesures du moteur » (existant) avec état vide « Disponibles quand le moteur tourne » ;
6. liens « Arbre des nœuds » et « Graphe audio ».

**Journal** (reste de la largeur), données de `GET /api/engine/log` (`seq`, `time`, `stream`, `message`) :

1. en-tête « sclang et scsynth · *n* lignes » ;
2. barre : filtres segmentés Tout · scsynth · sclang · Service · Erreurs *n* (compteur `stateDanger` s'il n'est pas nul), recherche, `Toggle` « Suivre la fin » (remplace « Fin du journal »), « Copier » (lignes filtrées) ;
3. une ligne = trois colonnes : heure `HH:MM:SS.mmm` (96 px, `textSecondary`), pastille de source (64 px), message en `fontMono` 12 ;
4. **coupure aux mots seulement** (`Text.Wrap`, plus de `WrapAnywhere`) ; les espaces de tête sont conservés (indentation de scsynth) ;
5. couleurs réservées : `service` en `accent`, `stderr` / `error` en `stateDangerText` sur fond rouge très léger ; le reste en `text` ;
6. survol d'une ligne : date complète en infobulle.

### 3 · Diagnostic · API (maquette 7 bis)

1. Colonne gauche (560 px) : titre « API SCMixer », « OpenAPI 3.1 · *n* opérations », « Actualiser », filtre.
2. Opérations **regroupées par tag** du document OpenAPI (Analyseur, Bancs, Moteur, Sources…), groupes repliables avec compteur.
3. Une ligne de 32 px par opération : pastille de méthode en `fontMono` (GET `accent`, POST `stateOk`, PUT et PATCH `stateWarn`, DELETE `stateDanger` ; bordure seule, pas d'aplat), route en `fontMono`, résumé en `textSecondary` coupé par une ellipse (le résumé complet est dans la fiche).
4. Fiche de l'opération : méthode et route en titre, « Copier la route », résumé, tags, puis blocs **Paramètres**, **Corps de la requête**, **Réponses** (code, description, type de contenu, lien vers le schéma) et **Schéma** (champs, types, descriptions). « JSON brut de l'opération » replié en bas.

### 4 · Dictionnaire DSP (maquette 8)

1. Colonne gauche (300 px) : « Étages DSP · *n* étages », filtre (étage, réglage ou fonction SC), étages groupés par **section publiée par le catalogue** (Source, Multibande, Master et Cue, Bancs de mesure, Moteur). Ligne : libellé français à gauche, clé en `fontMono` `textSecondary` à droite.
2. Fiche intégrée au centre :
   - fil d'Ariane « section · SynthDef `nom` », titre = libellé + clé, « Détacher ↗ » ;
   - onglets soulignés : `accent` sous l'onglet actif, jamais d'inversion de fond. Onglets, dans cet ordre : **Réglages et fonctions** · **Code** · **Variantes** *n* (seulement si l'étage en accepte) · **Notes** *n* · **Aide** · **Graphe** (toujours le dernier) ;
   - *Réglages et fonctions* : signatures des fonctions SC en `fontMono` `accent`, puis un tableau par fonction. Colonnes : argument, rôle, origine (« Signal du graphe » en `textSecondary`, « Réglable » en `stateOk`), réglage lié avec sa clé et son défaut. Les fonctions secondaires (Lag.kr…) sont repliées sur une ligne de résumé. Pour un étage sans fonctions documentées : tableau des réglages du catalogue (libellé, clé, plage, défaut, affichage, échelle), bandes supplémentaires, conditions `appliesTo`.
3. Colonne droite (330 px) :
   - « Code de l'étage » (`CodeView`) : les lignes de l'étage dans la SynthDef, avec numéros de ligne, mises en valeur (`selectionZone3` et filet `accent`) ; le reste en `textSecondary` ; pas de retour à la ligne, défilement horizontal ; lien « Voir la SynthDef » ; bouton « Créer une variante… » (ouvre l'onglet Variantes avec une nouvelle variante créée depuis l'implémentation appliquée), présent seulement si l'étage accepte des variantes. Le moteur publie la plage de lignes de chaque étage ;
   - « Notes » : champ d'édition, avec un état « enregistré » / « non enregistré » et l'endroit où la note est gardée (« Notes locales à ce poste, par étage »).

### 5 · Fiche DSP, onglets

| Onglet | Aujourd'hui | Correction |
|---|---|---|
| Code | SynthDef entière, coupée au milieu des identifiants, sans numéros | `CodeView` : numéros de ligne, pas de coupure (défilement horizontal), lignes de l'étage mises en valeur, saut vers la première ligne de l'étage à l'ouverture ; « Créer une variante… » si l'étage accepte des versions |
| Notes | zone de texte sans contexte | même champ que la colonne de droite, avec l'état d'enregistrement ; compteur *n* sur l'onglet quand une note existe |
| Aide (maquette 8 bis) | HTML schelp brut : titre géant à chaque argument, avertissement noyé, exemples coupés | sélecteur de fonction compact (HPF · Lag) ; source « Aide locale SuperCollider · HPF.schelp · en anglais » et lien « Ouvrir dans l'aide SC ↗ » ; titre + description courte ; arguments en liste alignée (argument `fontMono` demi-gras, texte, **réglage SCMixer lié** à droite) ; `WARNING` en encadré `cautionBg` ; exemples en bloc de code défilant avec « Copier », jamais exécutés depuis SCMixer. La conversion du schelp en blocs (titre, arguments, avertissements, exemples) se fait côté moteur, le QML n'analyse pas le HTML |
| Graphe | « UGens compilés (0) » et liste déroulante vide | voir § 6 bis (maquette 8 quater) |

### 6 · Modifier l'implémentation dans une variante : onglet Variantes (maquette 8 ter)

Dans l'interface on parle de **variantes** (traitements personnalisés), comme le contrat (`processing-variants`) ; le modèle natif s'affiche comme le **traitement d'origine**, protégé ; chaque copie est une variante. Le mot « version » n'est pas employé.

Cet onglet s'appuie uniquement sur `/api/processing-variants` (GET liste, POST copie, PATCH nom / note / formule, DELETE, POST `/validate`, POST `/apply`). L'onglet n'existe que pour les étages que le moteur déclare compatibles (aujourd'hui hp, lp, compressor et limiter, en source ou en sortie). Cette liste vient du moteur, pas du QML.

1. Colonne des variantes (200 px) : traitement d'origine avec cadenas (« traitement d'origine · protégé »), puis les variantes, chacune avec sa cible (« appliquée à vlc », « non appliquée ») ; boutons « Nouvelle variante de celle-ci » (POST avec `variantId`) et « Nouvelle variante depuis *source* » (POST avec `scope`, `stage`, `target`).
2. Éditeur de la variante choisie : Nom (1 à 60 caractères), Note (jusqu'à 4 000), Formule en `fontMono` avec numéros de ligne (jusqu'à 4 096 caractères).
3. « Vérifier » appelle `/validate` sans enregistrer. Si la formule est valide : voyant `stateOk`, « Formule vérifiée par le moteur », suivi du modèle d'origine et des arguments. Sinon : message du moteur en `stateDangerText` sous la formule. « Enregistrer » (PATCH) vérifie aussi avant d'écrire.
4. Quand une cible applique encore l'état précédent de la variante, l'éditeur l'indique sur fond `cautionBg` (« vlc applique encore l'état précédent de cette variante ») avec « Réappliquer à vlc ».
5. « Cible : *source* ▾ » suivi de « Appliquer » (POST `/apply`, cibles `src-n`, `master`, `cue` compatibles). « Supprimer… » en `stateDangerText`, avec une confirmation qui rappelle que les presets et les cibles gardent leur instantané.
6. Traitement d'origine sélectionné : formule en lecture seule, pas de Nom, de Note ni d'Enregistrer, un seul bouton « Créer une variante pour modifier ».
7. Colonne de droite de cet onglet : « Comparer à l'origine » (formule d'origine en lecture seule, `CodeView`), puis « Ce qu'il faut savoir », quatre phrases tirées du contrat : créer une variante ne change aucune source ; « Appliquer » installe la SynthDef et en garde un instantané dans la session ; une modification ne touche pas les cibles déjà appliquées ; la suppression laisse intacts les presets et les cibles.

### 6 bis · Le graphe SC du traitement : onglet Graphe (maquette 8 quater)

Dernier onglet de la fiche. Données : la route du graphe compilé (préalable P11), jamais une reconstruction à partir du code.

**Convention de dessin.** On reprend celle des outils de référence de l'écosystème SuperCollider, hsc3-dot (Rohan Drape) et scalacollider-dot (H. H. Rutz), qui exportent le graphe d'UGens d'une SynthDef vers Graphviz. Quelqu'un qui connaît SC doit reconnaître le dessin.

| Élément | Représentation |
|---|---|
| UGen | **case à compartiments** : en haut, un port par entrée, libellé du nom d'argument (`in`, `freq`, `mul`, `add`) ; au milieu, l'index d'exécution suivi du nom (`16_HPF`, comme `dumpUGens`) et le taux à droite ; en bas, un point par sortie (deux pour `In.ar(…, 2)`). Les opérateurs (`BinaryOpUGen`, `UnaryOpUGen`) s'affichent par leur symbole (`×`, `−`, `+`) |
| Contrôle | **trapèze** « nom : défaut » (`hz : 100`), au-dessus des UGens qu'il alimente. Le nom du réglage SCMixer lié est en infobulle et dans l'information de sélection |
| Constante | **pas de nœud** : sa valeur est écrite dans le port qui la reçoit, en `codeNumber` (`0.5`, `0.1`) |
| Liaison | flèche d'un point de sortie vers un port d'entrée. Le taux de la source se lit à la fois à la couleur et au trait : `ar` en trait plein `controlBorder`, `kr` en tirets `nodeSynth`, `ir` en pointillés `textSecondary`, `dr` en tirets longs `stateWarn` |
| Sens | de haut en bas, dans l'ordre d'exécution (`synthIndex`) ; les contrôles en tête |

1. Barre : sélecteur « Étage · SynthDef entière » ; légende (ar, kr, contrôle, étage), générée à partir de ce qui est affiché ; à droite « ordre de dumpUGens · *n* UGens sur *m* ».
2. Les UGens de l'étage sont sur `panel2`, avec un contour selon leur taux, dans une zone translucide `selectionZone2` titrée par le libellé de l'étage. Les UGens hors de l'étage sont estompés (`panel`, contour `line`, texte `textSecondary`). En vue « SynthDef entière », chaque étage a sa zone.
3. Mise en page calculée (couches dans l'ordre d'exécution, réduction des croisements), jamais de positions codées. Rendu : `Shape` avec `CurveRenderer`, traits de largeur constante, aucun `scale` sur le dessin ; zoom et déplacement comme dans le graphe audio (`rendu-graphe-audio-agent.md`). Texte en `fontMono`, jamais sous 9,5 px ; au zoom arrière, les libellés de port disparaissent avant les noms.
4. Sélection d'un UGen : contour `accent` 2 px et ligne d'information sous le graphe (« 17_MulAdd (ar) · entrées : 16_HPF, mul, add ; sortie vers 18_− »), avec « Voir la ligne *n* du code » (onglet Code, ligne mise en valeur) et « Aide *UGen* » (onglet Aide).
5. Moteur arrêté : pas de liste vide. État vide « Le graphe des UGens compilés s'affiche quand le moteur tourne », avec un lien « Démarrer le moteur » si l'action est possible.
6. Le niveau *Détail* du graphe audio ouvre cet onglet pour le nœud choisi (même source de données).

### 7 · Tests

- Le journal coupe aux mots, garde les espaces de tête, filtre par source, compte les erreurs. Le lien « Dernière erreur » fait défiler jusqu'à la bonne ligne. « Suivre la fin » se coupe quand on remonte dans le journal.
- API : groupes construits à partir des tags du document, sans liste en dur ; ligne d'opération à hauteur fixe ; JSON brut replié par défaut.
- Dictionnaire : sections et étages issus du catalogue, sans liste en dur ; « Fiche DSP… » depuis un insert ouvre le bon étage ; « Détacher » ouvre la même fiche ; ordre des onglets respecté, Graphe en dernier ; l'onglet Variantes et le bouton « Créer une variante… » sont absents pour un étage non compatible.
- Graphe : rendu à partir de la route du graphe compilé (données de test), zone de l'étage, sélection reliée au code et à l'aide, état vide moteur arrêté.
- Variantes, contre le serveur de test : copie depuis une variante et depuis une cible ; vérification valide et invalide ; enregistrement ; avertissement de version précédente ; application ; suppression d'une copie ; natif en lecture seule.
- Captures comparées aux maquettes 7, 7 bis, 8, 8 bis, 8 ter et 8 quater.

### Décisions à confirmer

- Démarrer / Arrêter / Redémarrer : uniquement dans le Diagnostic, ou aussi dans la barre du haut.
- Place de l'onglet Dictionnaire DSP (après Traitements, proposé).
- Publication par le moteur de la plage de lignes de chaque étage dans la SynthDef, de l'aide schelp découpée en blocs (P12) et du graphe compilé (P11).
- **Confirmé le 4 décembre** : notes des fiches **locales au poste** (par étage) ; la `note` d'une variante reste le champ Note de son éditeur.
- Terme affiché : « Variantes » (traitements personnalisés), « traitement d'origine » pour le modèle natif — confirmé le 4 décembre.

---

# Partie 14 · Vérification : espace Mesures

## Consigne agent · Espace Mesures : adhérence du code et corrections préalables

À faire **avant** `mesures-agent.md` (maquette 9). Même méthode que les autres vérifications : tu mesures, tu corriges ce qui empêche la refonte, tu rends un verdict GO / NO-GO.

État mesuré sur `main@b8114b4` (4 décembre 2026). `feat/viz-onde` y est entièrement fusionnée.

### Ce que tu ne fais pas

- Aucune modification de la mesure elle-même : SynthDefs d'analyse, flux `/api/ws/viz`, calcul du spectre, mètres.
- Pas de changement visuel dans cette passe ; pas de push ni de merge sans accord.

### 1 · Constats

| Fichier | Constat | Conséquence |
|---|---|---|
| `panels/ProcessingWorkspace.qml` | l'onde (`waveSection`) et la réponse (`ChainResponseGraph`) sont créées par l'atelier Traitements puis **accrochées** dans les panneaux de Mesures par `parent: ws.waveformHost` / `ws.responseHost` | Mesures n'a pas de cible propre : il montre ce que Traitements a sélectionné ; impossible de regarder la réponse de vlc pendant qu'on règle Master ; les ancrages conditionnels (`anchors.left: parent === … ? … : undefined`) sont fragiles |
| `MixerWindow.qml` | `hauteurCompacte` du panneau d'onde calculée à partir d'une propriété de l'atelier Traitements (`hauteurOndeRepliee`) ; titre construit avec `traitements.source` | adhérence entre deux espaces |
| `ProcessingWorkspace.qml` (onde) | onde cachée derrière un `Toggle` ; hauteur fixe 144 px ; source seulement (pas de Master ni Cue) ; erreur reconnue par comparaison de la route (`path === ws.vizPath`) ; libellé de cible construit en dur (« Master — sorties … », valeurs de repli 1 et 3) | bandeau vide tant qu'on ne clique pas ; textes et repli à revoir |
| `graphs/ChainResponseGraph.qml` | `topDb: 6`, `bottomDb: -60` fixes ; deux courbes (repère 0 dB et chaîne) confondues quand la chaîne est neutre ; aucune indication « chaîne neutre » ; 7 tailles en px | 90 % de la hauteur vide pour une courbe plate ; bosses au-delà de +6 dB coupées |
| `graphs/ChainResponse.js` (77 lignes) | la réponse de la chaîne est **calculée dans le client** à partir des réglages et de formules recopiées des UGens | double vérité avec SuperCollider (formules de `CurveMath.cpp`) ; RHPF et RLPF approchés ; les variantes ne sont pas dessinées |
| `panels/AnalyzerPanel.qml` | replié par défaut (`expanded: false`) et déplié seulement au démarrage ; réponses reconnues par `path.startsWith("/api/analyzer/")` ; 4 routes en dur | colonne vide ; logique réseau dans la vue |
| `graphs/FrequencyGraph.qml`, `SpectrumGraph.qml` | échelles passées en propriétés fixes ; graduation qui démarre à `floor(topDb / gridDb)` : le haut de l'échelle n'est pas toujours libellé | le +6 n'apparaît pas sur la capture |

### 2 · Corrections préalables

| Id | Correction | Pour |
|---|---|---|
| M1 | **Sortir l'onde et la réponse de l'atelier Traitements** : `measures/WaveformPanel.qml` et `measures/ResponsePanel.qml` autonomes, qui reçoivent une cible (`{scope, id}`) ; plus aucun `parent:` vers un autre espace ; Traitements peut instancier les mêmes composants pour son usage en ligne | cible propre de Mesures |
| M2 | **Cible de l'espace Mesures** : `MeasuresContext` (modèle) avec `target` et `followProcessing` (suivre la sélection de Traitements, désactivé par défaut) ; la liste des cibles vient du store (sources, Master, Cue) | sélecteur de cible |
| M3 | **Réponse mesurée par SuperCollider, à faire maintenant** (décision du 5 décembre) : voir `reponse-sc-agent.md`. Le client ne calcule plus aucune réponse ; `ChainResponse.js` et les fonctions de réponse de `CurveMath` sont supprimés après les tests de parité | réponse fiable, variantes dessinées, fin de la double vérité |
| M4 | **Échelle calculée** : fonction pure `ResponseScale.js` (testée) : haut = max(+6, multiple de 6 au-dessus du maximum + 3 dB) ; bas = min(−12, multiple de 6 sous le minimum − 3 dB), borné à −60 ; échelles fixes au choix (±12, ±24, +6 / −60). Graduation qui libelle toujours le haut et le bas | réponse lisible |
| M5 | **Analyse et onde par le client** : `client.analyzer.start/stop/state`, `client.viz.set(target, enabled)` ; plus de comparaison de chemin dans les vues ; erreurs remontées par une promesse ou un signal typé | panneaux sans logique réseau |
| M6 | **Résumé de la chaîne** : le moteur (ou `processing-graph`) donne pour la cible la liste des étages qui modifient la réponse (actifs, non neutres) avec un résumé court (« Passe-haut 80 Hz », « Égaliseur 3 bandes ») ; le QML ne déduit pas la neutralité des valeurs | ligne de contexte, état « chaîne neutre » |
| M7 | **Tokens** : tailles des graphes (marges, épaisseurs : chaîne 2,5 px, onde après 1,8 px, avant 1,2 px pointillé) dans le thème ; plus de px en dur dans `ChainResponseGraph.qml` | refonte |

### 3 · Contrôles

| Id | Contrôle | Attendu |
|---|---|---|
| V1 | `git grep -n "waveformHost\|responseHost\|hauteurOndeRepliee" desktop/qml` | aucun résultat |
| V2 | `git grep -n "topDb: \|bottomDb: " desktop/qml` | aucune échelle de réponse fixée dans une vue (le spectre garde 0 / −96 en propriété du composant) |
| V3 | `git grep -n "startsWith(\"/api\|path === ws.vizPath" desktop/qml` | aucun résultat |
| V4 | Mesures et Traitements peuvent afficher deux cibles différentes en même temps | OK |
| V5 | Tests : `ResponseScale` (courbe plate → +6 / −12 ; HP 80 Hz + bosse +4 → +12 / −30 ; bosse +14 → +18), `MeasuresContext` (suivre / ne pas suivre), parité de la mesure SC avec `CurveMath` relevée avant suppression (voir `reponse-sc-agent.md` § 4) | verts |

### 4 · Verdict

| Étape | Dépend de | Verdict |
|---|---|---|
| Cible et ligne de contexte | M1, M2, M6 | |
| Onde avant / après | M1, M5, M7 | |
| Réponse en fréquence | M1, M3 (`reponse-sc-agent.md`), M4, M7 | |
| Spectre Master et sorties | M5 | |

M3 est à faire maintenant : la réponse en fréquence de la refonte s'appuie directement sur la route du moteur.

---

# Partie 15 · Réponse en fréquence mesurée par SuperCollider

## Consigne agent · Réponse en fréquence mesurée par SuperCollider

À faire **maintenant** (décision du 5 décembre 2026), avant ou en même temps que `mesures-agent.md`. Remplace la correction M3 de `verification-mesures-agent.md`.

### Le besoin

La courbe « Réponse en fréquence » n'est pas fournie par SuperCollider : l'interface la **recalcule**. `desktop/src/CurveMath.cpp` (`filterResponse`, `eqResponse`, `crossoverResponse`, `highPassResponse`) applique des formules de biquad à partir des métadonnées `response` du catalogue (`engine/src/contract/synthdef-catalog.js`), et `desktop/qml/graphs/ChainResponse.js` assemble le tout. Résultat :

- deux vérités : le son que produit SC, et une approximation dessinée par Qt ;
- des modèles seulement approchés (`RHPF`, `RLPF` : `approximate: true`) ;
- les variantes (traitements personnalisés) ne sont pas dessinées du tout (« modèle inconnu ») ;
- chaque nouveau modèle d'étage exige une formule de plus dans le client.

**Principe : c'est SuperCollider qui donne la courbe.** Le moteur mesure la réponse impulsionnelle de la chaîne réelle de la cible, avec les SynthDefs réellement chargées (variantes comprises) et les réglages en cours, puis en tire la réponse en fréquence. L'interface ne fait que la dessiner.

### Ce que tu ne fais pas

- Tu ne modifies pas les SynthDefs de traitement ni le son de la chaîne en direct : la mesure ne doit jamais s'entendre ni toucher les bus de sortie.
- Tu n'ajoutes pas de nouvelle formule de filtre, ni côté client ni côté moteur.
- Pas de push ni de merge sans accord.

### 1 · Contrat

```
GET  /api/sources/{id}/response?points=160
GET  /api/outputs/{id}/response?points=160          (id = master | cue)
POST /api/sources/{id}/response/preview              { "overrides": { "<étage>": { "<réglage>": valeur } }, "points": 160 }
POST /api/outputs/{id}/response/preview
```

Réponse (`ChainResponse`) :

```json
{
  "target": "src-6",
  "revision": 42,
  "sampleRate": 48000,
  "method": "impulse",
  "points": [ { "hz": 20.0, "mid": -24.1 }, { "hz": 20.9, "mid": -23.4 } ],
  "marks": [
    { "kind": "cutoff", "hz": 80, "db": -3.0, "stage": "hp" },
    { "kind": "peak", "hz": 3000, "db": 4.0, "stage": "eq" }
  ],
  "stages": [ { "stage": "hp", "label": "Passe-haut", "summary": "80 Hz", "neutral": false } ],
  "excluded": [ { "stage": "limiter", "reason": "nonLinear" } ],
  "neutral": false
}
```

- `points` : 32 à 512 points répartis en logarithme de 20 Hz à 20 kHz ; `mid` toujours, `side` pour Master et Cue.
- `marks` : points remarquables calculés par le moteur sur la courbe mesurée (coupures à −3 dB, sommets et creux de plus de 1 dB), avec l'étage responsable quand il est identifiable.
- `stages`, `neutral` : résumé de la chaîne, qui alimente la ligne de contexte et l'état « Chaîne neutre » de `mesures-agent.md`.
- `excluded` : étages non linéaires (compresseur, limiteur, écrêteur) contournés pendant la mesure, que l'interface cite sous le graphe (« Compresseur et limiteur non pris en compte : traitements dynamiques »).
- `revision` : révision du traitement de la cible ; le client ignore une réponse plus ancienne que celle qu'il affiche.
- Erreurs : `409 ENGINE_NOT_RUNNING`, `404` cible inconnue, `422` réglage d'aperçu invalide.
- Le moteur publie aussi l'événement `response.changed { target, revision }` sur le WebSocket existant après chaque changement de traitement, pour que le client relise la courbe sans interroger en boucle.

### 2 · Mesure dans SuperCollider

1. **Chaîne copiée, isolée** : une copie de la chaîne de la cible (mêmes SynthDefs, variantes comprises, mêmes réglages ou réglages d'aperçu), en contournant les étages listés dans `excluded`.
2. **Excitation** : une impulsion de Dirac (un seul échantillon), à −20 dBFS. Pour une sortie : une mesure avec gauche = droite (`mid`) et une avec gauche = −droite (`side`).
3. **Capture** : 16 384 échantillons à la fréquence de la session (0,34 s à 48 kHz), enregistrés dans un tampon.
4. **Calcul** : FFT de la réponse (`Signal.fft` dans sclang, ou FFT dans le moteur Node), module en dB, normalisation par le niveau d'excitation, lissage en 1/24 d'octave, rééchantillonnage sur les `points` demandés.
5. **Deux façons de faire, à départager par un essai mesuré** :
   - **NRT (préférée)** : rendu hors temps réel (`Score.recordNRT`, scsynth `-N`) avec les SynthDefs compilées : aucun risque pour le son en direct. À mesurer : temps par calcul, disponibilité des SynthDefs compilées pour le rendu.
   - **Temps réel isolé** : groupe dédié en fin d'arbre sur le serveur en marche, bus audio privés, aucune connexion aux sorties, `RecordBuf`, puis libération. À retenir seulement si NRT est trop lent ; vérifier qu'aucun bus de sortie n'est touché et mesurer la charge CPU.
6. **Cache** par `(cible, revision, empreinte des réglages d'aperçu)`. Les aperçus arrivent au plus toutes les 150 ms (anti-rebond déjà présent côté client) ; une demande plus récente annule la précédente.
7. Objectif : moins de 250 ms par calcul sur la machine de référence. Tu relèves les temps réels et tu les écris dans le rapport.

### 3 · Côté client

1. `ResponsePanel` (et le graphe de Traitements) lisent `GET …/response` et, pendant un réglage, `POST …/response/preview`. Plus aucun calcul de réponse dans le QML.
2. Repères chiffrés, état « Chaîne neutre », résumé de la chaîne et liste des étages exclus viennent de la réponse.
3. **Suppressions**, une fois les tests de parité verts : `ChainResponse.js`, et dans `CurveMath` les fonctions de réponse en fréquence (`filterResponse`, `eqResponse`, `crossoverResponse`, `highPassResponse`, `cutoffHz`) ainsi que leurs tests ; les métadonnées `response` du catalogue qui ne servent plus. Les courbes de transfert statiques (`compressorCurve`, `limiterCurve`, `clipperCurve`) ne sont pas des réponses en fréquence : elles restent pour l'instant, à traiter de la même façon plus tard.

### 4 · Tests

- Moteur, avec scsynth : chaîne neutre plate à ±0,1 dB ; `BHiPass` 80 Hz : −3 dB à 80 Hz ±2 % ; `RHPF` mesuré sans drapeau d'approximation ; une **variante** modifiée donne une courbe différente de son traitement d'origine ; un aperçu ne modifie pas la chaîne en direct (réglages relus identiques) ; aucune écriture sur les bus de sortie pendant la mesure ; `409` moteur arrêté ; `revision` croissante ; cache touché au second appel.
- Parité de transition : sur les fixtures actuelles, écart entre la mesure et `CurveMath` relevé dans le rapport (attendu < 0,5 dB pour les biquads exacts) ; les écarts plus grands sont expliqués (ce sont les approximations qui disparaissent).
- Client : plus aucune référence à `ChainResponse.js` ni aux fonctions supprimées de `CurveMath` ; réponse plus ancienne ignorée ; état « Chaîne neutre » ; étages exclus affichés.

### 5 · Rapport attendu

Méthode retenue (NRT ou temps réel) avec les temps mesurés, écarts de parité, fichiers supprimés, routes ajoutées à `openapi.yaml` et schémas Zod.

---

# Partie 16 · Espace Mesures

## Consigne agent · Espace Mesures

Référence visuelle : **maquette 9** (`maquettes/maquette-9-mesures.png` / `.html`, composant `MaquetteMesures`).
**Préalables obligatoires** : `verification-mesures-agent.md` (M1 à M7, verdict GO / NO-GO) et `reponse-sc-agent.md` (réponse mesurée par SuperCollider).
Cadre : `systeme-de-design-scmixer.md`.

### Le besoin

Sur la capture du 4 décembre (moteur en marche), l'espace est presque inutilisable :

- l'onde avant / après n'est qu'un bandeau vide avec « Afficher l'onde en direct » ;
- la réponse en fréquence occupe tout l'écran pour une ligne plate collée en haut (échelle +6 / −60 dB), sans dire que la chaîne est neutre ;
- le spectre Master est replié dans une colonne vide ;
- les panneaux suivent la sélection de l'atelier Traitements au lieu d'avoir leur propre cible.

### Ce que tu ne fais pas

- Aucune modification de la mesure (SynthDefs d'analyse, flux d'onde, calcul du spectre, mètres).
- Aucune valeur inventée : un point non mesuré n'est pas dessiné ; une échelle ne cache pas une valeur hors cadre sans le dire.
- Pas de push ni de merge sans accord.

### 1 · Disposition (1280 × 800)

- **Ligne de contexte** sous la barre commune : « Cible » + sélecteur (sources, Master, Cue, avec identifiant et largeur en `textSecondary`) ; `Toggle` « Suivre la sélection de Traitements » (désactivé par défaut) ; à droite, résumé de la chaîne publié par le moteur (« Chaîne : **Passe-haut** 80 Hz · **Égaliseur** 3 bandes · 7 étages neutres »).
- Colonne gauche (reste de la largeur) : **Onde avant / après** (hauteur fixe 250 px) puis **Réponse en fréquence** (reste de la hauteur).
- Colonne droite (420 px) : **Spectre Master** puis **Sorties** (crête et RMS de Master et Cue, `fontMono`).
- Tous les panneaux restent détachables (`Panel`) ; leur hauteur ne dépend d'aucun autre espace.

### 2 · Onde avant / après

1. Le panneau garde sa hauteur même à l'arrêt. **État arrêté** : dans la zone de tracé, texte centré « L'onde de *cible* n'est pas collectée » et bouton principal « Afficher l'onde » ; si le moteur est arrêté, « Disponible quand le moteur tourne ».
2. **État actif** : barre « Direct ● » (contour `accent`), « Figer l'image » / « Reprendre le direct », cadence en sélecteur segmenté (1 /s · 4 /s · flux), légende par **style de trait** (avant : pointillé 1,2 px `textSecondary` ; après : plein 1,8 px `accent`), « Arrêter l'onde » à droite. Sous-titre : « *cible* · direct, 4 images/s » ou « figée à HH:MM:SS ».
3. Ligne du zéro en `line`. Tracé sur `surfaceDeep`, sans texte dans le dessin.
4. Master et Cue : le contrat ne prévoit l'onde que pour les sources (`PUT /api/sources/{id}/viz`, aucune route pour les sorties). Cible Master ou Cue : le panneau l'écrit (« L'onde n'est disponible que pour les sources ») au lieu d'un bouton inactif.
5. Erreur d'activation : bandeau `dangerBg` dans le panneau, avec le message du moteur.

### 3 · Réponse en fréquence

1. Courbe de la chaîne de la cible **mesurée par SuperCollider** (`GET …/response`, `reponse-sc-agent.md`) ; aucun calcul dans le client. Sortie : courbes M (`accent`) et S (`bandHigh`). Étages non linéaires exclus de la mesure cités sous le graphe (`excluded`).
2. **Échelle ajustée** par défaut (`ResponseScale.js`) : la courbe occupe la hauteur utile ; le haut et le bas sont toujours libellés ; le 0 dB en trait `controlBorder` 1,5 px. Sélecteur segmenté à droite : Ajustée · ±12 dB · ±24 dB · +6 / −60. L'échelle choisie est écrite dans le sous-titre (« échelle +12 / −30 dB, ajustée à la courbe »).
3. **Repères chiffrés** aux points remarquables publiés par le moteur (`marks`) : fréquence de coupure à −3 dB des filtres, sommets des bosses (« −3 dB · 80 Hz », « +4 dB · 3 kHz »), en `fontMono` 11, point de 4 px.
4. **Chaîne neutre** : le graphe se réduit (hauteur minimale 140 px) et affiche « Chaîne neutre : aucun étage ne modifie la réponse de *cible* » ; plus de légende « 0 dB · Chaîne » sur deux lignes confondues.
5. **Aperçu** pendant un réglage dans Traitements (`POST …/response/preview`) : courbe en pointillé `stateWarn`, légende « aperçu pendant un réglage ».
6. Valeur hors cadre en échelle fixe : flèche au bord du graphe avec la valeur (« ▲ +14 dB »).
7. Survol : fréquence et gain sous le pointeur (`fontMono`), ligne verticale `line`.

### 4 · Spectre Master et sorties

1. Panneau **déplié par défaut**. Analyse arrêtée : zone de tracé vide avec « Analyse arrêtée » et bouton principal « Démarrer l'analyse ».
2. Analyse en cours : « Analyse ● » (contour `accent`) qui l'arrête ; sélecteur M / S · G / D ; à droite « tiers d'octave · 15 Hz » (valeurs publiées par le moteur) ; légende : barres M (`accent` 50 %), ligne S (`bandHigh` 2 px), **crête maintenue** (trait `textPrimary` 1,5 px au-dessus de chaque barre).
3. Graduation 0 à −96 dB par pas de 24 ; fréquences 31, 125, 500, 2k, 8k, 16k.
4. Bloc **Sorties** : Master et Cue, crête et RMS en `fontMono` (données des mètres existants) ; « — » quand non mesuré.

### 5 · Tests

- Qt Quick Test : cible propre (Mesures sur vlc pendant que Traitements est sur Master) ; « Suivre la sélection » ; états arrêté / actif / figé de l'onde ; réponse : échelle ajustée, chaîne neutre réduite, repères, valeur hors cadre, aperçu ; spectre déplié par défaut, états arrêté / en cours.
- `ResponseScale` : cas de `verification-mesures-agent.md` V5.
- Captures comparées à la maquette 9, moteur en marche et arrêté.

### Décisions

- **Confirmé le 5 décembre** : échelle de la réponse « Ajustée » par défaut ; réponse en fréquence mesurée par SuperCollider dès maintenant (`reponse-sc-agent.md`).
- Constat : l'onde n'existe que pour les sources (pas de route pour Master et Cue).

À confirmer :

- Onde de Master et Cue : à ajouter côté moteur, ou rester aux sources.

---

# Partie 17 · Vue Couloirs (mastering multipiste)

## Consigne agent · Vue Couloirs (mastering multipiste)

Référence visuelle : **maquette 10** (`MaquetteCouloirs`, `maquettes/maquette-10-couloirs.html` / `.png`).
**Définitions qui font foi** : section **Couloirs** du design system (`design-system/couloirs.md`). Vocabulaire, limites, couleurs de bande, états de carte et règles de mutation y sont figés : tu ne les réinterprètes pas ; un cas non couvert se signale à l'utilisateur.
Cadre : `systeme-de-design-scmixer.md` ; règle des mutations reprise de `deplacement-blocs-agent.md`.

### Le besoin

Faire du mastering multipiste en temps réel : plusieurs sources, ou un signal découpé en bandes, chacune avec sa chaîne de traitements SCMixer et de VST3, vers Master, Cue ou des couloirs de bus. Représentation en couloirs horizontaux où l'on dépose des étapes, à la manière des chaînes d'effets d'Ableton.

Décisions de l'utilisateur : 6 bandes au maximum par répartiteur ; filtres LR4 par défaut ; redécoupage d'une bande permis ; un couloir peut aller vers plusieurs destinations ; couloirs de bus voulus ; VST3 sur toute largeur de canaux ; inserts VST3 enregistrés dans la session ; Master et Cue deviennent des couloirs de sortie.

### Ce que tu ne fais pas

- Tu ne modifies pas les algorithmes des traitements existants (SynthDefs des étages, valeurs par défaut).
- Tu ne changes pas le traitement des étages de sortie : la chaîne de Master et Cue devient un couloir de sortie, avec les mêmes étages et réglages.
- Pas de push ni de merge sans accord ; une branche par lot, commits en français à l'impératif.

### État de départ (mesuré sur `main@b8114b4`)

- Chaînes **fixes** : `SOURCE_STAGES = ['mix','input','inputCompressor','eq','hp','lp','pitch','smoothing']`, `OUTPUT_STAGES = ['mix','eq','infraHpf','sideHpf','clipper','compressor','limiter']` (`engine/src/contract/schemas.js`) ; routes `/api/sources/{id}/processing/{stage}`.
- Multibande seulement dans `bandCompressor` : trois bandes fixes, répartition LR4 par cascades (`CROSSOVER_CASCADES = ['lowLp','midHp','midLp','highHp']`, deux UGens en série par cascade).
- Inserts VST3 temporaires, stéréo, placés avant `mix` (`panneau-vst3-agent.md`).
- Topologie relue dans scsynth : `GET /api/{sources|outputs}/{id}/processing-graph`.

### Lot 0 · Vérification

Relève et écris dans le rapport : la façon dont sclang construit et ordonne aujourd'hui les nœuds d'une source ; ce qui, dans le moteur et le client, suppose la liste fixe d'étages (recherche de `SOURCE_STAGES`, des clés d'étage en dur côté QML) ; la gestion actuelle des bus privés ; le coût CPU d'une cascade LR4 par canal. Verdict GO / NO-GO pour chaque lot suivant.

### Lot 1 · Modèle de couloir dans le moteur

1. Nouveau modèle de session `lanes[]` : `{ id, kind: "source" | "bus" | "output", sourceId?, outputId?, name, steps[], destinations[] }`. Une étape : `{ id, type: "processing" | "vst3" | "splitter" | "sum" | "selector", bypass, … }` avec, selon le type, `stage` + `model` (+ `variantId`), `plugin`, `bands[]`, `pointB`. Une bande : `{ id, fromHz, toHz, steps[], splitter? }` (niveau 2 au plus).
2. **Migration** : la chaîne fixe actuelle de chaque source devient un couloir de source dont les étapes reprennent l'ordre et les réglages de `SOURCE_STAGES` ; Master et Cue deviennent deux couloirs de sortie dont les étapes reprennent `OUTPUT_STAGES` et dont la destination est leurs canaux physiques actuels ; destination initiale de chaque source = le couloir de sa sortie actuelle. Une session ancienne se recharge sans perte ; test dédié.
3. Identifiants d'étape stables, jamais réutilisés ; `revision` par couloir.
4. Les routes `/api/sources/{id}/processing/{stage}` et `/api/outputs/{output}/processing/{stage}` existantes restent valides (elles adressent l'étape correspondante) jusqu'à la fin de la refonte de l'interface.
5. Contrat (`openapi.yaml`, Zod) : `GET /api/lanes`, `GET /api/lanes/{id}`, événement WebSocket `lanes.changed { laneId, revision }`.

### Lot 2 · Mutations

`POST /api/lanes/{id}/steps` (insérer : type, modèle ou plugin, position `after`), `PATCH /api/lanes/{id}/steps/{stepId}` (déplacer, contourner, réglages), `DELETE …/steps/{stepId}`, `PUT /api/lanes/{id}/destinations`, `POST/DELETE /api/lanes/{id}/steps/{stepId}/cuts` (ajouter ou retirer une coupure d'un répartiteur), `POST /api/lanes` (couloir de bus), `DELETE /api/lanes/{id}` (bus seulement).

- Chaque mutation renvoie l'état **demandé** puis publie la topologie **confirmée** ; un échec renvoie le message du moteur. L'inverse de chaque mutation est disponible pour l'annulation.
- Les limites de `couloirs.md` § 2 sont vérifiées **par le moteur** (codes d'erreur explicites : `MAX_BANDS`, `MAX_DEPTH`, `SUM_REQUIRED`, `CYCLE`, `NO_DESTINATION`) et publiées pour que l'interface désactive l'action avant le dépôt (`GET /api/lanes/limits`).
- Pendant une mutation, aucune coupure audible au-delà de ce que le moteur garantit aujourd'hui pour un changement de modèle ; mesure et décris le comportement dans le rapport.

### Lot 3 · Répartiteur générique et somme

- SynthDefs de répartition pour 2 à 6 bandes, filtres **LR4** (même principe que les cascades du multibande actuel), largeur de canaux de la source ; une bande = un bus privé.
- Somme : addition des bandes ; avec LR4 la somme est plate en amplitude, sans compensation ; si d'autres pentes sont publiées un jour, la compensation est documentée dans le dictionnaire des paramètres.
- Redécoupage : un répartiteur dans une bande (niveau 2), refusé au-delà.
- Coupures par défaut : `couloirs.md` § 2.

### Lot 4 · VST3 dans un couloir ou une bande

1. Étape `vst3` insérable à n'importe quelle position d'un couloir (source, bus ou sortie) ou d'une bande, en reprenant le mécanisme d'insert existant (hôte, retour, états `opening`, `active`, `unresponsive`, `failed`, `missing`, `ejected`).
2. **Toute largeur de canaux** : l'hôte ouvre le plugin avec la disposition de bus du couloir (2, 4, 8… canaux). Un plugin qui ne la prend pas en charge est refusé (`VST3_LAYOUT`) avec la disposition qu'il accepte.
3. **Enregistrement dans la session** : référence du plugin (identifiant de classe VST3, chemin, nom), état du plugin (chunk ou état de processeur et de contrôleur), contournement, position. Au rechargement : réouverture et restauration de l'état ; plugin absent → étape en état `missing` à sa place, couloir intact, signal qui la contourne ; l'utilisateur peut la retirer ou la remplacer.
4. La règle actuelle « inserts temporaires, non enregistrés » est levée par ce lot ; `panneau-vst3-agent.md` est à mettre à jour en même temps (bandeau « Inserts temporaires » retiré).

### Lot 5 · Couloirs de bus, couloirs de sortie et destinations

Couloir de bus = somme des envois reçus ; couloirs de sortie Master et Cue = somme des envois reçus, chaîne de sortie, canaux physiques ; destinations multiples avec niveau et muet ; un couloir de sortie n'envoie que vers des canaux physiques ; détection des cycles côté moteur (`CYCLE`) ; ordre d'exécution SC calculé par le moteur (sources, puis bus selon leurs dépendances, puis sorties). La copie Master → Cue existante devient une action sur le couloir Cue.

### Lot 6 · Mesures

Vumètres par couloir, par bande et par destination ; réduction de gain des étapes dynamiques ; indice `instrumented` pour l'état des rails. Mêmes flux que les mètres existants.

### Lot 7 · Interface

Vue **Traitements › Couloirs**, à côté de *Réglages* et *Graphe audio*, conforme à la maquette 10 et à `couloirs.md` :

1. Couloirs dans l'ordre publié ; sous-couloirs en retrait (12 px par niveau) avec les couleurs de bande du § 5 ; intertitres « Bus » et « Sorties ».
2. Cartes d'étape et leurs six états (§ 4) ; sélection → réglages et fiche DSP dans le panneau existant.
3. Colonne Sortie : gélules empilées, menu « Destinations » (cases Master, Cue, couloirs de bus ; niveau ; muet ; destinations interdites grisées avec leur raison).
4. Bibliothèque à gauche, glisser-déposer avec barre d'insertion et vignette ; actions interdites désactivées avant le dépôt, avec leur raison.
5. « + Nouveau couloir » : couloir de bus (une source a déjà son couloir).
6. Aucune position, aucun type, aucun nombre de bandes en dur dans le QML : tout vient de `GET /api/lanes` et de `GET /api/lanes/limits`. Rendu `Shape` + `CurveRenderer`, texte jamais sous 11 px.

### Tests

- Moteur : migration d'une session ancienne (sources et sorties) ; VST3 sur 8 canaux et refus d'une disposition non prise en charge ; inserts VST3 relus au rechargement, plugin absent en `missing` sans casser le couloir ; insertion, déplacement, retrait, contournement et annulation ; 2 à 6 bandes ; refus à 7 (`MAX_BANDS`) ; redécoupage au niveau 2, refus au niveau 3 (`MAX_DEPTH`) ; somme créée avec le répartiteur et non supprimable seule ; somme LR4 plate à ±0,1 dB (mesure de réponse de `reponse-sc-agent.md`) ; destinations multiples ; cycle refusé ; ordre d'exécution avec bus ; mutation refusée → topologie inchangée.
- Interface : vue construite depuis une topologie de test sans aucune donnée en dur ; états de carte ; actions désactivées avec raison ; couleurs de bande pour 2 à 6 bandes ; sous-bandes à la couleur du parent ; captures comparées à la maquette 10.

### Décisions

- **Confirmé le 5 décembre** : VST3 sur toute largeur de canaux ; inserts VST3 enregistrés dans la session ; Master et Cue en couloirs de sortie.

---

# Partie 18 · Référence du système de design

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

- **Espaces par activité** : Mixage, Traitements, Dictionnaire DSP, Mesures, Session, Diagnostic, Effets VST3, plus les espaces personnels. Le Dictionnaire DSP est une référence de lecture (fiche DSP de chaque étage) ; le Diagnostic ne garde que *Moteur et journal* et *API*. Onglet actif : fond `accent`, texte `surfaceBase`.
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
| `CodeView` | code SuperCollider, formule d'une variante, exemple d'aide | `fontMono` 11,5–12 ; numéros de ligne ; **jamais de retour à la ligne** (défilement horizontal) ; coloration `codeComment` / `codeString` / `codeNumber` / `codeIdent` ; plage de lignes mise en valeur en `selectionZone3` + filet `accent` ; « Copier » |
| `MonoLine` | ligne de journal | colonnes heure (96 px, `textSecondary`) · pastille de source · message `fontMono` 12 ; coupure **aux mots** seulement, espaces de tête conservés ; couleur réservée au service (`accent`) et aux erreurs (`stateDangerText`) |
| Fiche DSP (`DspSheetView`) | détail d'un étage | intégrée au Dictionnaire DSP, détachable ; onglets soulignés dans cet ordre : Réglages et fonctions · Code · Variantes · Notes · Aide · Graphe (toujours le dernier) ; un onglet sans données affiche un état vide qui dit pourquoi, jamais une liste vide |
| Groupe d'incidents | liste d'échecs répétitifs (incidents VST3…) | regroupement par cause publiée par le moteur, puis par dossier ; compteur et action groupée (« Exclure les 58… ») ; détail technique replié ; avertissement sur le voyant, pas sur le texte |
| `RecordStatus` | prise en cours | voyant `recActive`, « REC », durée `fontMono`, bouton Arrêter ; présent dans la barre commune et dans Session |

Créer un composant commun dès qu'un motif sert **deux fois**, pas avant. Un composant lit des rôles, émet des intentions (`moved`, `toggled`, `bypassToggled`) et n'appelle jamais l'API lui-même.

### 7 · Graphes et visualisations

- Fond `surfaceDeep`, quadrillage `line`, graduations `fontGraph` `textSecondary`, 0 dB en trait plus épais.
- **Échelle** : une réponse en fréquence s'affiche par défaut à **échelle ajustée** à la courbe confirmée (haut et bas toujours libellés), avec des échelles fixes au choix ; une valeur hors cadre est signalée au bord. Une courbe neutre réduit le graphe et le dit en clair (« Chaîne neutre… »).
- **Un graphe de mesure ne se replie jamais à vide** : arrêté, il garde sa place et affiche ce qui manque et le bouton qui le lance (« Démarrer l'analyse », « Afficher l'onde »).
- **Repères chiffrés** aux points remarquables (coupure à −3 dB, sommets) en `fontMono` 11, plutôt qu'une lecture à l'œil.
- Plusieurs tracés : distingués par **le style de trait** autant que par la couleur (somme en trait plein 2,5 px `textPrimary`, bandes en pointillé dans leur couleur ; avant / après en `signalPre` pointillé / `signalPost` plein).
- Poignées : disque de 9 px de rayon dans la couleur de la bande, lettre en `onAccent`.
- **Graphe audio : le rendu ne sait rien de SCMixer.** La structure (groupes, ordre d'exécution, nœuds, bus, sommes) est imposée par SuperCollider ; l'interface la représente sans en figer quoi que ce soit. Le dessin se déduit des bus lus et écrits : bus suivi par des nœuds successifs d'un groupe = rail horizontal ; bus à plusieurs écrivains = rail vertical relié par des traits orthogonaux, un point par connexion ; bus privé relu plus loin = dérivation ; écriture sur une sortie du serveur = puce terminale ; cycle = retour pointillé marqué.
- Aucun nom d'étape, de type, de sortie ou de SynthDef dans le code du graphe ; aucun nombre fixe de colonnes, rangées ou rails ; dimensions en tokens. Les indices publiés par le moteur (`kind`, `alignKey`, `instrumented`, libellés, liens) améliorent la lecture mais restent facultatifs : sans eux, le graphe reste juste.
- Activité : son détecté = trait plein 3 px `stateOk` ; silence mesuré = trait plein 2 px `controlBorder` ; non mesuré = pointillé. Niveaux de détail *Groupes · Nœuds · Détail* ; le texte ne rétrécit jamais. Légende générée à partir de ce qui est affiché.
- **Vue Couloirs** : vocabulaire (couloir, étape, répartiteur, bande, sous-couloir, somme, sélecteur A/B, destination), limites (6 bandes, LR4, 2 niveaux, somme obligatoire, pas de cycle), états de carte et couleurs de bande figés dans la section **Couloirs** du design system (`couloirs.md`), qui fait foi.
- **Graphe d'une SynthDef (onglet Graphe de la fiche DSP)** : convention de l'écosystème SC (hsc3-dot, scalacollider-dot). UGen = case à compartiments (ports d'entrée nommés en haut, `index_nom` et taux au milieu, sorties en bas) ; contrôle = trapèze « nom : défaut » ; constante écrite dans le port, sans nœud ; sens de haut en bas dans l'ordre d'exécution ; taux lu à la couleur **et** au trait (`ar` plein `controlBorder`, `kr` tirets `nodeSynth`, `ir` pointillés, `dr` tirets longs `stateWarn`). Données lues par le moteur dans la SynthDef compilée, jamais reconstruites depuis le code ; UGens de l'étage dans une zone `selectionZone2`, le reste estompé.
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

- **Texte technique** (message brut, commande, chemin, JSON) : jamais en vue principale ni en rouge ; replié sous « Détail » ou « JSON brut », en `fontMono` `textSecondary`. Le QML ne lit pas le texte d'un message pour en tirer une cause : le moteur publie une clé et un libellé.
- **Bouton indisponible** : bordure pointillée `controlBorder`, texte `textSecondary`, et la raison écrite à côté.

### 9 · Interaction et accessibilité

- Tout élément interactif : focus clavier visible (`focusRing` 2 px) et `Accessible.name`.
- Clavier : Tab dans un ordre logique ; flèches pour passer d'un étage, d'une bande ou d'un nœud au voisin ; Entrée pour ouvrir ; Échap pour annuler une saisie ou fermer un volet.
- Raccourcis globaux : Panic et arrêt de prise, valables dans toutes les fenêtres.
- Une seule action principale par zone ; une action destructive se confirme et dit ce qu'elle touche.
- À 355 px : les commandes d'urgence et d'arrêt restent sur la première ligne, le reste passe dessous ou en liste.

### 10 · Textes

- Français, phrases courtes, vocabulaire de studio : « Coupure », « Contournement », « Envoi Cue », « Copier Master → Cue ».
- Boutons : verbe à l'infinitif (« Arrêter la prise », « Réinitialiser la source »).
- Valeurs : unité toujours affichée, point décimal quelle que soit la langue du système (décision du 24 décembre 2026) (« −3.2 dB », « 1.00 kHz »), signe moins typographique.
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
