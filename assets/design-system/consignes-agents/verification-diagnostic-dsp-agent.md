# Consigne agent · Vérification de l'adhérence et corrections préalables (Diagnostic, Dictionnaire DSP, fiche DSP, incidents VST3)

À faire **avant** les consignes d'implémentation `diagnostic-dictionnaire-dsp-agent.md` (maquettes 7 à 8 quater) et `incidents-vst3-agent.md` (maquette 5 bis). Même méthode que `verification-restructuration-agent.md` : tu mesures, tu corriges ce qui empêche la refonte, tu rends un verdict GO / NO-GO par étape.

État mesuré sur `main` (b8114b4, 4 décembre 2026). Le catalogue VST3 (onglets Effets, Incidents…) et l'onglet Graphe de la fiche DSP **ne sont sur aucune branche du dépôt**. Pousse-les avant de commencer, ou applique les contrôles V8 et V9 sur ta copie locale.

## Ce que tu ne fais pas

- Pas de changement visuel dans cette passe (sauf effets de bord inévitables, à signaler) : tu déplaces et découpes, la refonte vient après.
- Pas de changement du traitement du son, des SynthDefs ni de la logique des variantes.
- Pas de push ni de merge sans accord.

## 1 · Mesures (relevées ; à refaire après tes corrections)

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

## 2 · Corrections préalables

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

## 3 · Contrôles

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

## 4 · Verdict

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
