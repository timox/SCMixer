# Rapport de suivi — architecture SCMixer / TimoxVasio

**27 décembre 2026 — audit en cours.** Finalité : produire depuis SCMixer un standalone natif Linux et Windows sans fork de logique, sans traitement de secours et sans redondance. Les constats ci-dessous constituent un registre de suivi, non une attestation de conformité.

## PR et livraisons associées

| PR | Périmètre | État |
|---|---|---|
| [SCMixer #256](https://github.com/timox/SCMixer/pull/256) | Optimisation des SynthDefs, chemins de mutation, refus explicite, publication TimoxVasio, règles AGENTS, audit standalone | Brouillon ; qualification Windows/ASIO et intégration à réaliser |
| [TimoxVasio #164](https://github.com/timox/TimoxVasio/pull/164) | Publication sans identité d'acquittement, événements réels du registre, suppression de reprises de configuration et règles AGENTS | Brouillon ; qualification Windows à réaliser |

Voir aussi [inventaire quick fail SCMixer](quick-fail-2026-12-27.md) et [inventaire TimoxVasio dans la PR #164](https://github.com/timox/TimoxVasio/blob/codex/quick-fail-routing-20261227/docs/audits/quick-fail-2026-12-27.md). Les futurs lots et PR sont ajoutés ici : aucun numéro fictif, ni statut « corrigé » avant patch effectivement proposé.

## Procédés de référence à formaliser

| Procédé | Entrée | Propriétaire de la règle | Résultat et condition d'échec |
|---|---|---|---|
| Conception | Modification explicite du modèle | Contrats de session et catalogue DSP existants | Nouveau modèle valide ; référence, largeur ou liaison invalide → erreur |
| Construction du plan | Modèle valide | Compilateur commun du plan de couloir et du graphe | Ordre topologique, opérations, paramètres et sondes ; cycle ou opération inconnue → erreur |
| Génération | Plan + cible OS/architecture + moteur de référence qualifié | Générateur existant | Un artefact pour la cible ; fonction incompatible, dépendance absente ou compilation échouée → erreur |
| Exécution | Artefacts préconstruits + configuration de périphériques | Exécuteur du plan ; adaptateur système pour l'IO | Un flux, un graphe ; précondition matérielle violée → erreur avant traitement |
| Publication | Déclaration d'entrées/sorties du client | Endpoint, registre TimoxVasio souverain | Un envoi sans ID, sans ACK ni GET subséquent ; erreur d'envoi ou événement de refus affiché |
| Consultation | Demande explicite de l'état | TimoxVasio | Un GET, résultat observé à cet instant ; état invalide, indisponible ou incohérent → erreur |

La maquette ne porte pas la plateforme de destination. Les informations de fabrication décrivent l'artefact, pas une seconde version du modèle. La règle de traitement et l'ordre doivent être dérivés une fois, même si l'interface consomme une représentation de présentation. Les transformations de représentation sont des fonctions de la référence et non des autorités concurrentes.

La cible est un seul moteur standalone commun aux OS. Le choix entre le backend natif généré et le moteur SuperCollider existant **reste à instruire et valider** (couverture fonctionnelle, égalité numérique et coût). Il ne doit pas être décidé implicitement par la présence d'un contrôle MIDI, OSC, d'un fichier ou d'une bibliothèque. Pas de nouveau DSP réimplémenté pour Linux. La base Linux existante dans `installer/linux/scmixer` et `engine/src/runtime/pipewire.js` utilise JACK/PipeWire ; étudier sa réutilisation avant tout nouvel adaptateur.

### Machine à états logique de la publication

Trois observations indépendantes : **émission locale**, **inscription dans le registre souverain TimoxVasio**, **buffers effectivement ouverts**. Ne pas les fusionner dans un booléen ready ou supposer une livraison exactement une fois.

| Etat / autorité | Entrée | Transition |
|---|---|---|
| Client connecté | Déclaration explicite valide | Un publish sans ID → état local envoyé/non vérifié ; erreur transport terminale ; si rupture après émission, résultat distant inconnu. |
| Registre TimoxVasio | Réception d'une déclaration cohérente | Commit du registre et événement de changement réel ; en cas de refus, état valide précédent conservé et erreur observable. |
| Observateur | Evénement registre/périphérique/moteur | Utiliser ses données sans déclencher un GET. Une incohérence invalide l'opération concernée. |
| Client | Demande explicite de vérification | Un GET state ; divergence/erreur signalée, aucun renvoi. |
| Registre TimoxVasio | Fermeture de connexion ou processus terminé | Retrait des déclarations liées à cette connexion ; événement réel. Une nouvelle déclaration est une nouvelle action explicite, pas la réparation automatique de la précédente. |

Ce contrat de référence doit être confronté au code et aux essais ; il ne signifie pas que les deux PR sont déjà conformes. En particulier, le procédé de préparation de capacité (>8 entrées) reste à modéliser sans acquittement ni boucle d'ouverture.

## Constats et actions — ordre de traitement

P0 = incohérence de conception / blocage Linux ; P1 = coût ou traitement superflu ; P2 = qualification/outillage. Les emplacements correspondent aux sources inspectées de la branche de travail ou à la base TimoxVasio ; les numéros de ligne peuvent évoluer.

| ID | Priorité | Preuve / emplacement | Action / état |
|---|---|---|---|
| ARC-01 | P0 | `experiments/qt-faust/portable/build.py:28–59`, `Mix.cpp:310–330,744–757` : choix moteur implicite dupliqué ; trois DLL compilées/chargées même lorsque SC joue | Choisir le moteur de référence avant génération ; supprimer les artefacts, branches et prédicats devenus inutiles. À traiter. |
| ARC-02 | P0 | `engine/src/sc/lane-plan.js`, `lane-splitters.js:100–153` et `engine/sc/graph.scd` décrivent chacun les règles d'ordre/présence des étages | Ramener à un plan canonique du couloir ; matérialisation live/export distincte seulement si fonctionnellement nécessaire. À traiter. |
| ARC-03 | P0 | `portable/profile_data.py:42–128` reproduit le validateur JS ; un ordre inverse des sorties et sources a été accepté lors du test Python ; `graph_data.py:125–126` transforme `laneRecord` en Skip | Réutiliser le validateur et le plan existants aux frontières d'entrée ; refuser les opérations non prises en charge. Cas reproduits par audit architecture. À traiter. |
| ARC-04 | P0 | `portable/portable_defs.py:43–110` : paramètres non numériques → 0 ; échec du chemin biquad natif → seconde compilation FaustCollision | Déterminer le chemin compilé par le contrat ; aucun rattrapage si le chemin choisi échoue. À traiter et qualifier sur la bibliothèque de modèles. |
| ARC-05 | P0 | `.github/workflows/portable.yml` Windows 2022, `windows.py`, MinGW ; `portable-layout.js:348` exige .exe ; `portable-build.js` pas de cible OS ; `presets.js:255` seul artefact conservé | Définir fabrication native multi-OS sans dupliquer la logique du modèle. Nom et manifeste de l'artefact découplés du modèle. À traiter après ARC-01–04. |
| ARC-07 | P0 | Graphe statique partiel de 96 modules JS et 343 imports relatifs : cycles `contract/lanes.js ↔ contract/schemas.js` et `session/session-model.js ↔ session/lane-steps.js` ; dépendances bidirectionnelles contract/sc et session/sc au niveau dossiers | Déplacer les schémas de variantes vers leur propriétaire de niveau inférieur, sans copie ; déplacer `parse` partagé dans `contract/errors.js` existant après vérification. Zéro nouveau cycle et retrait des cycles attestés. Analyse regex sur base + patch local, C++/dynamique à examiner. À traiter. |
| ARC-06 | P0 | `portable/Audio.h:6,29` contient windows.h et HANDLE jusque dans Data ; `Audio.cpp:49`, `Driver.h`, `DevicePanel.h`, `Mix.cpp` mêlent primitives système et orchestration | Isoler IO/processus/notifications dans la frontière système existante ; garder le code DSP et le plan indépendants. À traiter. |
| EVT-01 | P0 | Standalone `Timox.h` GET automatique à 100 ms et à la réception de client.routing.changed ; `PortableWindow.h` GET après arrêt/erreur | Retrait des GET après publication, événement de refus consommé directement, bouton vérification seul GET de vérification ; test loopback adapté. Proposé #256, compilation Qt Windows à vérifier ; dépend de #164 pour le payload de refus. La sélection du pilote conserve sa lecture initiale d'information, distincte de la publication. |
| EVT-02 | P0 | `portable/Driver.h:237–249`, `PortableWindow.h:100–103`, `Timox.h:139–146` : réservation tardive puis jusqu'à 60 réinitialisations ASIO espacées de 50ms | Non supprimé isolément : la capacité annoncée à l'ouverture doit être fixée par un procédé unique en amont. Définir le contrat des clients de plus de huit entrées sans réinitialisation ni acquittement ; un nombre insuffisant doit refuser l'ouverture. À traiter avec TimoxVasio. |
| EVT-03 | P0 | SCMixer `timoxvasio-client.js:481–505` : reconnexion automatique et republication ; `desktop/src/ApiClient.cpp:23–26` GET d'état déjà envoyé par WS (`engine/src/api/server.js:165`), GET paramètres sur événement moteur | Distinguer interruption d'un flux et demande explicite ; supprimer lectures redondantes. Réexaminer la reconnexion automatique résiduelle au regard du contrat sans reprises. À traiter. |
| EVT-07 | P0 | `engine-process.js:310–315,573–605` déclenche applyRoutes sur routingReady ; `timoxvasio-client.js:412–428` GET et configuration.apply, :326–332 préparation de capacité soumise à une réponse | Distinguer déclaration et configuration, démontrer nécessité des deux traitements ; formaliser capacité avant ouverture, pas de GET déclenché par événement de publication. À traiter. |
| EVT-04 | P0 | TimoxVasio `src/wasapi_bridge_manager.cpp:135–190,503–535` ouvre/ferme/réouvre et relance pont ; `native_audio_manager.cpp:96–112` réouverture sur notification | Une préparation et une ouverture ; session en erreur jusqu'à nouvelle action, sans arrêter des routes indépendantes. À traiter côté TimoxVasio. |
| EVT-05 | P1 | SCMixer `runtime/process-registry.js:60–83` assimile corruption/IO à registre vide ; `engine-process.js:1247,1266–1278` erreurs de libération ignorées ; `desktop/src/ApiDocument.cpp:29–61` demandes perdues/rejouées | Refus explicites ; ne reconnaître que l'absence réelle d'un registre initial ; nettoyage des seules ressources engagées. À traiter. |
| EVT-06 | P1 | TimoxVasio `src/vasio_driver.cpp:477–497,645–650` : substitution du régime de priorité et de l'exécuteur de nettoyage | Choix RT explicite ; analyser durée de vie du nettoyage avant de supprimer la seconde méthode. À qualifier. |
| DSP-01 | P0 | `portable/Graph.h:248–269,349–355,431–449` fondu dépendant de la taille de bloc ; SC A/B VarLag 20 ms, envoi 5 ms, bypass immédiat dans `scengine/player.scd:151–154` | Définir sémantique de transition unique en temps/échantillons ; refuser l'export d'une sémantique différente. Banc existant de transitions à compléter. |
| DSP-02 | P1 | `graph_data.py:200–201`, `sc_plan.py:27–30`, `build.py:48–50` reconstruisent tables/sondes pour deux exécuteurs | Abaisser le plan une fois pour le moteur retenu. À traiter avec ARC-01. |
| DSP-03 | P1 | `engine/sc/lane-spectrum.scd:4,81–91`, `viz.scd:3–23`, `vst-host.scd:4–19,187–198` : registres de présence parallèles à la bibliothèque ; sondes déplacées en série et toutes libérées lors d'échec | Réutiliser SynthDescLib global, déplacer uniquement les ancres modifiées ; erreur observable. À traiter. |
| DSP-04 | P1 | `Graph.h:359–365` Meter calcule maxima non consommés ; `Audio.cpp:32–49` sondes calculées sur tous points ; `Probe.h:140–147` ring LUFS calculé même sans utilisateur | Retirer calculs morts après vérification de consommateurs ; traiter les seules mesures effectivement demandées ; mesurer coût CPU avant/après. À traiter. |
| DSP-05 | P1 | Standalone mesure stéréo, Atelier SC mesure largeur entière ; opérations `SetEvent` dans callbacks | Définir contrat des mesures ; qualifier coût réel avant changement du mécanisme de notification. À traiter ; aucun décrochage démontré. |
| CI-01 | P1 | `portable/build.py:60–62` tests génériques par chaque maquette ; `portable.yml:63` répète test_profile déjà en CI ; `version.py:121–124` répète les trois tests CPU après `build.py:76–85` | Tests invariants communs une fois ; un essai du binaire distribué par cible effective ; intégrité paquet séparée du DSP. À traiter. |
| CI-02 | P0 | `Mix.cpp:746–748` --avx2 silencieusement converti en FMA/x64, `portable.yml` pas de déclenchement PR | Refus profil CPU explicite incompatible ; qualification PR du générateur véritable, pas seulement Linux atelier. À traiter. |

## Mesures, preuves et conditions de clôture

- Chargement biblio SynthDef : sur banc isolé, froid 235,727 → 51,188 ms (4,6×) ; chaud 20 passages 1058,495 → 1,411 ms (environ 750×), 160 → 0 définitions recompilées. Ce n'est pas le délai complet de l'atelier ni une mesure du CPU audio.
- Audit architecture : test Python de validation de l'ordre inversé accepté, et de laneRecord abaissé en Skip, effectué par l'agent architecture.
- Audit DSP : mesure compilée C++ du Ramp extrait de Graph.h : rampe 16/32/64 échantillons = 0,333/0,667/1,333 ms à 48 kHz ; ce n'est pas un test de graphe complet. Rapport expérimental existant `experiments/qt-faust/README.md:273–283` indique erreur transitoire max 1,26e-2 et RMS 7e-5 ; ne pas présenter la parité comme acquise.
- Tests exécutés localement : SCMixer lint, tests ciblés JS (235 succès, 3 échecs, 1 ignoré ; réessai configuré des 3 tests de rendu : 2 réussis, 1 sclang timeout), 52 gardes desktop ; tests existants portable `test_graph.py` et `test_native_biquads.py` réussis dans Linux. TimoxVasio : 14 tests Electron et loopback SDK C++ Linux réussis. Les changements C++ Qt de EVT-01 restent non compilés sous Windows dans ce contexte.
- Qualification finale : même modèle minimal puis modèles représentatifs (routage multicanal, transitions, contrôles et fichiers) ; génération native d'un ELF Linux et d'un exécutable Windows. Aucun changement de plan dû à l'OS. Test audio réel sous PipeWire et ASIO : pas de décrochage (0 xrun), échéance callback respectée, P99/P99.9/max, charge CPU, coût par sonde ; vérifier transitoires/phase/gain avec le comparateur numérique existant et ses seuils approuvés. Ne pas modifier un seuil pour masquer un échec.
- Chaque lot suivant doit avoir sa PR, ses mesures réellement exécutées, son périmètre et ses limitations. Ne pas considérer les PR brouillon ou les preuves statiques comme du code qualifié.

## Compétences mobilisées

- Architecture : `sc-mix-hub` + référence architecture, `ponytail` ; cartographie des frontières, modèle et plan.
- Génie logiciel : `ponytail`, `api-builder` ; cartographie des contrats, contrôle des redondances et des chemins d'erreur.
- DSP : `audio-dsp-review`, `audio-numerics-review`, `audio-performance-debug` ; transitions, boucles temps réel, sondes et protocoles de mesure.
- La règle projet prime sur toute suggestion externe de cache, ACK, multi-validation, broker, retry ou failover. Les trois audits sont des revues par preuves, pas des validations complètes ; le responsable de l'intégration consolide les constats et suit les PR.

### Références externes examinées et appliquées en revue

Les agents ont consulté les sources et références pertinentes sans installer de skill tiers et sans exécuter de script externe. Sélection : [software-architecture-analysis](https://github.com/magnus919/agent-skills/tree/main/software-architecture-analysis) (cartographie et preuve), [software-architecture](https://github.com/magnus919/agent-skills/tree/main/software-architecture) (frontières et invariants), [api-design-and-evolution](https://github.com/magnus919/agent-skills/tree/main/api-design-and-evolution) (contrats de commandes/événements/erreurs), [event-storming](https://github.com/dnpotter001/event-storming-skill/tree/main/skills/event-storming) (états et transitions), [code-review-and-quality](https://github.com/addyosmani/agent-skills/blob/main/skills/code-review-and-quality/SKILL.md) (organisation, dépendances, réduction du nombre de chemins). L'Event Storming sert à modéliser, pas à introduire de l'event sourcing, CQRS, broker, saga ni stockage supplémentaire.

Critères de revue pour chaque PR : autorité unique, flèches de dépendances, pas de nouveau cycle, preuve observable par invariant, quantité de traitements/lectures avant/après, limites et SHA exact de la qualification. Les grandes fonctions sont examinées par responsabilité, jamais scindées sur un quota de lignes arbitraire.

## Références audio libres — règle obligatoire (27 décembre 2026)

La décision utilisateur interdit de réimplémenter un traitement déjà existant. Avant tout lot audio, le responsable vérifie les deux projets, les bibliothèques et les sources amont pertinentes : ALSA, PulseAudio, PipeWire, Mixxx et, selon le DSP, SuperCollider. Chaque PR associe la preuve (projet, version/SHA, fichier/symbole, comportement) à la décision de réutilisation. Une incompatibilité avérée bloque la proposition jusqu'à arbitrage utilisateur ; aucun nouveau moteur, wrapper ou chemin de secours pour contourner cette règle. Voir `AGENTS.md`. Consigne ajoutée à SCMixer #256 et TimoxVasio #164 ; aucun changement audio dans ce commit documentaire.
