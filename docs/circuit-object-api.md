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
3. `readComponentDefinition` — GET /api/components/{id} : consulter
   faust.micro-silences.3, référencé dans le catalogue existant GET /api/parameters.
   La réponse est la même ComponentDefinition que celle du circuit.
   specialization.x = 3 fixe le nombre de positions à la conception ;
   les contrôles Faust t0, t1, t2, y et cycleMs sont modifiables dans chaque instance.
4. Répéter `insertCircuitComponent` avec les quatre exemples « micro-silences
   bande 1 à 4 ». Renseigner le répartiteur, son port de bande et la révision
   courante. Quatre instances référencent la même définition.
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
Le nombre x appartient à la définition (specialization.x) : choisir une autre
valeur revient à choisir une autre définition et un nombre de contrôles t adapté.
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

1. `readPortableModel` : lire la maquette/proposition existante et son catalogue
   de briques. La famille native correspond à faust.micro-silences.3.
2. `saveModelLayout` (PUT /api/models/{id}/layout) : enregistrer un panneau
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
