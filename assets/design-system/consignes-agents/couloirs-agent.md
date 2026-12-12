# Consigne agent · Vue Couloirs (mastering multipiste)

Référence visuelle : **maquette 10** (`MaquetteCouloirs`, `maquettes/maquette-10-couloirs.html` / `.png`).
**Définitions qui font foi** : section **Couloirs** du design system (`design-system/couloirs.md`). Vocabulaire, limites, couleurs de bande, états de carte et règles de mutation y sont figés : tu ne les réinterprètes pas ; un cas non couvert se signale à l'utilisateur.
> **12 décembre 2026** : la présentation de la vue est remplacée par la carte de nœuds. Suivre `carte-couloirs-agent.md` et `design-system/couloirs.md` § 9 pour tout ce qui s'affiche ; les lots moteur ci-dessous restent valables.

Cadre : `systeme-de-design-scmixer.md` ; règle des mutations reprise de `deplacement-blocs-agent.md`.

## Le besoin

Faire du mastering multipiste en temps réel : plusieurs sources, ou un signal découpé en bandes, chacune avec sa chaîne de traitements SCMixer et de VST3, vers Master, Cue ou des couloirs de bus. Représentation en couloirs horizontaux où l'on dépose des étapes, à la manière des chaînes d'effets d'Ableton.

Décisions de l'utilisateur : 6 bandes au maximum par répartiteur ; filtres LR4 par défaut ; redécoupage d'une bande permis ; un couloir peut aller vers plusieurs destinations ; couloirs de bus voulus ; VST3 sur toute largeur de canaux ; inserts VST3 enregistrés dans la session ; Master et Cue deviennent des couloirs de sortie.

## Ce que tu ne fais pas

- Tu ne modifies pas les algorithmes des traitements existants (SynthDefs des étages, valeurs par défaut).
- Tu ne changes pas le traitement des étages de sortie : la chaîne de Master et Cue devient un couloir de sortie, avec les mêmes étages et réglages.
- Pas de push ni de merge sans accord ; une branche par lot, commits en français à l'impératif.

## État de départ (mesuré sur `main@b8114b4`)

- Chaînes **fixes** : `SOURCE_STAGES = ['mix','input','inputCompressor','eq','hp','lp','pitch','smoothing']`, `OUTPUT_STAGES = ['mix','eq','infraHpf','sideHpf','clipper','compressor','limiter']` (`engine/src/contract/schemas.js`) ; routes `/api/sources/{id}/processing/{stage}`.
- Multibande seulement dans `bandCompressor` : trois bandes fixes, répartition LR4 par cascades (`CROSSOVER_CASCADES = ['lowLp','midHp','midLp','highHp']`, deux UGens en série par cascade).
- Inserts VST3 temporaires, stéréo, placés avant `mix` (`panneau-vst3-agent.md`).
- Topologie relue dans scsynth : `GET /api/{sources|outputs}/{id}/processing-graph`.

## Lot 0 · Vérification

Relève et écris dans le rapport : la façon dont sclang construit et ordonne aujourd'hui les nœuds d'une source ; ce qui, dans le moteur et le client, suppose la liste fixe d'étages (recherche de `SOURCE_STAGES`, des clés d'étage en dur côté QML) ; la gestion actuelle des bus privés ; le coût CPU d'une cascade LR4 par canal. Verdict GO / NO-GO pour chaque lot suivant.

## Lot 1 · Modèle de couloir dans le moteur

