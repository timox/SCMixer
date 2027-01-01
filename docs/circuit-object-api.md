# Circuit : modèle objet et API d'atelier

Un circuit existe dès sa conception, avant sa présentation et sa fabrication.
Le contrat OpenAPI 3.1 reprend le modèle objet et les recherches de l'atelier.
Il n'introduit ni second moteur DSP ni second document éditable.

| Objet | Responsabilité | État dans ce jalon |
|---|---|---|
| Circuit, Input, Output, ProcessingGraph | Frontières, traitement et routage | Vue métier HTTP dérivée du document canonique |
| ComponentDefinition, ComponentInstance, Parameter | Identité, définition et valeurs propres à chaque instance | Lecture et insertion par API, modification et retrait par identité |
| Port, Connection, WetDry, ParameterBinding | Routes, points Dry/Wet, dépendances de contrôle déclarés | Dérivés du graphe existant ; ports auxiliaires génériques à compléter |
| Signal, AnalysisContract, ModulationContract, Capabilities | Flux, mesures séparées, génération, contraintes numériques et temporelles | Modèle documenté ; les capacités non déclarées ne sont pas inventées |
| PublicInterface, Presentation | Contrôles publics puis dessin, sans copie des valeurs | Maquette existante ; séparation du contrat public à réaliser |
| ComponentPublication | Sous-circuit publié et dépendances versionnées | Contrat cible, publication non implémentée |
| CircuitSupervisor | Autorité d'édition avant compilation et événements | Contrôle du document ; pas d'éjection audio à chaud |
| BuildTarget, BuildRequest, BuildJob, QualificationReport | Raccordements externes et fabrication sur révision validée | Contrat cible, sans nouveau moteur de fabrication |

## Exercice quatre bandes — uniquement dans Swagger

Le service HTTP existant écoute sur 127.0.0.1:3100 par défaut ; le port
SCMIXER_ENGINE_PORT permet de choisir une autre valeur. Le moteur audio
peut rester arrêté. Ouvrir http://127.0.0.1:3100/swagger. Tous les corps de
requête sont proposés dans Swagger ; aucun script de construction n'est
nécessaire. Chaque commande utilise la révision retournée par la précédente.

1. POST /api/models/circuits : choisir l'exemple « circuit VST3 vide ».
   Relever id, revision et processingGraph.routing[0].id.
2. POST /api/models/{id}/circuit/components : choisir l'exemple « répartiteur
   quatre bandes ». Remplacer revision et after.objectId par les valeurs
   retournées. after.portId = out. Relever l'identité du répartiteur et ses
   quatre splitter.bands[].portId.
3. Répéter POST /api/models/{id}/circuit/components avec les quatre exemples
   « micro-silences bande 1 à 4 ». Renseigner le répartiteur, le port de
   bande choisi et la révision courante. Chaque réponse donne le circuit entier.
4. GET /api/models/{id}/circuit : quatre instances distinctes référencent
   une seule définition faust.micro-silences.3, plus le répartiteur et sa somme.
   GET /api/models/{id}/circuit/components/{componentId} lit l'une des instances.
5. PATCH /api/models/{id}/circuit/components/{componentId} : modifier y
   de 5 à 12 ms sur une seule instance et vérifier que les autres sont intactes.
6. DELETE /api/models/{id}/circuit/components/{componentId}?revision=...
   : retirer l'instance par ID et vérifier le reste du circuit. Une révision
   obsolète donne HTTP 409.

Le test d'intégration exécute ces appels réellement, sans accès direct au
stockage ni au constructeur interne. Le séparateur, la somme et l'insertion
utilisent les commandes canoniques existantes. L'exemple ne construit pas le
circuit au démarrage du serveur.

Le DSP temporel de l'exercice utilise ba.period (bibliothèque Faust
basics.lib), une conversion explicite du temps en échantillons, des fenêtres
circulaires réunies par une union logique et une porte commune aux deux
canaux. Les paramètres sont cycleMs, y et une position par silence t0…t(x-1).
Le nombre x appartient à la définition. Aucune compensation, limiteur, fondu,
suréchantillonnage ni délai d'encapsulation n'est ajouté. Les vérifications
audio C++ du workflow sont distinctes du test des commandes HTTP.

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
