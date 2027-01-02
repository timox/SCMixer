# Circuit : modèle objet et API d'atelier

Un circuit existe dès sa conception, avant sa présentation et sa fabrication.
Le contrat OpenAPI 3.1 reprend le modèle objet et les recherches de l'atelier.
Il n'introduit ni second moteur DSP ni second document éditable.

| Objet | Responsabilité | État dans ce jalon |
|---|---|---|
| Circuit, Input, Output, ProcessingGraph | Frontières, traitement et routage | Vue métier HTTP dérivée du document canonique |
| ComponentDefinition, ComponentInstance, Parameter | Identité, définition et valeurs propres à chaque instance | Lecture et insertion par API, modification et retrait par identité |
| Port, Connection, WetDry, ParameterBinding | Routes, points Dry/Wet, dépendances de contrôle déclarés | Dosage Wet/Dry insérable et réglable via les commandes existantes ; ports auxiliaires génériques à compléter |
| Signal, AnalysisContract, ModulationContract, Capabilities | Flux, mesures séparées, génération, contraintes numériques et temporelles | Modèle documenté ; les capacités non déclarées ne sont pas inventées |
| PublicInterface, Presentation | Contrôles publics puis dessin, sans copie des valeurs | Interface locale native et sélection partielle du circuit ; panneaux réutilisables depuis la maquette existante |
| ComponentPublication | Sous-circuit publié et dépendances versionnées | Contrat cible, publication non implémentée |
| CircuitSupervisor | Autorité d'édition avant compilation et événements | Contrôle du document ; pas d'éjection audio à chaud |
| BuildTarget, BuildRequest, BuildJob, QualificationReport | Raccordements externes et fabrication sur révision validée | Contrat cible, sans nouveau moteur de fabrication |

Pour les variantes SC-DSP, `Parameter.id` est le nom déclaré de la variable :
le même identifiant sert dans `parameterValues`, les commandes de modification
et les références de `ParameterBinding`. Les adresses internes `mxVarN` du
plan portable, des commandes de couloir et des maquettes restent inchangées.

## Exercice quatre bandes — uniquement dans Swagger

Le service HTTP existant écoute sur 127.0.0.1:3100 par défaut ; le port
SCMIXER_ENGINE_PORT permet de choisir une autre valeur. Le moteur audio
peut rester arrêté. Ouvrir http://127.0.0.1:3100/swagger. Tous les corps de
requête sont proposés dans Swagger ; aucun script de construction n'est
nécessaire. Chaque commande utilise la révision retournée par la précédente.

1. `createCircuit` — POST /api/models/circuits : choisir « circuit VST3 vide ».
   Relever id, revision et processingGraph.routing[0].id.
2. `insertCircuitComponent` — POST /api/models/{id}/circuit/components :
   choisir « répartiteur quatre bandes » (coupures explicites 80, 800 et 8000 Hz,
   exemple de conception à 48 kHz). Renseigner la révision, le nœud de transit
   et le port out. Relever les quatre splitter.bands[].portId.
3. `listFaustPrimitives` — GET /api/components/primitives : consulter les
   signatures typées des quatre fonctions temporelles et des trois opérateurs
   existants de Faust (max, modulo, union).
   `publishFaustComposition` — POST /api/components/compositions : choisir
   l'exemple Micro-silences. Le corps décrit 17 instances de primitives, leurs
   connexions, les deux canaux et les cinq paramètres en millisecondes.
   Le superviseur refuse un cycle (409) ou un port incompatible (400).
   Relever l'identifiant de la définition publiée ; il est également accessible
   via `readComponentDefinition` et dans le catalogue GET /api/parameters.
   Aucune définition Micro-silences prédéfinie ne subsiste à côté de ce graphe.
4. Répéter `insertCircuitComponent` avec les quatre exemples « micro-silences
   bande 1 à 4 ». Renseigner le répartiteur, son port de bande et la révision
   courante. Remplacer ID_RETOUR_COMPOSITION par l'identifiant obtenu à l'étape 3.
   Quatre instances référencent la même définition.