1. Nouveau modèle de session `lanes[]` : `{ id, kind: "source" | "bus" | "output", sourceId?, outputId?, name, steps[], destinations[] }`. Une étape : `{ id, type: "processing" | "vst3" | "splitter" | "sum" | "selector", bypass, … }` avec, selon le type, `stage` + `model` (+ `variantId`), `plugin`, `bands[]`, `pointB`. Une bande : `{ id, fromHz, toHz, steps[], splitter? }` (niveau 2 au plus).
2. **Migration** : la chaîne fixe actuelle de chaque source devient un couloir de source dont les étapes reprennent l'ordre et les réglages de `SOURCE_STAGES` ; Master et Cue deviennent deux couloirs de sortie dont les étapes reprennent `OUTPUT_STAGES` et dont la destination est leurs canaux physiques actuels ; destination initiale de chaque source = le couloir de sa sortie actuelle. Une session ancienne se recharge sans perte ; test dédié.
3. Identifiants d'étape stables, jamais réutilisés ; `revision` par couloir.
4. Les routes `/api/sources/{id}/processing/{stage}` et `/api/outputs/{output}/processing/{stage}` existantes restent valides (elles adressent l'étape correspondante) jusqu'à la fin de la refonte de l'interface.
5. Contrat (`openapi.yaml`, Zod) : `GET /api/lanes`, `GET /api/lanes/{id}`, événement WebSocket `lanes.changed { laneId, revision }`.

## Lot 2 · Mutations

`POST /api/lanes/{id}/steps` (insérer : type, modèle ou plugin, position `after`), `PATCH /api/lanes/{id}/steps/{stepId}` (déplacer, contourner, réglages), `DELETE …/steps/{stepId}`, `PUT /api/lanes/{id}/destinations`, `POST/DELETE /api/lanes/{id}/steps/{stepId}/cuts` (ajouter ou retirer une coupure d'un répartiteur), `POST /api/lanes` (couloir de bus), `DELETE /api/lanes/{id}` (bus seulement).

- Chaque mutation renvoie l'état **demandé** puis publie la topologie **confirmée** ; un échec renvoie le message du moteur. L'inverse de chaque mutation est disponible pour l'annulation.
- Les limites de `couloirs.md` § 2 sont vérifiées **par le moteur** (codes d'erreur explicites : `MAX_BANDS`, `MAX_DEPTH`, `SUM_REQUIRED`, `CYCLE`, `NO_DESTINATION`) et publiées pour que l'interface désactive l'action avant le dépôt (`GET /api/lanes/limits`).
- Pendant une mutation, aucune coupure audible au-delà de ce que le moteur garantit aujourd'hui pour un changement de modèle ; mesure et décris le comportement dans le rapport.

## Lot 3 · Répartiteur générique et somme

- SynthDefs de répartition pour 2 à 6 bandes, filtres **LR4** (même principe que les cascades du multibande actuel), largeur de canaux de la source ; une bande = un bus privé.
- Somme : addition des bandes ; avec LR4 la somme est plate en amplitude, sans compensation ; si d'autres pentes sont publiées un jour, la compensation est documentée dans le dictionnaire des paramètres.
- Redécoupage : un répartiteur dans une bande (niveau 2), refusé au-delà.
- Coupures par défaut : `couloirs.md` § 2.

## Lot 4 · VST3 dans un couloir ou une bande

1. Étape `vst3` insérable à n'importe quelle position d'un couloir (source, bus ou sortie) ou d'une bande, en reprenant le mécanisme d'insert existant (hôte, retour, états `opening`, `active`, `unresponsive`, `failed`, `missing`, `ejected`).
2. **Toute largeur de canaux** : l'hôte ouvre le plugin avec la disposition de bus du couloir (2, 4, 8… canaux). Un plugin qui ne la prend pas en charge est refusé (`VST3_LAYOUT`) avec la disposition qu'il accepte.
3. **Enregistrement dans la session** : référence du plugin (identifiant de classe VST3, chemin, nom), état du plugin (chunk ou état de processeur et de contrôleur), contournement, position. Au rechargement : réouverture et restauration de l'état ; plugin absent → étape en état `missing` à sa place, couloir intact, signal qui la contourne ; l'utilisateur peut la retirer ou la remplacer.
4. La règle actuelle « inserts temporaires, non enregistrés » est levée par ce lot ; `panneau-vst3-agent.md` est à mettre à jour en même temps (bandeau « Inserts temporaires » retiré).

## Lot 5 · Couloirs de bus, couloirs de sortie et destinations

Couloir de bus = somme des envois reçus ; couloirs de sortie Master et Cue = somme des envois reçus, chaîne de sortie, canaux physiques ; destinations multiples avec niveau et muet ; un couloir de sortie n'envoie que vers des canaux physiques ; détection des cycles côté moteur (`CYCLE`) ; ordre d'exécution SC calculé par le moteur (sources, puis bus selon leurs dépendances, puis sorties). La copie Master → Cue existante devient une action sur le couloir Cue.

## Lot 6 · Mesures

Vumètres par couloir, par bande et par destination ; réduction de gain des étapes dynamiques ; indice `instrumented` pour l'état des rails. Mêmes flux que les mètres existants.

## Lot 7 · Interface

Vue **Traitements › Couloirs**, à côté de *Réglages* et *Graphe audio*, conforme à la maquette 10 et à `couloirs.md` :

1. Couloirs dans l'ordre publié ; sous-couloirs en retrait (12 px par niveau) avec les couleurs de bande du § 5 ; intertitres « Bus » et « Sorties ».
2. Cartes d'étape et leurs six états (§ 4) ; sélection → réglages et fiche DSP dans le panneau existant.
3. Colonne Sortie : gélules empilées, menu « Destinations » (cases Master, Cue, couloirs de bus ; niveau ; muet ; destinations interdites grisées avec leur raison).
4. Bibliothèque à gauche, glisser-déposer avec barre d'insertion et vignette ; actions interdites désactivées avant le dépôt, avec leur raison.
5. « + Nouveau couloir » : couloir de bus (une source a déjà son couloir).
6. Aucune position, aucun type, aucun nombre de bandes en dur dans le QML : tout vient de `GET /api/lanes` et de `GET /api/lanes/limits`. Rendu `Shape` + `CurveRenderer`, texte jamais sous 11 px.

## Tests

- Moteur : migration d'une session ancienne (sources et sorties) ; VST3 sur 8 canaux et refus d'une disposition non prise en charge ; inserts VST3 relus au rechargement, plugin absent en `missing` sans casser le couloir ; insertion, déplacement, retrait, contournement et annulation ; 2 à 6 bandes ; refus à 7 (`MAX_BANDS`) ; redécoupage au niveau 2, refus au niveau 3 (`MAX_DEPTH`) ; somme créée avec le répartiteur et non supprimable seule ; somme LR4 plate à ±0,1 dB (mesure de réponse de `reponse-sc-agent.md`) ; destinations multiples ; cycle refusé ; ordre d'exécution avec bus ; mutation refusée → topologie inchangée.
- Interface : vue construite depuis une topologie de test sans aucune donnée en dur ; états de carte ; actions désactivées avec raison ; couleurs de bande pour 2 à 6 bandes ; sous-bandes à la couleur du parent ; captures comparées à la maquette 10.

## Décisions

- **Confirmé le 5 décembre** : VST3 sur toute largeur de canaux ; inserts VST3 enregistrés dans la session ; Master et Cue en couloirs de sortie.