5. Pour chaque branche insérer explicitement « dosage Wet/Dry » avec after =
   sortie out du traitement et dry = port de bande du répartiteur. Le dosage
   100 % préserve le silence demandé. La commande utilise le sélecteur SCMixer
   existant, non un nouveau mixeur. Le point Dry est le signal de la bande,
   jamais le signal large bande. Les références hors couloir ou en aval sont
   refusées.
6. `readCircuit` — GET /api/models/{id}/circuit : quatre définitions (répartiteur,
   micro-silences, dosage, somme), dix instances et dix-neuf connexions.
   `readCircuitComponent` lit une instance et sa définition.
7. `editCircuitComponent` — PATCH /api/models/{id}/circuit/components/{componentId}
   : modifier y de 5 à 12 ms sur une seule instance et vérifier que les autres
   sont intactes. Le dosage se règle avec values.wetPct ; remettre 100 % pour
   conserver des silences complets. Une révision obsolète donne HTTP 409.
8. `removeCircuitComponent` — DELETE /api/models/{id}/circuit/components/{componentId}?revision=...
   : retirer d'abord le dosage, puis la transformation de la première bande.
   Vérifier les identités et réglages intacts des trois autres branches.

Le test d'intégration utilise le **client Swagger officiel livré par
swagger-ui-dist** : résolution de la spécification OpenAPI complète, puis
exécution par operationId des opérations effectivement publiées. Il lit les
exemples du document et transmet les références retournées par les commandes.
Aucun accès au stockage, constructeur interne ou circuit préassemblé. Ce test
contrôle le contrat et le fonctionnement HTTP, pas le rendu HTML dans un navigateur.

Le DSP temporel de l'exercice utilise ba.period (bibliothèque Faust
basics.lib), une conversion explicite du temps en échantillons, des fenêtres
circulaires réunies par une union logique et une porte commune aux deux
canaux. Les paramètres sont cycleMs, y et une position par silence t0…t(x-1).
Le nombre x correspond au nombre de fenêtres du graphe interne : modifier
la composition (nombre de fenêtres, de positions, connexions d'union) et
publier une nouvelle définition. Les instances conservent leurs valeurs
propres. La bibliothèque de variantes existante conserve le manifeste
immuable ; l'instantané référencé par une instance voyage dans le profil
portable pour permettre à la fabrication existante de reconstruire la source
sans dépendre de la machine d'édition ni copier du code Faust. La source
des primitives reste uniquement `engine/faust/temporal.lib`.
La publication valide le graphe typé ; la compilation Faust et la
qualification hôte sont des étapes distinctes. Les primitives audio et de
contrôle exposées dans ce premier périmètre ne sont pas un nouveau moteur
temps réel.
Aucune compensation, limiteur, fondu,
suréchantillonnage ni délai d'encapsulation n'est ajouté. Les vérifications
audio C++ du workflow sont distinctes du test des commandes HTTP.

## Présentations comme propriété du composant

Une définition versionnée référence zéro ou plusieurs présentations
`ComponentDefinition.presentations`. Son `publicInterface` décrit les contrôles
locaux réellement manipulables (Faust natif). L'instance référence la famille
de panneau existante de sa maquette, par `ComponentInstance.presentation`.
Après enregistrement, le circuit expose la sélection des contrôles natifs
(non figés dans `interface.constants`) par références d'instances ; état
`partial` tant que tous les autres types et macros ne sont pas modélisés.

Exercice depuis Swagger, après la construction du circuit et **sans changer son DSP** :

1. `getModelsById` : lire la maquette/proposition existante et son catalogue
   de briques. La famille correspond à l'identifiant de la composition publiée.
2. `putModelsByIdLayout` (PUT /api/models/{id}/layout) : enregistrer un panneau
   de la famille dans `layout.interface.dsp`, par exemple label « Micro compacte »,
   columns = 2. Déclarer explicitement les constantes dans la maquette, jamais
   dans la présentation.
3. `publishComponentPresentation` : fournir l'identité de l'une des quatre
   instances et les révisions audio et graphique, name « Compacte ». La réponse
   constitue un objet ComponentPresentation immuable. Refaire la même publication
   à partir d'une maquette détaillée (columns = 4) sous le nom « Détaillée ».
4. `readComponentDefinition` : les deux références sont visibles sur la même
   définition. `readComponentPresentation` lit le fragment à partir de son ID.
5. `applyComponentPresentation` : sélectionner l'ID d'une présentation pour
   une instance compatible et les révisions courantes. La maquette est
   validée et écrite par le chemin PUT layout existant, le graphe et les valeurs ne changent pas.
   Réutiliser la même présentation dans un autre circuit portant cette définition.

Les fragments sont enregistrés dans le stockage de maquettes de PresetStore,
par identité de contenu. Ils réutilisent exactement les champs visuels existants
(interface.dsp, labels, shapes, sizes, large). La position d'onglet, les choix
d'exposition, les valeurs audio et les liaisons MIDI/OSC restent à la charge
du circuit destinataire. Une surface liée à un autre traitement n'est pas
publiable. La révision de définition doit être connue et exacte. Aucune
mise à jour de la présentation publiée ne se propage à un circuit : la
sélection en instancie explicitement le fragment de maquette. La liste
des présentations n'est pas recopiée dans les circuits. Une publication
effective émet componentPresentations.changed ; une sélection utilise models.changed.

Limite conservée du Studio actuel : un panneau est partagé par les instances
d'une même famille **dans la même maquette**. Choisir une représentation distincte
par instance nécessitera une évolution du modèle graphique existant ; aucune
nouvelle couche de rendu ni copie de la bibliothèque de widgets n'est introduite.

## Contrats et autorités

- GET /api/openapi.json : contrat Swagger complet ; les schémas de commandes
  sont générés depuis les validateurs Zod.
- GET /api/circuit-model : classes, relations et références aux projets
  étudiés (Faust, SuperCollider, PipeWire, HISE, Aethel, VST3, FaustModular,
  JSPatcher, FaustMod, Faust Playground, DawDreamer).
- PresetStore est la seule autorité persistante. CircuitSupervisor reprend
  la mutation existante : validation CircuitContent, commit et événements.
  Les nouvelles commandes exigent une révision du circuit, valident le port
  et réutilisent insertHostEffect, addLaneStep, removeLaneStep,
  setComponentValues et materialize. Les commandes historiques de couloirs
  appellent ce même superviseur ; aucun retry, cache ou moteur parallèle.
- circuit-object.js est une vue dérivée. Les noms et les identités natives
  viennent du catalogue Faust. La maquette ne pilote pas le graphe.
- Les schémas cibles documentent aussi l'interface publique indépendante,
  la publication des sous-circuits et le cycle de vie dynamique. Leur
  présence dans Swagger ne signifie pas que ces capacités sont implémentées.
- Le DAG audio existant et le refus des cycles de liaisons de réglages sont
  vérifiés séparément. Le graphe mixte audio/contrôle/événements et les
  dépendances d'ancêtres restent à généraliser.
- Le retrait du document ne garantit ni l'éjection d'un DSP en traitement
  temps réel ni la continuité d'un callback matériel. Aucun test de rendu
  audio ou de VST3 sur hôte n'est supposé par le contrôle HTTP.
- Aucun changement de la PR concurrente de reprise du générateur VST3, de
  la cible CLAP ni du processus de fabrication.

## Proposition d'évolution : atelier graphique public et par instance

Audit des sources existantes : `MaquetteDocument.h`, `MaquetteOverlay`,
`CellMap`, `Bricks.h`, `Eq.h`, `MixerSurface.h`, `ControlMap.h`,
`portable-layout.js`, `portable-values.js`, `circuitParameters()`.
Le défaut principal est la clé actuelle famille.paramètre qui impose une
présentation et une exposition communes à plusieurs instances. Les identités
stables instanceId/parameterId existent déjà ; les généraliser est préférable
à introduire un deuxième atelier.

| Objet public proposé | Responsabilité |
| --- | --- |
| PublicInterface | Projection automatique des commandes de la maquette enregistrée, ou sélection hôte explicite indépendante. |
| PublicParameter | Identité stable, label, accès, automation, cible(s) ParameterReference. |
| ParameterBinding | Liaison existante vers un ou plusieurs paramètres ; une macro utilise le mécanisme de liaison existant et annonce sa formule. |
| Presentation | Maquette découplée ; référence directement les paramètres par instance et les points de mesure. |
| Page / Container | Onglets et grilles existants ; organisation hiérarchique. |
| WidgetDefinition | Catalogue dérivé des briques Qt : bouton, fader, potentiomètre, courbe, mesure. |
| WidgetPlacement | Instance visuelle, grille, style, conversion d'affichage et liaison vers ParameterReference ou point de mesure. |
| ComponentPresentation | Gabarit immuable, liaisons locales par parameterId résolues vers l'instance à l'application. |

**Non exposé ≠ figé.** La non-exposition ne transforme pas le paramètre en
constante de compilation. Figer est une décision distincte. Un paramètre
sélectionné peut être automatisable sans widget ; plusieurs widgets peuvent
pointer vers la même valeur. Les plages d'affichage ne changent pas le domaine
DSP. Un vumètre nécessite un point de mesure déclaré, pas une analyse
créée silencieusement.

L’interface publique VST3 est automatiquement générée à partir de la maquette
enregistrée : `publicParameters: null`, `publicInterface.status: defined` et
`publicInterface.exposureMode: automatic`. Les commandes par instance, y compris
les deux axes des pads et les groupes imbriqués, déterminent les références
automatisables. Plusieurs widgets liés au même paramètre ne créent qu'une
entrée ; les textes et mesures n'en créent aucune. Le canevas explicite vide
est valide et ne publie aucun réglage de composant. Les maquettes historiques
par famille utilisent les contrôles existants, y compris les niveaux des branches
actives (identité `@level`), hors constantes déclarées.
Avant le premier enregistrement de maquette, la projection est vide.

`availableParameters` demeure la projection des contrôles du programme pour les
deux cibles. Une dérogation facultative est possible via
`PUT /api/models/{id}/circuit/public-interface` : une liste de références définit
le mode `explicit` (une liste vide n'expose aucun réglage), et `null` rétablit
le mode automatique. Les documents historiques sans cette propriété conservent
leur contrat antérieur. Seule la dérogation modifie la révision du circuit ;
l'enregistrement ordinaire de la maquette modifie uniquement sa propre
révision et publie l'interface calculée dans l'événement existant.

Les paramètres sélectionnés sont automatisables par l'hôte ; le SDK marque
les autres paramètres internes `kIsHidden` sans `kCanAutomate`, mais ils restent
utilisables par l'éditeur du plugin selon sa présentation. Le bypass hôte VST3
normalisé reste indépendant. Le générateur vérifie la même projection sur le
document exporté ; aucune seconde liste automatique n'est stockée. Ni le
DSP, ni ses valeurs, ni les domaines ne sont modifiés.

## Exercice Morsure : composition, pas import d'un effet opaque

L'exemple `morsure` de `publishFaustComposition` (Swagger) reconstruit Acid
01 Morsure à partir de la source canonique `scvst.acid01` (SC-VST
`bc1a4dfa30bc1822dfb346172d1579d138941b46`), sans modifier cette définition.
La nouvelle composition utilise son propre nom Faust (`Morsure`) : ses
adresses de contrôle sont `/Morsure/<paramètre>`. Le nom historique de la
source de référence ne constitue ni une dépendance ni un contrat à reproduire.
Il assemble 70 nœuds, 19 primitives distinctes ; le catalogue complet contient
26 signatures. Le manifeste est un exemple de conception éditable, non un
nouveau DSP codé à la main. Le fichier `faust-primitives.js` expose des
signatures et références à des symboles existants, pas des algorithmes DSP.

- `FaustSymbolReference` : bibliothèque, symbole, révision (la révision
  de `sc.lib` provient du catalogue FaustCollision déjà épinglé ;
  celle des builtins relève de la version de compilateur enregistrée par la
  fabrication). La bibliothèque temporelle reste celle du dépôt.
- `ConstantValue` : entier signé Faust, réel, ou tableau fixe de réels.
  Une constante n'est pas un paramètre exposé. Aucune conversion silencieuse
  des types, aucun code arbitraire envoyé par le client.
- Ports : `audio` à la cadence échantillon, `control` à la cadence de
  contrôle, `numeric` pour une opération conservant la cadence la plus
  rapide de ses entrées, `scalar` et `table` pour les constantes.
  `a2k`, `kr2ar` et la cadence de bloc interne de 64 échantillons de sc.lib
  sont explicites. Les signatures temporelles précédentes restent admises.
- Les identifiants de paramètres, plages, pas, valeurs initiales et trois contrôles
  d'hôte (hostBpm, hostPhase, hostPositioned) sont identiques au catalogue
  historique ; seules les adresses utilisent la nouvelle racine. Les contrôles hôte ne deviennent pas des commandes utilisateur.
  Le manifeste autorise explicitement la modulation native existante :
  aucune modulation n'est ajoutée sans sélection.
- La séquence de 16 accents, la sélection tempo local/hôte, le phasor,
  l'enveloppe exponentielle, les bornages 40–300 BPM et 60–12000 Hz, les
  lissages historiques 20 et 6 ms, le gain fixe 1,6, la suppression DC et
  les deux saturations tanh sont visibles dans le graphe. Le maximum
  nominal historique 0,8 du niveau final reste inchangé.
- Les options `-ftz 2` et les bibliothèques `sc.lib`, `sctables.lib`
  sont publiées par la définition, sans ajouter limiteur, compensation,
  suréchantillonnage, wet/dry ou moteur.
- Les sorties de transformation requièrent un port audio ; une liaison
  contrôle/audio incompatible ou un transport incomplet donne HTTP 400.
  Interdiction des cycles inchangée.

Parcours Swagger : `listFaustPrimitives`, `readComponentDefinition`
(scVST historique : `scvst.acid01`), `publishFaustComposition` (exemple
`morsure`), `createCircuit` (VST3), `insertCircuitComponent` (exemple
`morsure`, identité et révision renvoyées), puis `getModelsById` pour le
profil de fabrication. Le test `api-morsure.test.js` utilise le client
Swagger officiel et les opérations HTTP publiques. Le test portable
`test_morsure.py` obtient ses définitions par le même parcours HTTP puis
par le constructeur portable existant et compile les deux sources Faust
avec les options historiques.

Qualification locale (Faust 2.79.3, `sc.lib` à
`df1fc95e8ffc453b85e6a56276a56f494c8bd22e`) : 8 secondes par fréquence,
44,1/48/96/192 kHz, blocs variables 17–256, deux entrées différentes,
variations de tous les réglages et modes de synchronisation ; 3 040 800
trames stéréo, différence bit à bit nulle, signal fini et non nul. Il s'agit
de la comparaison native Faust, pas d'un essai matériel ni d'une mesure
de latence du VST3 chargé dans un hôte. Les qualifications Windows et VST
restent distinctes.


## Éditeur Qt du modèle objet

Dans l'atelier des circuits, la vue Modèle objet utilise directement
`readCircuit` ; elle expose l'entrée, le ProcessingGraph (routage, instances,
connexions, liaisons de paramètres), les sorties, les définitions et leurs
nœuds Faust, les interfaces publiques, présentations, cible et superviseur.
Les références de port sont celles du document, y compris les bandes. Le
catalogue vient de GET /api/parameters déjà chargé par le client. Les
commandes insert/edit/removeCircuitComponent passent par ProcessingResources
et les routes générées, avec la révision du document. La réponse entière
remplace le document affiché, sans GET de confirmation. Un événement
models.changed externe invalide la révision affichée, sans relire ni rejouer
une commande implicitement. La lecture suivante est demandée par l'utilisateur.

La carte interactive utilise uniquement la projection des ports publics,
avec la disposition et les tracés de `LaneMap.js`. Les positions manuelles
sont des données de présentation temporaires, indépendantes du routage.
Le choix d'un port permet une insertion ; le déplacement audio demande
explicitement la commande `editCircuitComponent` avec `after`. Les bandes,
les sommes et le chemin Dry utilisent les connexions réelles. Un port
incohérent est signalé, sans reconstruire le graphe côté Qt.

La carte est l'espace de conception principal : le panneau Modèle objet est
entièrement masqué par défaut et peut être réaffiché à la demande. Le clic
droit sur un objet distingue les opérations de traitement et de routage ;
le port de sortie ou le bouton « + » d'une liaison ouvre le menu d'insertion
sur cette référence exacte. Le formulaire n'occupe de place qu'après le
choix d'une opération. Un prédécesseur série unique permet « Insérer avant » ;
le choix Dry suit les ports du même couloir, en respectant les répartiteurs
et leur somme. Les commandes et la bibliothèque existantes sont réutilisées :
la validation métier, les contraintes d'admissibilité et les écritures restent
du ressort de l'API.

Contrats PATCH ajoutés, exclusifs et révisionnés :
- `after` : déplacement du traitement dans son couloir, via le même
  validateur et la même opération que la carte existante ;
- `cut: {hz, remove}` : édition des coupures existante ;
- `modulation` : liste des LFO/enveloppes Faust, ou null ;
- `parameterBindings` : liste des liaisons entrantes de l'instance,
  identifiées par les couples instance/paramètre publics ; liste vide pour
  les retirer. Les adresses de variante ne sont traduites qu'au moteur.
  Le validateur CircuitContent vérifie les références et l'absence de cycle.

Le Studio existant est accessible directement depuis le circuit enregistré.
Les commandes qui ne sont pas encore modélisées restent dans la carte
des couloirs, une seule vue active.

L'éditeur de composition utilise GET /api/components/primitives puis
POST /api/components/compositions, sans URL ni validateur DSP distinct.
Le brouillon est exactement le corps de FaustComposition ; il peut être
vide ou copié depuis une définition publiée. L'utilisateur ajoute des
primitives et choisit, pour chaque port nommé, une référence vers une
entrée audio, un paramètre, un autre nœud ou une constante typée explicite.
Les références de sortie, les domaines des paramètres et les options
de compilation sont éditables. La carte dérive les liens du brouillon ;
les constantes sont affichées dans l'inspecteur. Aucun nœud supplémentaire
n'est introduit dans Faust. La publication renvoie une définition
immuable ; les instances existantes ne sont pas remplacées. Le catalogue
est actualisé par l'événement parametersChanged déjà existant.

Le contrat `editCircuitRouting` permet de créer un bus vide, remplacer
les envois d'une frontière ou d'un bus, et retirer un bus vide non utilisé.
Chaque `Connection` de type route expose son `routingOwner`, distinct
de son véritable port source en fin de chaîne. Les destinations
référencent les ports publics, le niveau et l'état muet sont explicites,
la matrice de canaux est obligatoire. L'inspecteur réutilise LaneChannelField ;
la mutation appelle le validateur de routage existant, qui refuse les
cycles et les destinations incompatibles. Les positions graphiques
n'ont aucune incidence sur le signal.

La fabrication est accessible directement dans le Studio à partir de la
maquette enregistrée. Le bouton lit la destination de compilation par
l'API existante, puis déclenche la même action d'export/build (confirmation
VST3, révisions et destination explicites). Le statut distingue une
demande acceptée d'un artefact réellement disponible. Aucun nouveau
service de compilation n'est créé : la fabrication utilise toujours le
workflow configuré. Le workflow VST3 intégré à SCMixer réutilise le générateur du Builder à la
révision `b540a0f19d0feec666b39cd9369a72663d536dbf`, déplacé dans
`vst3/generator`. Le moteur envoie l'unique export validé
(`hostContent`, `graph`, `layout`, `hostInterface` et les révisions).
Le générateur reconstruit le graphe par le même code SCMixer, vérifie cette
projection et résout les identités stables vers les slots générés. Les ParamID
d'un circuit explicite dérivent du couple instance/paramètre ; la nouvelle
identité VST3 distingue ce contrat incompatible des versions historiques.
Le workflow ne modifie pas le dépôt ; le JSON, le plugin, les rapports et
les empreintes sont déposés comme artefacts. La maquette par instance de
l'atelier graphique reste à implémenter.

Préalables graphiques : branche `codex/circuit-object-editor`, thème
SCMixer généré existant, contrôles ActionButton/ValueField/ComboBox
partagés, aucun nouveau jeton ni changement de couleur. L'audit de
l'atelier a confirmé la liste sans carte spatiale et l'absence de
commandes objet pour les coupures, déplacements et liaisons ; celles-ci
sont remplacées par le graphe et les commandes ci-dessus.
