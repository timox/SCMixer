# Rapport de suivi — architecture SCMixer / TimoxVasio

**27 décembre 2026 — audit en cours.** Finalité : produire depuis SCMixer un standalone natif Linux et Windows sans fork de logique, sans traitement de secours et sans redondance. Les constats ci-dessous constituent un registre de suivi, non une attestation de conformité.

## [PR #320](https://github.com/timox/SCMixer/pull/320) · Direct natif · 28 décembre 2026

Sur la base `23ff96c`, les 40 Direct ont été traduits avec FaustCollision
`df1fc95`. Le [relevé de fidélité](sc-vst-direct-native.json) conserve
126 réussites sur 140 scénarios à 48 kHz, blocs de 64. Les 14 écarts
concernent neuf effets exclus. Parmi les 31 conformes, 12 correspondent à
des fonctions déjà disponibles dans SC-DSP et 19 rejoignent le catalogue
FAUST. Les équivalences fonctionnelles ne garantissent pas la même course
de réglage. Par exemple, Division douce règle le volume à 1/diviseur.

Les neuf Acid de main et Low End sont inchangés. Les adaptations locales
des primitives ont été retirées. Les résultats des essais sur ces adaptations
restent dans l’historique de la branche et ne justifient aucune admission.
La suite Acid dépend des corrections acceptées dans FaustCollision.

Le test du graphe stéréo Direct sous Linux donne une erreur maximale nulle
face aux classes FAUST en série. Sur 1 500 blocs, moyenne 47,5 µs et maximum
806 µs. Essai hors ligne sur machine partagée, sans hôte VST3 matériel.
Les autres fréquences et les échéances en conditions réelles restent à qualifier.
[Sources et reproduction](../../experiments/qt-faust/portable/SC-VST-compatibility.md#banque-direct).

## Création des nouveaux circuits standalone — capacité physique (30 décembre 2026)

Sur `a19e612f8819efc595a2160aba5c2422c78141cb`, le nouveau `POST /api/presets` acceptait un port non annoncé malgré le filtrage de la boîte de création Qt : les deux tests HTTP ciblés reproduisent un statut 201 au lieu du refus. Le contrat `GET /api/outputs/physical` existant reste l'autorité d'inventaire : pour TimoxVasio, `physicalOutputPairs` expose en plus les voies individuelles du pilote physique sélectionné dont `capabilitiesKnown` est vrai ; pour ASIO/WASAPI direct, `WindowsAudio.info.outputs` provient de la sonde déjà exécutée lors de la sélection/préparation. Les paires et la limite de la session DJ restent inchangées. Aucun nouveau probe lors de la création, aucune ouverture, reconfiguration ou publication. La UI lit l'inventaire à l'ouverture explicite du dialogue, puis le moteur valide à la création avant l'écriture. Les circuits déjà enregistrés et les copies de collection ne sont pas migrés.

Le backend Linux actuel (`engine/src/runtime/pipewire.js`, `installer/linux/README.md`) expose l'horloge et des ports JACK virtuels SCMixer reliés à l'extérieur ; il ne possède ni sélection d'une sortie physique ni correspondance de ses numéros de ports avec ceux d'un périphérique choisi. Il ne faut donc pas compter ces ports comme des sorties physiques. Le nouveau parcours signale l'absence de capacité, comme avant côté interface, et la refuse également côté API. Le raccordement au backend physique de la fabrication Faust Linux reste nécessaire : aucun support standalone Linux supplémentaire n'est revendiqué.

Preuve locale du correctif proposé : 117 tests API/routage/TimoxVasio réussis, 8 tests du contrat OpenAPI réussis ; les cas couvrent 13 voies ASIO simulées, la voie 13, une capacité réduite, une voie physique isolée et les trous sans remplissage artificiel. ASIO/WASAPI matériel et tests Qt natifs non exécutés localement ; CI requise. Aucun changement de DSP ou du wrapper SDK.

## PR et livraisons associées

| PR | Périmètre | État |
|---|---|---|
| [SCMixer #256](https://github.com/timox/SCMixer/pull/256) | Optimisation des SynthDefs, chemins de mutation, refus explicite, publication TimoxVasio, règles AGENTS, audit standalone | Branche d’intégration : sept lots fusionnés après CI verte. Qualification de l’ensemble au SHA final et intégration dans main à réaliser ; ASIO matériel non qualifié |
| [TimoxVasio #164](https://github.com/timox/TimoxVasio/pull/164) | Publication sans identité d'acquittement, événements réels du registre, suppression de reprises de configuration et règles AGENTS | Conflit avec main résolu ; GUI, SDK Linux et PWAR verts au SHA `068685dda`; SDK Windows en cours |
| [SCMixer #257](https://github.com/timox/SCMixer/pull/257) | ARC-03 — refus des plans incohérents et des traitements non pris en charge | Fusionnée dans #256, 24 tests Python OK ; validation commune à poursuivre |
| [SCMixer #258](https://github.com/timox/SCMixer/pull/258) | EVT-03 — suppression reprise de publication et GET d'état desktop | Fusionnée dans #256 (`995a88218339a09da7792bba28c66c90b1b1d6c8`) après CI moteur/Qt Windows et Linux vertes |
| [SCMixer #259](https://github.com/timox/SCMixer/pull/259) | DSP-04 — suppression d'un calcul de pic sans consommateur et banc partagé | Fusionnée dans #256, test C++ Linux et mesure reproductible OK ; pas de qualification matérielle |
| [SCMixer #260](https://github.com/timox/SCMixer/pull/260) | ARC-04 — compilation DSP déterministe, refus d'échec, lecture unique des contrôles | Fusionnée dans #256 ; 9 DSP générés, d6 C++ Linux exécuté ; Windows et transitions à qualifier |
| [SCMixer #261](https://github.com/timox/SCMixer/pull/261) | ARC-07 — suppression des deux cycles de dépendances JavaScript | Fusionnée dans #256 (`1ae07584af212dc349f0b8a2acfbce0f05499ad8`) après CI moteur Windows et Linux vertes |
| [SCMixer #262](https://github.com/timox/SCMixer/pull/262) | CI-01/02 — qualification unique des sources et profils CPU, CI du standalone | Fusionnée dans #256 (`745a1c53703953bcc0ea3f2fa76fc2ed27accf42`) après CI Windows standalone/moteur/Qt et Linux vertes |
| [SCMixer #263](https://github.com/timox/SCMixer/pull/263) | EVT-05 — refus du registre des processus incohérent | Fusionnée dans #256 (`ccabdf5bf8fc55d7c8091b9e6829b4d0ea2c71a9`) après CI Windows moteur et Linux vertes |
| [SCMixer #275](https://github.com/timox/SCMixer/pull/275) | EVT-03a — catalogue publié sur changement réel | Fusionnée `1c5c04a2a1d33972bd96a6ff0df99fa7621997fc` ; 9 checks verts, arbre identique au checkout CI. Reconnexion desktop à traiter |
| [SCMixer #276](https://github.com/timox/SCMixer/pull/276) | ARC-02a — suppression du plan fixe sans consommateur | Fusionnée `8f49b5930fa149fc510e986defaac5dda5febf08` ; 8 checks applicables verts, Qt ignoré, arbre identique au checkout CI. Ordre commun live/export non résolu |
| [SCMixer #277](https://github.com/timox/SCMixer/pull/277) | ARC-06a / DSP-01a — coeur Faust sans Win32, transition indépendante du découpage | Fusionnée `23663c908fa377218ef49f0d3b5fc45f41b88df7` ; 7 checks applicables verts, arbre identique au checkout CI. Ni standalone Linux ni VST3 qualifié |

| [SCMixer #283](https://github.com/timox/SCMixer/pull/283) | Reconnexion explicite Qt | Fusionnée `479d402527041d84c212d34736f49e96d4181b6f` ; 18/18 Qt, 7 checks applicables, arbre testé identique. |
| [SCMixer #284](https://github.com/timox/SCMixer/pull/284) | Sept DSP Acid qualifiés, catalogue commun | Fusionnée `b606f3e4e71d43bb43738f8e4a6e4706393b0676` ; 8 checks applicables, graphe Faust réel, 7 effets, écart 0. |
| [SCMixer #285](https://github.com/timox/SCMixer/pull/285) | EVT-07a — consommation unique de la demande de routes | Fusionnée `99d6925378bd24e846184d56479cecc8ee098771` ; 7 checks applicables, arbre testé identique. |
| [SCMixer #286](https://github.com/timox/SCMixer/pull/286) | EVT-02 — E/S standalone figées, ouverture ASIO unique | Fusionnée `d644e8754ad13045cec6d7a244a08185b08381a7` ; assertions mock ASIO vertes Windows, arbre testé identique, aucune mesure matérielle. |
| [SCMixer #287](https://github.com/timox/SCMixer/pull/287) | ARC-02b — plan canonique et identités stables | Fusionnée `1718856918f474638f194306f6c72ee5f369425f` ; anciennes maquettes à refaire, modèles sonores conservés. |
| [SCMixer #288](https://github.com/timox/SCMixer/pull/288) | VST-01 — sidechain logique dans le graphe Faust | Fusionnée `487dbe6365880235fd355f85a1297c0cdf061b29` ; 9 checks verts, arbre final qualifié avec delta documentaire #292 ; aucun VST3 fabriqué. |
| [SCMixer #289](https://github.com/timox/SCMixer/pull/289) | Qualification conjointe des macros Acid | Fusionnée `996afd7b4ae552e337fbe257d6017bbcbfc657af` ; résultats historiques corrigés par #290. |
| [SCMixer #290](https://github.com/timox/SCMixer/pull/290) | Alignement NRT et admission Metal | Fusionnée `4dfb3dfc2bdf59cdfd6767330a54d4d053b3da4c` ; huit Acid au catalogue, sept conformes aux douze scénarios, Corde à onze. |
| [SCMixer #291](https://github.com/timox/SCMixer/pull/291) | Vumètre numérique dBFS, mêmes sondes | Fusionnée `ec2f6112550a2e01f3bc9a65e0d5a477cda54f54` ; aucune nouvelle mesure DSP. |
| [SCMixer #292](https://github.com/timox/SCMixer/pull/292) | Diagnostic Pluck / Corde | Fusionnée `9d46de8cee26a1102edd8c9221570fef77c07252` ; documentation de l'expérience locale seulement, aucune correction du traducteur ni requalification de Corde avec la dépendance actuelle. |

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

La cible est un seul moteur standalone commun aux OS. La décision utilisateur est désormais Faust comme moteur unique des fabrications (couverture fonctionnelle, égalité numérique et coût à qualifier) ; SuperCollider reste la référence du moteur live existant, non un moteur alternatif pour ces fabrications. Il ne doit pas être décidé implicitement par la présence d'un contrôle MIDI, OSC, d'un fichier ou d'une bibliothèque. Pas de nouveau DSP réimplémenté pour Linux. La base Linux existante dans `installer/linux/scmixer` et `engine/src/runtime/pipewire.js` utilise JACK/PipeWire ; étudier sa réutilisation avant tout nouvel adaptateur.

### Machine à états logique de la publication

Trois observations indépendantes : **émission locale**, **inscription dans le registre souverain TimoxVasio**, **buffers effectivement ouverts**. Ne pas les fusionner dans un booléen ready ou supposer une livraison exactement une fois.

| Etat / autorité | Entrée | Transition |
|---|---|---|
| Client connecté | Déclaration explicite valide | Un publish sans ID → état local envoyé/non vérifié ; erreur transport terminale ; si rupture après émission, résultat distant inconnu. |
| Registre TimoxVasio | Réception d'une déclaration cohérente | Commit du registre et événement de changement réel ; en cas de refus, état valide précédent conservé et erreur observable. |
| Observateur | Evénement registre/périphérique/moteur | Utiliser ses données sans déclencher un GET. Une incohérence invalide l'opération concernée. |
| Client | Demande explicite de vérification | Un GET state ; divergence/erreur signalée, aucun renvoi. |
| Registre TimoxVasio | Fermeture de connexion ou processus terminé | Retrait des déclarations liées à cette connexion ; événement réel. Une nouvelle déclaration est une nouvelle action explicite, pas la réparation automatique de la précédente. |

Ce contrat de référence doit être confronté au code et aux essais ; il ne signifie pas que les deux PR sont déjà conformes. Le procédé standalone à topologie figée a été corrigé dans #286 ; l'édition SCMixer conserve son contrat de publication existant.

## Constats et actions — ordre de traitement

P0 = incohérence de conception / blocage Linux ; P1 = coût ou traitement superflu ; P2 = qualification/outillage. Les emplacements correspondent aux sources inspectées de la branche de travail ou à la base TimoxVasio ; les numéros de ligne peuvent évoluer.

| ID | Priorité | Preuve / emplacement | Action / état |
|---|---|---|---|
| ARC-01 | P0 | `experiments/qt-faust/portable/build.py:28–59`, `Mix.cpp:310–330,744–757` : choix moteur implicite dupliqué ; trois DLL compilées/chargées même lorsque SC joue | Choisir le moteur de référence avant génération ; supprimer les artefacts, branches et prédicats devenus inutiles. À traiter. |
| ARC-02 | P0 | `engine/src/sc/lane-plan.js`, `lane-splitters.js:100–153` et `engine/sc/graph.scd` décrivent chacun les règles d'ordre/présence des étages | Ramener à un plan canonique du couloir ; matérialisation live/export distincte seulement si fonctionnellement nécessaire. À traiter. |
| ARC-03 | P0 | `portable/profile_data.py:42–128` reproduit le validateur JS ; un ordre inverse des sorties et sources a été accepté lors du test Python ; `graph_data.py:125–126` transforme `laneRecord` en Skip | Réutiliser le validateur et le plan existants aux frontières d'entrée ; refuser les opérations non prises en charge. [PR #257](https://github.com/timox/SCMixer/pull/257) : refus à la frontière JSON et ordre vérifié sans replanifier. Le validateur miroir reste à unifier ; refus en atelier à instruire, sans dupliquer le contrôle. |
| ARC-04 | P0 | `portable/portable_defs.py:43–110` (base) : paramètres non numériques → 0 ; échec du chemin biquad natif → seconde compilation FaustCollision, déclenchée pour d6 dans un journal du banc DJ | [PR #260](https://github.com/timox/SCMixer/pull/260) : chemin sélectionné avant compilation, refus en cas d'échec, une lecture des contrôles et sources ; compatibilité syntaxique Faust corrigée. Tests Linux OK ; qualification Windows et transitions ouverte. |
| ARC-05 | P0 | `.github/workflows/portable.yml` Windows 2022, `windows.py`, MinGW ; `portable-layout.js:348` exige .exe ; `portable-build.js` pas de cible OS ; `presets.js:255` seul artefact conservé | Définir fabrication native multi-OS sans dupliquer la logique du modèle. Nom et manifeste de l'artefact découplés du modèle. À traiter après ARC-01–04. |
| ARC-07 | P0 | 98 modules JS/MJS (espree), 343 imports relatifs : cycles `contract/lanes.js ↔ contract/schemas.js` et `session/session-model.js ↔ session/lane-steps.js` | [PR #261](https://github.com/timox/SCMixer/pull/261) : 336 arêtes, zéro SCC cyclique ; parse unique dans errors.js, composition du schéma des couloirs après Snapshot, retrait des deux z.lazy de contournement. 198 tests passés ; CI Windows/Linux verte ; analyse des dépendances de dossiers/C++ reste à qualifier. |
| ARC-06 | P0 | `portable/Audio.h:6,29` contient windows.h et HANDLE jusque dans Data ; `Audio.cpp:49`, `Driver.h`, `DevicePanel.h`, `Mix.cpp` mêlent primitives système et orchestration | Isoler IO/processus/notifications dans la frontière système existante ; garder le code DSP et le plan indépendants. À traiter. |
| EVT-01 | P0 | Standalone `Timox.h` GET automatique à 100 ms et à la réception de client.routing.changed ; `PortableWindow.h` GET après arrêt/erreur | Retrait des GET après publication, événement de refus consommé directement, bouton vérification seul GET de vérification ; test loopback adapté. Proposé #256, compilation Qt Windows à vérifier ; dépend de #164 pour le payload de refus. La sélection du pilote conserve sa lecture initiale d'information, distincte de la publication. |
| EVT-02 | P0 | `portable/Driver.h:237–249`, `PortableWindow.h:100–103`, `Timox.h:139–146` : réservation tardive puis jusqu'à 60 réinitialisations ASIO espacées de 50ms | Décision utilisateur : E/S du modèle figées en sortie de l’édition des couloirs ; le portable ne redimensionne pas le pilote. Correctif `codex/p0-fixed-standalone-io-20261227` : ouverture unique ou refus explicite, publication uniquement descriptive. [PR #286](https://github.com/timox/SCMixer/pull/286) fusionnée, test simulé ASIO Windows réussi ; qualification matérielle non réalisée. |
| EVT-03 | P0 | SCMixer `timoxvasio-client.js:481–505` : reconnexion automatique et republication ; `desktop/src/ApiClient.cpp:23–26` GET d'état déjà envoyé par WS (`engine/src/api/server.js:165`), GET paramètres sur événement moteur | Distinguer interruption d'un flux et demande explicite ; supprimer lectures redondantes. [PR #258](https://github.com/timox/SCMixer/pull/258) : timer de republication supprimé, GET d'état Qt supprimé. Reconnexion du flux Qt et lecture du catalogue sur événements restent à instruire ; Qt Windows et moteur qualifiés en CI. |
| EVT-07 | P0 | `engine-process.js:310–315,573–605` déclenche applyRoutes sur routingReady ; `timoxvasio-client.js:412–428` GET et configuration.apply, :326–332 préparation de capacité soumise à une réponse | Distinguer déclaration et configuration, démontrer nécessité des deux traitements ; formaliser capacité avant ouverture, pas de GET déclenché par événement de publication. À traiter. |
| EVT-04 | P0 | TimoxVasio `src/wasapi_bridge_manager.cpp:135–190,503–535` ouvre/ferme/réouvre et relance pont ; `native_audio_manager.cpp:96–112` réouverture sur notification | Une préparation et une ouverture ; session en erreur jusqu'à nouvelle action, sans arrêter des routes indépendantes. Audit approfondi dans [#164](https://github.com/timox/TimoxVasio/pull/164), refactor bloqué par qualification COM/ownership du FIFO. Modèle single-open local identifié, non implémenté. |
| EVT-05 | P1 | SCMixer `runtime/process-registry.js:60–83` assimile corruption/IO à registre vide ; `engine-process.js:1247,1266–1278` erreurs de libération ignorées ; `desktop/src/ApiDocument.cpp:29–61` demandes perdues/rejouées | [PR #263](https://github.com/timox/SCMixer/pull/263) : seul ENOENT autorise un registre initial vide ; erreur IO/JSON/identité ou PID dupliqué refusés avant inventaire et écriture. Nettoyage et lectures restantes à traiter. |
| EVT-06 | P1 | TimoxVasio `src/vasio_driver.cpp:477–497,645–650` : substitution du régime de priorité et de l'exécuteur de nettoyage | Choix RT explicite ; analyser durée de vie du nettoyage avant de supprimer la seconde méthode. À qualifier. |
| DSP-01 | P0 | `portable/Graph.h:248–269,349–355,431–449` fondu dépendant de la taille de bloc ; SC A/B VarLag 20 ms, envoi 5 ms, bypass immédiat dans `scengine/player.scd:151–154` | Définir sémantique de transition unique en temps/échantillons ; refuser l'export d'une sémantique différente. Banc existant de transitions à compléter. |
| DSP-02 | P1 | `graph_data.py:200–201`, `sc_plan.py:27–30`, `build.py:48–50` reconstruisent tables/sondes pour deux exécuteurs | Abaisser le plan une fois pour le moteur retenu. À traiter avec ARC-01. |
| DSP-03 | P1 | `engine/sc/lane-spectrum.scd`, `viz.scd`, `vst-host.scd` : registres de présence parallèles à la bibliothèque ; sondes déplacées en série et toutes libérées lors d'échec | Spectre et onde : réutilisation de `~mxLoadDefs` / `SynthDescLib.global`, retrait des seules définitions nouvellement chargées si confirmation refusée ; contrôle local sclang 3.13 à frontière serveur simulée, après relecture 4→2 synchronisations et confirmations, deux SynthDefs sérialisées identiques. Test live de spectre étendu pour vérifier aussi le chargement de l'onde (test audio d'onde ignoré en CI sur carte virtuelle) ; qualification scsynth réelle en CI. [PR #350](https://github.com/timox/SCMixer/pull/350) fusionnée `0712398684f89e23b1da25e79833766ec621cd1d` (arbre exact, CI 52485271697/52485271716, 9 verts, 653 réussis/5 ignorés/0 échoué moteur). Refus de sonde : la demande rejetée était encore mémorisée dans `~mxLaneSpectrumLast` et rejouée par `~mxLaneSpectrumRefresh` lors de l'ouverture/retrait d'un VST (`vst-host.scd`). sclang 3.13, frontière serveur simulée : 1 confirmation, 1 sync, 1 bundle de nettoyage et 1 d_free au refus, chacun à 2 après refresh avant correction ; chacun reste à 1 après correction, cibles vides et cause inchangée. Réinitialisation de la demande existante au refus, aucun retry ni état ajouté. Test live existant étendu à la confirmation refusée puis refresh, [PR #351](https://github.com/timox/SCMixer/pull/351) fusionnée `64d4a944af0a1f4faff061b1114f6b23e69ffbe1` (arbre exact, CI 52488002976/52488003171, 9 verts, scsynth réel et 653 réussis/5 ignorés/0 échoué moteur). Refus pendant le refresh après ouverture d’insert : avant correction, une sonde active est libérée mais le résultat `failed|cause` n’est pas relayé, donc le client conserve un affichage obsolète. sclang 3.13 à frontière scsynth simulée et récepteur OSC localhost réel : une sonde active et un point VST en attente, ouverture puis confirmation refusée ; 1 événement normal avant correction, 2 événements (résultat normal et cause du refus) après. Même canal de placement, même acceptation du résultat et même alerte, pas de nouveau flux ni de relance. API : 2 abonnés informés, points actifs vides, aucune nouvelle commande ; tests spectre/relais et contrat OpenAPI verts (28 tests distincts). QML : retrait des trames et statistiques, arrêt de la capture/comparaison existantes, sélection conservée ; test Qt et scénario réel scsynth étendus, qualification native en CI requise. CI initiale 52490788608, test scsynth 518 : le récepteur OSC fournit un Symbol, confirmé par sclang 3.13 réel ; assertion corrigée par `asString` sans changer le résultat exigé. Nettoyage avant envoi du bundle : un `basicNew` préparé mais jamais envoyé ne crée pas de nœud serveur. Vrai sclang à frontière serveur simulée : active 3001, préparée 3002, refus largeur 3 ; avant libération des deux identifiants, après 3001 seule. Rejeu des bundles sur scsynth 3.13 NRT avec la vraie SynthDef de spectre : `FAILURE IN SERVER /n_free Node 3002 not found` → aucun échec. Refus avant toute création : bundle vide 1→0 ; refus de sync après envoi : même `n_free` du nœud engagé. Cause inchangée, pas de relance. Test live étendu à la sonde préparée et aux erreurs de libération, CI réelle requise. Registre VST, déplacement et libération sélective en cas d'échec partiel restent à traiter ; les déplacements explicites après changement de graphe sont conservés (un autre nœud peut s'intercaler sans changement d'identité de l'ancre). Aucun gain CPU ou test matériel revendiqué. |
| DSP-04 | P1 | `Graph.h:359–365` Meter calcule maxima non consommés ; `Audio.cpp:32–49` sondes calculées sur tous points ; `Probe.h:140–147` ring LUFS calculé même sans utilisateur | Retirer calculs morts après vérification de consommateurs ; traiter les seules mesures effectivement demandées ; mesurer coût CPU avant/après. [PR #259](https://github.com/timox/SCMixer/pull/259) : maxima inutilisés retirés, ancrages conservés, banc livré. Coût des sondes réellement consommées et ring LUFS restent à examiner. |
| DSP-05 | P1 | Standalone mesure stéréo, Atelier SC mesure largeur entière ; opérations `SetEvent` dans callbacks | Définir contrat des mesures ; qualifier coût réel avant changement du mécanisme de notification. À traiter ; aucun décrochage démontré. |
| CI-01 | P1 | `portable/build.py:60–62` tests génériques par chaque maquette ; `portable.yml:63` répète test_profile déjà en CI ; `version.py:121–124` répète les trois tests CPU après `build.py:76–85` | [PR #262](https://github.com/timox/SCMixer/pull/262) : suites invariantes déplacées vers CI existante ; une qualification du binaire par cible CPU ; version et intégrité du modèle contrôlées après téléchargement. |
| CI-02 | P0 | `Mix.cpp:746–748` --avx2 silencieusement converti en FMA/x64, `portable.yml` pas de déclenchement PR | [PR #262](https://github.com/timox/SCMixer/pull/262) : AVX2 explicite incompatible ou flags contradictoires → erreur 36 ; qualification Windows du générateur appelée par la CI PR. Résultats finaux attendus. |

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

## Passe suivante — lots proposés et gains mesurés (27 décembre 2026)

Les trois PR sont séparées et empilées sur #256 à `c6e3244aa328aaa472bed271e7a49b18f68997b6`, sans fusion. Les tests ont été exécutés localement sur la copie de travail (avec les autres lots indépendants présents) ; les fichiers modifiés sont identifiés par leurs blobs et les commits PR ci-dessous. La CI doit confirmer sur chaque SHA. Aucun nouveau moteur, cache, protocole ou dépendance audio.

| Lot / SHA de PR | Avant | Après | Mesure ou preuve |
|---|---|---|---|
| ARC-03 #257 `5f9beb81234e3f173f6ed4abbf682ca6e3262a68` | Ordre inversé, boucle, sidechain tardif acceptés ; laneRecord abaissé en Skip | Refus avant génération, aucune sortie de génération en cas de refus ; plan valide conservé | 24/24 tests test_profile, test_catalog, test_bench_model. 6 couloirs/8 arêtes 389,60 → 398,25 µs (+2,22 % ; +8,65 µs) ; synthétique 128/252 5628,93 → 6017,92 µs (+6,91 %). Coût de validation supplémentaire, pas un gain audio ; pas de second tri topologique. |
| EVT-03 #258 `285d6cc4e93afe368373dd7bbffee7862748f85a` | Après fermeture et 1001 ms simulées : 2 connexions, 3 publications total | 1 connexion, 2 publications total ; aucune nouvelle connexion/publication automatique après rupture | Test existant avant patch échoue avec [2,3], après passe [1,2]. 32/32 tests JS ; Prettier/ESLint OK. GET state desktop à raccordement 1 → 0 par inspection ; GET initial catalogue conservé (HTTP total 2 → 1). 52/52 gardes Node desktop, test natif Qt modifié mais non exécuté. |
| DSP-04 #259 `fdce58e00c845a8f3aa3be74dd6e932b382f35aa` | Maxima de Meter sans lecteur | Ancre Meter et mesures de points maintenues, aucun pic concurrent | Banc exploratoire 1,969999 → 1,757282 µs/bloc (-10,798 %). Banc final livré 1,860190 → 1,800855 µs/bloc (-3,190 %) ; variabilité, ne pas extrapoler. 716800 octets / 179200 float32 identiques bit à bit, SHA256 f695ef2a1465ae423e70f4a46a61d59971d2f9e74d54187c3fe123346125d2c2. Test C++ routage Linux OK. |

DSP-04 : AMD EPYC 9V74, g++ 14.2, -O3 -ffp-contract=off, 5 couloirs, Meter stéréo, blocs 64, sept essais alternés d'un million de blocs sur même CPU. Plages finales avant 1,765010–2,238795, après 1,725967–1,904272 µs/bloc. À 48 kHz, suppression de 96000 paires abs/max/s et 1500 accès atomiques/s par Meter stéréo. Le test et le banc partagent la fixture, sans pilote ni calcul des sondes Spectrum dans le temps mesuré. Repro depuis la branche #259 : `git show c6e3244aa328aaa472bed271e7a49b18f68997b6:experiments/qt-faust/portable/Graph.h > /tmp/Graph.h` puis `python -B experiments/qt-faust/portable/bench_meter.py --baseline /tmp/Graph.h --faust-include /chemin/vers/include`.


### DSP-04b — historique de sonde uniquement pour les lecteurs concernés (28 décembre 2026)

- Constat sur `487dbe6365880235fd355f85a1297c0cdf061b29` : `StereoProbe::process` calcule le cumul glissant de trois secondes (`longRing[2250]`, `longSum`) pour chaque bloc et chaque point. Recherche des usages : `portable/Audio.cpp` (couloirs + points), `portable/Headless.cpp` (profil) transmettent toujours `nullptr` au résultat Loudness ; les seuls véritables lecteurs 3 s sont `live.cpp` et `windows.cpp`, qui publient à 10 Hz. Le cumul de 400 ms, le poids K, le spectre, le RMS, le peak et les autres éléments de Frame sont réellement consommés et conservés. [SuperCollider 3.14.1, RunningSum, FeatureDetection.cpp:346–395](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/FeatureDetection.cpp#L346-L395), blob `0849065acfa83600eb711dc9cb9113b55390049c` : le tampon d'historique appartient à l'instance du UGen qui le calcule ; notre `engine/sc/lane-spectrum.scd` produit le short-term lorsque son SendReply loudness le consomme. On conserve l'algorithme existant, sans ajouter un DSP ni recopier la mesure.
- Propriété : chaque lecteur de Loudness conserve son unique historique 3 s (initialisé avec la sonde et alimenté à chaque bloc même sans publication). La routine commune fournit la même énergie de bloc déjà calculée à ce lecteur ; les consommateurs de Frame seuls n'allouent ni ne mettent à jour cet historique. Aucun changement de format Frame, de sélection de points, de fréquence de publication, de valeurs mesurées ou d'audio. Pas de cache ni de deuxième calcul de poids K, pas de modification Graph/SDK/sidechain/FilePlayer.
- Preuve locale C++17, GCC 14.2, AMD EPYC 9V74, `-O3 -ffp-contract=off -mavx2 -mfma`, 48 kHz, blocs 64, FTZ/DAZ, 6 sondes × 6000 blocs, signaux déterministes stéréo corrélés/anticorrélés/indépendants/silence et NaN/Inf de test. Publication Frame tous les 50 blocs, Loudness tous les 75. Durée 8 s, plus de deux rotations de l'historique long. Avant/après **strictement bit à bit** : sans lecteur 3 s 230400 octets SHA256 `28427ac713220a181bd983c65591324047e26a162dc2d7e3c0003d5dfbc1522e` ; avec lecteur 3 s 238080 octets SHA256 `8aa4ca06d80bbd973e4ac3c4239bb72a68289646f730230522efa79f8c476e31`. `sizeof(StereoProbe)` 35400 → 17392 octets (18008 économisés, ~50,87 % par sonde), sonde + historique 3 s inchangés à 35400. Compilation effective de `Audio.cpp` en ELF partagé à partir de la fixture Graph existante du même SHA réussie ; ce n'est pas une fabrication complète Linux. clang-format 18.1.8 vérifié. Les exécutables historiques live/windows et le matériel ne sont pas exécutés localement.
- Banc `experiments/qt-faust/portable/bench_probe_consumers.cpp`, basé sur le banc de sonde utilisé précédemment pour les profils CPU, une seule fixture pour les deux modes. Sur CPU logique 0, sept essais alternés avant/après, 6000 blocs par essai dont 5800 chronométrés, médiane des moyennes : 6 sondes 46,023296 → 46,917163 µs/bloc (+1,94 %), 32 sondes 224,094039 → 226,665630 µs/bloc (+1,15 %). Première série locale sur la même boucle : 43,549903 → 41,737535 et 295,956106 → 275,865027 µs/bloc. Variabilité du runner importante : **aucun gain CPU établi**. En revanche un cumul long inutile et 18008 octets par sonde sans lecteur 3 s sont retirés de façon déterministe. Aucun xrun ni mesure ASIO/PipeWire revendiqués. Le coût des autres mesures par consommateur et le périmètre multicanal DSP-05 restent à traiter.
- Reproduction en utilisant le dossier de référence et le code du banc livré, sans modifier la source audio ni lancer un nouveau test CI redondant :

```sh
mkdir -p /tmp/probe-consumer-before
git show 487dbe6365880235fd355f85a1297c0cdf061b29:experiments/qt-faust/Probe.h > /tmp/probe-consumer-before/Probe.h
p=experiments/qt-faust
g++ -std=c++17 -O3 -ffp-contract=off -mavx2 -mfma -DBASELINE -I/tmp/probe-consumer-before "$p/portable/bench_probe_consumers.cpp" -o /tmp/probe-before
g++ -std=c++17 -O3 -ffp-contract=off -mavx2 -mfma -I"$p" "$p/portable/bench_probe_consumers.cpp" -o /tmp/probe-after
for mode in 0 1; do
  /tmp/probe-before 6 6000 "$mode" /tmp/probe-before.raw &&
  /tmp/probe-after 6 6000 "$mode" /tmp/probe-after.raw &&
  cmp /tmp/probe-before.raw /tmp/probe-after.raw &&
  sha256sum /tmp/probe-after.raw || exit 1
done
```

### Réutilisation des références libres et preuves

- ARC-03 : computeOrder existant et validate_graph, SuperCollider 3.13 SHA `31885032db394f4d2b7d39eaf90e17927383e39d`, `server/scsynth/SC_Group.cpp:65` Group_Calc, `SC_Graph.cpp:537` Graph_Calc parcourent l'ordre établi. Aucun code amont copié ; pas de généralisation sur les cycles SC. Conserver plan existant, refuser ordre invalidé. La validation miroir JS/Python reste un chantier.
- EVT-03 : état WS existant server.js et client TimoxVasio ; PipeWire 1.4.9 SHA `fd60e04525f3a04d90bf50085222e0cc9139b4a4`, `src/tools/pw-cat.c:672,728` on_core_error/on_state_changed : EPIPE/erreur/déconnexion interrompent le procédé. Pas de nouveau protocole. Une modification effective de session peut émettre une nouvelle déclaration ; ce n'est pas une reprise de la précédente.
- DSP-04 : SuperCollider 3.13 même SHA, `server/plugins/TriggerUGens.cpp:2374–2564` SendPeakRMS, next_a/next_k, SendNodeReply : mesure explicite avec consommateur ; garder Audio.cpp et points existants, pas de banque concurrente. Le benchmark réutilise la fixture test_graph.py.
- EVT-04 : TimoxVasio `src/wasapi_clock_host.cpp:85–118` modèle single-open déjà existant, PortAudio v19.7.0 (Pa_OpenStream/Pa_GetStreamInfo/Pa_StartStream, PaWasapi_GetFramesPerHostBuffer), Mixxx 2.5.0 `src/soundio/sounddeviceportaudio.cpp:339–385` même PaStream. En création 2 Open + 1 Start par pont (4 ouvertures pour 2 ponts) contre cible 1+1 (2 pour 2) ; décompte statique, non mesure d'un patch. Réutiliser le worker propriétaire pour allouer FIFO après Open et publier via ready existant ; pas de transfert inter-thread COM. Voir [rapport #164](https://github.com/timox/TimoxVasio/blob/codex/quick-fail-routing-20261227/docs/audits/quick-fail-2026-12-27.md). Pas de patch non qualifié ni nouvelle PR pour EVT-04.

### Prochain ordre de travail

P0 restant : EVT-04 (lifecycle WASAPI à qualifier), EVT-07 (déclaration et configuration du routage), ARC-01/02 (moteur Faust unique et plan canonique, maquettes ordinales à traiter), ARC-05/06 (cible Linux et frontières système). Aucune revendication d'absence de décrochage, de gain d'insertion DSP complet ou de standalone Linux fini.

## Passe ARC-04 et ARC-07 — 27 décembre 2026

Deux PR indépendantes empilées sur #256, non fusionnées. Fichiers des lots vérifiés par blobs de la branche #256 avant modification. Essais locaux, copie de travail contenant d'autres lots indépendants ; CI à confirmer sur SHA de chaque PR.

| Lot / SHA de PR | Avant | Après | Mesure |
|---|---|---|---|
| ARC-04 #260 `a6091e885f4ee71779304b47682068e42565b683` | Repli si compilation ou liaison échoue ; valeur invalide remplacée par zéro ; deux lectures des contrôles et de la source | Une sélection préalable, erreur terminale ; validation une fois; huit DSP identiques | Banc de 8 DSP déjà traduits, 3 alternances : médiane 9,584063 → 9,274465 s (-3,23 %), lectures .controls 16 → 8, .dsp 16 → 8, 8 invocations Faust inchangées. Huit en-têtes identiques SHA256 et contrôles identiques. |
| ARC-07 #261 `14dfd6d8ea0958c78633ee241378375a29bb49b4` | Deux SCC cycliques, 343 arêtes | 0 SCC, 336 arêtes ; 2 z.lazy de contournement supprimés | 118/118 tests existants avant et après + 80/80 autres tests routes après, 198/198 au total. Prettier, ESLint ciblé, diff --check OK. Modules locaux accessibles lane-steps 21 → 8, lanes 7 → 2, analyzer 23 → 3. |

### ARC-04 : preuve du chemin de secours réellement emprunté

Trace locale antérieure du modèle DJ à neuf DSP : `d6: native call layout unsupported, keeping FaustCollision`, suivie de la tentative sur `d6.dsp`, qui échoue SIGALRM (Faust 2.79.3). Le binding des 14 biquads réussissait, mais `eq_controls.bind` cherchait exclusivement l'incrément de boucle `faust_wrap_add(i0, 1)` alors que le compilateur Linux émettait `i0 + 1`. Une seule reconnaissance stricte des deux syntaxes connues, refus pour toute autre forme/ambiguïté. Ce n'est pas une nouvelle implémentation DSP. Le split contrôle/audio choisi reste actif si aucun biquad natif dans le préfixe.

- Procédé : lecture et validation des valeurs de contrôle une fois par SynthDef → métadonnées et traduction existantes → sélection des transformations par leurs préconditions → compilation des composants sélectionnés → liaison → artefacts ; toute erreur arrête la génération. Une absence d'optimisation applicable autorise la compilation d'origine, jamais un échec.
- `python -B experiments/qt-faust/portable/test_native_biquads.py` réussi (C++ et invariants Python). Une invocation Faust si erreur de compile ou de bind, aucune seconde ; cas sans optimisation : un appel direct. Valeurs invalides, NaN, Inf, doublons refusés.
- Comparaison : sur le banc `prepare_model({}, out, True)`, traductions locales antérieures avec l'EQ de sortie retiré du plan (huit DSP), recopier build/synthdefs et build/faust dans un dossier propre par essai, exécuter `write_metas` puis `compile_faust` avec le code de base et celui du lot, mesurer perf_counter et compter Path.read_text des extensions .controls/.dsp et run du compilateur. Avant 10,114 / 9,584 / 9,050 s, après 8,944 / 9,274 / 10,927 s ; variance, pas de gain temps réel déduit.
- Neuf DSP du modèle complet, mêmes traductions locales : 10 invocations Faust (deux composants pour d6, pas de repli), 11,928 s ; d6 14 biquads natifs, 122 contrôles de bloc. C++ g++ -O3 -ffp-contract=off, 256 blocs de 64 échantillons stéréo à 48 kHz, sorties finies, crête 0,149999976 (test de démarrage, non équivalence numérique des transitions). Préfixe synthétique sans section native également vérifié en banc isolé.
- Réutilisation : [FaustCollision df1fc95](https://github.com/vanderaalle/faustcollision/blob/df1fc95e8ffc453b85e6a56276a56f494c8bd22e/translator/build.py#L63-L95), translator/build.py:63–95 (échec de traduction → sortie 1) ; [Faust 2.79.3](https://github.com/grame-cncm/faust/blob/384f648988c05640a42637cb89e7191e9ad7d6eb/compiler/generator/cpp/cpp_instructions.hh#L452-L471) et [2.95.5](https://github.com/grame-cncm/faust/blob/ba7873735a7168ae2a7492f3a75312c6cbccd917/compiler/generator/cpp/cpp_instructions.hh#L454-L486) visit(BinopInst*) et cpp_code_container.cpp:319 : génération de l'addition directe puis helper wrap pour int32. Réutilisation du compilateur, du traducteur et des optimisations existantes sans dépendance supplémentaire.
- Limite : la chaîne Windows est verrouillée à Faust 2.95.5, non exécutée ici ; modèle natif Linux complet et ASIO non qualifiés. Aucun gain de latence UI ni de traitement audio revendiqué.

### ARC-07 : organisation du code

Les schémas `Lanes` et `ProcessingVariantSnapshot` ne sont pas récursifs ; les deux `z.lazy` ne servaient qu'à différer la dépendance circulaire. Le constructeur de Lanes est appelé une fois dans schemas.js après Snapshot, avec validateLanes existant ; pas de deuxième contrat. La validation parse est déplacée sans modification de sémantique dans contract/errors.js. Pas de re-export de secours, wrapper ni nouveau module.

Analyse par AST espree des imports statiques relatifs (98 modules .js/.mjs sous engine/src ; aucun cycle détecté après). Mesure à froid Node v24.24.0 : 12 processus neufs/cible hors échauffement, ordre mélangé seed 246, temps autour de await import() par performance.now(), machine partagée.

| Import | Avant (ms) | Après (ms) |
|---|---:|---:|
| lanes | 104,33 | 82,67 |
| lane-steps | 214,28 | 124,24 |
| analyzer | 210,85 | 84,03 |
| schemas | 104,07 | 110,28 |
| session-model | 212,98 | 241,04 |

Dispersion importante (session-model 169–392 vs 188–375 ms) : seule la réduction certaine des dépendances est retenue comme gain architectural, pas de déduction sur la modification d'un couloir ni les performances DSP. Tests existants ciblés et routes sans duplication ; aucun nouveau test de comportement déjà couvert. Voir PR et rapport de qualification.

## Qualification et intégration des PR (décision du 27 décembre 2026)

L'agent créateur suit les checks, traite les commentaires et résout les fils effectivement corrigés, qualifie puis fusionne. Aucun contournement de la CI. Intégration progressive sur #256 avant main, dépendance TimoxVasio #164.

| PR | Résultat et action |
|---|---|
| #257 | CI style/contrat + Debian 13/Ubuntu 26.04 PipeWire/paquets réussies (52036397364 / 52036397366). Tests Windows non déclenchés par ce lot. Fusion **dans branche #256**, commit b2bfbff5fb1571777405744b03ed5fb165b117a6. |
| #259 | CI style/contrat/Linux réussies (52036507881 / 52036507977) ; test C++ local. Fusion dans #256, commit 59b9fef9186bc6c31c18948c74813f93659e0e20. |
| #260 | CI style/contrat/Linux réussies (52037780573 / 52037780659) ; compile Faust 2.95.5 Windows non exercée dans cette CI. Fusion dans #256, commit 9c4a9c4677ba15e6b610c799a29a8a5eef506b26. |
| #258 | CI 52036406397 : Qt 17/18 bins OK, tst_mixerpreview attendait 3 requêtes alors qu'il n'en reste que 2 (catalogue + modèle, état par WS) ; assertion corrigée f194cb04c0ea519ca071c207a4ec7c0e418a48b2, 52/52 gardes Node desktop. Moteur Windows : 2 échecs NRT hérités de #256, voir ci-dessous. |
| #261 | CI moteur Windows 160899998941 : mêmes 2 échecs NRT hérités de #256, pas de régression propre démontrée. Linux en cours lors du contrôle initial ; qualification après intégration du correctif base. |
| #256 | Deux erreurs reproductibles CI 52032221801 (moteur 160881275182) : fixture sans révision + assertion de message UGen. Correctif de la fixture décrit ci-dessous, CI intégrée à confirmer. |
| TimoxVasio #164 | Conflit réel AGENTS.md avec main (évolutions MIDI), aucune CI exécutée sur ancien HEAD, suite queued. Résolution en cours sans suppression des règles de main. |

Aucun commentaire/review thread au contrôle initial des 7 PR. #257/#259/#260 fusionnées sur branche d'intégration et non main, qualification native finale distincte des tests locaux. Vérifier les nouvelles CI au SHA intégré.

**NRT** : le test synthétique `impulse-render.test.js` construisait des couloirs sans révision, puis ajoutait une étape tone sans faire évoluer la révision. `laneSplitterCode` supprimait donc le traitement inutile aux révisions identiques, ce qui générait un `;` seul avant capture. Reproduction réelle via `File.readAllString(snapshot).compile` sur SC 3.13 : `ERROR: syntax error, unexpected ';', expecting '}'`, ligne 95. Révisions des fixtures cohérentes avec le contrat (pas de réintroduction du recalcul) : même script compilé avec succès `MX-COMPILED`. Le 2e test reconnaît strictement le nom UGen ZZZ dans l'erreur réellement émise, notamment `UGen 'ZZZ' not installed.` (Windows SC 3.14.1). Deux tests NRT exécutés localement et réussis (SC 3.13, `SCMIXER_SC_PLUGINS` explicitement renseigné), test live snapshot non exécutable localement faute de serveur JACK autorisé ; CI Windows requise. ESLint/Prettier OK.

**EVT-02/07** : l'allocation dynamique des buffers au-delà de 8 est intentionnelle. Arbitrage utilisateur ultérieur : topologie standalone figée ; aucune demande automatique de redimensionnement du pilote, contrairement à la gestion des couloirs dans SCMixer. Le pilote annonce sa capacité ; la création des buffers sélectionne les canaux requis et refuse une capacité insuffisante.


## Passe CI-01/02, EVT-05 et intégration — 27 décembre 2026

| Lot | Avant | Après / preuve |
|---|---|---|
| #262 `b3b35bbfcdd04bc58576d2dfbcdb010d50d79f0c` | 3 suites invariantes et 6 exécutions du binaire par génération | 0 suite invariante par modèle et 3 exécutions du binaire assemblé (une par profil CPU), suites invariantes dans CI sources ; 6 invocations retirées. Mesure Linux des trois suites : 0,959 + 4,893 + 2,109 = 7,961 s évitées par génération, temps Windows et CPU audio **non mesurés**. 24/24 Python + 2 suites C++ Linux OK. CI Windows portable 52040205541, job 160907047331 : invariants C++, standalone généré, 3 profils CPU avec test audio synthétique, refus flags contradictoires, artefact et manifeste verts. Linux 52040205547 vert. Fusion dans #256. Journaux CI : 4,845 s (deux invariants C++ déplacés) et 2,281 s (trois exécutions conservées). Coûts observés, pas un A/B Windows direct avant-après. Les 3 profils publient 6 sondes et donnent la même énergie 0,4096 puis 0,3072 pour le fader testé. |
| #263 `3854fe7e8e00894b559f3fa5b468811bd5f9343b` | Registre illisible ou objet JSON assimilé à un tableau vide, test existant exigeait cette substitution | Refus avec cause ; seules les données absentes ouvrent un registre initial vide. Aucune énumération de processus ni écrasement du registre incohérent. Test existant remplacé ; 19/19 tests ciblés Linux, deux inventaires Windows ignorés localement, lint/format OK. CI Windows moteur 52040487971 et Linux 52040487784 vertes. Fusion dans #256. |
| #258 `3428617f176e685a3b3a7aab877b051c28278bf2` | Échec Qt test obsolète et NRT hérités | CI 52039886059 complète, y compris Windows Qt et SC, Linux 52039886106 complet ; fusion dans #256 `995a88218339a09da7792bba28c66c90b1b1d6c8`. |
| #261 `5a24279dc496cfd93aa550dd49c7b6187527b4b1` | Échecs NRT hérités | CI 52039881133 moteur Windows et style verts (Qt non déclenché), Linux 52039881131 complet ; fusion dans #256 `1ae07584af212dc349f0b8a2acfbce0f05499ad8`. |
| #256 `c713ee23b842b1d8b076ddaf1028390862034252` | Fixture NRT incohérente | CI 52039185441 et Linux 52039185852 vertes après correction. La nouvelle branche d'intégration sera qualifiée au SHA final avec #262/#263. |
| TimoxVasio #164 `068685dda28c6775d79ab0ea14f63520c65b97c8` | Conflit AGENTS avec main, 3 tests GUI ne publiaient pas d'événement réel ; API.md omettait driver.diagnose | Merge main dans la branche PR, conflit résolu en conservant MIDI/Link et quick fail ; mocks raccordés aux événements, documentation FR/EN et contrat API alignés. GUI 52040283939, SDK Linux 52040283952, PWAR 52040284023 verts ; SDK Windows 52040283878 en cours. Aucun GET de confirmation ajouté. |

### EVT-02/07 — conception de l'allocation dynamique à conserver

Constat : `Driver.h` exécute ASIOInit puis, si les entrées sont insuffisantes, une déclaration manageInputs et jusqu'à 60 réinitialisations espacées de 50 ms (3 s de temporisation maximale, **pas** un gain mesuré). `PortableWindow.h::settled` appelle ensuite attach à nouveau, d'où seconde publication possible. Dans TimoxVasio, `VasioClientManager::SetClientChannels` modifie les capacités annoncées dans le mapping et signale le client. Pour scsynth, `PrepareScsynth` et `TakePreparedLocked` constituent déjà la réservation consommable ; `Scan` applique les canaux avant `SetEngineAttached(true)` et `SignalClient()`. Le SDK ASIO 2.3 (PDF blob f45a512c966232a50eacfff2fd1d5da58bd0b42d, p.5–6, 20, 30) distingue l'initialisation, la lecture de capacité, la création des buffers et le reset (arrêt/exit puis init explicite). La boucle n'est pas ce lifecycle.

**Décision définitive du 27 décembre 2026** : aucune extension du contrat TimoxVasio. Le modèle a des E/S et leurs largeurs définies dans l'édition des couloirs, figées au passage dans l'atelier. Existant vérifié : `portable.js::portableModel` dérive le graphe du modèle enregistré ; `portable-layout.js::validatePortableLayout` ne permet que l'ordre et les libellés des tranches existantes, et `Audio.h::defaultRouting` dérive les ports de `graph::ports` généré. Aucun second contrat de topologie ajouté. Le procédé du standalone est indépendant de la gestion dynamique de SCMixer : initialiser le pilote, lire une fois les capacités, comparer au dernier indice physique affecté (et non au seul nombre de canaux logiques), vérifier le format et ouvrir une seule fois les buffers. Refuser immédiatement un indice hors capacité ; après ouverture réussie seulement, le client TimoxVasio peut publier son routage descriptif sans `manageInputs` ni acquittement. Une capacité supérieure à 8 reste prise en charge dès lors que le pilote l'annonce. Le mécanisme de configuration des capacités de TimoxVasio (valeur par défaut et profil exécutable) reste inchangé. Pas de nouveau contrat, de réservation, de cache ni de relance. SCMixer éditable conserve ses publications et sa gestion dynamique.

Références : SDK ASIO 2.3 embarqué dans TimoxVasio `e0e53149dfaff3114ce08fcd55397fb82d3aa63e`, `asiosdk/common/asio.h:578,824–861` ; `src/vasio_driver.cpp:245–249,371–375` (capacité annoncée, vérification des indices) ; `docs/API.md:134,508–526` (profils et publication). Référence libre PortAudio `147dd722548358763a8b649b3e4b41dfffbcfbb6` (version déjà épinglée pour WASAPI), `src/hostapi/asio/pa_asio.cpp:982,2303` : lit les canaux annoncés après l'initialisation, ouvre les buffers choisis. Sa tentative de secours de taille de tampon à 2307–2324 n'est pas reprise. Pas de nouveau composant à intégrer pour supprimer le redimensionnement.

Correctif `codex/p0-fixed-standalone-io-20261227` : supprime la fonction widen, reserve, managing et les branches d'inspection préouverture. Le test existant de publication ne requiert plus l'ancien mode et vérifie le message réellement envoyé. Un test de l'ouverture unique utilise l'interface ASIO existante pour simuler un manque de capacité en entrée ou sortie et une capacité suffisante, avec refus volontaire de createBuffers. Cette qualification de contrat est exécutée une seule fois dans le lancement de référence qui valide déjà les contrôleurs, indépendamment du profil CPU, sans nouvelle invocation. Avant : jusqu'à 61 init et getChannels, 60 Sleep(50) et une publication anticipée ; après : un init et getChannels et aucune attente ou publication sur refus. Au plus 3 s de temporisation retirées **par lecture du code, pas un gain mesuré**. Le chemin de réussite sans redimensionnement conserve une ouverture de buffers. Aucun effet de CPU audio, matériel ou absence de décrochage démontré ; CI Windows requise. L'atelier VST3 actuel ne fournit pas de sidechain externe, sujet distinct.

### EVT-07a — consommation unique de la demande de configuration de routes

- Reproduction sur `b6320945486bba4dd48cf2f7b762282f3c28650c` : ouverture des buffers signalée, première configuration toujours en cours, deux modifications explicites de la sortie Master. `engine-process.js::#applyRoutes` sérialise bien les appels mais chacun lit la dernière session à son exécution, même si `ctx.routesPending` a été consommé. Le test ajouté, avant correction, observe trois appels `applyRoutes` (sans destination, sortie 3, sortie 3), au lieu de deux. Dans `timoxvasio-client.js::applyRoutes`, chacun déclenche une lecture d'état puis uniquement si nécessaire `configuration.apply`.
- Correction : la demande initiale est marquée en attente comme les mutations, puis consommée une fois au point déjà sérialisé et uniquement quand les buffers sont disponibles. Les travaux déjà en file sans demande ne font ni lecture ni configuration. Une vraie mutation ultérieure continue à créer une demande ; pas d'état miroir, cache, relance ni nouvel acquittement. La publication descriptive, la disponibilité des buffers et la configuration des vraies routes restent distinctes. Référence TimoxVasio `e0e53149dfaff3114ce08fcd55397fb82d3aa63e`, `docs/API.md` et `src/control_api_server.cpp` : configuration avec révision attendue, refus en cas de conflit, `client.routing.publish` réservé au client attaché. Aucune modification du protocole ASIO ou des capacités >8.
- Preuve : test de régression rouge avant (3 appels, doublon) puis vert après (2 appels, dernière destination intacte) ; 76/76 tests existants et nouveau cas sur `engine-process.test.js` + `timoxvasio-client.test.js`, Prettier et ESLint réussis. Une lecture d'état redondante évitée dans le scénario simulé par inspection du consommateur ; ni mesure réseau réelle, ni gain de CPU ou de temps réel revendiqué. CI à qualifier avant fusion. EVT-02/07 allocation ASIO distincte reste ouverte : respecter les capacités effectivement annoncées, ne pas inventer de contrat, ne pas modifier la publication ni supprimer >8.

### Nouveaux constats séparés

- EVT-08 (P0) : TimoxVasio `control_api_server.cpp:3034–3037` émet directement routes.changed à la réponse configuration.apply ; dispatcher :796–805 peut aussi l'émettre avec engine.status. Un seul producteur de routes.changed, payload autoritaire cohérent ; l'UI n'invalide pas une lecture/relance un GET en raison de la double notification. Corriger le producteur, pas ajouter un cache de déduplication.
- EVT-09 (P1) : `process-supervisor.js::recoverOrphans` arrête automatiquement des processus attribués à un service disparu et lance des inventaires répétés ; vérifier le contrat de démarrage (incohérence → refus explicite plutôt qu'une réparation automatique). Non modifié par #263.
- Diagnostic Windows TimoxVasio `physical_asio_host.cpp:409–415` : un init échoué avec la fenêtre moteur déclenche un deuxième init avec la fenêtre top-level ; qualifier si test diagnostique explicitement demandé ou véritable chemin de secours. Non modifié.

**Bilan de l'intégration SCMixer** : #257, #258, #259, #260, #261, #262, #263 fusionnées sur la branche #256. La branche finale doit passer style/contrat, Windows moteur, Qt, fabrication native Windows (nouveau job #262), Debian 13/Ubuntu 26.04, et vérification des commentaires et du SHA avant fusion main. Le merge de #164 (contrat commun) précède celui de #256 ; aucune PR avec check en échec ou commentaire bloquant ne doit être fusionnée. Les essais physiques restent un jalon de qualification de distribution, non démontré par la CI.

## Bilan post-fusion — 27 décembre 2026

- TimoxVasio #164 : HEAD `068685dda28c6775d79ab0ea14f63520c65b97c8`, fusion `ddea50a23a2a674aace0fbd8e1c8d56bf8be65ec` à 02:08:42 UTC. Checks PR verts : SDK Windows 52040283878, GUI 52040283939, SDK Linux 52040283952, PWAR 52040284023. **Écart de procédure** : base réelle `195e35be15b140aa9af79bf34e358ac2c5bd6bb5` (PR #165), HEAD en retard de quatre commits, 35 fichiers différents entre HEAD et merge. Revue sans constat terminée après fusion. Sur le SHA fusionné : SDK Windows 52042357490 vert (contrat, profils, horloge, API et graphe), SDK Linux 52042357351 vert, PWAR 52042357493 vert, moteur Windows Electron 52042357305 vert. Aucun run GUI distinct sur ce SHA constaté ; qualification GUI intégrée non démontrée.
- SCMixer #256 (incluant #257–#263) : HEAD `b3fc574e4e0f2b2d3d97f9b3f8b088f828d7886d`, base `d1ad1c4c4c52189409bf28cfb941e03e1b0f214c` à jour, fusion `c7910a040548ae8ee4302820c71fd1942777762e` à 02:08:58 UTC, arbre identique au HEAD. CI PR 52041163773 verte (style, moteur, Qt, nouveau standalone Windows), Linux Debian/Ubuntu 52041163810 verte. Aucun commentaire bloquant constaté ; revue sans constat terminée après fusion. CI post-fusion 52042382603 et Linux 52042382692 terminées avec succès ; style, moteur et standalone ignorés sur le push, leur preuve reste la CI PR sur arbre identique.
- Mesures antérieures conservées : SynthDef 1058,495 → 1,411 ms sur 20 passages chauds, 160 → 0 recompilations ; meter −3,19 % sur banc isolé ; aucune extrapolation au CPU audio réel. Pas de nouvelle mesure matérielle ASIO/PipeWire, xrun, latence callback ou parité numérique des transitions. Aucun seuil modifié. Allocation dynamique >8 et choix du moteur standalone non modifiés. Aucune release lancée par cette qualification.
- Statut : fusions constatées, qualification logicielle SCMixer acquise sur arbre testé ; TimoxVasio qualification d’intégration partielle (GUI au SHA fusionné manquante). Qualification matérielle ouverte. Ce bilan remplace les statuts d’attente antérieurs sans effacer leur historique.


## Suivi Faust, MIDI/OSC et bibliothèque — 27 décembre 2026

### Constats nouveaux et décisions utilisateur

- **ARC-01 / MIDI-01 (P0)** — `portable/build.py:27–35` et `Mix.cpp:311–330` choisissent SuperCollider dès qu'un moteur de contrôle MIDI/OSC est déclaré, ou qu'une source fichier existe. Pourtant Faust 2.95.5 fournit [MidiUI](https://github.com/grame-cncm/faust/blob/2.95.5/architecture/faust/gui/MidiUI.h) (blob `4b2a9b0f9727a5b4a95d7516d8c5c5dfcbf8857b`), [midi.h](https://github.com/grame-cncm/faust/blob/2.95.5/architecture/faust/midi/midi.h) (`f094be270157ac6e1fd31fbcc8e22a3eeffa2a23`), [rt-midi.h](https://github.com/grame-cncm/faust/blob/2.95.5/architecture/faust/midi/rt-midi.h) (`71fcc787adf3b840e0cf11405203f7dce80f6285`) et [OSC](https://faustdoc.grame.fr/manual/osc/). MIDI prioritaire, OSC facultatif. Décloisonner commande et moteur ; ne pas embarquer SC pour MIDI/OSC. Décision utilisateur suivante : Faust moteur cible unique, migration des fonctions existantes et parité à qualifier avant retrait du chemin SC de production.
- Limites de réutilisation : `Graph.h:66–70,114–127,200–218` recopie les valeurs atomiques dans les zones Faust à chaque bloc ; MidiUI écrit dans ces dernières, donc branchement direct erroné et concurrence potentielle. `ControlMap.h:128–140` affecte les boutons en note toggle par défaut, mode non équivalent à `key` Faust. `rt-midi.h:70–111,132–135,152–174` ouvre tous les ports physiques et diffuse sur tous les ports de sortie ; cela ne correspond pas à la sélection explicite de SCMixer. `midi.h:276–298,466–486` intercepte des contrôleurs RPN/NRPN admis par le mapping manuel SCMixer. Réutiliser transport/parseur officiel et le setter canonique `GraphValues` + conversions `MixerSurface` / `ControlMap` ; migrer seulement les règles métier existantes de `player.scd` après contrat. Pas de nouvel état miroir ni de routine de détection maison. Les fonctions fichiers audio et fidélité des transitions DSP sont des conditions séparées ; aucun nouveau moteur/patch MIDI proposé avant modélisation.
- **OSC-01 (P1)** — le manuel Faust décrit l'activation optionnelle d'OSC, mais aussi la recherche automatique d'un port disponible. L'intégration devra garantir le port déclaré (échec explicite si inaccessible) ; ne pas réutiliser cette reprise automatique. OSC externe ne doit pas être confondu avec OSC interne scsynth. Aucun serveur OSC à lancer si désactivé.
- **UI-01 (P1)** — `desktop/qml/panels/LaneView.qml:48,57,966–980,1186–1188` : un seul pending global, activé par Muet et toutes les mutations. `LaneLibrary.qml:307–319,469–475` confond le verrou d'une commande en cours et l'incompatibilité du DSP ; les motifs affichés changent la hauteur des tuiles. #264 réutilise `adjustable` pour la disponibilité réelle et garde `editable` pour autoriser une mutation (une seconde commande de structure n'est pas acceptée durant la première). Aucun état, cache, temporisation ni retry supplémentaire. PR #264 fusionnée au SHA 889f06936a1f63ef98b0692e67f9d8a471c6eb3f ; CI Windows 18/18 dont QuickTest QML, CI Linux 4/4, 52/52 gardes Node, revue Codex sans constat. La tuile peut encore être momentanément grisée ; l'architecture de transaction et les révisions restent à revoir, sans masquer les conflits. Relecture de couloir à chaque `lanes.changed` / recréation de la liste à étudier séparément ; aucun gain de latence mesuré ni test visuel matériel ; qualification Qt réalisée en CI.
- **DSP-06 (P1)** — `portable/portable_defs.py:69–117` utilise `-lang cpp -single -cn` (et `-sts` selon le chemin). Pas de recherche `faustbench/faustbench-llvm`, ni `-vec/-vs/-lv/-mcd/-dlt` dans le générateur. L'argument `vectorize` ne pilote pas `-vec` : il ne concerne que `native_biquads.bind`. `build.py:55–58` compile déjà `-O3 -ffp-contract=off`, profils x64/FMA/AVX2 ; `-march=native` existe dans le banc expérimental, pas en diffusion générique. `eq_controls.py:57–87` et `native_biquads.py:35–45` attendent une boucle scalaire, donc une activation globale de `-vec` n'est pas compatible sans qualification. `eq_controls.py` et `NativeBiquad.h:112–120` déplacent déjà des calculs de contrôle hors boucle échantillon. `-ffast-math` n'est pas une optimisation à imposer : notamment `Driver.h:138–160` dépend de `std::isfinite`. Étudier aussi les blocs partiels avant les modes à taille fixe. FTZ/DAZ déjà appliqués dans Audio/Headless.

### Première expérimentation Faust (DSP-06)

Architecture officielle `bench.cpp` de Faust 2.79.3/LLVM 19.1.7, GCC 14.2, Linux VM AMD EPYC 9V74, `-O3 -march=native -ffp-contract=off`, bloc 64, fréquence de référence 44,1 kHz. DSP brut généré `d8.dsp`, `mx_output_clipper` (SHA256 `8713fbd4df47408d81c07a14071701aa788835f588f983bd333976254c94bbc7`), FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`, sc.lib SHA256 `dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892`.

| Options Faust | Débit MB/s | CPU DSP estimé à 44,1 kHz | Écart de débit |
|---|---:|---:|---:|
| `-scal` (défaut) | 1681,25 | 0,0734172 % | référence |
| `-vec -vs 32 -lv 0` | 920,931 | 0,134819 % | -45,2 % |
| `-scal -mcd 0 -dlt 32` | 2378,35 | 0,0617556 % | +41,5 % |

Outil `faustbench`/LLVM non installé dans le préfixe extrait ; réutilisation de l'architecture officielle employée par `faust2bench` (pas une réimplémentation). Commande reproductible à partir du DSP généré, en utilisant les includes de la version choisie :

```sh
faust -I "$FAUST_LIB" -I "$FC/translator/faust" -i -a "$FAUST_LIB/bench.cpp" -single $OPTIONS d8.dsp -o candidate.cpp
g++ -std=c++17 -O3 -march=native -ffp-contract=off -I "$FAUST_INCLUDE" candidate.cpp -o candidate
./candidate -bs 64
```

Source générée par le banc de graphe existant, non modifiée ; une mesure par variante, durée d'observation ~5 s, débit basé sur les 50 meilleurs temps, refus de priorité temps réel du système, contrôles par défaut. CPU DSP estimé par l'outil, **pas** CPU du processus. Ce résultat ne prouve ni équivalence numérique, ni gain global, ni délai de callback, ni absence de décrochage. Version locale différente de Faust 2.95.5 utilisée en production Windows. Ne pas appliquer ces options en production sur la foi de ce seul essai. Suite : outil de recherche des options officiel sur la version épinglée, modèle de référence et familles représentatives, réutilisation des comparateurs existants à 48 kHz, transitions et tailles de bloc effectivement admises, mesures de mémoire et callback sur matériel ; un profil retenu en fabrication, aucun autotuning en exécution. Référence : [Optimizing the Code](https://faustdoc.grame.fr/manual/optimizing/).

Compétences de cette revue : `sc-mix-hub`, `ponytail`, `audio-dsp-review`, `audio-performance-debug`. Les mesures et le correctif UI sont distincts ; aucune nouvelle bibliothèque de contrôle ni modification du DSP distribué dans ce lot.


### Décision et premier jalon de fabrication par modèle (FAUST-01 / BENCH-01)

Décision utilisateur : standalones Faust Linux et Windows, nouvelle cible VST3, protocole de benchmark et fichier d'options par modèle. Lien de la [PR de ce lot](https://github.com/timox/SCMixer/pulls?q=is%3Apr+head%3Acodex%2Fstandalone-bench-trace-20261227).

- Faute identifiée dans le banc historique : `bench_model.py` accepte seulement le graphe fixe `bench-model.json`, `Headless.cpp` impose 8 entrées/4 sorties/30 opérations et `bench.py` fixe les indices des nœuds. Ce banc conserve sa valeur pour une comparaison SC/portable de quatre platines ; il n'est pas le protocole de mesure de chaque modèle. `Mix.cpp::testAudio` exerce déjà le vrai Audio de la console, mais même dans un modèle joué par SC. Refuser explicitement la **mesure Faust** si le modèle actuel joue via SC ; ne pas retirer à ce stade le MIDI/fichiers utilisé par les modèles hérités.
- Jalon : `compile_options.py` enregistre une fois chaque appel Faust effectif (y compris les deux sources après découpe EQ), son SHA256 avant compilation, versions Faust/GCC/FC, empreintes des fichiers C++ finaux après transformations, empreintes des bibliothèques locales du traducteur, commandes C++ des DLL et de l'exécutable. `compile-options.json` est le constat de fabrication par modèle dans l'artefact ; `build.json` ne duplique pas les options, référence seulement l'empreinte ; la vérification d'intégrité existante du paquet en contrôle la liaison au modèle. Les sources Faust effectives et les deux bibliothèques locales de traduction sont livrées dans sources/faust pour reproduction. Aucune nouvelle commande de compiler pour enregistrer son argv. Version/empreinte des outils et sources sont qualification/provenance, pas une couche de cache. Dépendances CMake/PortAudio/MIDI auxiliaires hors périmètre de ce fichier de compilation DSP ; moteur actif explicitement marqué. `qualification: null` obligatoire. Aucun choix d'option n'est déduit du microbenchmark.
- Jalon : `Mix.cpp::testAudio` étend le chemin de vérification audio déjà existant par `--test --benchmark-audio --generic|--fma|--avx2`. Le profil explicite incompatible est refusé. Pas de deuxième moteur ni deuxième lancement pour mesurer le même binaire. Les trois profils déjà compilés sont mesurés seulement à la demande du workflow ou au test de référence CI ; la diffusion à profil unique qualifié reste à réaliser. Bench 48 kHz/64, 750 blocs de chauffe, 4500 mesures par scénario : état enregistré, routages ouverts, fader min et mouvement (si direct). Durée autour du vrai Audio::process (sondes incluses), moyenne, P50, P99, P99,9, max, dépassements budget 1,333 ms, empreintes modèle/options/DLL et hôte. Consommation des sondes synthétique entre blocs, hors mesure. Pas de pilote, mesure de process CPU OS, xrun, latence callback matériel ou équivalence numérique. Rapports JSON par profil dans l'artefact ; faute de mesure/identité, build en erreur. La comparaison de profils sur CI virtuelle est exploratoire, une qualification de distribution requiert la cible réelle.
- Essais locaux : test existant `test_native_biquads.py` étendu et réussi avec GCC 14.2 ; quatre appels Faust 2.79.3 réels vérifiés sur d0_native, d6Controls, d6_native et d8, preuve de capture des commandes et empreintes exactes, pas de compilation Windows locale. Le manifeste d'essai isolé SHA256 `451330e0d768e62d5fa420c2667620a826aea3d2f1307f041a915faf6c8756f9` n'est pas un profil de production. Qualification CI Windows de la nouvelle option en attente au dépôt de la PR. Aucun gain du standalone complet démontré.
- Suite BENCH-02 : réutiliser les outils officiels Faust sur DSP effectifs (après transformation, vérifier compatibilité des flags avec le générateur), qualifier par comparateur numérique et transitions existants, mesurer l'artefact sur cible représentative, sélectionner une configuration valide puis publier le fichier d'options qualifié par modèle (proposition `models/compilation/<model-id>.json` hors glob du catalogue) et cible. L'identité doit lier modèle, versions, sources générées et preuve. Aucun profil trouvé par nom seul, aucune invalidation/reconstruction automatique, aucun autotuning au démarrage ; profil demandé absent/incohérent = erreur. L'import/consommation des options n'est pas implémenté par le présent jalon ; pas de mutation du profil choisi au runtime.

### VST-01 (P0) : une cible supplémentaire, le même moteur

Audit statique sur Faust 2.95.5, SDK Steinberg [VST3 3.8](https://github.com/steinbergmedia/vst3sdk/tree/v3.8.0_build_66) licence MIT et [SC-VST](https://github.com/timox/SC-VST/tree/bc1a4dfa30bc1822dfb346172d1579d138941b46). Faust propose `faust2juce` (script blob 630b702f…, CMake et VST3), mais `juce-plugin.cpp:863–889,1046–1077,1104` (blob bd01903…) et [juce-dsp-adapter.h](https://github.com/grame-cncm/faust/blob/2.95.5/architecture/faust/dsp/juce-dsp-adapter.h) (blob c40a37e…, lignes 62–64,126–135,154–172) présentent bus principal unique, adaptation de canaux et allocation/reconstruction si format change, timer GUI. Écarter cette architecture stock pour un modèle SCMixer multibus strict ; ne pas introduire JUCE juste pour VST3. Réutiliser fabrique, CMake et tests hôtes déjà présents (SC-VST CMakeLists.txt:56–88,133–140) et SDK officiel, pas le moteur SC ni traitement stéréo implicite de son processor. `public.sdk/source/vst/utility/sampleaccurate.h`, exemples `again_sampleaccurate` et `againsidechain`, validator SDK : références pour automation sample-accurate, bus auxiliaires et validation.

Plan canonique `portable-graph.js:253–383`, `graph_data.py:53–80,198–231` → `GraphData.h`, `Dsps.h`, même `Graph::Executor` et `GraphValues`. Le wrapper plugin se limite aux primitives hôte : entrées/sorties nommées (Master/Cue, sidechain), activation, fréquence, blocs, paramètres, état, PDC/queue et rendu offline. Aucun ASIO/PipeWire/TimoxVasio dans le plugin par défaut, pas de rabattement stéréo ni silence de substitution si arrangement incompatible. Identités ParamID stables dérivées des clés existantes `MixerSurface.h:524–547` et collisions vérifiées à fabrication ; ne pas utiliser indices de graphe variables. P0 : Graph.h fixe 48 kHz/64 (init DSP, Lag), Ramp et bypass dépendants de count ; automation avec offsets variables et découpage variable hôte imposent une sémantique commune de transition. Corriger DSP-01 d'abord ; premier VST3 expérimental 48 kHz/float32 et blocs qualifiés explicitement, rejeter format non qualifié sans resampling. Le SDK validator puis un test hôte du binaire effectivement distribué sont spécifiques à VST3 ; mêmes preuves DSP déjà exécutées pour le moteur partagé. Pas de plugin généré ni testé dans ce lot.

Compétences : `vst3-review`, `audio-dsp-review`, `audio-numerics-review`, `audio-performance-debug`, `sc-mix-hub`, `ponytail`. Le responsable a vérifié les blobs de base et préservé les corrections de #256, notamment l'absence de triple relancement des tests dans version.py.

### Clôture de la réserve GUI TimoxVasio #164

Le run GUI 52040283939, [job 160907162388](https://github.com/timox/TimoxVasio/actions/runs/52040283939/job/160907162388), a réellement extrait le merge synthétique `6fb3c263042986e9fa632f8ba2a73dc48af66dd4` : merge du HEAD `068685dda...` dans la base `195e35be15b...` (#165). Les objets Git du merge synthétique et du merge distribué `ddea50a23a2a674aace0fbd8e1c8d56bf8be65ec` ont le même arbre `c38979d0d27f7b016f7390e2d8b27779be5e40c7` et les mêmes deux parents. L'arbre final est donc qualifié sans répéter la suite GUI : npm ci, 79 tests Electron/release-plan, 60 suites React / 422 tests, build de production réussis. Les 14 jobs push du SHA ddea50a2 sont également verts. Pas de job GUI sous le SHA nominal (workflow seulement PR), mais identité stricte du code et lockfiles réellement testés. Pas d'essai matériel.


### BENCH-01 — qualification initiale de la PR #265 et corrections de revue (27 décembre 2026)

- [PR #265](https://github.com/timox/SCMixer/pull/265), HEAD initial `75200bcbc6ff97f1162de8156faa838a7ce30193`, base `ea97cfc30f3ff0a05423b6070419f49579b2882f`. Les journaux de checkout des jobs CI (style, moteur, Qt, portable) et de construction Debian/Ubuntu attestent le merge synthétique `2b3b490373a32b6df4d783a8c1dba2f83ffe16dd` ; ses parents sont la base et le HEAD ci-dessus, arbre `549fbbd30e1610c975494f4c85a5eba98118b862` identique au HEAD. [CI 52044263531](https://github.com/timox/SCMixer/actions/runs/52044263531) 5 jobs verts ; [Linux 52044263474](https://github.com/timox/SCMixer/actions/runs/52044263474) 4 jobs verts, dont installation/démarrage moteur. Aucun ELF standalone Linux qualifié.
- [Artefact Windows 17949926698](https://github.com/timox/SCMixer/actions/runs/52044263531/artifacts/17949926698) téléchargé et lu. build.json confirme le SHA synthétique ; empreintes SHA256 du modèle, des options, des trois DLL mesurées, des sept sources Faust effectives, des en-têtes finaux et des deux bibliothèques de traduction vérifiées sur les octets du ZIP. Faust 2.95.5 (ba7873735), MinGW GCC 13.1.0, FaustCollision df1fc95e8ffc453b85e6a56276a56f494c8bd22e. Sept invocations Faust : -lang cpp -single -cn, -sts sur les chemins natifs/contrôles ; aucune recherche de flags. C++ -O3 -ffp-contract=off, x64 -march=x86-64, FMA -mfma, AVX2 -mfma -mavx2 -mprefer-vector-width=256. qualification: null.
- Modèle 4x2, 48 kHz/64, runner Windows Server 2022, AMD64 Family 25 Model 1 Stepping 1 ; quatre scénarios, 4500 blocs mesurés après 750 de chauffe chacun. Résultats initiaux (microsecondes par bloc, moyenne/P99/max) :

| Scénario | x64 | FMA | AVX2 |
|---|---:|---:|---:|
| saved | 156,35 / 240 / 337,4 | 96,68 / 120,8 / 207,7 | 97,18 / 136,6 / 193,9 |
| open | 154,77 / 197,2 / 290,9 | 96,83 / 131,1 / 248,6 | 96,88 / 120 / 1371,2 |
| fader-min | 155,97 / 232,2 / 762,8 | 96,21 / 105,6 / 164 | 96,56 / 119,7 / 224,2 |
| fader-motion | 154,80 / 187,1 / 336,4 | 96,62 / 108,5 / 233,4 | 97,36 / 147,6 / 205,8 |

Un dépassement du budget 1333,33 µs pour AVX2/open ; zéro pour les autres scénarios. Ce n'est pas un xrun mesuré, ni une preuve de performance matérielle. Une seule série par profil dans une VM ; FMA/AVX2 sont proches, aucune sélection définitive. Les mesures initiales ne conservent pas les durées brutes et le rapport texte x64 a été écrasé par FMA.

- Revue Codex au HEAD initial : deux constats P2 [nom du rapport FMA](https://github.com/timox/SCMixer/pull/265#discussion_r5064079045) et [durées brutes](https://github.com/timox/SCMixer/pull/265#discussion_r5064079047). Correctif proposé : un couple profil/arguments pour les rapports texte et JSON (mode normal native conservé), conservation de blockTimesNs dans l'ordre d'acquisition avant le tri des percentiles, contrôle de présence des rapports et de cardinalité des durées brutes à la frontière existante. Pas de deuxième parcours audio, changement DSP, seuil ou repli. Nouvelle CI et revue nécessaires sur le HEAD corrigé ; ne pas fusionner sur la preuve initiale. La sélection du profil par modèle, la migration MIDI/fichiers, les transitions, le VST3 et le standalone ELF restent ouverts.

### BENCH-01 — clôture de la PR #265 (27 décembre 2026)

- PR #265 fusionnée à 14:24:24 UTC au SHA `875413f3e0a0f22132c13ae30827d15cf8192557`. HEAD final `3f4e7233dcfd632a7fc9c44d89b9e997a1813899`, base finale `41bde77614863cb8bde6f78fc3f139c5f0f22d02`. La CI a réellement extrait le merge synthétique `aa37f3989760dd02202be75f47a14e400ed7e6ab` ([job portable Windows](https://github.com/timox/SCMixer/actions/runs/52120911637/job/161165504120), [job Ubuntu](https://github.com/timox/SCMixer/actions/runs/52120911680/job/161165319577), confirmé par `build.json`). Les objets Git du merge synthétique et du merge distribué ont **les deux mêmes parents et le même arbre** `d420c989ee876b5b40a8caed48fb36dc95b6a270` : la base avancée a bien été incluse dans la CI finale. Vérification rétrospective, aucun second lancement nécessaire pour démontrer cette identité.
- [CI Windows 52120911637](https://github.com/timox/SCMixer/actions/runs/52120911637) : 5 jobs verts (style, fichiers modifiés, moteur, Qt, console autonome). [CI Linux 52120911680](https://github.com/timox/SCMixer/actions/runs/52120911680) : 4 jobs verts (paquets Debian/Ubuntu et démarrages du moteur). Les deux constats P2 de la revue initiale ont été corrigés dans `20377c071895193b9a0f3f3af307109827a4cad7`, fils répondus/résolus ; revue Codex finale sur le HEAD 3f4e7233 sans constat ouvert. Aucun seuil modifié pour ces corrections. Les paquets Linux qualifient SCMixer/moteur, **pas** un ELF standalone.
- [Artefact final 17980608878](https://github.com/timox/SCMixer/actions/runs/52120911637/artifacts/17980608878), version 2.0.0-build.736. ZIP téléchargé et lu : trois rapports texte distincts, trois `benchmark-audio-*.json`, `compile-options.json`, `build.json`. Vérification indépendante des empreintes SHA256 du modèle `eee3b6af37359889a3b429b97358e9dac5ea49c22f14eefa68973fddfec8ac1a`, manifeste `01d039a0ac7bea8c7550b5169e223eb8235f6c33d1ebfd6fd8bb3ff0dfebde88`, trois DLL mesurées, sept sources Faust effectives, neuf en-têtes et deux bibliothèques de traduction, sur les octets livrés. Les 54 000 durées brutes (3 × 4 × 4500) sont présentes ; moyenne, P50, P99, P99,9, maximum et dépassements recalculés exactement selon le contrat du banc. Pas de nouveau test ni de nouvelle exécution DSP.
- Options effectivement enregistrées : Faust 2.95.5 (ba7873735, LLVM 23.1.3), GCC MinGW 13.1.0, FaustCollision df1fc95e8ffc453b85e6a56276a56f494c8bd22e ; sept appels `-lang cpp -single -cn` (avec `-sts` selon les sources). C++ `-O3 -ffp-contract=off`, x64 `-march=x86-64`, FMA `-mfma`, AVX2 `-mfma -mavx2 -mprefer-vector-width=256`. Cible windows-x64, moteur Faust, `qualification: null`. Aucune recherche d'options Faust ni sélection de profil dans ce lot.

Mesures finales du modèle 4x2, runner Windows Server 2022 AMD64 Family 25 Model 1 Stepping 1, 48 kHz/64, 750 blocs de chauffe et 4500 blocs mesurés par scénario et profil (microsecondes par bloc, moyenne/P99/P99,9/max) :

| Scénario | x64 | FMA | AVX2 |
|---|---:|---:|---:|
| saved | 153,97 / 203,8 / 249,6 / 269,6 | 96,61 / 105,6 / 158,0 / 177,3 | 98,03 / 137,2 / 323,3 / 1457,5 |
| open | 153,63 / 188,6 / 267,2 / 362,3 | 96,44 / 115,0 / 173,2 / 205,4 | 96,90 / 111,5 / 169,3 / 217,3 |
| fader-min | 153,37 / 187,5 / 241,0 / 291,5 | 96,23 / 105,0 / 141,5 / 164,5 | 96,56 / 105,4 / 154,3 / 182,5 |
| fader-motion | 157,07 / 249,9 / 345,6 / 579,9 | 97,69 / 160,0 / 166,5 / 168,1 | 97,16 / 111,1 / 160,7 / 205,5 |

Moyenne agrégée sur les quatre scénarios à cardinalité identique : x64 154,51 µs, FMA 96,74 µs, AVX2 97,16 µs (durée synthétique moyenne respectivement −37,4 % et −37,1 % par rapport à x64 pour les deux derniers). Un seul dépassement du budget 1333,33 µs, AVX2/saved ; zéro dans les 11 autres couples profil/scénario. Le maximum initial AVX2/open ne se retrouve pas au même scénario : l'origine des extrêmes n'est pas établie, ne pas les attribuer au DSP ou à la VM sans mesure. **Ce sont des durées de traitement Audio::process en VM, avec sondes, sans périphérique**, pas des mesures de CPU du processus, de latence callback ASIO/PipeWire, de xrun, ni de fidélité numérique. Le coût de consommation des sondes entre blocs n'est pas inclus. Aucune conclusion de gain matériel ou de supériorité générale de FMA/AVX2 ; aucun profil qualifié.

État : BENCH-01 (traçabilité de fabrication et mesure synthétique) livré. BENCH-02 (sélection et consommation d'un profil explicite par modèle, outils Faust officiels, fidélité numérique et mesure matériel), MIDI natif (transport existant, mapping et setter canonique), DSP-01 (transitions à taille de bloc variable), VST-01 (SDK existant et même exécuteur Faust), standalone Linux (génération ELF et qualification PipeWire) restent ouverts. Réutiliser les mécanismes existants ; aucune couche, moteur, secours, cache ni répétition des tests communs. Compétences mobilisées pour cette clôture : `audio-performance-debug` et `ponytail`.

### BENCH-02 — campagne par modèle (27 décembre 2026)

- Catalogue de référence des exports utilisateur : [SCMixer-Builder e3a48d1704e9c8e5aa4e290586d41c143fbf6112](https://github.com/timox/SCMixer-Builder/tree/e3a48d1704e9c8e5aa4e290586d41c143fbf6112/models). Les cinq exports sont valides et leurs octets correspondent aux objets Git : 4XCR1604-Compressor (Faust), 4XCR1604/warm4 (SC, MIDI+OSC), stress8 (SC, OSC), Fileplayer (SC, fichiers + MIDI/OSC). Le dossier models/ de SCMixer est vide de modèles publiés ; ne pas recopier le catalogue. Le benchmark Faust des trois modèles à contrôleurs est un essai du composant DSP, pas de leur moteur actuellement joué. Fileplayer est explicitement refusé par ce banc (aucune entrée physique, lecture native indisponible).
- [PR #268 — généralisation BENCH-02](https://github.com/timox/SCMixer/pull/268) : réutilise la génération de production, sépare la préparation commune (traduction, sources et graphe) de la compilation des candidats, généralise les dimensions du Headless existant sans modifier le mode NRT DJ historique. Candidats scalaires identifiés dans [Faust 2.95.5 faustbench.cpp](https://github.com/grame-cncm/faust/blob/2.95.5/tools/benchmark/faustbench.cpp#L333-L350) : référence, -mcd 0/8/32, -mcd 0 -dlt 32 ; pas de -vec global (liaison/optimisations SCMixer scalaires), pas de -ffast-math. Un essai ne modifie aucun modèle ; même plan et profil CPU explicite, comparaison binaire du signal, durées brutes, manifeste par candidat. Le benchmark ne chronomètre que Graph::Executor, pas les sondes ni la console ; `qualification: null` toujours. Tests existants test_native_biquads.py exécutés localement et réussis après séparation de la préparation ; la CI de production reste nécessaire.
- Première campagne locale exploratoire 4XCR1604-Compressor (prototype avant factorisation finale de la préparation commune, Faust 2.79.3, sclang 3.13.0, GCC 14.2, VM Linux AMD EPYC 9V74, FMA, 48 kHz/64, 750 chauffe + 4500 mesures, 3 passages × 2 scénarios × 5 candidats). Les 30 rendus sont bit à bit identiques par scénario. Référence : moyenne 154,23 µs, P99 472,91 µs, 66 dépassements / 27000 blocs ; -mcd 0 : 142,72 µs, P99 553,76 µs, 74 dépassements ; meilleur classement échéances/P99 = référence. Variabilité importante de l'hôte ; pas de conclusion de gain matériel ni de sélection. Les résultats des autres modèles et le lancement Windows sont précisés ci-dessous ; le benchmark de l'artefact complet reste à faire. L'identité de code final est à établir en CI ; la mesure initiale ne constitue pas sa qualification.
- Décision utilisateur : Fileplayer reste un standalone, **jamais un VST3**. Pour VST3 imposer une liste positive de traitements DSP qualifiés pour les buffers, les bus et les événements de l'hôte. Pas de lecteur autonome ni ouverture de périphérique/routage physique ; pas de suppression de fonctionnalité ni d'adaptation implicite pour réussir la génération. Validation à la fabrication dans le contrat de cible, pas de deuxième bibliothèque DSP. Règle ajoutée à AGENTS.md ; la cible VST3 elle-même reste à mettre en œuvre.


#### BENCH-02 — campagne locale terminée, CI et campagne Windows

- [PR #268](https://github.com/timox/SCMixer/pull/268) fusionnée au SHA `73efc943557a263f7bd66812c4befaba4b3c5d02`, 15:48:17 UTC. La CI a extrait `73646e900019ecf41d9cf5944efc4b82a43b3478` (logs checkout Windows et construction des paquets Linux) ; objet Git avec **les mêmes parents** `7208a2fd19f99dea9778000e212cf03da2c73327` et `6ae514f43a0fa3aa2bb87957b0d9da175d097203` et le même arbre `edbe5e8a175ca3afecce5e99c8f91b27d6ba81c7` que le merge effectif. [CI 52131873598](https://github.com/timox/SCMixer/actions/runs/52131873598) : style, fichiers modifiés et standalone Windows verts, moteur et Qt Windows ignorés par le filtre de périmètre ; [CI Linux 52131873617](https://github.com/timox/SCMixer/actions/runs/52131873617) : quatre jobs verts. Revue Codex sur HEAD sans constat. Ne pas confondre ces checks avec la qualification matérielle ni avec la campagne de comparaison des options.
- Campagne locale complète pour les quatre graphes admissibles : **540 000 durées brutes, 120 rendus déterministes, 20 manifestes** dont les SHA256 correspondent aux rapports, 5 candidats × 2 scénarios (réglages sauvés et mouvement de contrôles) × 3 passages × 4500 blocs. Tous les rendus sont bit à bit identiques entre candidats par scénario ; pas de comparaison au moteur SC actuellement actif. Mesures sur VM Linux AMD EPYC 9V74, Faust 2.79.3, GCC 14.2, sclang 3.13.0, FMA, 48 kHz/64, budget 1333,33 µs. Les trois rapports post-factorisation contiennent les hashes des sources benchmark utilisées ; Compressor mesuré sur le prototype (hashes séparés). Les fichiers bruts ont été conservés dans l'archive individuelle de campagne remise à l'utilisateur ; aucun besoin de relancer les mêmes essais.
- Classement lexicographique par nombre de dépassements, P99 puis moyenne ; le temps est celui du graphe Faust sans sondes, sans périphérique. Les résultats sont des observations en VM, non des gains de CPU temps réel ni des xruns mesurés.

| Modèle | Premier candidat | Moyenne réf./candidat (µs) | P99 réf./candidat (µs) | Dépassements réf./candidat (sur 27000) |
|---|---|---:|---:|---:|
| 4XCR1604-Compressor | référence | 154,228 / 154,228 | 472,911 / 472,911 | 66 / 66 |
| 4XCR1604 | -mcd 0 -dlt 32 | 63,216 / 62,999 | 285,149 / 297,607 | 33 / 32 |
| stress8 | -mcd 0 -dlt 32 | 385,721 / 333,294 | 1922,381 / 1042,076 | 465 / 171 |
| warm4 | -mcd 0 -dlt 32 | 270,954 / 252,546 | 1837,845 / 1738,134 | 501 / 437 |
| Fileplayer | bloqué | — | — | — |

Pour 4XCR1604, différence négligeable et P99 dégradé ; pour stress8, durée moyenne −13,6 % et P99 −45,8 % observés ; pour warm4, moyenne −6,8 % et P99 −5,4 % observés. Pas de sélection de profil, même si certaines pistes sont prometteuses. Fileplayer : refus explicite (le graphe Faust ne lit pas le signal fichier, aucun signal substitué), rapport bloqué et retour non nul. Il demeure un standalone ; il est exclu du périmètre VST3 par décision utilisateur indépendamment de la limitation du banc.
- [Builder #9](https://github.com/timox/SCMixer-Builder/pull/9) : campagne [run 52132341661](https://github.com/timox/SCMixer-Builder/actions/runs/52132341661), déclenchée pour `all` en mode explicite expérimental, SHA Builder `0b11a25be288e9081e02ca088279484c2cee90db`, source SCMixer `6ae514f43a0fa3aa2bb87957b0d9da175d097203`, Faust prévu 2.95.5. Résultats finaux et preuves ci-dessous. Revue bot P1 : expression du SHA incompatible avec l'analyse existante de release.py. Corrigée sur `e3ace47c3cf2c922adfc8bdb7bce48f7ea9fc620` (SHA production littéral conservé, sélection explicite du SHA expérimental avant checkout) ; les 16 tests existants de sélection/release passent localement, fil résolu. La modification de sélection de révision nécessite une preuve ciblée avant fusion de Builder, pas une répétition des rendus de la campagne initiale.
- Restent à établir : qualification des variantes par modèle sur matériel et des translations des modèles SC, consommation explicite du manifeste qualifié ; banque de traitements VST3 restreinte et validation du contrat de cible ; traitement fichier autonome dans le futur pipeline ; MIDI natif, transitions à taille de bloc variable, VST3 et Linux standalone. Aucun nouveau moteur, aucun profil sélectionné, aucun VST3 ni standalone ELF disponible.


#### BENCH-02 — campagne Windows terminée, contrôle du 27 décembre 2026

Le [run Builder 52132341661](https://github.com/timox/SCMixer-Builder/actions/runs/52132341661) est terminé : sélection et quatre jobs de mesure réussis, Fileplayer en échec explicite, preview/draft ignorés. Aucun binaire de distribution publié. Révisions : Builder `0b11a25be288e9081e02ca088279484c2cee90db`, SCMixer `6ae514f43a0fa3aa2bb87957b0d9da175d097203`. Faust 2.95.5, MinGW GCC 13.1.0, FMA, 48 kHz/64, deux scénarios, trois essais par candidat, 4500 blocs mesurés après 750 de chauffe. Les runners ne sont pas tous du même modèle CPU : AMD64 Family 25 Model 17 (les deux 4XCR1604), Family 25 Model 1 (stress8), Family 26 Model 2 (warm4), stepping 1. Comparaisons intra-modèle exclusivement.

| Modèle / artefact | Premier candidat (échéances, P99, moyenne) | Moyenne réf./candidat (µs) | P99 réf./candidat (µs) | Dépassements réf./candidat (27000 blocs chacun) |
|---|---|---:|---:|---:|
| [4XCR1604-Compressor](https://github.com/timox/SCMixer-Builder/actions/runs/52132341661/artifacts/17985276348) | -mcd 0 | 109,888 / 103,348 | 154,5 / 145,6 | 0 / 0 |
| [4XCR1604](https://github.com/timox/SCMixer-Builder/actions/runs/52132341661/artifacts/17985720457) | -mcd 0 | 42,105 / 37,295 | 46,7 / 40,9 | 0 / 0 |
| [stress8](https://github.com/timox/SCMixer-Builder/actions/runs/52132341661/artifacts/17984803038) | -mcd 0 -dlt 32 | 318,364 / 303,583 | 367,7 / 354,4 | 0 / 0 |
| [warm4](https://github.com/timox/SCMixer-Builder/actions/runs/52132341661/artifacts/17985288609) | -mcd 8 | 102,676 / 102,047 | 181,9 / 110,0 | 0 / 0 |
| [Fileplayer](https://github.com/timox/SCMixer-Builder/actions/runs/52132341661/artifacts/17985765774) | bloqué | — | — | — |

- Les deux derniers ZIP ont été lus et leurs empreintes SHA256 correspondent à celles publiées par Actions : stress8 `2240aa2a06580d95b18d35e673d0aba0861ce88086e175a48733fedcf3f000d3`, warm4 `743555aa91c825314ae4eca37116156827adf0e64a43e2195babd59c3d1341be`. Les empreintes des modèles source et des quatre fichiers de banc correspondent aux sources Git épinglées après conversion LF vers CRLF ; celles des modèles générés, signaux d'entrée, chronologies, dix manifestes, dix exécutables, 70 en-têtes (comptage par manifeste, inclus GraphData.h partagé), 60 entrées de compilation Faust et bibliothèques locales ont été vérifiées sur les octets livrés. Les journaux portent les révisions attendues. Recalcul exact de toutes les statistiques par essai et classement agrégé depuis les 270 000 durées brutes supplémentaires ; tous les hashes de rendu déclarés correspondent à leur référence par scénario et les deux derniers rendus bruts conservés sont cohérents avec les hashes. Les autres rendus ne sont pas tous conservés sous forme de PCM individuel. Les trois artefacts déjà vérifiés n'ont pas été relus.
- Total Windows : 540 000 durées brutes, 20 manifestes et 120 exécutions de rendu ; deux dépassements seulement, stress8 avec -mcd 0 (1418,1 µs) et -mcd 32 (1432,2 µs). Le candidat -mcd 0 a la moyenne la plus basse pour stress8 (294,405 µs) mais perd au critère d'échéance. Pour warm4, -mcd 0 donne 94,170 µs de moyenne et P99 125,8 µs ; -mcd 8 arrive en tête au P99, pas à la moyenne. Réductions moyennes observées pour les premiers candidats : respectivement 6,0 %, 11,4 %, 4,6 % et 0,6 % ; P99 stress8 -3,6 %, warm4 -39,5 %. Le changement de classement Linux/Windows ne permet pas d'isoler l'effet OS, compilateur ou matériel. Aucune promotion de profil. Mesure du graphe seulement, sans sondes, callback pilote, xrun ni comparaison numérique avec SuperCollider ; `qualification: null`.
- Fileplayer reste un standalone, jamais VST3. Le job en échec est conservé comme tel : lecture fichier non disponible dans ce graphe Faust, zéro bloc mesuré, aucun signal de substitution. La campagne et son échec global ne doivent pas être maquillés en succès complet.
- Builder #9 : au contrôle, tête `e3ace47c3cf2c922adfc8bdb7bce48f7ea9fc620`, base `e3a48d1704e9c8e5aa4e290586d41c143fbf6112`. Le fil P1 est résolu ; la revue automatique affichée porte encore sur l'ancienne tête. Le diff depuis le run initial modifie exclusivement le choix de révision dans portable.yml : constante de production restaurée, écriture conditionnelle dans GITHUB_ENV avant checkout. Aucune CI constatée sur la tête corrigée ; une preuve ciblée de cet effet reste requise. Nouvelle revue demandée, sans relancer les mesures. Pas de fusion Builder tant que cette preuve manque.
- PR documentaire #269, tête initiale `35f955c172c643d08606b256d78463bb12c67c53` : six checks réussis, trois jobs Windows ignorés, revue Codex sans constat, aucun fil ouvert. Logs des jobs 161203749207 et 161203749740 : extraction du merge synthétique `2a7948a42c0c202cbaa38e2d1bc592f4bb00cf7f`, arbre `db1c53c60ff7474dff552b7bb70a519cdbfb9b77` identique à la tête initiale, parents base `73efc943557a263f7bd66812c4befaba4b3c5d02` et tête initiale. La présente mise à jour est documentaire uniquement ; la qualification de sa nouvelle tête reste à contrôler avant fusion. Aucun test ajouté ni seuil modifié.

- Clôture de [#269](https://github.com/timox/SCMixer/pull/269) : fusion `079aad915e8f8d2d3b3b5d4ecb975b655769f63d`, arbre `f881a93f3800d2a18dc49b2f78a38e27e82aecdf` égal au merge synthétique réellement checkouté `83a08ce8be10a260febf34bb77b32d952765d762`. Six jobs applicables réussis, trois jobs Windows ignorés par périmètre documentaire, revue Codex sans constat sur la tête `0c326cc20f37ebc8ab38b4ce5a12350b4bb495d2`, aucun fil ouvert. Aucune mesure répétée ni qualification matérielle supplémentaire.

### Atelier : modèle à bus hôte VST3 (AT-VST-01)

[PR #272](https://github.com/timox/SCMixer/pull/272), branche `codex/vst3-atelier-model-20261227`.

- Base d'analyse : `73efc943557a263f7bd66812c4befaba4b3c5d02`. Les maquettes du choix de cible ont été approuvées le 27 décembre 2026.
- Préalable : le modèle autonome v3 contient Master/Cue et des destinations physiques ; conversion implicite vers VST3 interdite. GO pour le modèle à bus hôte explicite et l'éditeur commun ; fabrication VST3 non raccordée.
- La liste positive est portée par les fiches du catalogue SC-DSP, filtrées lors de la création. Les 44 effets de ce catalogue traitent un signal entrant ; sources fichier, enregistrement, générateur et périphériques restent hors de ce périmètre. Aucun moteur ni compilateur ajouté.
- Un modèle VST3 contient actuellement une chaîne série mono/stéréo ; le graphe, les définitions et les paramètres sont générés par les fonctions communes. L’export identifie la cible et les bus sans numéros physiques. Le workflow Windows et l’application à une session refuseront ce modèle.
- Vérification locale : parcours API création, rejet FilePlayer, maquette, export, refus de fabrication standalone et d'application, état de session inchangé. Pas de benchmark audio supplémentaire : aucun DSP ni callback audio modifié.
- Reste : raccordement de l’adaptateur Steinberg au même exécuteur et aux mêmes classes Faust, fréquence/blocs variables, sidechain auxiliaire, parallèle, automation/MIDI hôte et essais de l’hôte. Aucun VST3 utilisable ni profil de compilation sélectionné par cette PR.

### DSP Faust natifs dans le modèle à bus hôte

- Provenance : [SC-DSP #9](https://github.com/timox/SC-DSP/pull/9), `ae4dc329beefe4f23fe48fc3a00ca59ae61aa5aa` ; le fichier `faust-dsp.json` est le produit de son `sync.py`, sans modification. Les plages, adresses et valeurs initiales proviennent du JSON UI du compilateur Faust 2.79.3, la banque de profils du calibrage hors ligne. Aucun réseau neuronal ni nouveau calcul audio dans SCMixer.
- Le catalogue commun publie les DSP natifs ; le modèle à bus hôte conserve l'identifiant de source, son empreinte et les réglages initiaux du profil. Le graphe portable utilise les contrôles Faust réels, la maquette et les mécanismes de liaison déjà utilisés par les autres familles. Deux instances de la même source partagent une définition dans l'export, mais pas les arguments. Le couloir de session SuperCollider n'admet pas cette étape. Un bus de largeur incompatible ou un profil inconnu est refusé.
- Préalable UI : le sélecteur de DSP du modèle VST3 (#272) et la maquette commune (#271) sont intégrés ; le choix de profil utilise le ComboBox existant, sans changer l'architecture des vues. Le dictionnaire présente le code natif sans proposer sa conversion en variante SuperCollider.
- Qualification : tests API de la chaîne mixte, deux profils et une définition, refus mono et profil inconnu, sauvegarde et export. La fabrication autonome est toujours refusée ; la consommation de cette référence native par le constructeur VST3 reste à qualifier. Aucun résultat de performance ou essai Renoise n'est revendiqué à l'étape de conception.

- Clôture de #272 : fusion `1c46032ed71f3b15e856c170399e4bd2883a7228`, arbre `cddd284cad4819a12cd7b67ef75f5a9f7f31bd9c` identique au checkout CI `5bbeae05d809412d5a2db8ba9cce80c9194a03a2`. Neuf checks verts, aucune remarque Codex sur `9eefab503e774a06fe88a9c01c5ab9476390833c` ([preuve de clôture](https://github.com/timox/SCMixer/pull/272#issuecomment-8126880592)). Qualification CI de l'atelier seulement.

### MIDI natif Faust et consommation des options par modèle (MIDI-01)

[PR #270](https://github.com/timox/SCMixer/pull/270). Décision utilisateur : supprimer la réimplémentation WinMM, utiliser les composants MIDI de Faust ; aucun deuxième moteur, aucune seconde copie des valeurs DSP.

- Références réellement lues : [Faust 2.95.5, SHA ba7873735a7168ae2a7492f3a75312c6cbccd917](https://github.com/grame-cncm/faust/tree/ba7873735a7168ae2a7492f3a75312c6cbccd917/architecture/faust/midi), `RtMidi.h/cpp`, `midi.h` (`midi_handler::handleData2`, `midi` callbacks), `rt-midi.h` (`openMidiInputPorts`, `openMidiOutputPorts`). Cette dernière classe ouvre tous les ports et ne fournit pas de sélection physique ; son décodeur NRPN consomme certains CC bruts que le mapping SCMixer permet explicitement. `MidiUI` lie les zones DSP, alors que le mapping SCMixer est dynamique et utilise les contrôles canoniques de Surface.
- Réutilisation directe de RtMidi fourni dans le paquet Faust déjà épinglé (installation de tout le dossier MIDI selon [build/CMakeLists.txt L457-L465](https://github.com/grame-cncm/faust/blob/ba7873735a7168ae2a7492f3a75312c6cbccd917/build/CMakeLists.txt#L457-L465)). Un seul backend compilé sur Windows ; aucun appel WinMM de la console, aucune bibliothèque téléchargée séparément. `midi_handler` traite note on/off et bend ; les trames RtMidi CC sont remises à l'interface `midi::ctrlChange` sans interprétation RPN pour conserver tous les CC du contrat. Adaptation minimale des messages et de la sélection, sources amont inchangées avec notices, empreintes dans compile-options.json. Le périphérique virtuel Windows MIDI Services déjà existant reste distinct : RtMidi WinMM ne sait pas créer ce port, aucun deuxième transport physique.
- Autorité : valeurs atomiques du graphe. `Binding` réutilise la conversion de Surface et la mutation du vrai widget / éditeur EQ. Un événement de valeur indique les seules clés modifiées ; retour MIDI/OSC depuis la valeur courante, suppression de `published`, de la recherche inverse itérative et du booléen d'origine global. Origine conservée par port ; autres contrôleurs informés, notes renvoyées pour les voyants comme dans `player.scd::publish`. Le nouveau port choisi reçoit seul son instantané initial. Pas de relecture périodique ni d'acquittement. Énumération lors du choix ou du redémarrage audio explicite, noms identiques numérotés selon `player.scd::portNames`, propre endpoint virtuel exclu. Échec de transmission observable dans panneau et journal, sortie fautive retirée, aucune réouverture automatique.
- Sept remarques MIDI de revue Codex traitées dans ce changement ; vérifier les fils au SHA final. Le test du contrat est intégré à l'exécution existante de la console de référence, une seule fois indépendamment du profil CPU : CC brut réservé, bend 14 bits, note et relâchement, origine du retour, noms et exclusion du port propre, mapping OSC exclusivement toggle. Ce test n'ouvre pas de contrôleurs matériels. La preuve matérielle des entrées/sorties réelles et de la virtualisation MIDI demeure à établir ; aucun standalone Linux/VST3 ni gain CPU revendiqués.
- CI précédente de #270 (tête `5bd5a000e6e75afb244b4f0e47cc25c0b17906e1`, checkout `c0de3c5b562e72cb81e0d79c413705542ee40b2a`) : 9 checks verts, 639 tests moteur réussis, 5 ignorés existants, 0 échec. Cause de l'échec précédent : bind UDP du port langage du test, corrigé par l'allocation unique du port par le système. Profil de compilation : contrôle des identités du modèle, générateur et sources préparées avant compilation ; test Python existant réussi localement, pas de nouveau benchmark ni profil matériel sélectionné. CI et revue de la nouvelle intégration indispensables avant fusion.

- CI du premier remplacement `a520b85d37de533e89a448ad3ffb5dbd29375d5f` : checkout `dea80b1f1bc18880e058b20f42991f8801a23515`, compilation effective de RtMidi.cpp depuis le paquet Faust, console et moteur verts, revue sans constat. Le journal a révélé que le mode benchmark de la CI excluait le test des commandes : correction ciblée `e86dd3e082e30d3435fdbb988e32134332518218`, test une seule fois avant le traitement audio, sans modifier le protocole de mesure. Le contrôle de position du Muet reprend la combinaison des deux valeurs de la tranche et du Mix, déjà couplées par le widget ; assertion dans le test existant de réinitialisation de tranche. Intégration de #273 (base `e41131293833c72d5cab13282fc404fdd9593dca`) : rapport conservé, qualification requise du nouvel arbre exact. Aucun essai de matériel MIDI réel.

- Checkout CI `43581f77aac6e0d7491c81e0c40414f81ece17a5` (tête `f1b67958cedf8c9941296eb44b9893f78b95dc02`, base `e41131293833c72d5cab13282fc404fdd9593dca`, arbre `87203e61ae16e06bf31f1d55df0c324290c3d3dc`) : console Windows verte (job 161268534544), compilation réelle de RtMidi.cpp et exécution explicite de `--test-controllers` avant la mesure AVX2. Neuf fils de revue précédents résolus. Deux constats supplémentaires OSC : une valeur arbitraire du test pouvait croiser les fréquences EQ, et une nouvelle destination de retour ne recevait pas l'état initial. Le test de transport unique de référence exerce désormais le toggle et le croisement bas avec des valeurs admissibles explicites, et la publication initiale puis au changement de destinataire ; suppression du test arbitraire répété pour chaque modèle/profil. Les tests de couverture des contrôles et les tests DSP de chaque modèle restent inchangés. Publication OSC par le chemin d'émission existant, une fois à la configuration, sans copie des valeurs ni acquittement ni surveillance et sans réémission MIDI pour un changement de destination OSC. Qualification CI et revue de la nouvelle tête requises ; aucun seuil, profil matériel ou cible supplémentaire.

### Lot P0 — publication événementielle du catalogue DSP (EVT-03a)

- Base d'analyse : `9d7e24ea853058b441c73db7a2023dd9267c5c81`. [Branche du correctif](https://github.com/timox/SCMixer/compare/main...codex/p0-catalog-event-20261227).
- Cause : ApiClient demandait le catalogue à chaque `engineStateChanged` ; chaque GET reconstruisait le même catalogue. L'autorité des capacités est `EngineProcess.#models`. Le procédé publie un état complet `parametersChanged` uniquement lorsque ces capacités changent ; le serveur réutilise `buildParameterCatalog`, et le desktop réutilise `parametersReceived`. Une lecture initiale lors de la connexion subsiste ; une réponse initiale tardive ne remplace pas un événement plus récent. Aucun nouveau cache ni mécanisme de reprise. Le contrat OpenAPI est actualisé.
- Mesure locale sur le harness HTTP/WebSocket existant (moteur audio simulé), connexion, démarrage puis arrêt : 5 événements d'état dans les deux cas. Avant/après : 6/1 GET (−83,3 %), 6/2 constructions du catalogue (−66,7 %), 4 245 037/1 409 365 octets JSON hors autres événements (−66,8 %). Une publication de changement après démarrage ; aucune au stop. Ce n'est pas une mesure du temps d'insertion GUI ni du CPU DSP, ni une qualification matérielle.
- 37 tests ciblés Node réussis (API moteur, contrat, catalogue des événements) ; tests existants étendus pour vérifier la publication lors du changement de capacités, l'absence de nouvelle publication au redémarrage identique et l'absence de GET lié à l'état moteur côté Qt. Formatage Qt contrôlé ; exécution Qt attendue en CI. Aucun seuil modifié.
- Périmètre partiel : le procédé de reconnexion automatique de l'interface desktop demeure à examiner séparément ; aucune modification du protocole TimoxVasio. Les autres P0 restent ouverts.

- Publication EVT-03a : [PR #275](https://github.com/timox/SCMixer/pull/275), tête `0f6b78d7cf419639b1ad6ffdca15a496528955c7`, arbre proposé `31017733d579ad0244ed2c17fa7205f103841ea8`. Qualification CI en cours lors de la préparation du lot suivant.

### Lot P0 — plan fixe : retirer les étapes non fixes calculées puis jetées (ARC-02a)

- [Branche du correctif](https://github.com/timox/SCMixer/compare/main...codex/p0-fixed-plan-20261227). Base source `9d7e24ea853058b441c73db7a2023dd9267c5c81` ; lot empilé sur EVT-03a pour conserver le rapport.
- Cause : `lane-plan.js` matérialisait les nœuds de copies utilisateur et de structure, puis `sourceFixedPlan` et `outputFixedPlan` les filtraient. Le plan complet n'avait aucun consommateur de production (uniquement ses propres tests). Autorité : couloir canonique de session ; seuls les vrais plans fixes sont consommés par `commands.js`. Les autres nœuds sont matérialisés par le programme de couloir `lane-splitters.js`. Retrait du plan hypothétique, des projections et de la sélection de variantes sans consommateur ; même ordre et mêmes valeurs des plans fixes, 35 lignes nettes supprimées. Les tests exercent désormais les fonctions de production, la couverture effective des copies reste dans les tests des splitters.
- Référence examinée : [SuperCollider 3.14.1 Node.sc](https://github.com/supercollider/supercollider/blob/Version-3.14.1/SCClassLibrary/Common/Control/Node.sc) : `Synth.new` envoie un seul /s_new avec action/target, `Node.moveBefore/moveAfter` déplacent le nœud choisi. Aucun changement de ces primitives ni nouvelle couche.
- Banc local JS ciblé : plans comparés profondément égaux pour chacune des deux configurations avant chronométrage, 300 paires alternées, quatre copies et un sélecteur par racine. 16 sources, 18 racines : 90→0 lectures de réglages parasites, médiane 0,286→0,239 ms (-16,4 %). 64 sources, 66 racines : 330→0 lectures, 0,751→0,627 ms (-16,6 %). Ce sont des mesures de planification de contrôle, pas de temps d'insertion GUI ni de CPU audio.
- 18 tests plan/splitters et 68 tests API couloirs/sources/sorties verts, Prettier et ESLint verts. Couverture desktop statique 52/52 sur le même état de ces fichiers. SuperCollider 3.14.1 non disponible localement, qualification complète attendue en CI. Aucun seuil changé. Le plan canonique unique live/export, notamment la règle de placement du gain, reste à traiter ; ARC-02 n'est pas clos.

- Publication ARC-02a : [PR #276](https://github.com/timox/SCMixer/pull/276), tête `0fa3958540fda14491ddea751d4efbab8a2878ee`, arbre proposé `874a10fc90a0d29d4bb578d6a1203c94786c46ee`. Empilée sur #275, pas de clôture avant qualification CI.

### Lot P0 — cœur Faust découplé de Win32 et transitions indépendantes du découpage (ARC-06a, DSP-01a)

[PR #277](https://github.com/timox/SCMixer/pull/277). [Branche du correctif](https://github.com/timox/SCMixer/compare/main...codex/p0-faust-core-transitions-20261227). Base source `9d7e24ea853058b441c73db7a2023dd9267c5c81`, empilée sur ARC-02a. Les deux corrections concernent le même exécuteur et sont qualifiées ensemble.

**ARC-06a.** Appel du pilote → exécuteur commun → sondes → résultat booléen indiquant que la trame a effectivement été publiée. L'unique événement Win32 appartient désormais au Driver existant, qui notifie après cet appel ; mêmes chemins ASIO/WASAPI et même périmètre de mesure Windows (DSP+sondes+notification). Suppression de HANDLE/windows.h/SetEvent du cœur Audio, une lecture atomique supprimée dans le banc Windows. Factory et contrat d'appel versionnés `createAudioFramesV2`, chargement strict de cette version uniquement. Aucun callback supplémentaire, cache, polling ou reprise ; aucune nouvelle dépendance. Références lues : [Mixxx 2.5.0 sounddeviceportaudio.cpp](https://github.com/mixxxdj/mixxx/blob/2.5.0/src/soundio/sounddeviceportaudio.cpp) L44–69, L610 (le callback périphérique délègue au moteur), [PortAudio v19.7.0 portaudio.h](https://github.com/PortAudio/portaudio/blob/v19.7.0/include/portaudio.h) L750–834 (contrat RT, déjà utilisé par WASAPI).

- Avant : compilation g++ Linux arrêtée sur windows.h introuvable. Après : même cœur compilé en bibliothèque ELF x86-64, chargé et factory V2 exécutée ; 200 blocs / 12 800 frames, publications aux blocs 50,150,200, avec une trame non consommée au bloc 100 ; sorties et sondes finies, énergie positive. Preuve locale AMD EPYC 9V74, g++ 14.2.0, -std=c++17 -O3 -ffp-contract=off -fPIC -shared, DSP existants du modèle stress8 (Faust 2.79.3, `qualification: null`). Test d'intégration local après superposition de DSP-01a : même résultat, ELF SHA256 `5f439762aea4c9c851d32769351e0ab314200851b055f81cc25a10f8cace40a5`. Aucun gain CPU déclaré ; ni flux PipeWire, ni exécutable autonome Linux complet ni VST3 produit. ABI Windows à qualifier en CI.

**DSP-01a.** Propriétaire de la progression : Ramp de Graph.h déjà utilisé par Select et Sends, réutilisé pour wet/bypass ; suppression de l'interpolation concurrente. Entrée = cible, états = première cible directe, stable, transition de 64 échantillons, retarget depuis dernière valeur émise. À la fin du bypass, DSP arrêté à la frontière exacte de l'échantillon, même si au milieu d'un callback. Aucun changement de la durée nominale native à 48 kHz/64 ni de seuil. Les sources libres ont été contrôlées :
- [Faust 2.95.5 basics.lib (faustlibraries d02cd2479fa657bf25e0fe714efb01a26e33d811)](https://github.com/grame-cncm/faustlibraries/blob/d02cd2479fa657bf25e0fe714efb01a26e33d811/basics.lib#L663-L706), ba.ramp(n) pente fixe, ba.line(n,x) récurrence et init différentes, pas le contrat du Ramp de routage qui doit aussi borner le calcul DSP.
- [SuperCollider 3.14.1 FilterUGens.cpp VarLag_next](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/FilterUGens.cpp#L861-L950) utilise le compteur temps×SAMPLERATE, émet l'ancien niveau avant incrément ; pas le premier coefficient natif. [Mixxx 2.5.0 SampleUtil::applyRampingGain](https://github.com/mixxxdj/mixxx/blob/2.5.0/src/util/sample.cpp#L131-L157) dépend du nombre d'échantillons du tampon. Réutilisation du Ramp local plutôt qu'import ou implémentation audio supplémentaire.

- Test existant `test_graph.py/cpp` étendu : même chronologie d'événements, partitions irrégulières ≤64, sélection A/B, envois directs/mappés, insert à état interne, retarget, fin de bypass. Écart max avant 0,466366619 (échec), après 0 exact (succès), seuil 1e-5 inchangé ; chemins générique et AVX2/FMA verts. 1 792 floats à blocs 64 identiques bit à bit, SHA256 `0810cff5891035e69c9fccd6cdf685cfcc2c0daa8fea956b1d44e92b3525ec32`. Fixture du banc Meter commun étendue : ne pas comparer ses valeurs absolues historiques sans tenir compte de cette modification.
- Banc Headless existant : 4XCR1604, mêmes DSP générés, Faust local 2.79.3, g++ 14.2 -O3 -ffp-contract=off -mfma, CPU logique 2, 48 kHz/64, trois essais alternés/version/scénario, 750 chauffe + 4500 mesures/essai, 54 000 mesures conservées. Rendus full et motion de 5 376 000 octets chacun identiques bit à bit (full SHA256 `1427db10873208d82d157426961038cb0e7e52c22e9b0964db00660aef746c4e`, motion `d1eee24b13e7945836c846032de55c2438b3ea6b53b86a6e4f363479b4fe8f55`). Médiane full 43,356→42,684 µs (-1,55 %), motion 42,965→44,837 µs (+4,36 %). P99 full 155,599→132,340 µs, motion 134,678→118,301 µs. Bruit notable, pas de gain CPU reproductible ; maxima dépassant l'échéance nominale ne sont pas des décrochages constatés. Synthèse brute SHA256 `25f8b1d297535b4d5de7b8f13f2a21144d369fec6e2836d8971a058f131546f6`. Graphe sans sondes ni pilote, pas de qualification matérielle ni du profil de production Faust 2.95.5.
- Reste : contrat de fréquence et bloc hôte (au-delà de 64 ou autre fréquence), parité avec SC historique (VarLag A/B 20 ms, envois 5 ms, bypass immédiat), transitions internes Faust, mesure sous ASIO/PipeWire, fabrication Linux, VST3. Ne pas déclarer DSP-01, ARC-05/06 ou la migration complets. Aucun nouveau moteur, aucun profil sélectionné. Compétences appliquées : audio-dsp-review, audio-numerics-review, audio-performance-debug, ponytail. Qualification CI et revue requises avant fusion.

### Clôture de la passe P0 : preuves des trois fusions

Les trois lots ont été fusionnés dans l'ordre, les deux derniers étant initialement empilés. La base du présent suivi documentaire est `fbc4f257ffb80a86908c5456008e815b7fc0a995`, après la fusion indépendante #274 (SC-VST Acid) qui n’a pas modifié ce rapport ; aucune qualification de ses DSP supplémentaire n’est revendiquée ici. Les révisions de base ont changé après les fusions précédentes mais pas leurs arbres ; le diff de chaque PR reciblée ne contient que les fichiers attendus. Aucun test ni benchmark relancé pour ces changements de référence équivalents.

| PR | Tête qualifiée | Merge synthétique réellement checkouté | Arbre CI et arbre fusionné (identiques) | Fusion |
|---|---|---|---|---|
| [#275](https://github.com/timox/SCMixer/pull/275) | `0f6b78d7cf419639b1ad6ffdca15a496528955c7` | `cbe46e9deedbf54e14912f18d0bc746b2b2a1271` | `31017733d579ad0244ed2c17fa7205f103841ea8` | `1c5c04a2a1d33972bd96a6ff0df99fa7621997fc` |
| [#276](https://github.com/timox/SCMixer/pull/276) | `0fa3958540fda14491ddea751d4efbab8a2878ee` | `a5be3c0808720dc561132126172b6345093b7692` | `874a10fc90a0d29d4bb578d6a1203c94786c46ee` | `8f49b5930fa149fc510e986defaac5dda5febf08` |
| [#277](https://github.com/timox/SCMixer/pull/277) | `80fbc2364d75dbf2e6ecaf71a45fbbfb84da5e67` | `910b31b8888c9792538c355190425a033e5496ea` | `66196260b0f61904eda6b89c1c7b8f2c1517f6ef` | `23663c908fa377218ef49f0d3b5fc45f41b88df7` |

- #275 : base `9d7e24ea853058b441c73db7a2023dd9267c5c81`, [CI 52158953371](https://github.com/timox/SCMixer/actions/runs/52158953371) et [Linux 52158953408](https://github.com/timox/SCMixer/actions/runs/52158953408), neuf checks verts. Logs de checkout style, moteur, console, Qt (18/18 ctest), paquets Debian et Ubuntu ; revue Codex terminée sans constat, aucun fil ouvert. [Preuve de clôture](https://github.com/timox/SCMixer/pull/275#issuecomment-8128607826).
- #276 : [CI 52159306700](https://github.com/timox/SCMixer/actions/runs/52159306700), [Linux 52159306699](https://github.com/timox/SCMixer/actions/runs/52159306699), huit checks applicables verts ; Qt ignoré (aucune modification desktop). Base lors des tests `0f6b78d7cf419639b1ad6ffdca15a496528955c7`, à la fusion `1c5c04a2a1d33972bd96a6ff0df99fa7621997fc` : même arbre `31017733d579ad0244ed2c17fa7205f103841ea8`. Diff final exactement lane-plan.js, son test et rapport. Revue sans constat, aucun fil. [Preuve de clôture](https://github.com/timox/SCMixer/pull/276#issuecomment-8128647574).
- #277 : [CI 52159485544](https://github.com/timox/SCMixer/actions/runs/52159485544), [Linux 52159485400](https://github.com/timox/SCMixer/actions/runs/52159485400), sept checks applicables verts ; moteur SC et Qt ignorés (périmètre portable). Base test `0fa3958540fda14491ddea751d4efbab8a2878ee`, base fusion `8f49b5930fa149fc510e986defaac5dda5febf08` : même arbre `874a10fc90a0d29d4bb578d6a1203c94786c46ee`. Onze fichiers attendus ; job portable 161289018424 confirme « Écart maximal des transitions suivant le découpage : 0 », OK. Revue sans constat, aucun fil. [Preuve de clôture](https://github.com/timox/SCMixer/pull/277#issuecomment-8128661395).
- Qualification CI seulement ; l'artefact local ELF n'est pas un standalone Linux livré. Les délais réels de callback, xrun, pilotes, profils matériels et comparaisons SC/Faust ne sont pas qualifiés. Aucun gain CPU global annoncé.

### ARC-02b — divergence résiduelle de placement du gain (P0, constat initial)

Le plan complet incluant les ancres doit être canonique, non reconstruit dans les consommateurs. Lors de la revue suite à #276, reproduction par les vraies fonctions `sourceFixedPlan`, `laneSplitterCode`, `portableLaneProgram` et l’export public `portableModel` sur un modèle avec écrêteur copié juste après input. Le live (`lane-splitters.scd` sélection de la première ancre existante L419, insertion avant L463) et l'export (`lane-splitters.js` portableFixed, pendingSteps) ne décrivent pas toujours le même ordre de signal.

| Étapes fixes présentes | Ordre live SC | Ordre export |
|---|---|---|
| Aucune, sauf entrée/mix | entrée → gain → DSP inséré → mix | entrée → DSP inséré → gain → mix |
| EQ seul | entrée → gain → DSP inséré → EQ → mix | entrée → DSP inséré → gain → EQ → mix |
| Lissage et/ou compresseur d'entrée | entrée → DSP inséré → étage(s) mobile(s) → gain → mix | ordre identique |

Exemple analytique, pas une mesure audio : entrée 0,8, gain 0,5, écrêteur franc à −6 dB ; live avant le mix 0,4 ; export 0,5 × 10^(−6/20) = 0,25059. L'ordre est donc un contrat audio, pas une optimisation neutre. D'autres effets à vérifier : variantes, sélecteurs, splitters, fold et ancres de sondes ; `commands.js:396–402` répète une règle d'ancrage en fonction du premier étage présent. Proposition : utiliser le plan fixe existant comme propriétaire de l'ordre des nœuds fixes, résoudre les ancres des étapes non fixes (gain interne, fold, taps, DSP) une seule fois à partir des nœuds réellement présents ; live, export et sondes consomment ce plan. Arbitrage utilisateur demandé sur l'ordre cible. Aucun changement de signal effectué et aucune qualification SC/Faust revendiquée.

### EVT-03b — reconnexions desktop encore présentes (P0, reste à traiter)

`desktop/src/ApiClient.cpp` programme encore automatiquement un nouvel essai toutes les 2 s après rupture. `desktop/src/WaveformView.cpp` programme aussi une reprise de la socket de visualisation toutes les 2 s sur erreur ou déconnexion. Les deux procédés sont indépendants du publish TimoxVasio. Modéliser l'erreur observable et la demande de nouvelle connexion explicite, sans boucle automatique ; conserver les abonnements légitimes et la publication d'état d'une nouvelle connexion. Le contrat TimoxVasio demeure inchangé ; EVT-02 est traité séparément par l'ouverture unique du standalone à E/S figées. Aucun chiffre de gain non mesuré.

**Correctif proposé — [PR #283](https://github.com/timox/SCMixer/pull/283)**, base `b323ad034e6556a7ba38ccc344a2a3c90ecd4297`.

- Autorités : `ApiClient` pour la connexion de contrôle, `WaveformStream` pour les abonnements et la socket d'onde. Le canal Qt existant signale ouverture, erreur et fermeture ; aucun transport ni état des paramètres ajouté. Ouverture initiale ou action explicite → attente de l'état initial / premier échantillon → connecté ; erreur ou rupture → échec terminal, cause visible, requêtes concernées terminées, aucune relance. La première vue abonnée ouvre le flux d'onde, le dernier désabonnement le ferme. La fermeture suivant une erreur termine la même opération, sans nouvelle demande ; les images non figées sont invalidées. Aucun effet sur les commandes TimoxVasio, le moteur ou le signal.
- Retrait statiquement constaté : deux minuteurs de 2 s et leurs connexions de reprise, un pour chaque canal indépendant, plus aucun chemin automatique de réouverture après erreur. Test API existant modifié pour compter les ouvertures après 2,1 s et après demande explicite ; test du flux d'onde existant étendu au même contrat sur un socket local ; test du refus initial de handshake et parcours Qt du bouton de connexion. Il s'agit de cas distincts, pas de tests du DSP. Gain CPU/délais GUI non mesurés ; les compteurs d'ouvertures réelles attendent la CI Qt (Qt 6.12 non installé dans le contexte local).
- Contrôles locaux : 52 gardes statiques existants réussis, dont 6 revérifiés après la modification de présentation ; les trois premiers échecs de collecte étaient liés aux fichiers manquants de la copie partielle, résolus par récupération des fichiers de `main` et vérification de leurs SHA. `clang-format` 18.1.8 exécuté sur les C++ modifiés, contrôle strict réussi. Règles du design system et audit des interfaces consultés ; GO pour un changement fonctionnel local avec composants existants, sans refonte ; recette visuelle / accessibilité Qt sur poste et tests Windows restent à établir. La documentation contradictoire du desktop et de pilotage événementiel est corrigée. Aucun seuil audio modifié.


- CI initiale #283 : tête `eb4e1231abd2759ff3f86feb58767b1a96e19bef`, checkout `6f43fb287f1c71393d968f36b75aff1494441f5c` ([job Windows 161311186120](https://github.com/timox/SCMixer/actions/runs/52166426000/job/161311186120)). `tst_apiclient` et `tst_waveform` réussis : après rupture, une seule ouverture au total pendant 2,1 s, puis la deuxième uniquement sur demande. Le test de référence #275 ([job 161287146853](https://github.com/timox/SCMixer/actions/runs/52158953371/job/161287146853), blobs ApiClient et test identiques à la base) exigeait deux ouvertures sans action, dans un délai maximal de 3 s. Ces compteurs établissent le retrait de l'ouverture automatique, pas un gain CPU. 17/18 ctest réussis, `tst_qml` 377 succès/1 échec : clic du nouveau bouton reçu 0 fois au lieu d'une. Le test ne synchronisait pas la mise en page après son apparition ; reprendre le procédé existant de `test_barreCommuneEtroite` (attente de rendu, vérification géométrique, puis un seul clic) sans affaiblir l'assertion. Nouvelle CI requise, cause de l'échec du geste à confirmer par la qualification. Linux Debian et Ubuntu verts, revue sans constat sur la tête initiale. Aucun effet matériel revendiqué.

- CI corrective : tête `61dd9e80ad3e57ff12f221d52fa84018c8d0884c`, checkout `1a13a0439c7ffc1b1cf24cfb9f8066c2ef88eaf7`, [CI 52167455563, job Qt 161314476820](https://github.com/timox/SCMixer/actions/runs/52167455563/job/161314476820) : 18/18 ctest, dont ApiClient, Waveform et QML ; [Linux 52167455628](https://github.com/timox/SCMixer/actions/runs/52167455628) quatre checks réussis ; revue sans constat sur la tête corrective. Les PR #282 et #285 ont avancé main : requalification de l'arbre combiné requise. Aucun changement de code Qt par ce rapprochement, aucun gain CPU ni essai matériel revendiqué.

### Atelier — présentation numérique du vumètre (DSP-04/05, aucune nouvelle sonde)

- Le widget partagé `Mixer::Meter` consomme déjà les niveaux G/D, les crêtes maintenues et le compteur de clips alimentés par le point de mesure choisi. Ajout du style `numeric` (dBFS, niveau et crête par canal) dans cette même brique, choix libre dans la maquette et conservation du point stable `op:<id>` / `end`. Le moteur, les mesures, le compteur, les limites de sondes et la remise à zéro sont inchangés. Aucun coût audio ni gain supplémentaire revendiqué. La qualification des mesures multicanales et du coût par consommateur (DSP-04/05) demeure ouverte.
- Base du complément : #287, tête `0eee4bb2e1dab79451528121a518c615d5d48ba3`. GO local pour étendre une brique existante (pas de refonte d'écran) : rôle niveau/alerte conservé, libellés et nombres, police à chasse fixe pour les données. Le test API existant de maquette révisée et export réussi avec le style numérique, deux tests Python de génération/liaison réussis, format et lint JS vérifiés. Test Qt existant étendu à la sélection du style et la peinture multi-formats ; compilation et rendu Qt non exécutés localement, qualification CI nécessaire. Ne pas fusionner ce complément avant l'intégration de #287 dans main et vérification de l'arbre final. Aucun changement de code dans les branches des autres agents.

- Complément du 28 décembre : la forme **Crêtes** réutilise `StereoProbe::Frame.peak/truePeak` définis dans `experiments/qt-faust/Probe.h` (base `7134bc8`) et déjà consommés par la sonde commune. Le contrat correspondant `engine/sc/lane-spectrum.scd` calcule le maximum de la crête d’échantillon et l’estimation inter-échantillons x4; aucune reprise de ce calcul, aucun nouveau DSP ou abonnement. Les anciennes crêtes maintenues du widget sont en réalité des maxima de niveaux G/D, donc libellé corrigé. La forme Crêtes distingue indisponibilité, silence, dBFS et estimation dBTP sur les canaux effectivement mesurés; le compteur existant dénombre les lectures dont la crête d’échantillon atteint 0 dBFS, non les échantillons écrêtés. `Mixer::Meter` reste l’unique composant, choix de forme facultatif, même identité de point, aucun changement de graphes, de mesures ou de contrat de transport. Les mesures multicanales et l’étalonnage ne sont pas qualifiés par ce changement.
- GO local pour étendre la brique sans refonte (règles éditeur portable/design system consultées, même palette, minimum de taille, 3 choix par rangée); le rendu reste à vérifier sur Qt/Windows. Test API existant rouge avant l’ajout de la forme (400), vert après (33/33); test Python exporte deux formes au même point et conserve le nombre de points (21/21); gardes desktop 52/52. Test Qt existant étendu à la sélection, la réception de valeurs divergentes, la valeur non disponible, le compteur et la remise à zéro; CI Qt obligatoire. Aucun nouveau coût de sonde ni qualification audio matérielle revendiqués, aucune modification du lecteur ou sélecteur de tranches traité par d’autres agents.

- Qualification CI de #305 avant rapprochement : HEAD `fc72ebe11c6da3b37bb331f439ad778924463ce1`, arbre `92e120c12b09967f4788511de048616e6c3a5a3f`, checkout synthétique `821ea91d990a116c1ad3fe36a6f8ef39a704ac92` ; Windows 52208520905 (moteur 647 réussis, 5 ignorés, zéro échec après relance ciblée du job ayant subi un refus UDP Windows 10013, Qt 18/18 et portable transitions 0), Linux 52208520977, neuf checks verts et revue Codex sans constat. Après les fusions #294/#301, les trois fichiers communs sont rapprochés à trois voies sans modification du lecteur ni de Link ; 33 tests API, 22 Python et 52 gardes desktop réussis localement, lint/format JS verts. Le rendu Qt et le moteur complet du nouvel arbre restent à qualifier en CI. Aucun test matériel.

- #305 fusionnée `bc1df07e1e759713450756ce5df3748beda2f7f7`, HEAD `c4cf33c72c91a97e626860e8770c65ba1fa2bfc2`, base `a89e3d2701ff537d27d4e8a5c7dd4650ffc57097`, merge testé `a9715302e1f9758f6554272988ca0b34ea0a33a2` : arbre final/testé identique `7f14ea5800e55ee4b57b8862d106024df4d829b7`. CI 52212141990/52212141991, dix checks verts (647 moteur, 5 ignorés, zéro échec ; Qt 18/18, lecteur Faust Linux, portable transitions 0, Debian/Ubuntu et smoke réussis), revue Codex sans constat, aucun fil. Preuve commentaire 8137325952. Aucune mesure de gain, qualification matérielle ni nouvelle mesure DSP.

- Lot suivant : interrupteur lié. Le `Mixer::Switch` existant et son `Binding` restent propriétaires de l’écriture et de l’état (dont inversion du contournement). Le registre des commandes primaires existant répertorie aussi ces widgets ; la vue liée réutilise le même composant et les six formes existantes, suit les notifications de l’original, y compris le rafraîchissement externe ou la remise à zéro, et n’enregistre aucune deuxième liaison. Identité stable de l’étape dans un onglet ; booléens DSP réels dans les panneaux, contournement dans un onglet uniquement. Les commandes spéciales sans argument DSP ne sont pas inventées. Aucun DSP, moteur, sonde, valeur ni routage supplémentaire. Tests API sauvegarde/export/refs incompatibles et Python ; tests Qt étendus au chemin lié/contrôleur/rafraîchissement/reset (CI requise). GO extension locale du composant existant, pas de refonte.
- Correction de qualification de #306 : ancien HEAD `d73f892c85765f8fcf288bf34a7cc3185ba12200`, run 52209248086, Qt 161449046135 : le test `linkedControlUsesOriginalParameter` attendait un interrupteur actif alors que le DJ VCF de `desktop/tests/fixtures/portable-model.json` (`step-7744dda9-d6ef-47bb-be31-a51b546ac588`) est explicitement contourné (`bypass: true`). Le test vérifie désormais la valeur initiale, le clic, l’unique liaison, le rafraîchissement externe et le retour au contournement du modèle ; mêmes assertions de mutation et de notification. Aucun changement de modèle ni de comportement du widget motivé par cet échec. Nouvelle CI Qt obligatoire.

- #306 fusionnée `6c6d4a0cefb61d4cbc67a6d59e9079721e4bcaf7`, HEAD `bd2e7003efccd51e96f6d81a2b241f479effd72f`, base #305, checkout CI `ff31a06ed47054fefda2e1051093aca6dbac03b4` : arbre du merge final strictement identique (comparaisons dans les deux sens vides). CI 52213477114 tentative 2 / 52213477121 dix checks verts, Qt 18/18, moteur 647 réussis/5 ignorés/zéro échec, portable réussi après HTTP 503 du téléchargement meson sans modification de dépendance, Acid écart 0. Revue Codex propre exact HEAD, aucun fil. Preuve commentaire 8138191037. Interrupteurs liés, aucun changement DSP ni qualification matérielle.

### Fabrication des définitions Faust natives du catalogue (DSP-FAUST-NATIF)

- Autorité : source et descripteur du catalogue SC-DSP synchronisé (Low End, provenance ci-dessus), empreinte SHA-256 vérifiée sur le contenu exact lors de la fabrication. L'étape hôte désigne la source, sans y injecter de code. Les réglages du profil restent des arguments d'instance. Le générateur portable existant conserve les indices et la fabrique `makeDef` ; une définition native ne passe ni par sclang, ni par FaustCollision, ni par les réécritures réservées aux SynthDefs traduites. Les définitions SC continuent à emprunter le parcours existant. L'unique compilation Faust vérifie aussi ses entrées/sorties et contrôles à partir du JSON du compilateur ; vérificateur partagé avec la qualification SC-VST #274. Aucun traitement DSP réimplémenté, aucune nouvelle pile, aucun fallback.
- Qualification locale réelle : Faust 2.79.3, sclang 3.13.0 et g++ ; modèle hôte stéréo Low End Tight Kick / Volume seul / Low End Deep Bass. Deux définitions compilées, source native intacte, deux instances indépendantes, contrôles et sorties finis et distincts sur 6400 échantillons ; compilation purement native sans sclang ni traducteur disponibles ; quatre refus (empreinte, largeur, variante détournée, exécuteur SC). Test automatisé dans la qualification CI de la fabrique existante. Pas de nouvelle mesure CPU ni de VST3 chargé dans Renoise : cette preuve porte sur la fabrication et la fabrique C++, pas sur le transport hôte ni sur l'installateur. La qualification Acid #274 ne constitue pas encore une admission au catalogue.

### SC-VST Acid : qualification de la progression de phase du transport

- Suite de #274 : extension du banc de fidélité existant, non du moteur. Source SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46`, `dsp/Modulation.h` (phase sur quatre temps), architecture NRT et C++ `tests/arch_render.cpp` de FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`. Réutilisation du stimulus, du comparateur et des seuils. Un calendrier de 1500 valeurs float32 commun aux deux rendus, 140 BPM, 48 kHz, blocs 64, deux secondes, sans changement des sources DSP originales. Pas de nouveau moteur, ni de duplication des boucles DSP.
- Preuve : 51 comparaisons réelles (17 compilés × 3 scénarios), 34 résultats statiques exactement identiques à #274 ; dix conformes aux trois scénarios, sept non conformes et sept refus de traduction. Metal et Pixels échouent lorsqu'on fait évoluer la phase ; détails, seuils et reproduction dans `experiments/qt-faust/portable/SC-VST-compatibility.md`. Code de sortie 1 attendu du banc, aucun échec d'exécution ou valeur non finie. Aucune nouvelle admission ; restent macros, sauts de position/tempo, CPU et transport VST3 réel, sans affaiblissement des seuils.

### Exécution du bus logique hôte dans le graphe Faust

- Cause reproduite après #279 : le modèle atelier exporte `graph.host.input/output`, un couloir `source` sans entrée physique ni destination. `graph_data.py` exigeait des entrées physiques et l'exécuteur ne pouvait donc pas traiter ce graphe, même si les définitions natives compilaient. Le nouveau raccord consomme ce contrat existant : un seul couloir logique, largeur mono/stéréo, sans port, gain, mute ou état hôte ajoutés. Le bus de l'exécuteur reçoit l'entrée avant toute écriture de sortie (buffers distincts ou en place), puis les opérations Faust et le même chemin d'émission écrivent la sortie hôte. Les branchements physiques ne changent pas.
- Preuves locales : tables d'un graphe physique identiques octet pour octet ; contrat mono/stéréo et refus de largeur/ports physiques ; test C++ existant du graphe avec en-têtes Faust officiels 2.95.5 : OK, écart maximal des transitions selon découpage 0. Un contrôle du chemin hôte avec la vraie classe Faust stéréo de volume `d3.hpp` extraite du ZIP stress8 #53 (SHA-256 ZIP `1ee3d367492ad479135f7dce3e5583f0e2e73834f25bbde06446ea2a505b5ce4`), trois instances et modifications indépendantes, 6400 échantillons, donne écart maximal 1,49011612e-8, énergie 133,648353. C'est une preuve du raccord, non une qualification Acid ou Low End.
- La qualification CI existante `test_native_faust.py` utilise désormais le véritable graphe hôte exporté : Low End Tight Kick / Volume / Deep Bass, comparaison au chaînage des mêmes classes Faust, automation distincte aux blocs 32 et 64, buffers en place et distincts, seuil 1e-5. Exécution Windows réelle au merge de test `f0ec5cb24af405c021e5ebc7f45c30b5ba65321e` ([CI 52163638994, job 161302257130](https://github.com/timox/SCMixer/actions/runs/52163638994/job/161302257130)) : écart maximal 2,98023224e-7, énergie 1589,43085 ; tests de fabrication, profils indépendants, refus et transitions existantes verts (écart 0). Nouvelle qualification après rapprochement de #280 ; aucun VST3, tempo/phase hôte, modulation sidechain ou résultat CPU n'est livré par cette modification.

### SC-VST Acid : plages physiques et balayage individuel des macros

- Suite de #280 : le décodeur SC-VST existant (`direct/MacroRanges.h`, `dsp/Preset.h`, révision `bc1a4dfa30bc1822dfb346172d1579d138941b46`) produit désormais `macroSlots` (une seule autorité : identité, plages, défaut, ordre des emplacements) dans le rapport hors ligne. Généralisation du calendrier de phase existant, non d'une nouvelle pile de test : même banc FaustCollision, même boucle audio, même score NRT, mêmes seuils. Un contrôle actif à la fois, valeurs float32 entre les bornes originales et défaut, 1500 blocs, 48 kHz ; transport libre. Pas de nouvelle logique DSP ni de changement des bornes de production.
- Preuve : 24 SynthDefs régénérés, les 17 sources traduites et SynthDefs compilés sont identiques octet pour octet ; 187 comparaisons effectuées, 51 résultats antérieurs strictement identiques, 89/136 macros conformes, sept effets conformes aux onze scénarios, dix au-dessus d'un seuil, sept refus de traduction. Robot, Miroir, Ricochet nouvellement non conformes aux macros. Tous les rendus finis, aucune erreur d'exécution ; le code 1 du banc est attendu. Résultats bruts [JSON](sc-vst-acid-macro-20261227.json), reproduction et limites dans `experiments/qt-faust/portable/SC-VST-compatibility.md`. Aucune admission, aucun gain CPU ni essai VST3 hôte revendiqué.

### SC-VST Acid : interaction simultanée des macros

- Extension du banc de #282, sans dépôt concurrent ni changement du moteur, du modèle ou des maquettes. Références identiques : SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46` / `direct/MacroRanges.h`, FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e` / `tests/arch_render.cpp`. Le calendrier unique de 1500 blocs (48 kHz, 64) contient huit colonnes validées à sa construction ; un seul événement NRT par bloc et une seule boucle de rendu Faust. Trajectoires alternées, transport libre, seuils amont inchangés.
- Qualification locale Faust 2.79.3, sclang 3.13.0, g++ 14.2.0 : 17 comparaisons réalisées sur programmes strictement identiques à #282, 5 conformes, 12 hors seuil, 7 exclusions de traduction non retestées. Les 11 scores historiques de Morsure sont identiques. Toutes les sorties ont une énergie finie non nulle. Six premiers échecs d'instanciation (pile locale 8 Mio, ASan stack-overflow dans main pour Dub acide) résolus par application du protocole de pile 256 Mio déjà documenté, sans correction DSP ni retry dans les outils. [Preuves brutes](sc-vst-acid-macro-joint-20261227.json), reproduction et limites dans `experiments/qt-faust/portable/SC-VST-compatibility.md`. Trance Gate et Corde, déjà admis pour 11 scénarios, échouent à ce nouvel essai. Aucun nouveau DSP admis, aucune suppression silencieuse, aucune mesure CPU ou qualification VST3 revendiquée.

### Raccordement catalogue SC-VST Acid — atelier de design

- Sept effets parmi les 24 sources (les onze scénarios de #282 conformes) : 01 Morsure, 03 Trance Gate, 04 Repli, 05 Dub acide, 11 Squelch, 13 Corde, 18 Hangar. Une seule source de fabrication générée par l'adaptateur existant, catalogue natif `faust-dsp.json` et dictionnaire commun déjà utilisé par Low End. Le générateur hors ligne vérifie les empreintes des programmes et l'audit #282, conserve Low End et n'admet pas les dix hors seuil ni les sept non traduits. Propriétaire SC-VST, SHA et origine par entrée. Synchronisation SC-DSP #11 préserve les admissions SC-VST (pas de deuxième copie dans SC-DSP).
- Autorités : macro physique du preset SC-VST (huit réglages éditables par effet), transport de l'hôte `direct/Transport.h::Transport::write` au SHA SC-VST ci-dessus, catalogue généré et graphe Faust existant. Les trois slots de transport ne sont ni dans les paramètres de l'atelier ni dans Values ; leurs zones sont reliées une fois à la construction, les valeurs sont reçues du callback hôte. Aucun calcul de tempo, nouvel état audio ou plugin JUCE. La fabrication native réutilise les deux librairies FaustCollision au SHA existant et les options de qualification.
- Essais locaux : compilation Faust 2.79.3 et g++ des sept sources dans le graphe hôte, 48 kHz, blocs 64, 1500 blocs, tempo/position et deux changements indépendants. Les sept sondes produisent des signaux finis non nuls ; écart maximal 0 par rapport aux mêmes classes avec le mixage d'insert existant. Deux mesures moyennes 56,547 et 70,544 µs/bloc, max 397,668 et 2913,948 µs/bloc (machine partagée, pas de qualification temps réel). Refus mono et transport absent, tests existants Low End et graphe physique verts. Pas de VST3 chargé dans Renoise ni de qualification des macros simultanées ; dépend de la fusion de #282 et de la préservation SC-DSP #11. Reproduction dans `SC-VST-compatibility.md`.

- CI de la tête `2b66dcb56d00e79173ad3d6733f1a0121304d6b3` : checkout `0566361184a8b6818d4278daea9057c71a67d61d`, [Windows 52167782240, job portable 161315652474](https://github.com/timox/SCMixer/actions/runs/52167782240/job/161315652474) et [Linux 52167782239](https://github.com/timox/SCMixer/actions/runs/52167782239) verts ; Faust 2.95.5, sept étages, écart 0, énergies toutes non nulles, 74,757 µs/bloc moyen et 140,300 µs max sur runner partagé (pas de garantie temps réel). P2 revue : `read_text()` normalisait les CRLF des programmes qualifiés, tandis que le SHA portait sur les octets exacts. Correctif : lecture unique des octets, même digest pour preuve et descripteur, décodage UTF-8 sans conversion de fins de ligne. Test ciblé rouge avant (CRLF transformé en LF), vert après (octets et digest identiques, provenance originale canonique LF inchangée) ; 4/4 tests Direct et `sync_sc_vst.py --check` sur les rapports et programmes qualifiés réels, snapshot LF inchangé. Aucun seuil ni DSP modifié. Requalification nécessaire après correction et avancée de main #285.

### SC-VST Acid — raccordement de Pixels avec option par définition

- Base `bc1df07e1e759713450756ce5df3748beda2f7f7` ; lacune démontrée par [#298](https://github.com/timox/SCMixer/pull/298) et [#299](https://github.com/timox/SCMixer/pull/299) : division flottante remplacée par multiplication par réciproque, deux scénarios hors seuil ; libfaust officielle 2.95.5 avec `FAUST_OPT=FAUST_SIG_NO_NORM`, 12/12 sous les seuils historiques. Le programme et les bibliothèques d'origine sont inchangés. Le rapport de macros conserve les résultats par défaut et la preuve de cette compilation précise.
- Autorité unique : descripteur généré par `sync_sc_vst.py`, préparation native existante dans `portable_defs.py`, invocation et manifeste dans `compile_options.py`. Environnement explicite du seul appel concerné, option ambiante refusée ; aucune option globale, deuxième compilateur ou traitement de remplacement. L'identité de profil comprend les options effectives. Les profils de fabrication antérieurs ne sont pas déclarés requalifiés.
- Essais locaux : compilation réelle Morsure/Pixels/Morsure avec libfaust 2.95.5 (adaptateur C API local pour le nom du JSON), deux classes Morsure identiques octet pour octet ; sorties Pixels tempo et conjointes identiques à #299 sur 96 000 frames chacune. Graphe hôte actuel, neuf classes, 1 500 blocs 48 kHz/64, écart 0, neuf énergies non nulles ; moyenne 63,770 µs/bloc et maximum 2 914,322 µs sur runner partagé. Le snapshot candidat comporte neuf Acid, aucune admission supplémentaire. Corde reste à 11/12 et n'est pas modifiée. Six tests Direct/options et 25 tests catalogue/profil réussis, `sync --check` réel. Détails et limites dans `experiments/qt-faust/portable/SC-VST-compatibility.md`. CI avec CLI distribuée et fusion encore requises ; pas de gain CPU, VST3, Validator ou essai matériel revendiqué.

### VST-01a — Fréquence d'échantillonnage explicite de l'exécuteur commun (28 décembre 2026)

- Base `487dbe6365880235fd355f85a1297c0cdf061b29`. Le constructeur de `Graph.h` imposait 48000 à Faust, puis la fonction Lag imposait séparément 48000 à la constante de décroissance. Un hôte VST3 peut négocier une autre fréquence ; le défaut est dans le moteur commun, pas dans le protocole de sidechain.
- Contrat : fréquence fournie obligatoirement à la construction, positive, transmise à chaque `dsp::init` et à la durée du Lag en secondes. Pas de valeur implicite, de conversion de fréquence, de second moteur, de modification de Ramp/Sum ou de changement de seuil. Les pilotes standalone existants et la référence headless historique restent à 48 kHz ; la référence historique refuse une autre fréquence. Références : [Faust 2.95.5 dsp.h](https://github.com/grame-cncm/faust/blob/2.95.5/architecture/faust/dsp/dsp.h) (`init(int sample_rate)`), [SC 3.14.1 FilterUGens.cpp](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/FilterUGens.cpp) (`Lag_next`, coefficient fondé sur la fréquence réelle). Réutilisation du paramètre de fréquence prévu par le SDK à `setupProcessing` pour le futur raccordement, pas une réimplémentation du SDK.
- Preuve locale : même classe Faust générée de compresseur stéréo que la #288, même signal et partition 31/64 ; g++ 14.2, `-O2 -ffp-contract=off`, comparaison à `dsp::init(rate)` direct. Avant, écart maximal 0,0744900703 à 44,1 kHz et 0,336018175 à 96 kHz (échecs au seuil existant 1e-5). Après : 2,60770321e-8 dans les quatre conditions (mono 48, stéréo 44,1/48/96 kHz), silence/clé active/bus désactivé distincts. Test de graphe existant étendu : durée 10 ms à 96 kHz (960 échantillons), 0,000250006909 obtenu pour 0,00025 attendu ; transitions par découpage écart 0 ; rejet d'une fréquence nulle avant allocation. Compilation locale des interfaces headless actuelle et historique.
- Non-régression synthétique 48 kHz/64 : fixture de `bench_meter.py`, mêmes sorties et ancres de sonde sur 200 blocs (716800 octets bit à bit, SHA256 `f695ef2a1465ae423e70f4a46a61d59971d2f9e74d54187c3fe123346125d2c2`), compilation de chaque révision avec sa propre signature, AMD EPYC 9V74, g++ 14.2, `-O3 -ffp-contract=off`, CPU 0, 7 essais alternés d'un million de blocs par variante. Médianes 1,389982 → 1,399726 µs/bloc ; plages 1,293048–1,489557 → 1,320490–1,567825. Pas de gain CPU démontré ; mesure de graphe avec fixture, pas de calcul de sondes complet ni de pilote.
- Restent ouverts : constantes `ControlDur` du traducteur et comportement des sources Acid/transport hors 48 kHz, raccordement SDK (bus et fréquence négociés, automation, taille maximale du bloc et segmentation), Validator et DAw, essais matériels. Pas de plugin VST3 livré ni d'ELF standalone Linux qualifié, pas de profil Faust sélectionné. Compétences : `vst3-review`, `audio-dsp-review`, `audio-numerics-review`, `sc-mix-hub`.

### VST3 — Sidechain hôte et référentiel de conformité (27 décembre 2026)

[PR sidechain](https://github.com/timox/SCMixer/pulls?q=is%3Apr+head%3Acodex%2Fvst3-sidechain-20261227), base de travail vérifiée `d644e8754ad13045cec6d7a244a08185b08381a7`. Décision utilisateur : le standard VST3 gouverne le raccordement ; aucun traitement compensatoire si l'hôte ne peut fournir la commande externe. Tous les plugins fabriqués doivent respecter les exigences applicables du SDK officiel et passer son Validator, sans réimplémenter ses tests. Références : [Steinberg : bus et sidechain](https://steinbergmedia.github.io/vst3_dev_portal/pages/Technical%2BDocumentation/Change%2BHistory/3.0.0/Multiple%2BDynamic%2BIO.html), [buffers des bus inactifs](https://steinbergmedia.github.io/vst3_dev_portal/pages/FAQ/Processing.html), [Validator](https://steinbergmedia.github.io/vst3_dev_portal/pages/What%2Bis%2Bthe%2BVST%2B3%2BSDK/Validator.html). SDK de référence 3.8 (voir audit précédent) ; mécanismes existants SC-VST à la référence `bc1a4dfa30bc1822dfb346172d1579d138941b46` : `CMakeLists.txt`, `vst3/processor.cpp`, notamment `setBusArrangements`. Le processeur SC-VST n'est pas copié dans SCMixer.

- Source de vérité : le traitement `inputCompressor` existant, catalogue `HOST_SIDECHAIN`, paramétrage et insertion communs ; son SynthDef `engine/sc/source-defs.scd` (`mx_inputCompressor_{width}`, `SoundIn.ar(w)` en mode portable et `keyBus`) possède une seule entrée auxiliaire mono. Le modèle fixe la largeur principale (1 ou 2), la sélection du compresseur dérive un seul bus auxiliaire partagé (`graph.host.sidechain`) ; pas de seconde propriété de routage à maintenir. Maquette et export le montrent, sans source ou port physique fictif. Les réglages existants, y compris le contournement initial du compresseur, sont conservés.
- Matérialisation : le plan `graph_data.py` consomme ces bus, `Graph.h` utilise le buffer de commande existant et sélectionne l'entrée externe du même DSP. Arbre mono 2 entrées/1 sortie, stéréo 3 entrées/2 sorties. Lorsque l'adaptateur hôte signale un bus auxiliaire inactif par un pointeur nul dans son tableau complet de canaux logiques, la commande est silencieuse ; pas de retour à la détection interne, de polling, de cache, de nouvelle formule ou de moteur secondaire. L'adaptateur VST3 devra appliquer le contrat officiel `activateBus`, `numInputs` et arrangements ; la convention interne de pointeur n'est pas un contrat imposé à l'hôte.
- Preuve locale : traduction avec FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`, sclang 3.13.0, Faust 2.79.3, g++ avec -O2 -ffp-contract=off, 48 kHz, blocs alternés 31/64 échantillons, 1500 blocs par largeur. Comparaison au même DSP compilé directement (entrée externe explicite) : erreur absolue maximale 2,60770321e-8 pour les deux largeurs ; énergie (sommes carrées sur les 50 derniers blocs de chaque état) commande nulle/active/désactivée : 855 / 31,667 / 855 (mono) et 1235 / 45,7412 / 1235 (stéréo). Refus du graphe amputé du bus. Test dans la qualification existante `test_native_faust.py`, qui appelle `test_host_sidechain.cpp`. Trois tests API VST3 verts ; ESLint et Prettier verts. Ce sont des essais de signal synthétique, pas une mesure de gain CPU ni une preuve de conformité d'un plugin hôte.
- Limite : la fabrication réelle des modèles SCMixer sous VST3 n'est pas encore raccordée. Il reste à matérialiser les interfaces du SDK dans l'adaptateur commun, notamment fréquence/maximum de bloc négociés (le Graph actuel travaille à 48 kHz avec des sous-blocs de 64), activation effective des bus, état, automation et cycles de vie, exécuter le Validator sur chaque binaire et le tester en hôte. Aucun plugin SCMixer généré, profil matériel sélectionné, standalone Linux qualifié ni résultat de Validator revendiqué dans ce lot.
### Clôture des PR #283 à #286 — 27 décembre 2026

- #283 : HEAD `ec764facf7b44e63b68476c34c1895242861dda0`, checkout CI `d01ef5cf9290e6eacca1c31873717834c9b86654`, [Windows 52170183123, Qt job 161323298470](https://github.com/timox/SCMixer/actions/runs/52170183123/job/161323298470) et [Linux 52170183153](https://github.com/timox/SCMixer/actions/runs/52170183153), Qt 18/18. Revue sans constat. Merge `479d402527041d84c212d34736f49e96d4181b6f`, arbre strictement identique.
- #284 : HEAD `57859923f0fac8b1b51e9cfe0467860cf08809d6`, checkout CI `ad37b7481697061122e9ccac80c067ca0ea3c510`, [Windows 52171004508, portable 161326054795](https://github.com/timox/SCMixer/actions/runs/52171004508/job/161326054795) et [Linux 52171004374](https://github.com/timox/SCMixer/actions/runs/52171004374). Quatre tests Direct, sept DSP Faust 2.95.5 compilés et exécutés dans le graphe hôte, 1500 blocs 48 kHz/64, écart 0, énergies non nulles ; 84,377 µs/bloc moyen et 342,800 max sur runner partagé (pas de garantie temps réel). P2 CRLF résolu après preuve et revue sans constat. Merge `b606f3e4e71d43bb43738f8e4a6e4706393b0676`, arbre identique. Catalogue main : Morsure, Trance Gate, Repli, Dub acide, Squelch, Corde, Hangar, 56 macros. 17 non conformes exclus ; aucun VST3 chargé dans Renoise ni qualification des macros simultanées.
- #285 : HEAD `be2b0cd4958d7f17d21dede9c20077ec048bec3a`, checkout `95da77819d4d8bcfbe8e140fc7f3bfdb39c17048`, [Windows 52169349978](https://github.com/timox/SCMixer/actions/runs/52169349978), [Linux 52169349972](https://github.com/timox/SCMixer/actions/runs/52169349972), moteur 642 réussis, 5 ignorés, zéro échec. Revue sans constat, merge `99d6925378bd24e846184d56479cecc8ee098771`, arbre identique.
- #286 : HEAD `f3f41601dcb8f273e60f382fb927e2e7be8c71f8`, checkout `55e96f9938a9a9499486b7f3e2d15de2d09c6899`, [Windows 52172349217, portable 161330291103](https://github.com/timox/SCMixer/actions/runs/52172349217/job/161330291103) et [Linux 52172349235](https://github.com/timox/SCMixer/actions/runs/52172349235), 7 checks applicables verts, revue sans constat. Le binaire de référence a réellement été lancé avec `--test --verify-audio --benchmark-audio --avx2 --test-controllers --test-asio-capacity` et a réussi. Le mock impose pour chacun des trois cas 1 init, 1 lecture des capacités, 1 release : manque d'entrée ou de sortie → 0 lecture de taille, 0 réglage de fréquence, 0 createBuffers ; capacité annoncée >8 → 1 de chaque avec refus volontaire de createBuffers et aucune relance. Ces nombres sont les assertions du test réussi, pas une trace ASIO matérielle. Aucun gain mesuré. Merge `d644e8754ad13045cec6d7a244a08185b08381a7`, arbre strictement identique au checkout CI. SCMixer éditable garde son contrat.

### ARC-02b — proposition de plan canonique et blocage maquette

Base `d644e8754ad13045cec6d7a244a08185b08381a7`. Reproduction : une insertion après l'entrée, sans étage fixe facultatif : le live insère devant le mix, donc après le gain ; l'export plaçait le gain après le traitement inséré (`input, laneClip, inputGain, mix`). Le plan des nœuds fixes existant est la référence ; l'ordre de racine commun dérive de ce plan et des ancres présentes, sans second calcul du placement du gain dans l'export. Le plan live, le programme portable et les entrées de mesure consomment cet ordre ; le gain est placé avant le DSP dans ce cas. L'ordre des étages fixes mobiles (smoothing/inputCompressor), la somme d'entrée et les taps existants restent tels qu'exécutés en live. Aucun DSP, moteur, fallback ou état ajouté. Référence officielle : SuperCollider 3.14.1, [Order of execution](https://doc.sccode.org/Guides/Order-of-execution.html), le signal suit l'ordre d'exécution des nœuds ; `~mxLaneInstall` utilise l'ancre addBefore.

Preuve locale : rouge avant, vert après ; 99/99 tests ciblés plan, splitters, commandes, couloirs, spectres, API presets, modèle portable. Format et lint verts. Modèle portable fourni régénéré, mêmes identités, définitions, valeurs, routage ; seuls les ordres changent. La suite intégrale locale lancée avant les dernières corrections (copie partielle, SuperCollider 3.13, JACK indisponible) n'est pas une qualification ; les essais NRT/live et la CI Windows sur arbre complet restent requis. Aucun gain CPU mesuré.

**Blocage avant fusion :** les maquettes existantes présentent des références ordinales (`stacks.stepN`, `probes`, `probeModes`, éléments de mesure `at`), et `revisionOf(preset)` ne couvre pas l'ordre généré. L'essai sur les deux versions du modèle portable fourni conserve `stacks.s0=["step2"], probes.s0=[2], probeModes.s0={"2":"spectrum"}` après `migrateLayout` et `validatePortableLayout` dans les deux cas, mais le rang 2 désigne l'identifiant `step-395d87b9-f65c-48a1-be07-b42163ece4a6` avant et `step-354ff76a-8d09-4d75-809f-95ecc32687c2` après. Le contrôle actuel accepte donc silencieusement une autre cible. La révision de preset seule ne détecte pas ce déplacement. Décision requise : préserver et migrer les références ordinales existantes vers les identifiants stables, ou demander la reprise explicite des maquettes concernées sans effacer leur contenu. Aucun changement de contrat, migration automatique, ni invalidation globale des maquettes introduit dans cette proposition. Ne pas fusionner avant résolution de ce point et CI/revue sur la tête définitive.

**Décision utilisateur (27 décembre 2026) :** abandonner les anciennes maquettes plutôt que migrer leurs références. Conserver les modèles sonores ; les maquettes sont à refaire. Ne pas conserver d'interpréteur ordinal ni d'outil de migration. La révision modèle inclut le domaine de contrat `stable-maquette-v1` : le mécanisme de révision existant rend les maquettes et fabrications antérieures obsolètes, sans suppression des fichiers utilisateur. Le nouvel enregistrement remplace la maquette. Les anciens exports contenant des références ordinales sont refusés par le générateur.

**Correction dans [#287](https://github.com/timox/SCMixer/pull/287) :** l'étape et la somme gardent leurs identifiants du graphe (`op:<id>`), l'entrée est `entry:<id du couloir ou de la bande>`, la fin est `end`. L'ordre des panneaux (`step:<id>`, `probe:<point>`), les sondes, modes et éléments de mesure utilisent ces identités. Les indices d'opération et bus numériques ne sont résolus que pour le graphe courant ; ils restent des adresses d'exécution internes. Les clés des cases et colonnes visuelles restent des positions dans la topologie figée du modèle. La frontière API valide le modèle enregistré au chargement ; l'export réutilise ce modèle validé. Le générateur Python résout les points du JSON reçu, l'interface Qt commune à l'atelier et à la console les associe aux mêmes opérations. Une référence inexistante est une erreur, sans substitution ni chemin historique. Aucune modification audio supplémentaire, aucun gain CPU annoncé.

Preuves locales du complément : 72/72 tests ciblés plan, splitters, commandes, couloirs, spectres et frontière portable sur cet état ; 30/30 tests API presets, dont rejet des rangs et identités absentes, réouverture et export ; 27/27 tests Python de contrat et génération, dont permutation de deux opérations avec conservation de la cible d'une sonde ; 51/51 tests statiques desktop ; routes Qt à jour, ESLint, Prettier et clang-format 18 sur les fichiers concernés. L'icône utilisée par les tests Python est le blob exact `52d2f218568206d2451e743f358e56acc5878a49` du dépôt. Tests Qt modifiés pour utiliser le nouveau contrat, à exécuter en CI Windows. Le premier résultat CI ne qualifie pas ce complément ; exiger une nouvelle CI et revue sur l'arbre final. Aucun essai matériel ni nouveau profil Faust sélectionné.

**Premier passage CI du complément :** les runs [52182728270](https://github.com/timox/SCMixer/actions/runs/52182728270) et [52182728288](https://github.com/timox/SCMixer/actions/runs/52182728288) ont réellement checkouté le merge synthétique `2992b7b148b2fa30d9036dc683db3cbe4c8c2f37` (base `d644e8754ad13045cec6d7a244a08185b08381a7`, arbre `9628159aae71a80cafc7156a7e2344085366648c`). Moteur Windows et style verts, revue Codex sans constat. Les quatre jobs de compilation Qt, portable, Debian et Ubuntu échouent sur la même erreur C++ : une référence de tableau JSON est indexée par une clé texte au lieu d’un indice (MixerSurface.h 214/215/231). Correction du type de boucle en QJsonValue, sans modification de l’identité, du DSP ni des seuils. Rapprochement de main après #289/#290 ; les modifications de qualification Acid sont conservées. Nouvelle CI intégrale nécessaire avant fusion. Aucun gain CPU ni qualification matérielle revendiqué.

### #288 — correction de compilation après rapprochement de main

- Reprise #288 après #287 à #291, base `ec2f6112550a2e01f3bc9a65e0d5a477cda54f54` : contrat stable de maquette et qualification Acid/Meter conservés. [CI Windows 52179028343, job portable 161351925334](https://github.com/timox/SCMixer/actions/runs/52179028343/job/161351925334) : échec C++ de la condition constante `lanes[-1].width` pour un graphe sans bus hôte. Correction du prédicat à la compilation, sans branche de traitement supplémentaire à l’exécution. Le test existant `test_graph.py` reproduit exactement l’erreur avant et réussit après, transitions écart 0. Le test sidechain existant, avec les classes Faust générées pour cette PR, reste vert en mono et stéréo (écart 2,60770321e-8, énergie nulle/active/désactivée inchangée). 31/31 tests API presets réussis sur les fichiers rapprochés. Nouvelle CI intégrale requise ; pas de gain CPU mesuré, ni de qualification matériel/Validator.

### Clôture de #288 — 28 décembre 2026

- Tête `fab88e1ff0805fa268b32d474740bda12e6d4323` ; les logs de checkout du style, du filtrage, du moteur, de Qt, du portable et des deux constructions Linux ont réellement utilisé `12a2168372b3774cbbcb199080320c1df7bb5b18` (base `ec2f6112550a2e01f3bc9a65e0d5a477cda54f54`, arbre `c75a4f68e25d306d98011b56faef06f1c29b8214`). Les deux jobs d'installation Linux consomment les paquets de ces constructions. [CI Windows 52191632941](https://github.com/timox/SCMixer/actions/runs/52191632941) et [Linux 52191633068](https://github.com/timox/SCMixer/actions/runs/52191633068) : neuf checks verts. Moteur [645 réussis, zéro échec](https://github.com/timox/SCMixer/actions/runs/52191632941/job/161392624821), Qt [18/18](https://github.com/timox/SCMixer/actions/runs/52191632941/job/161392624788).
- [Job portable 161392790976](https://github.com/timox/SCMixer/actions/runs/52191632941/job/161392790976) : les transitions du graphe physique ont un écart maximal 0 selon le découpage ; le sidechain hôte 1+1→1 et 2+1→2 a un écart max de 2,60770321e-8 devant la classe Faust de référence. Énergie du signal avec commande silencieuse/active/désactivée : 855 / 31,667 / 855 (mono) et 1235 / 45,7412 / 1235 (stéréo). Modèle Windows de référence effectivement fabriqué, build 805, nom « 4x2 input from Mix - 2EQ - output Master and Cue ». Ces comparaisons portent sur des signaux synthétiques, pas sur un callback matériel ni sur la conformité d'un plugin.
- [Revue Codex](https://github.com/timox/SCMixer/pull/288#issuecomment-8133812385) sur la tête définitive sans constat ; aucun fil non résolu. Base avancée à `9d46de8cee26a1102edd8c9221570fef77c07252` : seul delta depuis la base CI, rapport Markdown `experiments/qt-faust/portable/SC-VST-compatibility.md`, blob `5bf27640468b7e2ddc54233b03746a80a9b76a16` (#292, diagnostic Pluck sans modification des sources, catalogue, dépendances ou seuils). L'arbre attendu, construit d'une part depuis l'arbre CI + ce seul blob, d'autre part depuis main + les 17 fichiers de la PR, est identique : `9f5bbfe597587617f1501dd1a82839907cf6aec2`. Merge `487dbe6365880235fd355f85a1297c0cdf061b29` confirmé sur main avec les deux parents attendus et exactement cet arbre ; comparaison directe au checkout CI : un seul fichier, le rapport Markdown #292. Aucune répétition des essais sans effet nouveau.
- Limites : le modèle et le graphe Faust savent représenter/traiter un bus auxiliaire déclaré, mais il reste à raccorder la fabrication et les interfaces hôte VST3 conformément au SDK, notamment fréquence, taille du bloc, activation du bus, automation et état. Pas de Validator exécuté sur un plugin SCMixer, aucun nouveau profil matériel choisi, aucun standalone Linux généré ni gain CPU revendiqué.

### Préversion intermédiaire 0.2.52

Lancement [52192476291](https://github.com/timox/SCMixer/actions/runs/52192476291) du workflow existant Windows et Linux à 01:06 Paris, sur main `9d46de8cee26a1102edd8c9221570fef77c07252`, avant la fusion de #288. Paramètres : version 0.2.52, plateforme Windows et Linux, brouillon et préversion activés. Fabrication en cours lors de la rédaction ; ne pas annoncer les binaires avant le succès et le contrôle des artefacts. But : essai réel de réactivité, stabilité, des DSP et de l'atelier ; les anciennes maquettes restent à refaire. Les paquets Linux de l'application SCMixer ne constituent pas une fabrication de standalone Linux par l'atelier. Aucune publication automatique.

### DSP-01 — continuité de la sommation parallèle (28 décembre 2026)

- Base `487dbe6365880235fd355f85a1297c0cdf061b29` après fusion de #288 ; seul le sommateur commun du graphe est modifié, aucun nouveau DSP ni mécanisme de mélange réservé à un plugin. Autorité : `engine/sc/lane-splitters.scd`, `mx_laneSum_{width}` (deux produits audio/contrôle, puis somme). SuperCollider [Version-3.13.0, BinaryOpUGens.cpp, mul_ak](https://github.com/supercollider/supercollider/blob/Version-3.13.0/server/plugins/BinaryOpUGens.cpp#L1746-L1764) (blob `df3fee02b6d0bbe723242dccdc679aa7fc7efaa9`) utilise le gain précédent au premier échantillon, puis la pente ; ne pas recopier ce code : réutiliser `Ramp` de `Graph.h` avec sa progression existante, lecture au début du pas pour Sum et à la fin du pas pour Select/sends/wet inchangés. Chaque gain possède son état de transition propre (deux gains indépendants). Lectures des valeurs une fois par sous-bloc, progression une seule fois indépendamment des canaux ; pas d’allocation, verrou, attente ni I/O audio. Chemin fixe conservé sans interpolation. Aucun changement de bornes, valeur initiale, identité, graphe, ni durée historique (64 échantillons à 48 kHz). Le choix de fréquence hôte reste un chantier distinct.
- Référence mesurée : SynthDef de somme réel sous SC 3.13.0, NRT, 48 kHz, blocs 64, deux constantes 0,7 et 0,296859515, événements dry→wet à l'échantillon 256 et wet→dry à 512. Sur les 960 échantillons actifs (les 64 derniers du fichier NRT sont silencieux après libération du nœud), écart absolu max contre le graphe Faust avant correction 0,403140485, après 0 ; saut max lors de la transition 0,403140485 → 0,00629910827. Le pilote de graphe utilise le générateur courant, Tap existant par paire et Sum (entrée 4 voies, sortie 2) ; découpages différents aux mêmes indices d'événement : erreur 0.
- Le test de graphe déjà en CI (`test_graph.py` / `test_graph.cpp`) étend le scénario de transitions existant aux deux gains de Sum, phase de début/fin et retarget indépendant à mi-rampe ; mêmes seuils. Test rouge sur l'ancienne implémentation (5 assertions), vert sur la correction ; partition maximale 0. Pilote complémentaire avec **vraie classe Faust Compander** déjà issue de la bibliothèque (Faust 2.79.3, SC 3.13.0, g++ 14.2 -O3 -ffp-contract=off, 48 kHz) : 1500 blocs de 64, référence de mélange avec rampe, écart 0 sur sortie et trois points dry/wet/somme, ratio d'énergie wet/dry 0,20906512 ; 128000 échantillons stéréo multisinus, 64 vs 17+1+29+17, écarts sortie et sondes 0. La qualification porte sur le graphe Faust. Le contrat HostContent limite encore la cible VST3 aux étapes en série.
- Coût local indicatif : g++ 14.2 -O3 -ffp-contract=off, AMD EPYC 9V74, processus épinglé au CPU logique 2, scénario synthétique complet 4→2, deux passages alternés par version, 5 essais de 500000 blocs de 64 par état. Médianes des passages avant/après à gains fixes 414/395 ns et 355/401 ns par bloc ; changements à chaque bloc 357/552 ns et 372/568 ns. Variabilité à gains fixes ; surcoût observé pendant la transition environ 0,2 µs/bloc. Ne pas déduire un gain CPU ou l'absence de xrun ; mesures non matérielles, aucune sélection de profil ni revendication de qualification de plugin. État de transition additionnel préalloué (une rampe par second gain, indexée par opération comme l'existant). CI et revue du SHA final requises.
- Suite : autoriser le branchement existant copy/compresseur/sum et les faders/sondes stables dans le modèle hôte, sous contrat de validation unique. Ni nouveau compresseur ni seconde pile audio. Le Validator Steinberg et les essais d'hôte restent des étapes séparées.

- Fusion #295 au commit `7c817fb751e5ba775618988bd92c764a1222ebe2` après qualification du merge synthétique `2ee719b14be0a84d1ae3add45074d32f2419ce59`. Arbres identiques, sept checks applicables, Windows autonome et Debian/Ubuntu, écart des transitions suivant le découpage 0. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52197049626) · [CI Linux](https://github.com/timox/SCMixer/actions/runs/52197049621)

### DSP-01 — branches parallèles dans le modèle à bus hôte

- Dans la création du modèle à bus hôte, Ajouter en parallèle entoure un traitement admis avec le répartiteur copy et son sommateur existants. La branche Sec reçoit le signal entier et la branche Traité reçoit le même signal avec le DSP sélectionné. Les réglages de niveau restent les deux contrôles band.level du sommateur. Le modèle hérite des gains existants du répartiteur et de ses identifiants de branche. La largeur reste celle du bus hôte mono ou stéréo.
- Le constructeur de couloirs addLaneStep matérialise les branches. Le contrat des couloirs valide leur propriété, la paire copie/somme et l’unicité des identifiants. Le contrat HostContent vérifie encore l’admission de chaque DSP et ses éventuels paramètres à la bonne largeur. La maquette et l’export consomment le même graphe.
- Le test de création et d’export parcourt l’API, vérifie les deux bus, le compresseur unique sur la branche traitée, deux gains de somme et deux points de mesure. Suite locale des presets 32/32, gardes statiques desktop 52/52, ESLint et Prettier ciblés. Le parcours QML utilise le test de création existant étendu à l’action parallèle, à vérifier en CI.
- Qualification locale du graphe réellement généré après création du modèle, base 7c817fb, sclang 3.13.0, FaustCollision épinglé, libfaust officielle 2.95.5 et g++ 14.2 -O2 -ffp-contract=off. Pour chaque largeur, 1 500 blocs de 64 à 48 kHz, un Compander SC-DSP traduit par le chemin habituel, deux taps et un Sum. Écart de sortie et des trois sondes nul contre le pilote de la #295, ratio d’énergie traité/sec 0,179848098 en mono et 0,209065120 en stéréo. Saut maximal lors du passage sec vers traité 0,00629910827 pour les deux. Ces essais couvrent le graphe Faust hors ligne. Les tests de plugin et de l’hôte restent à qualifier.

### Égaliseur paramétrique inséré — bibliothèque et atelier

Le couloir utilise l’éditeur Qt de Master/Cue pour l’égaliseur paramétrique natif inséré. Le tracé de l’étape utilise le calcul `eqResponse` existant, avec la fréquence courante du moteur et les réglages confirmés de cette instance. Le clic droit dans la courbe pose un point avec la forme choisie en une modification. La prévisualisation portable et l’éditeur détaillé partagent le tracé configurable (plage des axes, résolution et réponse du filtre). La chaîne Master/Cue garde son contrat.

L’atelier à bus hôte reprend `mx_output_eq`, ses deux canaux et le traducteur existant. Deux instances gardent leurs propres contrôles. Banc local Faust 2.95.5 avec classe générée commune et `Graph` réel à 48 kHz, 1 500 blocs stéréo de 64 échantillons, modification du passe-haut puis du plateau aigu sur les deux instances. Écart maximal contre les deux classes Faust en série : 0. Énergies 1479,30217, 321,658589 et 2490,43111. Essais de l’API, des couloirs et des réponses : 83/83. Gardes statiques desktop : 52/52. Qualification Qt par CI à vérifier. Aucun coût audio mesuré ni essai sur un hôte VST3.

### UI-01 — Sélecteur de tranches dans un onglet de maquette

- Besoin : afficher à tour de rôle les branches ou tranches d'un ensemble, tout en laissant visibles les traitements communs après la somme. Un sélecteur configurable par onglet pour ce premier essai. Les blocs choisis occupent ensemble la case du premier membre ; les autres blocs conservent leurs emplacements. La sélection courante ne fait pas partie de la maquette enregistrée.
- La propriété `layout.interface.pages[page].selector` désigne des blocs de présentation existants. L'atelier et l'interface portable partagent le même widget Qt : QTabBar et QStackedWidget réorganisent les colonnes existantes, sans créer de seconde série de contrôles, changer les liaisons, commander le DSP ou modifier le graphe. Les identifiants doivent être distincts et appartenir à l'onglet. La configuration peut être annulée ou retirée.
- Base de développement `c72b01013922d7064a0406aa9052e34bf2fa0900` : 32/32 tests API presets (dont l'export du modèle avec compression parallèle : graphe strictement égal avant/après, double référence refusée), 22/22 tests Python d'import portable, 52/52 gardes statiques desktop. La suite Qt contient le parcours du sélecteur : création par le dialogue, réduction de deux colonnes à une case, conservation des contrôles et de la colonne commune, navigation souris/clavier sans commande ni modification du document, annulation. Ce parcours natif reste à exécuter en CI Windows : le SDK Qt est absent de l'environnement local.
- Aucun gain CPU/latence revendiqué : le gain attendu concerne l'espace de présentation. Aucun profil Faust ni nouvelle cible de fabrication n'est qualifié par cette modification. Le versionnement des maquettes et le remplacement des sessions restent hors périmètre.

- Reprise après #302 et #303 : rapprochement sur `7134bc8248797c8b8cb77207ffd52ab06bc87e88`, conservation de l'éditeur EQ et des liaisons de gains de branches. Le fil de revue P2 signale qu'une famille ou un réglage présent seulement dans une vue masquée ne révèle pas cette vue. La sélection appelle le sélecteur existant sur la colonne qui contient réellement le contrôle ; une représentation déjà visible reste prioritaire. Le test Qt existant du sélecteur vérifie désormais la sélection d'une famille et d'un réglage masqués, sans modification de maquette ni commande audio. Après rapprochement : 33/33 tests API presets, 22/22 tests Python, 52/52 gardes statiques desktop ; ESLint, Prettier et clang-format 18 verts. La qualification Qt native de cet état reste requise.
- Clôture [#303](https://github.com/timox/SCMixer/pull/303) : HEAD `26db2596257e59a6147673c34c2e4930ea1793ca`, merge synthétique testé `46d60cef4fafccd4eb0a81c142e5dc3b22eade56`, fusion `7134bc8248797c8b8cb77207ffd52ab06bc87e88`, arbres identiques. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52205120668) et [CI Linux](https://github.com/timox/SCMixer/actions/runs/52205120663) : neuf checks verts, moteur 647 réussis, 5 ignorés, zéro échec ; Qt 18/18 ; portable transitions écart 0. Le contrôle lié cible le niveau déjà existant de la branche par identifiant stable, sans valeur audio supplémentaire. Revue sans constat. Aucun plugin VST3 livré.

### DSP-05 — mesures de largeur réelle du bus (standalone)

- #307 fusionnée `9572459b09c088061d2443328787265fae9742ef`, HEAD `c34b53afa04e31b9d8dfd894061fe5f544c4717d`, base #306, merge testé `e16a14a4024d934a133058b5b0b6d68e45861065` ; comparaison finale vide dans les deux sens et ancêtre commun HEAD. CI 52218990766 / 52218991301, neuf checks applicables (moteur 647 réussis, 5 ignorés, zéro échec ; Qt ignoré par filtre). Le job portable 161480368094 compile neuf DSP Acid et confirme sur 1500 blocs 48 kHz/64 un écart du graphe de zéro, neuf énergies non nulles, transitions 0. Temps indicatifs 113,493 µs/bloc moyen et 201,600 maximum, runner partagé. Codex propre, aucun fil. Preuve commentaire 8138432768. Pixels est dans le catalogue avec son option de compilation seule ; aucun VST3/hôte ou gain CPU qualifié.
- Cause DSP-05 : capture portable précédemment limitée à deux canaux. Dans un graphe source → bus quatre voies → sortie, seules les voies 3/4 portent +0,625/−0,25 ; la sortie physique reçoit exactement ces valeurs mais les deux premiers canaux de la mesure de bus et du point d'entrée valent zéro. Le contrat existant `engine/sc/lane-spectrum.scd` définit le mid = somme / largeur, la crête globale, l'énergie moyenne, l'offset maximal, les niveaux AC par canal stéréo et les RMS par canal au-delà de deux voies. Corrélation uniquement en stéréo ; true peak et puissance K indisponibles pour plus de deux voies, sans affectation des haut-parleurs. Le portable conserve la mesure stéréo après le Mix d'une source ; les points d'entrée et les bus mesurent la largeur de l'opération réelle. Le mono n'est plus dupliqué pour calculer l'énergie. Pas de nouveau type de sonde, pas de calcul du DSP filtrant en parallèle, pas de repli implicite.
- L'exécuteur, les trames et la classe de mesure existants utilisent la même largeur dérivée du graphe. Les buffers sont alloués à la construction, aucune allocation supplémentaire dans le callback. La trame utilise une seule série de niveaux de 1 à 16 voies (limite existante du modèle) ; les formes de Meter existantes la lisent directement, et Scope affiche le RMS global et la largeur hors stéréo. Les mesures globales conservent leur sémantique et l'indisponibilité explicite dBTP. Le changement de disposition binaire de Data implique le seul symbole interne `createAudioFramesV3`, chargeur strict, sans compatibilité descendante ni repli. Aucun changement de cadence ni du mécanisme de notification.
- Preuve locale sur les blobs de code de main vérifiés, g++ 14.2, 48k64 : fixture de routage existante étendue (largeur quatre seulement dans le test, fixture benchmark inchangée), mesures et sorties intactes, transitions identiques sous partitions (écart 0) et Lag 96 kHz intact. Graphe du cas précédent et véritable `Audio.cpp` avec en-tête issu du générateur commun (graphe sans définition DSP) : 600 blocs, quatre partitions 17/1/29/17, écart de sortie exactement zéro ; point d'entrée et bus donnent niveaux 0/0/0,625/0,25, crête 0,625, RMS 0,336572800446, offset 0,625, corrélation −2, puissance et dBTP −1. Publication toutes les 50 fenêtres complètes. Ce test ne qualifie pas les périphériques ni un plugin VST3.
- Banc existant de sonde stéréo, 6×6000 blocs, mêmes signaux et publications x50/x75, O3/AVX2/FMA, anciens champs et historique Loudness strictement bit-identiques (nouvelle trame plus large, pas d'identité du nouveau fichier brut revendiquée). Mémoire par sonde stéréo sans historique long 17392 → 17872 octets (inclut allocation du ring ; +480 octets), 35400 → 35880 avec historique long. Trois essais alternés 6 sondes, moyennes µs/bloc respectives avant 42,239826/41,148381/43,533762, après 36,944743/42,638157/58,878469 : variabilité runner, aucun gain CPU établi. Le coût augmente avec la largeur réelle et reste à mesurer sur les modèles concernés ; aucun engagement RT. La CI Qt native est indispensable pour la présentation, pas exécutée localement.

- #308 première CI : Qt Windows et Linux verts, portable 161486243525 sur merge `dd24fbffd7b99329a956476e1ee77038d70b2dfe` échoué à la compilation de la fixture étendue : `Probe.h` dépendait de la macro non standard `M_PI`, absente sous C++17 MinGW avec ces en-têtes. Reproduction locale sur le même `test_graph.py` en préincluant cmath puis en supprimant la macro : même erreur, corrigée par une constante C++17 de même représentation double (`0x1.921fb54442d18p+1`). La fixture passe avec macro absente, transitions 0 et Lag 96 kHz après 10 ms 0,000250006909. Aucune modification du calcul de mesure ni des assertions ; nouvelle qualification CI obligatoire sur la correction.
- Clôture [#308](https://github.com/timox/SCMixer/pull/308) : HEAD `974d8a28b96233c42bdfbe239c55475bdf095e7c`, base #307, merge testé `2037c7e1fe1052628356ffcb305a9e016e8026fe`, fusion `436910b2980e46e732224fc2b4057f8067860463`, comparaisons dans les deux sens vides, ancêtre commun HEAD. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52226368902) et [CI Linux](https://github.com/timox/SCMixer/actions/runs/52226368901) : neuf checks applicables, moteur SC ignoré par filtre, Qt 18/18 dont MixerPreview, lecteur Faust/Linux/smoke verts. Portable 161505397110 : test_graph transitions 0, Lag 96k 0,000250006909, Acid graphe écart 0, manifeste ZIP sur SHA synthétique vérifié. Revue propre, aucun fil, preuve 8139652285. Pas de qualification matérielle ni gain CPU établi.

### Modulation Faust — preuve du mécanisme officiel

Voir [la qualification des primitives et de la composition](../../experiments/qt-faust/portable/SC-VST-compatibility.md#modulation-native-du-compilateur-faust--qualification-des-primitives-28122026). Faust 2.95.5 fournit la composition native par chemin de contrôle ; essais sur Low End à 44,1/48/96 kHz et Morsure/Pixels à 48k64, sans modification de leurs sources ni du moteur. Contrôles JSON identiques sous nom original, partitions 0, un aux commun pour plusieurs contrôles via route, preuve de neutralité à zéro avec une modulation additive. Le compilateur accepte un chemin absent sans effet : le descripteur canonique doit déterminer les cibles au moment de la fabrication. Aucun raccordement de cette nouvelle composition au graphe ou à l'atelier dans ce diagnostic. Arbitrage sur la sémantique du réglage de profondeur avant contrat d'édition ; pas de VST3/hôte ou de qualification matérielle.

- Clôture [#309](https://github.com/timox/SCMixer/pull/309) : HEAD `9a339eb75c570cde7fcc7a01e25994dabe2743af`, base #308, synthétique CI `77dd075743c81052181345e30c85a2a4b674b1ab`, fusion `80840a64e2323f5757940a3551039db4a86922a6`, arbre `0968898a0fbf7ebb60fe9cb8dd2691d5d0e1b67c` ; deux comparaisons finales vides. CI [Windows](https://github.com/timox/SCMixer/actions/runs/52228007608)/[Linux](https://github.com/timox/SCMixer/actions/runs/52228007588) huit verts (Qt/SC ignorés par filtre documentaire), portable transitions 0/Acid écart 0, manifeste ZIP exact, Codex propre, aucun fil. Le raccordement modulé reste soumis à l'arbitrage de sémantique décrit ci-dessus.

### Modulation native — première configuration LFO dans le contrat de fabrication

- Décision utilisateur du 28 décembre : valeur de base inchangée, modulation additive de profondeur signée en unité du paramètre, résultat borné au domaine canonique, zéro neutre. LFO bipolaire / enveloppe unipolaire ; absence de liaison auxiliaire = pas de sidechain et aucun repli sur le signal principal.
- Première étape (API du modèle hôte, pas de modification du SDK) : `effects[].modulation` choisit les cibles natives, leur source `lfo`, leur fréquence en Hz à la conception et leur profondeur initiale. La plage du contrôle de profondeur est ± l'étendue du paramètre et le pas dérive de celui du descripteur. Un contrôle par cible, exclus transport et noms absents, refus des doublons et des valeurs hors domaine. La profondeur est un réglage de la maquette existante, via les mêmes Values et commandes ; aucune deuxième valeur de base. Le sélecteur graphique pour la création de la modulation et la modulation par enveloppe/entrée auxiliaire restent à raccorder. Pas de modification dynamique de fréquence dans ce lot.
- Faust compose les sources originales verbatim dans `environment { ... }.process` et utilise son modificateur natif, seul `os.osc` et les bornes du descripteur. L'adresse absolue JSON seule ne sélectionne pas la zone (échec silencieux reproduit) : le descripteur plat vérifié permet le sélecteur de feuille, les adresses et tous les contrôles originaux sont vérifiés par le compilateur. Définition identifiée par cibles et fréquences dans l'ordre canonique ; profondeur propre à l'instance, jamais dans l'identité de définition. Aucun changement de programme de catalogue, profil, option de Pixels, fichier de bibliothèque, graphe C++, port hôte, traitement autonome ni moteur.
- Qualification locale sur base #315 : 34 API présélections/maquettes/export, 52 gardes desktop, format/lint passés. La suite intégrale locale n'est pas qualifiée (sclang absent du PATH, essais NRT en échec). Extension du banc natif existant : compilation réelle Faust 2.95.5 des trois définitions modulées (deux instances Low End, Morsure, Pixels) et des sources originales de référence, options Faust identiques dont FAUST_SIG_NO_NORM seulement pour Pixels. 1500 blocs de 64 à chacune des fréquences 44,1, 48, 96 kHz, profondeurs positives/négatives et zéro, deux paramètres Low End, transport sur les Acid, comparaison au signal des classes originales avec les valeurs de modulation issues du même oscillateur Faust et bornées à chaque sample. Écart max et partition 17/1/29/17 : 0 aux trois fréquences ; énergies 24163,8138 / 25199,3294 / 32400,3228. Moyenne indicative 35,225 / 31,258 / 36,148 µs/bloc. Ce test n'est pas une qualification SC multirate de ces Acid.
- Contrôle local distinct de compilation : une définition par DSP du catalogue courant avec ses huit cibles simultanées, fréquences 2–9 Hz et profondeur nulle ; 10/10 compilées, 80 nouvelles zones vérifiées, adresses/domaines des 8/11 contrôles originaux conservés. Aucun résultat de rendu exhaustif pour chaque paramètre ou nouvelle admission. Coût indicatif sur le graphe identique Low End ×2, Morsure, Pixels, g++ 14.2 -O3, 48k64, 50000 blocs, CPU logique 0, trois mesures par état : origine 52,546/61,364/45,848 µs/bloc ; modulations présentes à profondeur zéro 60,740/56,046/55,363 ; actives 53,346/49,471/50,551. Énergie du prélèvement du banc 1423,03648 avant/à zéro, 1909,77145 active ; variabilité du runner partagé, pas de gain CPU établi ni garantie temps réel. Aucun binaire VST3/hôte ou essai matériel.

### VST-01a — frontière de qualification des neuf programmes Acid

Le passage de la fréquence réelle au graphe (#297) ne corrige pas un littéral `ControlDur` à 48 kHz produit par le traducteur épinglé. [Qualification Direct à 44,1 et 96 kHz](../../experiments/qt-faust/portable/SC-VST-compatibility.md#acid-à-441-et-96-khz--qualification-de-lhorloge-interne-28122026), [scores et empreintes](sc-vst-acid-rate-20261228.json) : neuf sources du catalogue, trois scénarios par fréquence, 54 rendus SC/Faust finis non nuls, 18/54 conformes (phase imposée seule). Contre-épreuve locale par la règle existante du traducteur `ControlDur` → `float(sc.blocksize / ma.SR)` : 52/54 conformes, deux échecs Corde conjoints résiduels ; 18/18 sorties à phase imposée et 18/18 comparaisons d'identité original/candidat à 48 kHz bit-identiques. Options et seuils inchangés. Le banc unique peut désormais choisir sa fréquence et ses scénarios, sans deuxième renderer. Aucune modification du catalogue ni du moteur ; correction et campagne amont du traducteur (autorisation externe requise) avant intégration. Les trois scénarios candidats ne constituent pas une qualification complète aux autres fréquences ou sous un hôte ; aucun VST3 livré, aucun gain CPU mesuré.

- Clôture [#310](https://github.com/timox/SCMixer/pull/310) : HEAD `a65194dacd849e976c36a42b2669fb0c3d7326bb`, base #309, merge synthétique testé `497acfda644a6bf0188e3e366fd2b882901342be`, fusion `9786bbde83b0df935767d6994d1704a5c3a64d2e`, arbre `6d03d39dd058359e7036901f56e659c68ab4b9ee` identique. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52235204582) et [CI Linux](https://github.com/timox/SCMixer/actions/runs/52235204566) : huit checks applicables, Qt et moteur SC ignorés par filtre, portable Direct quatre tests réussis, transitions 0, graphe Acid écart 0, manifeste ZIP sur SHA synthétique exact. Codex propre, aucun fil. Le rapport multirate constate toujours la non-conformité des sources distribuées ; la contre-épreuve n'est pas intégrée au catalogue.

### Atelier — diagnostic du signal dans le vumètre existant

- Le panneau Mesures présente déjà le RMS sur 400 ms, la composante continue, la corrélation stéréo et le drapeau de signal invalide. La trame portable `StereoProbe::Frame` les contient aussi, mais le Meter de l'atelier (cinq formes) ne les affiche pas. La forme facultative « Signal » les lit au même point de mesure, en réutilisant le tableau chiffré de la forme Crêtes. La forme par défaut et les cinq autres formes restent inchangées. Décimale au point, rôles du thème existant, tiret jusqu'à réception d'une trame et lorsque la mesure n'est pas disponible, notamment hors stéréo pour la corrélation. RMS nul = −∞, composante continue en pourcentage, état invalide depuis la dernière lecture (pas un historique de défauts). Le compteur des lectures atteignant 0 dBFS reste celui du Meter.
- Design system, consigne Éditeur de maquette et règles des onglets consultés sur main `9786bbde` ; thème généré et style SCMixer présents, variante au sein du composant existant, pas de refonte. Pas de nouveau widget de mesure, de calcul audio, de graphe, de cadence, de liaison ni de seuil. Le contrat moteur, OpenAPI et l'import Python reconnaissent le même choix. Test API existant étendu à trois formes au même point : refus 400 sur le contrat précédent, 33/33 après correction ; 22/22 tests Python, nombre de points inchangé, 52/52 gardes desktop, lint et format. Le parcours du test Qt existant vérifie la sélection dans l'atelier, les lectures et la remise à zéro, et le rendu des six formes en petites et grandes cellules. Qt 6.12 absent localement : preuve native requise en CI. Aucun test matériel, aucune économie CPU ni fabrication VST3 revendiquée.

- Clôture [#311](https://github.com/timox/SCMixer/pull/311) : HEAD `f6e0a28ced1ef385ee90acb63d1f079d8574210d`, base #310, merge synthétique `b12aab76630612d22f1793da30a82d858ca8495d`, fusion `968227182922f646e02202bad5b255c4fc3af8d3`, arbre `a8bb34805cddbd8c390c751d5f7f7907c92059ce` identique. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52242881691)/[Linux](https://github.com/timox/SCMixer/actions/runs/52242881690) dix verts ; moteur 647 réussis, cinq ignorés, zéro échec ; Qt 18/18 dont MixerPreview, portable transitions 0/Acid écart 0, manifeste ZIP exact. Codex propre, aucun fil, preuve 8142265519.

### Atelier — données de présentation effectivement lues par Scope

- Constat sur main `96822718` : le mode du composant Scope est fixé à sa construction. Le spectre instantané ne lit que les 31 bandes dans paintEvent ; le spectrographe ne lit que l'image défilante et l'indicateur de première réception. Avant correction, les deux alimentaient systématiquement les deux représentations et initialisaient/effaçaient l'image.
- Dans le composant commun, seule la représentation affichée est désormais alimentée. Le spectre instantané ne réserve plus les 200 × 31 pixels RGB32 (24 800 octets de données d'image), ne déplace plus 31 × 199 × 4 = 24 676 octets par trame reçue et ne calcule plus les 31 couleurs/logarithmes de l'image invisible. Le spectrographe ne copie plus les 31 doubles destinés aux barres (248 octets par trame). Comptage exact sur les instructions supprimées, pas une mesure de temps CPU, de trafic mémoire matériel ou de débit audio. Le même flux et les mêmes mesures `StereoProbe::Frame`, la cadence, les niveaux et le compteur de clips restent inchangés. Aucun DSP, cache ni autre sonde.
- Design system, consigne Éditeur de maquette et règles des onglets consultés sur main ; aucune refonte, les deux formes et leurs rôles existants sont conservés. Un cas distinct de rendu dans MixerPreview vérifie successivement les bandes courantes du spectre, le décalage d'une colonne du spectrographe et leur remise à zéro sur deux trames. 48 gardes statiques desktop et formatage clang-format 18 du test réussis localement. Qt 6.12 et ses en-têtes sont absents localement ; la qualification native est requise en CI. Aucun gain CPU ni qualification matérielle revendiqués.

- Clôture [#312](https://github.com/timox/SCMixer/pull/312) : HEAD `71c9d2cc30c053d13e7592c961bb12dfd6f69427`, base #311, merge synthétique testé `899586c0695117b04888e06ecf357547cb6b8041`, fusion `285f96c9ac07e9a25f32c7f04a84f4b848670144`, arbre `fcbc63569e511396228e2811ec731a4e4f40b0e7` identique. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52250707244)/[Linux](https://github.com/timox/SCMixer/actions/runs/52250707215) neuf checks applicables (moteur SC ignoré par filtre), Qt 18/18 dont MixerPreview, portable transitions 0/Acid écart 0, quatre tests Direct et manifeste ZIP exact. Codex propre, aucun fil, preuve 8143640485. Aucun gain CPU mesuré.

### Acid — délai cubique à contrôle mobile

- Cause localisée dans la fonction `delayc` du traducteur épinglé : l'interpolation du délai contrôlé utilise une rampe calculée depuis des cibles de bloc, là où SuperCollider 3.14.1 `DelayX_perform` accumule en flottant l'état du délai. Références amont et [protocole](../../experiments/qt-faust/portable/SC-VST-compatibility.md#delayc--fidélité-du-délai-interpolé-à-contrôle-mobile-28122026), [preuves et SHA](sc-vst-acid-delayc-20261228.json). Contre-épreuve locale ciblée uniquement sur ce chemin de la bibliothèque commune, aucune édition du dépôt externe, aucune modification du moteur, du catalogue, des autres primitives de délai, des programmes Acid ou des seuils.
- Faust officiel 2.95.5, 48k64, mêmes 60 références historiques corrigées : 20/60 → 58/60 conformes, aucun verdict dégradé ; cinq conjoints conformes. Rafale, Frein et Puzzle 12/12, Miroir et Ricochet 11/12. Miroir avec en plus l'option officielle de Pixels seule pour son diagnostic : 12/12, pire 5,411014e-6 ; Ricochet reste hors seuil sur le pas. Cas amont existant DelayC : 15/15 rendus statiques bit-identiques avant/après ; une épreuve mobile de la durée : 0,001691629 → 1,027468e-7 dans la voie concernée, deux autres voies bit-identiques. Pas de nouvelle admission, neuf Acid présents inchangés. Autorisation et qualification amont nécessaires avant épinglage/régénération ; aucun VST3, hôte, matériel ou multirate qualifié.
- Coût isolé Rafale, même banc Faust officiel adapté 48k64 : médianes de débit 15,67745 → 15,75180 Mframes/s à contrôles fixes et 15,75330 → 15,66790 à contrôles aléatoires, g++ 14.2 -O3, EPYC 9V74 logique 2, 6 relevés par version/mode. La demande de priorité RT a échoué ; mesures partagées, aucun gain global ni garantie RT.

- Clôture [#313](https://github.com/timox/SCMixer/pull/313) : HEAD `030e67681f4736497834727b41c2816c841fae29`, base #312, merge synthétique testé `b5e2efe44e9bf4eabe01002055827e80da7433c0`, fusion `e81a04a1ab170a8c91282b54ce287e101922be76`, arbre `3fe0d6769e118eeb5b4452ba7c4364745a5b8bc1` identique. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52260702957)/[Linux](https://github.com/timox/SCMixer/actions/runs/52260703002) huit checks applicables (Qt/SC ignorés par filtre documentaire), portable transitions 0, Direct quatre tests, manifeste ZIP exact. Codex propre, aucun fil, preuve 8145184107.

### Acid — Lag.kr, déclenchements et coût numérique

- Cause localisée par la vraie primitive SC `Lag_next_1` à état double, par opposition à l'état flottant de `lag_kr` dans le traducteur épinglé. [Protocole](../../experiments/qt-faust/portable/SC-VST-compatibility.md#lagkr--précision-détat-et-déclenchement-de-robot-28122026), [preuves et SHA](sc-vst-acid-lag-20261228.json). Sur le calendrier Grain de Robot : 66/1499 cibles différentes (max 0,001953125) → 0, 10/96000 frames de déclenchement différentes → 0 ; Impulse directement contrôlé par les valeurs SC de Lag confirme 0 différence. Le K2A complet n'est pas bit-identique. Le candidat local réutilise les primitives double-single du traducteur uniquement pour l'état de Lag ; coefficient encore flottant, aucune prétention de fidélité double générale.
- 17 programmes × 12 scénarios, mêmes références et seuils historiques 48k64, Faust officiel 2.95.5, 137/204 → 139/204 conformes sans verdict dégradé. Robot 10/12 → 12/12 (Grain 0,00623548136 → 9,33850193e-7, conjoint 0,00460252782 → 1,09850510e-6, seuil 0,0003). Case_Lag_kr amont 15/15 jobs conformes avant/après et scores des sept autres voies inchangés, pas toute la suite amont.
- Coût Robot seul, banc Faust officiel adapté 48k64, g++ 14.2 -O3, EPYC 9V74 logique 2 : 6,09948 → 3,09796 Mframes/s à contrôles fixes (−49,21 %), 5,84767 → 2,982115 à contrôles aléatoires (−49,00 %), priorité RT refusée. Ce coût empêche de proposer ce candidat tel quel. Autorisation et qualification amont nécessaires ; neuf DSP Acid du catalogue inchangés, Robot exclu, pas de nouveau code, moteur, profil, qualification hôte/VST3 ni gain revendiqué.

- Clôture [#314](https://github.com/timox/SCMixer/pull/314) : HEAD `e0b0c998275690080130b137847ce38e3f935013`, base #293, merge synthétique testé `9bb8d7ed1fd2f233424410047837b2548c38f43b`, fusion `39d70a07be1344d39df3ef7e5bf36dde0763731d`, arbre `51bc0f477589aedcea21fc3375846a093cf73cef` identique. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52270579139)/[Linux](https://github.com/timox/SCMixer/actions/runs/52270579100) huit checks applicables (Qt/SC ignorés par filtre documentaire), portable transitions 0, Direct quatre tests, manifeste ZIP exact. Codex propre, aucun fil, preuve 8146716377.

### Acid — historique initial de LeakDC après un constructeur DSP

- Clôture [#315](https://github.com/timox/SCMixer/pull/315) : HEAD `2fbed1d3c8679833512e242d24b8c670b46a6c83`, base #314, merge testé `cb5f4e41708397e10c861c2aa0441863b6b580b2`, fusion `03b3f10a51faf243aac1d67ef758024d946883e1`, arbre `74933d1d7a4235334ab310f617aa317b8ffe08fd` identique et comparaison vide dans les deux sens. [CI Windows](https://github.com/timox/SCMixer/actions/runs/52279375048) tentative 2 / [Linux](https://github.com/timox/SCMixer/actions/runs/52279374981) huit checks applicables, Qt/SC ignorés par filtre documentaire. Le premier lecteur Linux a atteint son timeout après 22 min 54,7 s de téléchargement de Faust, avant tests ; relance limitée au job réel 161702824222, checkout synthétique exact et test lecteur PCM/codecs réussi. Portable 161702826140 transitions 0, Direct quatre tests, manifeste ZIP exact. Codex propre, aucun fil, preuve 8149225581. Le candidat LeakDC reste refusé : 3/15 cas amont, aucune modification de DSP.

- [Protocole](../../experiments/qt-faust/portable/SC-VST-compatibility.md#leakdc--valeur-du-constructeur-distincte-du-premier-échantillon-28122026), [preuves et SHA](sc-vst-acid-leakdc-20261228.json). `LeakDC_Ctor` SC3.14.1 mémorise l'entrée au constructeur, non le premier échantillon après le calcul de l'étage précédent. En particulier BPF et FreqShift ont déjà calculé un échantillon. Probe réel SC3.13/Faust officiel 2.95.5, 48k64, 96000 frames : instrumenter avant/après LeakDC sans changer les deux sorties finales, identiques bit pour bit à leurs propres originaux. Gorge/Orbite : erreur maximale pré-LeakDC 0,00012809038 / 2,20537186e-6, post-LeakDC 0,05377180874 / 0,06439840794 ; sortie Faust initiale nulle contrairement à SC, état de construction SC inféré non nul et différent. Transitoire exponentiel dominant isolé, sans correction artificielle du signal.
- Diagnostic local uniquement : historique initial nul dans le `leakdc` audio existant. Mêmes 24 références et seuils historiques, deux DSP exclus 0/24 → 24/24. **Refus** : le cas amont existant `case_LeakDC` avec offset constant régresse de 15/15 à 3/15 (seuil 0,0001) ; pire score 302,72517731 contre 3,69662327e-6 avant. Aucune intégration globale ou par effet, aucun changement de comparaison, pas de mesure CPU pour un candidat numériquement insuffisant. Étudier l'état de construction dans le traducteur commun après autorisation de périmètre ; aucune édition externe, aucun changement moteur/catalogue, neuf Acid présents, Gorge et Orbite exclus ; pas de qualification matérielle, multirate, hôte ni VST3.

### Studio et fabrication VST3 depuis Builder

Le sélecteur commun de Presets ouvre le parcours de conception. Vérification des préalables Qt sur la base e40fd929 : réutilisation de la famille Session, du sélecteur stylé existant et du menu Exporter de la maquette. La vue des effets VST3 hébergés dans SCMixer conserve sa fonction séparée. Le choix du studio filtre les modèles et les DSP avec les dimensions du bus. Le moteur conserve la cible du modèle ouvert, contrôle les révisions et vérifie le dépôt et la branche à l’envoi.

Builder régénère le graphe depuis hostContent avec le catalogue du moteur épinglé, puis vérifie le graphe exporté avant génération. SDK Steinberg 3.8.1, Graph.h et GraphValues.h communs. Vérification locale Linux x86-64 avec Faust 2.79.3 sur LowEnd, compresseur mono, compresseur stéréo et chaîne Low End, compression parallèle et égaliseur. Pour chacun, 47 tests du Validator réussis, rendu comparé au graphe, automation et rappel d’état contrôlés à 44,1, 48 et 96 kHz. Les quatre fréquences fractionnaires de test sont refusées explicitement. Les paramètres sont accessibles dans l’éditeur générique de l’hôte. L’affichage personnalisé de la maquette dans le DAW, les essais en DAW et le parcours Windows distant restent à vérifier séparément.

### Studio — sélection du LFO à l’insertion

- Base `c1e9e8d553c0537f3c13e68a98362992b04ffb29`. Consignes Qt, maquettes de référence et préalables de la famille Session relus. La vue Presets, ses champs et ses boutons stylés sont réutilisés. Deux LFO peuvent cibler des paramètres distincts du même DSP. Les cibles et les bornes de profondeur viennent de `GET /api/parameters`, dérivées du descripteur déjà employé par le moteur. Le brouillon appartient à la vue et part par la commande existante `saveVst3`. Le moteur valide et conserve le modèle, puis la maquette règle les valeurs du même graphe.
- API presets 34/34 et gardes desktop 52/52 en local. Le parcours Qt existant couvre la visibilité au changement de DSP, le refus d'une profondeur hors domaine, la sélection de deux cibles et les valeurs exactes dans la commande de création. Exécution Qt 6.12 requise en CI. Aucun moteur, port, calcul de signal ou règle de modulation modifié.
- [#317](https://github.com/timox/SCMixer/pull/317) fusionnée `530c63b059e1531b2cea24397a3ccdcdf5b07dae`, arbre identique au merge testé `80c634678a50c6ed657715712cac81c38dd71059`, 10 checks. Oracle et partitions du graphe Faust à 44,1/48/96 kHz : écart 0. [#316](https://github.com/timox/SCMixer/pull/316) fusionnée par son propriétaire sur #317. L'arbre final diffère du merge CI `0d45ef6ecd28013a19f4f6632de56d3bd74827a0` par les dix fichiers de #317. La CI historique de #316 ne qualifie pas cet arbre combiné.
- [Builder #12](https://github.com/timox/SCMixer-Builder/pull/12) fusionnée par son propriétaire `99a053a21ac2092cd669fe4bdd48a27569fa81a7`, arbre identique au synthétique testé `57b6bd97c9f1deb4ea738b19cac8001067a0cdab`. Le LowEnd témoin passe le rendu et le Validator (47/0). Le validateur de contrat, exécuté avec l'épingle SCMixer `e40fd929` et un LowEnd modulé créé par #317, refuse la clé `modulation`. Le même modèle passe le même contrôle sur #317. La fabrication des modèles modulés attend l'alignement et la qualification de Builder. Le workflow historique Warm Channel JUCE est toujours actif. [Reproduction et coordination](https://github.com/timox/SCMixer-Builder/pull/12#issuecomment-8150783815).
- Correctifs communs soumis à FaustCollision : [ControlDur](https://github.com/vanderaalle/faustcollision/pull/1), [DelayC](https://github.com/vanderaalle/faustcollision/pull/2) et [Pluck](https://github.com/vanderaalle/faustcollision/pull/3). Avec ces correctifs combinés localement, Corde passe 12/12 à 48 kHz et les six essais ciblés à 44,1 et 96 kHz. Le conjoint à 48 kHz descend de 0,000806222 à 0,000031046 avec un seuil de 0,0003. Les correctifs amont et la qualification du traducteur restent en attente. Aucun changement de dépendance ou de catalogue dans ce lot.

### Studio — clés des réglages Direct dans une maquette

- Qualification Direct : [#341](https://github.com/timox/SCMixer/pull/341) fusionnée `63766da12eb0ed8a7e041c1927624d4db1d7217d`, synthétique testé `d3135236865e822ff4a535d3334c17ba46cf9424`, six checks applicables, arbre exact ; 129/136 essais 44,1 et 96 kHz sur l'épingle. [#342](https://github.com/timox/SCMixer/pull/342) fusionnée `99707f71100361ff14423bf727ee90c4738356e7`, synthétique testé `85e4eff9307f460b461539dc19243b595cce0a61`, neuf checks applicables, arbre exact. Filtre et niveau seul : précision double officielle, 12/12 SC/Faust aux trois taux, 6/6 modulation, aucun seuil ou source modifié, coût isolé documenté dans [le rapport](sc-vst-filter-double-20261229.md). Pas de nouvelle admission ni qualification hôte.
- Les 19 effets Direct déjà présents portent leurs identifiants source `scvst.direct.<effet>` ; leurs 35 réglages ajoutent un quatrième segment. Le validateur syntaxique commun `familyKey` de `portable-layout.js` refusait ces clés (et les tirets), y compris les profondeurs de modulation. Reproduction : création du modèle hôte réussie, PUT layout HTTP 400. Autoriser les segments de ces clés existantes dans le même validateur et dans OpenAPI, sans changer l'identité ni le contrôle sémantique du graphe, la limite de longueur ou les domaines DSP.
- Après correction : 37/37 API presets, dont le cas initial et le refus explicite d'une cible absente ; création, sauvegarde et export réels des 19 Direct avec 35 réglages liés et graphes identiques. Modèle Filtre et niveau à deux modulations (fréquence par enveloppe auxiliaire, gain par LFO) : quatre contrôles liés et un Meter, contrat Builder `check.mjs` / `test_contract.mjs` sur `e6e8160638aa3709e7e1027e529a6904c430a825` accepté. Ce sont des preuves API et contrat de fabrication, pas des essais Qt, SDK ni Renoise. Aucune modification du moteur ou de la présentation graphique.

### Studio — enveloppe auxiliaire Faust, sans moteur supplémentaire

- [#327](https://github.com/timox/SCMixer/pull/327) fusionnée `0e8d155307897e90484c0cca0256e1be3f31fcc3`, HEAD `1ae04ae6688cebac523dc2eff53543300c57e15a`, merge testé `a3eb64729dfa111bd49631ca5942a516e9a854d8`, arbre identique dans les deux sens. CI 52392059562 / 52392059484 : dix checks verts, Qt 19/19 dont MixerPreview, moteur 649 réussis/5 ignorés/zéro échec, portable transitions 0, manifeste ZIP exact. Codex propre, aucun fil. Le CLIP est uniquement une forme du Meter commun, jamais un traitement audio ; pas de qualification matérielle ni d'interface VST3 annoncée.
- Décision utilisateur : conserver la valeur de base, ajouter une profondeur signée en unité du paramètre multipliée par l'enveloppe unipolaire, borner au domaine du descripteur canonique ; profondeur nulle neutre. Faust officiel 2.95.5, `libraries/analyzers.lib`, `an.amp_follower_ar(att,rel) = abs : si.onePoleSwitching(att,rel)` (secondes) ; syntaxe native de modulation et primitive `route` déjà qualifiées en #309. Une seule entrée auxiliaire mono déclarée si nécessaire, distribuée à chaque cible par le code Faust généré ; aucun autre suiveur, moteur, bus ou état de contrôle. Aux absent à l'initialisation : enveloppe nulle ; après retrait d'un signal actif : relâchement naturel sur entrée nulle, aucun repli sur le signal principal.
- Réutilisation de PresetsTab et de la fiche existante, valeurs attaque/relâchement en ms fixées à la conception, profondeur réglable par les contrôles existants. LFO et enveloppe peuvent cibler des paramètres distincts, pas le transport. Le contrat moteur reste propriétaire ; ni SDK ni Graph.h ni catalogue DSP modifiés. Les 29 programmes/descripteurs natifs LFO seuls (115 cibles) comparés exactement avant/après, identiques. 34 API, 51 gardes desktop, preuve Qt réelle requise en CI.
- Banc existant de modulation, quatre instances (deux LowEnd indépendantes, Morsure LFO, Pixels enveloppe avec option propre), Faust officiel 2.95.5, C++17 -O2 -ffp-contract=off, 1500 blocs64 par fréquence, aux nul au départ/actif/nul à nouveau, profondeurs modifiées, transport conservé. 44,1/48/96 kHz : écart maximal 0 devant les mêmes programmes originaux pilotés par l'oracle des fonctions Faust officielles, partitions 17+1+29+17 : 0 ; énergies 16825,8925 / 17319,8911 / 17816,0419. Enveloppe maximale 0,792154431 / 0,79114902 / 0,772398055 ; relâchement premier bloc sans aux puis dernier bloc 0,225342885→0,000161340198 / 0,246547908→0,000317910046 / 0,420591205→0,0150911603. Moyennes 36,461 / 38,303 / 32,945 µs/bloc sur runner partagé, aucune revendication de gain ou de temps réel. Pas encore d'essai hôte SDK/Validator de ce modèle, de publication ni de test Renoise.

### SC-VST — suite de la qualification des huit effets

- [SCMixer #320](https://github.com/timox/SCMixer/pull/320) fusionnée en `6a585f6`. Les 19 Direct indépendants sont intégrés. Les huit effets étudiés ci-dessous restent hors catalogue. Aucune modification du graphe, du moteur ou de l'épingle FaustCollision.
- Banc Linux, FAUST 2.79.3 en simple précision, 48 kHz, blocs de 64, deux entrées et deux sorties. Sources [SC-VST bc1a4df](https://github.com/timox/SC-VST/tree/bc1a4dfa30bc1822dfb346172d1579d138941b46/examples/direct) et [FaustCollision df1fc95](https://github.com/vanderaalle/faustcollision/tree/df1fc95e8ffc453b85e6a56276a56f494c8bd22e). Référence scsynth 3.13.0 et sonde stéréo de deux secondes de `experiments/qt-faust/portable/compare_sc_vst.py`.
- Acid 16 Prisme. Essai local dans le traducteur commun, `translator/faust/sc.lib`, `mapping.toml` et `codegen.py`. [DelayUGens.cpp](https://github.com/supercollider/supercollider/blob/Version-3.13.0/server/plugins/DelayUGens.cpp#L4643) fixe les dispersions à la relance de chaque tête. PitchShift_Ctor initialise le premier emplacement avec l'entrée. L'oubli de cet échantillon expliquait le score synchronisé de 0,000144 à dispersion nulle, ramené à 0,000000637. Trois scénarios sans dispersion sous 0,00001. Avec dispersion, 12/12 sous 1,5 dB sur cette exécution, maximum 1,3394 dB. Comparaison statistique, graines distinctes. Transposeur 4/4. Proposition locale à faire accepter en amont.
- Direct Passe-bas quatre pôles. Le calcul de [sc_reciprocal](https://github.com/supercollider/supercollider/blob/Version-3.13.0/include/plugin_interface/SC_InlineUnaryOp.h) change les coefficients des deux SOS en cascade. La division seule passe 1/4. En laboratoire, la table de 4096 estimations RCPSS du processeur AMD EPYC 9V74 suivie d'une itération de Newton en FAUST passe 4/4, maximum 3,30 × 10⁻⁸. Aucune garantie de correspondance avec les autres processeurs. Aucun profil matériel incorporé à SCMixer.
- Acid 19 à 24. Six SynthDefs originaux rendus par scsynth, canaux distincts, sorties finies et actives, premier échantillon non nul à l'indice 449 sur cette sonde. Deux LocalBuf mono de 1024 par effet, pas de 512. Banquise utilise MagFreeze et MagSmear, Éclats BinScramble et MagSmear, Portail BinShift, Peigne MagSmear et RectComb, Brume MagSmear, Silhouette LocalMax, MagSmear et BinShift. Les six traductions sont refusées dès MaxLocalBufs. [excluded.toml](https://github.com/vanderaalle/faustcollision/blob/df1fc95e8ffc453b85e6a56276a56f494c8bd22e/translator/excluded.toml) exclut également LocalBuf, FFT, IFFT et les chaînes PV. Le contrat du traducteur doit évoluer avant toute admission. Aucun substitut audio.

### Acid 23 Brume — pilote PFFFT et FAUST hors catalogue

Essai local dans le dossier de travail Brume, SCMixer 6a585f6, SC-VST bc1a4df, FaustCollision df1fc95 inchangé, PFFFT c136dfb, SuperCollider 3.13.0. bench.cpp reprend les conversions de SC_Complex.h et l’échéance du bloc de FFT_UGens.cpp. smear.dsp calcule en FAUST la moyenne de PV_UGens.cpp:333 sur les magnitudes, sans toucher à DC, Nyquist ou la phase. control.dsp et post.dsp réutilisent sc.lib. Aucune PR.

Deux rendus indépendants, mêmes résultats de fidélité sur 19 cas à 48 kHz/64. Pics d’impulsion décalés de 960 échantillons dans les deux moteurs. Les douze tests de commande dépassent le repère exploratoire de 10⁻⁵ RMS relatif, maximum de 3,96 × 10⁻⁵. Sur deux sinusoïdes le score atteint 3,19 × 10⁻⁴. Le diagnostic FFTW ne suffit pas à résorber l’écart. Charge moyenne de 0,34 à 0,57 % d’un cœur AMD EPYC 9V74 virtualisé, 74 dépassements muraux sur 450 000 blocs. Vérification sur machine audio et analyse des écarts nécessaires avant extension. Les cinq autres effets restent en attente.

### Acid 23 Brume — seconde qualification hors catalogue

Le pilote local calcule désormais le rayon une seule fois par bloc de 64 avec un pas de contrôle explicite. Les buffers FAUST de sortie sont distincts des entrées. Sonde probe.scd, stages.cpp et stages.py, 186 trames complètes pour chacune de cinq entrées à gauche. En mode libre, remplacer uniquement les phases par celles de SuperCollider 3.13.0 fait passer l’erreur RMS relative avant post-traitement de 2,79 × 10⁻⁵ à 1,07 × 10⁻⁶. Remplacer seulement les magnitudes laisse 2,79 × 10⁻⁵. Le passage de PFFFT en double précision ne règle pas cet écart. Aucun seuil modifié.

Les 19 comparaisons après reconstruction et nouveau rendu NRT conservent les scores initiaux. Les deux versions produisent les mêmes octets. Aucun diagnostic ASan ou UBSan. Mesures alternées de compare_runs.py, 450 000 blocs par version, CPU moyen de 0,457 % à 0,320 % d’un cœur, 83 puis 28 dépassements muraux. En cadence simulée sur 9 000 blocs, 205 fins tardives avec Brume, dont 190 démarrages déjà tardifs. Le témoin sans DSP présente 66 démarrages tardifs sur 9 000. Sur machine virtuelle, la tenue du délai de 1,33 ms reste non garantie. Pas d’admission, de publication ni d’extension aux cinq autres effets.

### Six effets Acid spectraux — banc commun local, hors catalogue

Dans AcidSpectral/engine.hpp, plan PFFFT c136dfb commun aux deux canaux, états séparés, trames de 1 024 points et pas de 512. Opérations FAUST de gel, flou, masque, déplacement, maxima et redistribution. Référence SuperCollider 3.13.0, PV_UGens.cpp et FFT_UGens.cpp, SC-VST bc1a4df. Éclats utilise RGen et deux graines contrôlées. Les 19 sorties de Brume V2 sont reproduites octet par octet. Banc Linux 48 kHz/64, FAUST 2.79.3, en-têtes 2.95.5. Aucun diagnostic ASan/UBSan sur les 120 cas principaux.

AcidSpectral/results/summary.json consigne, dans l'ordre Brume, Banquise, Peigne, Portail, Silhouette et Éclats (7213), 0/12, 12/12, 9/12, 12/12, 11/12 et 8/12 sous le repère exploratoire RMS relatif de 10⁻⁵. Éclats avec 39341 passe 0/12. Seul Portail est sous le repère sur ses 20 essais. Les pics mesurables coïncident avec la référence, avec déplacements variables sur Portail et Éclats. Le gel de Banquise masque les impulsions libres dans les deux moteurs. Reprise des impulsions à position fixe.

CPU moyen par instance en continu de 0,269 à 0,462 % d'un cœur, 129 dépassements sur 2 700 000 blocs. Retards de démarrage également présents sans DSP en cadence simulée. Mesures en machine virtuelle, aucune garantie matérielle. Aucun changement de production, de catalogue ou d'épingle et aucune PR FaustCollision.

### Intégration SCMixer — vérification préalable

La bibliothèque de PresetsTab lit déjà les fiches du dictionnaire DSP (maquette 8). La cible de session ne sait pas instancier de FAUST dans scsynth. Une chaîne autonome peut réutiliser le sélecteur, les commandes, les événements de sauvegarde et la maquette de chaîne existants. Aucun nouveau panneau, style, rechargement de session ou pilote audio. Le bus auxiliaire externe requiert toujours une cible hôte.

### Huit effets intégrés localement sur la base de SCMixer 0e8d155

Les mentions de travaux hors bibliothèque ci-dessus décrivent les essais antérieurs. Les entrées Direct Passe-bas quatre pôles, Acid 16 Prisme et Acid 19 à 24 figurent maintenant dans `engine/src/contract/faust-dsp.json`, avec les autres effets FAUST. Le dictionnaire de l’API et le sélecteur Qt lisent les mêmes fiches. Le filtre incorpore la table de réciproques du banc EPYC dans son programme FAUST, Prisme sa fonction de dispersion. L’épingle FaustCollision reste df1fc95.

Dans le studio de design, sélectionner **Chaîne autonome**, puis **Stéréo**. Ajouter l’effet, créer le modèle, ouvrir le studio et enregistrer la maquette. La chaîne dispose de ports physiques affectables et utilise le tempo interne. Une commande externe de sidechain nécessite toujours un hôte. Le modèle autonome ne se charge pas dans la session scsynth. La cible VST3 conserve l’ABI de transport SC-VST.

- Huit créations et relectures de modèle, enregistrements de maquette et exports via l’API, puis huit imports stricts de ces exports par le générateur standalone.
- Linux x86-64, FAUST 2.79.3, 48 kHz. Les huit graphes exécutés sur deux secondes produisent les mêmes échantillons par blocs de 37 et de 64. Les huit modules Audio.cpp compilés avec AVX2/FMA produisent un signal fini et non nul sur chaque voie, identique avec les découpes 1+63 à 63+1. Essai complémentaire du LFO sur l’étendue de Brume.
- Six rendus en tempo libre identiques au pilote après décalage explicite de 64 échantillons et calcul du mixage d’insert. Ce tampon ajoute 1,33 ms à 48 kHz. Les écarts du pilote par rapport à scsynth sont conservés dans [les résultats de référence](sc-vst-eight.json). Pas de compensation automatique en parallèle.
- Test de la bibliothèque et des deux chaînes hôte Direct et Acid avec le graphe C++ commun. Écart maximal nul entre les points de mesure du graphe et les instances FAUST de référence. Les tests de fidélité face à scsynth restent distincts.
- Test QML ciblé de PresetsTab sous Qt 6.8.2 hors écran avec la ressource simulée du test de bureau. Ni le paquet Windows avec pilotes ASIO ni un plug-in chargé dans un séquenceur n’ont été vérifiés ici.

### SCMixer #332 — revue et intégration à main 4f1cb89

Après intégration des enveloppes auxiliaires et des fiches de limites, nouvelle comparaison des six inserts compilés contre les rendus scsynth 3.13 à 48 kHz. Les 120 signaux de 96 000 trames, commandes physiques et transport par bloc ont été rejoués, avec vidange puis retrait des 64 échantillons de tampon. Écart maximal nul avec les sorties du pilote. Le critère de forme d’onde reste à 10⁻⁵ face à scsynth. Portail passe 20/20, Banquise 16/20, Éclats 12/20, Peigne 13/20, Brume 3/20 et Silhouette 16/20. Les cinq fiches incomplètement validées signalent cette limite et référencent les mesures par comparisonSha256. Toute attribution de qualificationSha256 à des résultats en échec fait échouer le contrôle.

La compilation Windows définit PFFFT_STATIC_DEFINE pour les sources directement intégrées au module audio. Le manifeste et le banc utilisent les seules bibliothèques matérialisées par la préparation du modèle. Low End seul ne nécessite aucun fichier .lib local.

### DSP-03c — inserts VST existants : définitions réellement nécessaires (29 décembre 2026)

Sur main `ce9acfda684ebfffd19e16b2bbc7af9aa03a1721`, le registre
`~mxVstWidths` du moteur live duplique la présence déjà détenue par
`SynthDescLib.global`. Une demande stéréo dans un bus de huit canaux
charge aussi le traitement huit canaux complet, jamais utilisé pour
cette insertion. Le rechargement du script oublie le registre parallèle,
mais pas les définitions de SuperCollider.

Références : SuperCollider 3.13, `SynthDef.add` et
`SynthDescLib.global` dans la bibliothèque de classes officielle ;
VSTPlugin 0.6.2, classes et UGen officiels issus de l'artefact Debian
[CI 52492023650, artefact 18132062182](https://github.com/timox/SCMixer/actions/runs/52492023650/artifacts/18132062182),
ZIP SHA256 `bac73e71c6c0964ea78074b6715b95ff47d095c9c1390367f038b71fab2a15b5`,
somme du .deb vérifiée. Blobs `vst-host.scd` et `graph.scd` extraits
identiques à main (`89a1670156b5c2da3f534f5a035cff17df00c830`,
`e445d36b02de1a1848497517d9c8105eb54ac382`).
Réutilisation de `~mxLoadDefs` : une sélection de disposition, deux
constructeurs nécessaires, un seul chargement si absent. La destination
est déterminée avant toute compilation. Le chemin des nœuds effectifs
confirme l'ordre et les ports comme auparavant ; seules les définitions
nouvellement chargées sont retirées si cette confirmation échoue.
Les définitions confirmées restent en bibliothèque même si le plug-in
refuse ensuite son ouverture ou sa disposition. Aucun traitement,
routage, délai ni mode de fabrication supplémentaire.

Vrai sclang 3.13 et classes VSTPlugin 0.6.2, frontière de synchronisation
scsynth simulée : ouverture de la bibliothèque de définitions pour
8→2 canaux, puis 8→8, puis rechargement du script :

| Observation | Avant | Après |
| --- | ---: | ---: |
| Définitions après demande partielle | 3 | 2 |
| Synchronisations de cette demande | 2 | 1 |
| Synchronisations après demande pleine puis rechargement | 4 | 2 |
| Objets SynthDesc conservés au rechargement | 0/3 | 3/3 |

Les trois SynthDefs sérialisées sont **strictement identiques** avant/après
(huit canaux `695fc08f…`, partielle `28c208c1…`, retour `ffb047c1…`).
Sur refus simulé de confirmation des nœuds pour une nouvelle disposition
8→4 après 8→2 : avant la définition 8→4 reste enregistrée, après elle
est retirée ; les deux définitions partagées gardent leur identité,
la même cause est renvoyée et le retrait existant est confirmé.
Deux interrogations de groupe, inchangées.

Vrai scsynth 3.13 NRT avec le module VSTPlugin 0.6.2 extrait du même
paquet : les deux dispositions et le retour sont chargés et instanciés,
sans erreur serveur. Sur un signal de huit valeurs distinctes
`(1..8)/16`, 48 kHz, blocs64, chemin direct explicitement contourné :
1152 frames avec la disposition partielle, 1600 avec la pleine,
écart maximal 0 pour les huit canaux. Aucun plug-in tiers ouvert
dans cet essai NRT ; il ne qualifie ni l'effet de celui-ci ni un hôte.
Le test VST3 live existant est étendu au chargement partiel puis
au refus de la disposition pleine avec conservation du retour commun.
La suite live VST3 complète n'est pas exécutée localement.
Aucune mesure de durée CPU ou de callback, aucun changement de catalogue,
moteur Faust, wrapper SDK ni fabrication VST3.
Les déplacements et le retrait concurrent des instances restent
des sujets distincts de ce lot.

### ARC — remplacement de source : refuser le routage avant la compilation (29 décembre 2026)

[PR #353](https://github.com/timox/SCMixer/pull/353) fusionnée
`636259af383f9c0e7fdd9bf3e4d086c3dfaffb7a`, arbre identique au merge testé
`e279a6396c4258bf025f69a096a3d60767d477ae`, CI 52498791481 tentative 2 et
52498791356 : neuf checks applicables réussis, revue propre, aucun fil.
La première tentative échouait seulement au téléchargement par nom de
l'artefact immédiatement après publication ; relance ciblée du job
concerné, téléchargement et vérification Windows du manifeste réussis.
Aucun changement de code/de workflow pour cette relance.

Sur cette base, `~mxReplaceSource` appelle `~mxEnsureWidth` avant les
préconditions de `~mxCreateSource`. Une largeur nouvelle, avec entrées
hors de la capacité déclarée, construit et confirme toute sa banque
avant de refuser la commande. Une attente de cette préconstruction
laisse aussi l'identité de la source accessible à d'autres commandes
alors que la transaction de remplacement est en cours.

Un seul chemin : `~mxSource` résout l'identité courante, puis la création
commune valide les canaux et l'affectation, réserve l'identité avant
`~mxEnsureWidth` et conserve sa transaction de libération/restauration
existante. Aucun changement de SynthDef, de fondu ou de bundle de
bascule. Aucun nouvel état, aucune répétition de commande.

Vrai sclang 3.13 (classes officielles), frontière de synchronisation et
confirmation scsynth simulée, avant/après sur les mêmes scripts : source
existante, largeur 10, canaux 250 à 259 pour une capacité 256. Cause
identique, ancienne source identique. 18 nouvelles SynthDefs, 1 sync,
18 confirmations avant ; **0, 0, 0** après. Temps d'une exécution isolée
0,7645 s → 0,000165 s sur le runner local, à frontière serveur simulée
(ce n'est ni une mesure matérielle ni un gain CPU du traitement DSP).
Remplacement avec routage valide et refus simulé de la première sync :
1 sync avant/après, réservation absente avant et active après, autre
accès à l'identité refusé pendant la réservation, cause et ancienne
source conservées. Pas de modification de la chaîne réellement jouée.

La même réservation doit rester en place jusqu'à la confirmation finale.
Avec une largeur déjà connue et les vrais objets sclang Server/Bus/Synth
(sans serveur audio ; seule la frontière de réponse est simulée), le
refus de l'unique sync finale expose auparavant prématurément la nouvelle
source. Après déplacement de la publication derrière cette attente, le
même refus laisse l'identité réservée pendant l'attente, rend l'accès
concurrent impossible, puis restaure le même objet et les mêmes IDs.
Un sync dans les deux cas, aucun changement de bundle ou de DSP.

Le test de graphe live existant couvre déjà les changements de largeur
et les fondus ; il est étendu au routage invalide et aux refus des deux attentes. Syntaxe compilée
avec sclang 3.13. La suite live locale n'a pas été exécutée : JACK dummy
refusé à la création du socket serveur (`Operation not permitted`).
Qualification scsynth réelle requise en CI. Le registre de largeur et
la construction des 18 définitions pour une largeur valide, ainsi que
les confirmations par nœuds de test, restent un sujet distinct à traiter
avec les vrais nœuds candidats de la création et des insertions ; aucun
changement de ce contrat dans ce lot.

### DSP-03d — source live : charger les définitions réellement utilisées (29 décembre 2026)

[#354](https://github.com/timox/SCMixer/pull/354) fusionnée
`67d3b470920ec1ef355cda1c283cadc5c321ae7e`, merge effectivement testé
`70aaa587eaad168eb53d7b11e33ace053c915a75`, arbre identique
`d65b865ebe9e05d76a93b5fbed8524b942621f84`. CI 52503950000 et
52503950036 : neuf checks applicables, moteur 653 réussis/5 ignorés,
fondu maxError 0, portable transitions 0, revue propre et aucun fil.

Sur cette base une source vide charge encore les 18 SynthDefs de sa
largeur alors que trois sont réellement utilisées. Le chargement de
largeur et ses 18 nœuds de contrôle doublent le propriétaire existant
`SynthDescLib.global`. Les constructeurs de `source-defs.scd` (sans
modification du DSP) deviennent sélectionnables par nom ; l'export et
l'introspection hors serveur conservent le même constructeur commun.
Suppression de `~mxEnsureWidth`, `~mxBuiltWidths` et de la commande
JS sans appelant. Une création, un remplacement ou un insert ne charge
que les définitions absentes requises via `~mxLoadDefs`. Les vrais
nœuds de la nouvelle source sont préparés en pause dans leur groupe
et vérifiés avant le bundle de bascule ; la même rampe complémentaire
et la publication derrière la sync finale sont conservées. Les
insertions du plan et le banc compresseur utilisent les mêmes
constructeurs. Pour un lecteur live, les définitions sont confirmées
par le vrai lecteur déjà vérifié dans la transaction, sans nœud
préliminaire supplémentaire ; ni le DSP ni le contrat de lecture ne
changent. L'état confirmé appartient à la bibliothèque existante et
au groupe réel, la réservation appartient à `~mxCreateSource`.
Sur refus de préparation, seules les ressources effectivement
engagées sont libérées et les nouvelles définitions non confirmées
retirées ; l'ancien fondu n'a pas été modifié. Sur refus après
bascule, rétablissement de l'ancienne chaîne comme dans #354.

Références : SuperCollider officiel 3.13 (classes Node/Group,
`Node.run(false)` sur le groupe et ses enfants, `Server.makeBundle(false)`
collecte les commandes sans les émettre, guides Bundled-Messages et
Order-of-execution, `SynthDef.add`, `SynthDescLib.global`). Réutilisation
des mécanismes de réponse `~mxQueryStageGroup` et `~mxInstallStage`
existants. Aucun UGen ajouté, ni cache, ni second registre, ni modification
du dimensionnement des ressources ; aucune évolution de l'exécutable
Faust ou du SDK.

Pilote sclang 3.13 : les 72 SynthDefs sérialisées des largeurs
1/2/8/64 et les 20 métadonnées tracées sont identiques octet pour octet
au constructeur d'origine ; les corps des constructeurs du candidat
restent identiques à ce pilote. Construction et sérialisation des
18 définitions ou des trois réellement nécessaires, médiane de trois
passages alternés, sans serveur audio :

| Largeur | Temps avant (ms) | Temps après (ms) | Octets avant | Octets après |
| --- | ---: | ---: | ---: | ---: |
| 1 | 208,40 | 6,68 | 83 356 | 3 870 |
| 8 | 596,27 | 19,58 | 163 499 | 10 451 |
| 64 | 6 602,85 | 97,18 | 796 257 | 55 114 |

Sur le candidat local, vrais objets Server/Bus/Group/Synth et
`~mxLoadDefs`, seules réponses serveur simulées : 13 assertions,
première source vide (6 canaux) 3 définitions, 2 syncs
(chargement puis bascule), 1 confirmation du groupe ; remplacement
même largeur 0 reconstruction, 1 sync finale et 1 confirmation.
Candidat incomplet à largeur 9 refusé, anciennes identité et IDs
inchangés, nouvelles définitions retirées ; refus de la sync finale
avec réservation maintenue, mêmes identité et IDs conservés.
Vrai scsynth 3.13 NRT, 48 kHz blocs64, test comparatif de la création
au moment de la bascule et de la préparation en pause (4 nœuds
originaux, DC et sinus 107/239 Hz) : deux rendus de 19 264 frames,
4 canaux, identiques bit à bit, crêtes 0,010210145 et 0,28374794.
Ce sont des preuves locales de compilation, protocole et signal
hors ligne, pas de temps de callback, ni de qualification ASIO/JACK.

Les tests existants sont adaptés : le plan de couloir part d'une vraie
source vide à largeur encore inutilisée, contrôle les trois définitions,
leur identité au remplacement, puis insère les étages du plan ;
le test de module absent doit refuser le vrai groupe candidat.
Syntaxe sclang vérifiée, 29 tests JS d'API/commandes/extraits/contrat
réussis individuellement et 9 dimensionnements JS réussis. Mesure
wirebufs complète non terminée dans la limite locale de 35 s
(elle reste à qualifier en CI) ; eslint/Prettier ciblés. La suite
scsynth live n'est pas exécutée localement (socket JACK refusé).
CI native et revue requises avant fusion.

[#355](https://github.com/timox/SCMixer/pull/355) fusionnée
`8027f8154aa2a586edc189cf80d065075795775d`, HEAD
`b775d9023154f614f620f98c6c4fa8896574958f`, merge effectivement testé
`8fdc914f03045a9f43f0769c5c09b20a62671311`, même arbre (comparaisons
dans les deux sens vides). CI 52510708081 et 52510708052 : neuf
contrôles applicables réussis, moteur 652 réussis/5 ignorés/0 échoué,
portable transitions 0 et manifeste exact. Deux constats de revue
corrigés : extrait de formule native utilisant désormais le préfixe
du constructeur commun, aperçu de réponse d'une définition demandée
non encore chargée construit exclusivement hors serveur via le même
constructeur. Tests réels 333/514/634 réussis, deux fils fermés après
preuve, revue propre HEAD exact. Qt ignoré par filtre.

### DSP-03e — export : construire uniquement les définitions de source demandées (29 décembre 2026)

Sur #355, `portableSynthDefScript` appelle encore `~mxBuildSourceDefs`
pour chaque largeur de source native, même si deux définitions seulement
sont exportées. Le plan validé `defs` détermine directement les noms et
largeurs ; utiliser `~mxSourceFactoriesFor`, le sélecteur commun de
`source-defs.scd`, puis les mêmes fonctions de `SynthDef` et de
sérialisation. Les variantes, définitions Faust natives, sorties et
opérations de couloirs restent inchangées. Aucun autre constructeur,
registre, cache, mécanisme de chargement ou moteur. Une référence
inconnue est refusée par le sélecteur existant. Référence SuperCollider
officiel 3.13 : classe SynthDef, `func`, `asBytes` ; même fonction
originale reconstruite avec les métadonnées de l'export, aucun
traitement remplacé.

Pilote local avec les vrais `defaultPortableExport` et `portableModel`
(révision #355 ; quatre sources aux largeurs 1/3/8/16, EQ original),
sclang 3.13, trois passages alternés par version. Les deux exports
finaux, avec fichiers de contrôle et définitions jouées, donnent :

| Modèle | Constructions source avant / après | Fichiers identiques | Octets identiques | Médiane construction source avant / après (ms) |
| --- | ---: | ---: | ---: | ---: |
| Référence | 18 / 2 | 22 | 156 598 | 161,830 / 7,049 |
| Quatre largeurs | 72 / 12 | 55 | 783 411 | 1 126,973 / 1 269,191 |

Les 77 fichiers `.scsyndef` et `.controls` comparés sont bit-identiques.
La réduction du nombre de constructions est démontrée ; le second
modèle ne montre pas de gain de temps sur le runner partagé. Ce n'est
ni une mesure de CPU audio, ni une qualification matérielle. Le
script généré par le candidat conserve le même appel que le pilote
(chaîne/symbole équivalents dans le sélecteur commun). Le test
existant des SynthDefs jouées est étendu au seul nouveau choix
d'export : rouge sur l'appel global, vert avec les deux noms attendus.
37 tests API de presets exécutés localement, tous réussis ; Prettier
et ESLint ciblés verts. CI réelle requise avant fusion.

[#356](https://github.com/timox/SCMixer/pull/356) fusionnée
`938aaeb42697af245ffd7ee92cdd2857d0e19986`, HEAD
`113bebc3b3c9be02e5df51316659569ce10766b8`, merge effectivement testé
`16d5fbcfbde7940bf5941af78b841ca2833347eb`, comparaison dans les
deux sens vide. CI 52513249142 et 52513249091 : neuf contrôles
applicables verts (Qt ignoré par filtre), moteur 652 réussis/5 ignorés,
transitions 0, lecteur FAUST Linux PCM/source/insert/pause/seek/loop/end/
segmentation/rate/fichier long réussi après le long checkout de la
dépendance Link. Revue propre HEAD exact, aucun fil. Artefact
18141157449, manifeste et digest ZIP vérifiés par la CI.

### DSP-03f — export : sélection des définitions de sortie (29 décembre 2026)

Le même export construit toute la banque de sortie même lorsque
le plan ne demande que les étages EQ et volume. Le filtrage commun
de la liste de constructeurs, extrait du sélecteur de source de #355,
refuse les noms absents avant toute matérialisation. Les trois
constructeurs des compresseurs et les cinq étages fixes restent les
expressions originales de `graph.scd` ; mêmes marqueurs dsp/formula,
noms, contrôles et chemin de sérialisation. `~mxBuildOutputDefs`
continue de matérialiser la banque complète pour ses consommateurs
actuels (initialisation live et introspection). L'export spécifie
uniquement les noms demandés, issus de `defs`. Le sélecteur ne
registre ni ne met en cache les définitions ; aucune compilation
alternative, aucune modification du moteur Faust ou du catalogue.
Référence SuperCollider officiel 3.13 : `SynthDef.func`, `asBytes`,
fonctions et dictionnaires existants. Le lecteur/limiteur déjà
construits au chargement du script ne sont pas rendus paresseux dans
ce lot ; l'initialisation du moteur reste inchangée.

Pilote local avec les deux modèles réels de #356, trois passages
alternés et comparaison à chaque passage :

| Modèle | Définitions sélectionnées avant / après | Nouvelles constructions au point mesuré | Fichiers identiques | Médiane avant / après (ms) |
| --- | ---: | ---: | ---: | ---: |
| Référence | 9 / 2 | 7 / 2 | 22 | 148,316 / 96,982 |
| Quatre largeurs | 9 / 2 | 7 / 2 | 55 | 161,007 / 149,329 |

Dispersion importante sur runner partagé, aucune revendication de
gain de CPU audio ou de temps réel. Le vrai script JS du candidat
produit lui aussi les 77 fichiers identiques au résultat de #356.
Troisième modèle réellement construit par `portableModel` : cinq
étages fixes, les compresseurs Compander et CompanderD, limiteur
explicitement inséré ; 34 fichiers (155 497 octets) identiques avant/
après. Au total 111 fichiers de trois exports comparés, tous exacts.

Sur sclang 3.13, comparaison de la banque complète et de chaque
définition sélectionnée : 18/18 identités (neuf définitions stock),
20/20 avec la classe sclang MixetteFaustRMS du dépôt chargée (dix
définitions, sans exécution du plug-in scsynth). Deux refus par cas
(nom inconnu et modèle non disponible). Le sélecteur source commun
reproduit les 12 définitions demandées aux largeurs 1/2/6/16,
refus et message du nom inconnu conservés. Le test existant de
l'export des SynthDefs jouées est rouge sur l'appel global et vert
sur les deux noms attendus ; 120/120 tests locaux API presets,
parameters et variant-formula, y compris les compilations sclang
réelles des formules, ESLint et Prettier ciblés verts. Pas de nouveau
test redondant ni de nouveau DSP. CI et revue requises.

Preuve de fusion #357 : `2abc27841d876289efcd2a9c3aa5c2ab1e31d4f4`,
HEAD `609f97cfa1f75f3ea8d8c8bc982e4d2233fa1af9`, merge checkouté
`e6e15a5ccf88bda96103081b6f9bfda669feaf08`, comparaisons dans les deux
sens vides, main et merged=true vérifiés. CI 52516119612/52516119580 :
neuf contrôles applicables, moteur 652/5 ignorés/0 échoué, lecteur
Faust Linux et portable transitions 0, artefact CI 18143735644
manifeste/digest exacts. Codex propre HEAD, aucun fil. Preuve détaillée
[8185060376](https://github.com/timox/SCMixer/pull/357#issuecomment-8185060376).

### DSP-03g — initialisation des sorties : confirmer les vrais nœuds (29 décembre 2026)

Cause : `~mxInit` chargeait tous les inserts de sortie, contrôlait
neuf SynthDefs par nœuds fictifs sur SuperCollider stock (dix avec
FaustRMS), puis créait les deux chaînes et se contentait d'un sync;
l'écrivain matériel n'était pas inclus dans ces contrôles. Un sync
n'est pas une preuve de réussite de création. Référence SuperCollider
3.13 : `SCClassLibrary/Common/Control/Server.sc:makeBundle` (restaure
aussi NetAddr sur erreur), `Node.sc:Synth.newMsg`, `HelpSource/Reference/Server-Command-Reference.schelp`
`/g_queryTree` et `/g_queryTree.reply`, `Common/Audio/SynthDef.sc:add`, `SynthDescLib`
comme bibliothèque de définitions. Réutilisation de la transaction
de source `~mxLoadDefs`, `~mxQueryStageGroup`, `~mxForgetDefs`,
`~mxInstallStage` sans autre registre ni DSP.

États : préconditions serveur/bus, chargement des définitions
nécessaires aux sorties, préparation des vrais groupes et chaînes,
confirmation unique des 14 nœuds de sortie (ID, nom, ordre),
publication de l'état seulement après succès. Si échec, retrait
des groupes envoyés, des bus alloués et des seules définitions
ajoutées par cette opération, retour d'erreur, aucune reprise.
La sonde de capacité du plug-in optionnel FaustRMS reste distincte
et inchangée. À l'insertion explicite d'un compresseur/limiteur,
le même chargeur et le même installateur de stage sont utilisés ;
les définitions déjà présentes ne sont pas construites. Le limiteur
n'est plus construit au chargement du script ; le marqueur de
formule conserve l'expression DSP native. L'introspection conserve
la banque entière. Les bancs et la matrice toujours chargés au boot
ne sont pas modifiés dans ce lot. Ni modification du plan/signal,
ni changement de catalogue, cible ou moteur Faust.

Reproduction locale, sclang 3.13 avec réponses serveur simulées
(diagnostic du protocole, pas de scsynth audio) : ancienne
initialisation déclare prêt avec neuf sondes fictives réussies, zéro
requête au vrai groupe. Candidat : une requête de groupe avec le
bundle réel des 14 nœuds, zéro sonde fictive, un sync de chargement;
14 lignes confirmées => prêt ; 13 lignes => erreur, pas d'état
publié, zéro définition ajoutée restante, allocateur audio revenu
à son premier bus privé (260). Classe FaustRMS absente dans ce pilote;
la sonde de disponibilité est conservée lorsque la classe est présente.
Le premier lancement simulé avec la classe optionnelle n'a pas reçu
la réponse du serveur, non utilisé comme preuve.

Construction et sérialisation des définitions effectivement chargées,
stock 3.13, cinq passages alternés incluant chargement du script :
17 -> 14 définitions, 73 507 -> 66 677 octets, 70/70 comparaisons
bit à bit des définitions sérialisées conservées. Médianes 270,125 -> 260,591 ms
(dispersion 237–425/252–363 ms, pas de gain de démarrage réel établi,
aucune mesure CPU audio). SynthDef du limiteur 2 349 octets identique.
120/120 tests API presets, parameters et variant-formula exécutés
localement, y compris les formules compilées par le vrai sclang ;
format/ESLint ciblés verts. Tests existants : vérification des inserts
absents au boot et Delays CompanderD après première insertion ;
le test réel `models.scd` fait échouer le chargement du vrai écrivain
avec le plug-in absent et vérifie le refus, les groupes et bus libérés,
la bibliothèque nettoyée puis une nouvelle opération explicite de test.
Le banc de mesure privé charge les inserts qu'il utilise par le même
chargeur. Compilation syntaxique sclang des scripts de test réussie,
mais leurs essais audio/scsynth réels restent à la CI. Aucun test
matériel, ni garantie temps réel ni nouvelle admission DSP revendiqués.
Export réel supplémentaire ciblé sur le déplacement du constructeur
du limiteur : même `portableModel` avec cinq étages fixes, Compander /
CompanderD et limiteurs de durées structurelles 10 et 30 ms sur
les deux sorties, mêmes 37 fichiers `.scsyndef`/`.controls` (156 959
octets) générés avant/après, bit à bit. Cela couvre la capture des
constantes par `def.func`, sans rejouer les exports inchangés.

### ARC-boot — preuve de fusion du lot des sorties et bancs à la demande

La PR #358 est fusionnée : `d9676e7690c4b5c76865ab28f418dc4003040169`,
HEAD `ab0ffb669748d7c3e5333d5dbe9673601ea5fef6`, merge réellement
checkouté `2d81acca2c8ea7594665b28159ee1f2db7eeedee`. Deux comparaisons
finales vides, ancêtre HEAD, arbre final/testé identique.
CI 52518630752/52518630782 : neuf checks applicables réussis, moteur
Windows 652/5 ignorés/0 échoué dont le refus de l'écrivain réel,
lecteur Faust Linux, portable (transitions 0), empaquetage et smoke
Debian/Ubuntu réussis, Qt ignoré par filtre. Revue Codex propre sur le
HEAD exact, aucun fil ; [preuve](https://github.com/timox/SCMixer/pull/358#issuecomment-8185414489).
Artefact portable CI 18142624030 digest
`03be89935ba076aaf14c603371f662d7925f39b86446330da60fa6744643d266`,
téléchargement et manifeste vérifiés par la CI ; pas d'essai matériel.

Les six SynthDefs de bancs n'ont pas de lecteur au démarrage. Elles
utilisent désormais les mêmes fabriques et `~mxLoadDefs` que les autres
étages. Le banc de compression charge uniquement sa source et sa sonde
ainsi que le compresseur existant. Le banc EQ charge le bruit rose,
la méthode demandée et le moniteur ; l'autre méthode reste absente.
Aucun changement des six traitements : sérialisation des six SynthDefs
avant/après strictement identique (3 561 octets au total).
SC 3.13 stock, cinq passages alternés, construction et sérialisation
des définitions de boot : 14 -> 8, 66 677 -> 63 116 octets,
40/40 identités bit à bit des huit définitions conservées.
Médianes 242,038 -> 245,530 ms (dispersion 238–250/235–269 ms),
aucun gain temporel établi ; nombres/octets réellement comptés,
pas de mesure CPU audio ni de promesse de temps réel.

Le démarrage du banc EQ renvoyait running même sans confirmation
des vrais nœuds. Pilote local réel sclang (réponses de scsynth
simulées, pas de serveur audio) : baseline zéro requête de groupe,
zéro attente de synchronisation, état running et réservations 260 -> 264.
Candidat : préparation des deux vrais nœuds en pause, confirmation
du groupe, seulement ensuite création du moniteur en pause à sa
position existante, confirmation du groupe de sortie puis activation
des trois nœuds dans un bundle unique. Aucun moniteur actif avant
confirmation de la chaîne. En cas de processeur absent : une seule
requête, refus, aucun moniteur créé, état stopped, bus 260 -> 260.
En cas de moniteur absent : deux requêtes sur les deux groupes,
refus, bus 260 -> 260. Sélection de méthode existante :
`~mxInstallStage` remplace `Synth.replace`, garde l'ancien
processeur si le candidat manque et ne publie pas les nouveaux réglages.
Le pilote inspecte les messages réels `/s_new` et `/n_run` de
`Server.makeBundle(false)` ; le cas de remplacement refusé conserve
l'état et l'objet précédent, la définition non confirmée est retirée.
Pas de mécanisme de réparation/reprise automatique.

Les tests existants `tests/sc/benches.scd` retirent la définition
réelle côté scsynth après son chargement (`/d_free` puis `/sync`)
pour les deux refus distincts, vérifient groupes/bus/définitions et
état stopped, puis démarrent explicitement le banc normal. Ils
vérifient également le remplacement refusé, la conservation de
l'ancien nœud et le retour effectif à la première méthode.
Compilation syntaxique sclang réussie, cinq tests API du banc verts
localement ; la qualification scsynth réelle reste à la CI.
Références : SC 3.13 `Node.sc` (newMsg, runMsg, Synth.replace) et
`Server.sc` (makeBundle), `Server Command Reference`
(/d_free, /g_queryTree.reply). Aucun nouveau DSP, catalogue,
contrat API, traitement Faust ou SDK modifié ; aucune livraison VST3.
La matrice demeure sur son chemin historique.

### Matrice : confirmer le basculement avant de libérer l'ancien graphe (29/12)

La PR #359 est fusionnée : `819389bdf3d7f93bc86740910d6fbac2a3c1c888`,
arbre `fe08e76a4e067f0e951c0b92302846a5918e869d` identique au merge testé
`6b0f7ddd826dd81d05067f6b848c83b318846d04`. CI Windows 52520506161
(652 réussis, 5 ignorés, zéro échec, banc EQ réel), Linux 52520506189,
9 checks applicables, revue sans constat sur la tête, aucun fil ouvert.
[Preuve](https://github.com/timox/SCMixer/pull/359#issuecomment-8185722910).

Quatre contre-épreuves sclang 3.13 (vraies commandes OSC produites par
`Server.makeBundle(false)`, réponses serveur simulées) :

- refus des nouveaux nœuds avant basculement : l'ancien chemin envoyait
  quand même une réactivation et une écriture du gain de sortie. Après
  correction : zéro commande sur les anciens nœuds/écrivains ;
  la définition déjà enregistrée reste présente ;
- première matrice refusée : les trois groupes créés restaient présents.
  Après : racine et groupe physique libérés, racine/source/physique à nil,
  définition nouvellement ajoutée retirée, allocateur inchangé (266→266) ;
- refus après basculement : l'ancien ordre des bus a,b restait remplacé
  par b,a. Réutilisation de la requête réelle `mxQueryStageGroup` pour
  mémoriser uniquement l'ordre serveur avant déplacement et le rétablir
  sur refus, sans état miroir persistant ;
- perte de réponse lors du sync final : l'ancien code libérait aussi
  le nouveau nœud après avoir détruit l'ancien, gardant une signature
  obsolète. La signature, les niveaux et les nouveaux nœuds confirmés
  sont maintenant conservés avant la libération ; l'erreur est propagée
  à la transaction appelante.

Le chemin existant de chargement des définitions construit `mx_lane_send`
uniquement quand une matrice a des arêtes. Une matrice vide ne crée ni
groupes ni définition ; le retrait de tous les bus/arêtes libère ses
groupes. Cinq alternances de construction/sérialisation sclang :
8→7 définitions au démarrage (63116→62619 octets), 35/35 identités des
définitions conservées ; les 497 octets de `mx_lane_send` restent
strictement identiques. Médianes 161,065→148,976 ms, dispersions
149–166/140–191 ms, pas de gain de temps démontré.

81 tests de contrat/API locaux réussis et 29 tests API lanes sur le
fichier de base exact réussis (le premier passage de ce fichier local
ancien échouait à l'import de Lanes). Analyse syntaxique des tests
contrôles, wirebufs, isolation et matrice, ESLint/Prettier verts ;
le test VST externe historique ne peut être analysé sans sa classe
VSTPlugin locale absente. Le banc de matrice existant est raccordé à
la suite d'intégration et vérifie les niveaux réels historiques,
les groupes/allocations, le refus avant et après basculement et la
perte de réponse après un sync réel (erreur volontaire).
CI scsynth nécessaire : les contre-épreuves locales ne sont pas un
test live, ni une mesure de décrochage ou de latence matérielle.
Pas de modification DSP, catalogue, traducteur, API ou SDK ; aucune
livraison VST3.

### Couloirs : distinguer préparation, bascule et libération (29/12)

La PR #360 est fusionnée : `5448ca7ae3c2b34904c3712ff06b38082c599675`,
arbre `7b944d51d9d4bb68605c1dfc4c6261156a9d6004` identique au merge testé
`aff656d69e6eabb010cf975f03242001da84b91b`, CI 52523156988/52523156962,
neuf checks applicables, moteur 653 réussis/5 ignorés/zéro échec dont
la matrice réelle, portable transitions 0 et manifeste exact. Revue
propre sur le HEAD, aucun fil. [Preuve](https://github.com/timox/SCMixer/pull/360#issuecomment-8186137000).

Trois contre-épreuves distinctes sur `~mxLaneInstall` (sclang 3.13,
messages OSC réels produits avec les primitives SC, réponses simulées) :

- Préparation refusée : ancien nœud 1202 réactivé inutilement avant
  correction ; candidat 1000 seul libéré après, allocations précédentes
  [260, 262] inchangées.
- Réponse de libération perdue : propriétaire encore référencé par 1202
  déjà libéré, candidat 1000 actif et bus privé ancien 260 non libéré.
  Après : propriétaire 1000, allocations effectives [262, 264],
  bus 260 libéré, erreur propagée.
- Enregistrement repris : ancien bus 260 restauré, mais sans retour
  de la position de 1203 devant 1202. Après : position et bus rétablis
  dans le même bundle, ancien programme conservé et candidat libéré.

Le propriétaire de la référence live reste l'entrée `laneProgram`
du couloir. Réutilisation de la réponse de préparation
`~mxQueryStageGroup` pour relever l'ordre effectif avant déplacement
du seul enregistreur repris. Requête nécessaire seulement si un
enregistreur est déplacé sans nouveau nœud candidat ; aucune réplique
persistante. Après bascule confirmée, publication du programme et de
ses points de commande puis libération des seules anciennes ressources.
Les échecs restent explicites. Le relevé du serveur et les primitives
`Synth.newMsg`, `Node.runMsg`, `Node.freeMsg`, `/n_before`,
`/g_queryTree.reply` de SC 3.13 (Node.sc, Server Command Reference)
sont réutilisés ; allocateur existant `ContiguousBlockAllocator.blocks`
(Engine.sc), aucune formule ou définition DSP modifiée.

Tests ciblés dans le banc de couloir/enregistrement existant
`engine/tests/sc/source-defs.scd` : erreur injectée après réponse
réelle du serveur à la préparation, à la libération finale, puis à la
bascule avec enregistreur en cours, conservation des nœuds, ordre,
bus, allocations, fichier et mesure du signal du programme confirmé.
Les scripts SC modifiés sont analysés localement sous sclang 3.13.
Le test réel scsynth Windows doit réussir en CI ; pas de serveur audio
local (JACK indisponible), pas de mesure de latence ou de gain CPU.
Aucun lecteur, SDK, modèle, catalogue, traducteur ou DSP de fabrication
modifié ; aucune livraison VST3.

### Couloirs : initialiser les départs du nouveau mix avant activation (29/12)

La PR #361 est fusionnée : `1811e93a0a07dd706840312c5749fcb6292ac7e4`,
HEAD `3c2ac8667ab24d24326f891303d0a29e96bc418b`, merge réellement
checkouté `59283708f0ba81bb8e989e406c20006299d9caeb`, deux comparaisons
finales vides, ancêtre HEAD, arbre final/testé identique.
CI Windows 52525584443/Linux 52525584433 : neuf checks applicables,
moteur 653 réussis/5 ignorés/zéro échec, cas réels de refus et
enregistrement réussis, portable transitions 0 et manifeste exact.
Revue propre sur HEAD, aucun fil. [Preuve](https://github.com/timox/SCMixer/pull/361#issuecomment-8186483376).

Le propriétaire des départs Master/Cue est le modèle de session
(`lane.destinations`, `monitorSends` et `laneSends`). Au remplacement
de la source, le diff des gains ne détectait pas de changement, alors
que `~mxCreateSource` construisait un nouveau mix avec les valeurs par
défaut du SynthDef (masterSend=1, cueOverride=-1). À la création et à la
restauration, les valeurs étaient envoyées après la création.
Reproduction avec le vrai modèle et le vrai générateur JS :
départ Master -12 dB et Cue -6 dB, déplacement de 1–2 vers 3–4.
sclang 3.13, messages `/s_new` réels du groupe candidat suspendu,
réponses serveur simulées : avant, Master 1 et Cue override -1 à
l'ajout et au remplacement ; après, 0,25118863582611 et
0,50118720531464 aux deux opérations. Le niveau Master n'est plus
initialisé 12 dB au-dessus du réglage. Ces valeurs sont issues du
même calcul Float32 déjà utilisé pour les contrôles live ; aucune
nouvelle formule, aucun état miroir, aucune modification du DSP.

Réutilisation du contrat SC 3.13 `Synth.newMsg` dans Node.sc et
`/s_new` (Server Command Reference), de `~mxCreateSource`,
`~mxControls` et `~mxForDef` (graph.scd). Les arguments sont fournis
au même nœud mix en pause avant le fondu existant.
Le chemin `~mxSetLaneSends` reste réservé à une variation effective
sur un nœud conservé. Création, restauration au boot, preset et
rétablissement transmettent les départs lors de la construction ;
chaque source reconstruite évite ainsi l'ancienne commande
supplémentaire `/n_set` + `/s_get` après création (comptage des
commandes, pas mesure de temps). Les changements de sidechain et
les liaisons de vumètres ne sont pas modifiés.

Tests locaux du contrat et API ciblés : 13/13 commandes, 72/72 API sources et moteur
sur les fichiers de base exacts (première exécution avec deux fichiers
de tests anciens écartée), 2/2 parcours départs et preset après extension
des assertions (démarrage, déplacement, refus avec rétablissement,
annulation, preset). Format/ESLint ciblés verts. Le banc de fondu
existant mesure désormais le déplacement largeur 2 vers 3 avec
Master à demi-niveau et Cue indépendant, et vérifie les contrôles
du vrai nœud candidat. Syntaxe sclang vérifiée ; scsynth Windows
réel reste à la CI. Pas de mesure de latence ou de CPU, aucune
qualification matérielle, aucun DSP/catalogue/SDK de fabrication
modifié et aucune livraison VST3.

La PR #362 est fusionnée : `854a62b251dd5c1e4bce118e9454007b55a5171f`,
HEAD `6d91dfdf77baf9362969235160a30f17f4ce4463`, merge testé
`d7dafb5b7131a024531efdae0d1725337eb67ba1` (arbres strictement identiques).
CI Windows 52528307625 et Linux 52528307616 : neuf checks applicables
verts, Qt ignoré par filtre, 653 tests moteur réussis, 5 ignorés,
aucun échec, y compris le vrai test de graphe SC (fondu et départs 2→3).
Artefact portable CI 18148582590, empreinte ZIP vérifiée
`0cc31dd30d31454b9296ddac29147cb654f07701e4a33ac857460df78132de82`,
transitions 0 et commit exact dans le manifeste. Revue propre au HEAD,
aucun fil.

### Liaisons natives des vumètres : uniquement si les nœuds ou les destinations changent

Un renommage de source sans changement de routage, avec un spectre
demandé, envoyait encore une commande à sclang contenant
`~mxLinkNativeMeters` et `~mxLaneSpectrumSet`. La première reconstruit
le dictionnaire indexé par les nodeID des nœuds de mix et des writers
de sortie ; la seconde repositionne les sondes et confirme leur
placement par `~mxSync`. Aucun de ces objets ne change lors d'un
renommage.

Le générateur existant compare ses liaisons dérivées des deux sessions
et réutilise la condition de reconstruction des sources. Il transmet
les liaisons au démarrage, après création/remplacement d'un mix (nodeID
différent), après retrait, ou modification des destinations effectivement
adressées. Le writer de sortie est construit au démarrage et le mix
d'une source ne peut être recréé que par `~mxCreateSource`
(`graph.scd`). Aucun cache, registre ou nouveau protocole. Les niveaux
et les routes sidechain/matrice conservent leurs traitements existants :
ce lot ne supprime pas les commandes de matrice ni de sidechain.
Une mutation audio continue à repositionner les sondes selon le chemin
existant.

Reproduction avec le vrai moteur API, ses sessions et sa file de
commandes (réponses sclang simulées) : A → B, même point d'analyse,
1 → 0 commande sclang. Le test existant de spectre échoue sur le
nombre de commandes avant la correction (4 au lieu de 3 au total)
et réussit après. Les assertions existantes de départs vérifient
aussi les liaisons après démarrage, déplacement, rétablissement,
permutation Master/Cue et retrait. Après sourdine, la mise à jour
du spectre reste confirmée ; seul le dictionnaire inchangé n'est
plus reconstruit. Suites ciblées : 119/119 (commandes, couloirs,
spectres, sources, moteur), format et ESLint verts. Pas de mesure
CPU, temps réel ou matérielle ; aucun DSP ni contrat de fabrication
modifié.

La première CI Windows 52530289294 (job moteur 162521769603,
650 réussis, 3 échoués, 5 ignorés) a mis en évidence trois essais
de rétablissement qui modifiaient uniquement `session.outputs`,
une vue dérivée sans mutation du couloir, en injectant une
commande `~mxOutputApply` vide à la place du plan réel. La commande
inutile de liaison masquait l'absence de plan inverse.
Reproduction locale du fichier exact : 3 échecs au même emplacement.
Le test utilise désormais `setOutputStage`, comme la route officielle,
pour insérer réellement le limiteur existant dans Master ; le plan
effectif propose sa création, le rétablissement restaure le plan
précédent (keep sans limiteur) et confirme `~mxSync`. Les trois cas
conservent leurs assertions de conservation de session enregistrée
et d'état moteur ; deux commandes exactement, aucune liaison de
vumètre superflue. 5/5 du fichier existant après correction,
format et ESLint verts. Seule la mise en situation du test est
corrigée, aucun changement du runtime depuis la première tête.

Fusion de [#363](https://github.com/timox/SCMixer/pull/363) vérifiée :
`4b934ebc1dcc96a01bd9d082040d864b21053da1`,
HEAD `717106702a031b355afbfa147cd9fd71a647ebdd`,
base `854a62b251dd5c1e4bce118e9454007b55a5171f`,
merge synthétique `87fd5097af27f36fd731a37bd3b422c0fa7a2ed2`.
Deux comparaisons de l'arbre final avec le synthétique sans différence,
ancêtre commun HEAD, merged=true sur main. CI 52531698656 et
52531698649, neuf checks applicables verts ; moteur Windows 653
réussis/5 ignorés/0 échoué, Qt ignoré par filtre, console autonome
transitions écart 0 et manifeste exact (artefact 18148992557,
SHA256 ZIP 9170448100c0cec556b85498630f017ddad461c07aae752bc94fa5a969c57ba6).
Revue Codex propre sur la tête, aucun fil.
[Preuve](https://github.com/timox/SCMixer/pull/363#issuecomment-8187490167).

### Routage live : commandes de clé et de matrice nécessaires

Deux commandes restaient déclenchées sans changement effectif par
`laneSendCode` : la liaison du bus de clé par `~mxSidechain` et
la transmission du plan de matrice par `~mxApplyMatrix`.
La première modifie le contrôle `keyBus` du compresseur d'entrée
effectivement présent ; la seconde résout les indices de bus privés
et compare la signature des nœuds de matrice dans sclang.

Le générateur compare désormais le plan avant/après, sans conserver
un autre état. La condition existante `sourceNeedsRebuild` indique
aussi les sources dont les bus ou nœuds peuvent changer : elle est
partagée pour les départs, les liaisons de vumètres, la clé et la
matrice. Une clé est envoyée si elle change, si le compresseur est
créé ou si l'une des deux sources change de bus. Retirer un
compresseur ne déclenche pas de commande sur le nœud absent ;
sa réinsertion réaffecte la clé conservée dans le couloir.
Le plan de matrice est dérivé par le même générateur uniquement
lorsque ses entrées utiles ou les sources reconstruites le demandent.
Un nouveau bus privé effectivement référencé impose l'envoi même
si les arêtes logiques sont identiques. La comparaison de la
signature réelle dans sclang est conservée : elle comprend les
indices effectivement alloués, que les sessions Node ne contiennent
pas. Pas de cache ni de deuxième calcul de routage audio.

Mesures sur le vrai moteur API, ses sessions et sa file de commandes,
avec réponses sclang simulées :

| Mutation | Avant | Après |
| --- | --- | --- |
| Renommer une source avec clé existante | Sidechain | aucune commande |
| Renommer un bus avec matrice et clé existantes | Sidechain + matrice | aucune commande |
| Modifier le gain d'une arête | Sidechain + matrice | matrice seule |
| Déplacer la source de commande | Remplacement + plan source + sidechain + vumètres | mêmes commandes |
| Déplacer une source sans arête de matrice qui sert de clé | Remplacement + plan source + sidechain + vumètres + matrice | mêmes commandes sans matrice |

Les deux tests API existants échouent sur les comptages avant
correction et réussissent après. Ils couvrent les réaffectations
de la clé lorsque l'une des sources est déplacée, le retrait et
la réinsertion du compresseur, la permutation et le rétablissement
des destinations, le refus d'une écriture de matrice (session
confirmée et commande inverse avec le gain précédent), ainsi que
les cas déjà vérifiés de démarrage et de retrait.
156/156 tests ciblés (commandes, couloirs, spectres, sources,
moteur et presets), 5/5 du test existant de rétablissement,
format et ESLint verts. La copie locale partielle ne permet
pas de qualifier la suite intégrale (tests hors périmètre
avec fichiers d'autres révisions et sclang absent) ; la CI
sur l'arbre exact est requise. Aucun changement scsynth/sclang,
DSP, SDK ou format de modèle ; aucun gain CPU ou temps réel
mesuré et aucune qualification matérielle revendiquée.

Microbanc du seul générateur JS `laneSendCode` sur les paires de
sessions réelles du pilote (Node 24.24.0, Xeon Platinum 8573C,
runner Linux partagé, non épinglé, 10 000 appels d'échauffement
par version et cas puis cinq séries alternées de 30 000) :
médianes en µs/appel, avant → après : renommage sans matrice ni
clé 18,28 → 18,59 ; renommage avec clé 11,05 → 11,66 ; renommage
avec matrice 14,38 → 17,13 ; gain de matrice 15,60 → 24,33 ;
déplacement d'une source référencée 10,43 → 17,91.
La comparaison et la projection ont donc un coût supplémentaire
côté Node sur ce banc ; le bénéfice démontré est la suppression
des envois et setters inutiles, pas un gain CPU du générateur.
La durée d'exécution dans sclang, le coût de la mutation complète,
le callback audio et les xruns ne sont pas mesurés.

### SCMixer #332 — correction des phases avant fusion

Les cinq échecs de qualification du pilote ont deux causes communes. SC_fftlib.cpp emploie une constante π arrondie en float puis calcule le sinus en double. Sur la deuxième trame gauche libre de Brume, 435 des 1 024 valeurs fenêtrées différaient avant correction, aucune après. Le changement de fenêtre seul permet à Brume de passer 11 cas sur 20. Le lissage de magnitude amplifie encore les différences de phase liées aux arrondis de la FFT directe.

La FFT directe utilise maintenant FFTW 3.3.10 en place comme scsynth 3.13 sous Linux. Les traitements restent en FAUST et la synthèse utilise PFFFT. Un plan partagé est créé avant le traitement. La première compilation d’un modèle spectral construit FFTW en statique et inclut ses sources dans l’archive. Aucun chargement de bibliothèque FFTW au démarrage de l’export.

Sur Linux x86-64, GCC 14.2, FAUST 2.79.3, 48 kHz, blocs de 64, les six inserts compilés passent chacun les 20 scénarios de [sc-vst-eight.json](sc-vst-eight.json). Les commandes et les entrées stéréo sont rejouées sur 96 000 trames avec vidange du tampon de 64 trames. Le seuil RMS relatif reste à 10⁻⁵. Le pire score est de 3,322 × 10⁻⁶ sur l’impulsion de Brume. Le test de provenance rejette désormais toute comparaison en échec. La comparaison numérique porte sur cette plateforme et ce plan FFTW. Les autres processeurs et versions de scsynth peuvent employer des plans différents.

## Bibliothèque VST3 et commandes X/Y

Branche `codex/vst3-bibliotheque-xy` sur f9d12cb. [Relevé de la bibliothèque](../vst3/audit-bibliotheque.md).
Le catalogue du moteur reste l’autorité pour les DSP insérables. LaneView sélectionne un transit par défaut et expose les commandes X/Y locales.
Le test API vérifie chaque insertion et le graphe. Le banc Qt isolé couvre la recherche et les axes Faust. La qualification sonore individuelle reste ouverte.

## Circuits, sessions et écoute VST3

Branche `codex/circuits-session-ecoute` après la PR #374. Voir [le parcours](circuits-ecoute.md), [l’écoute](../vst3/ecoute.md) et [les liaisons](../vst3/liaisons.md).
PresetStore détient la copie de travail et vérifie la version avant écriture atomique. La carte porte les traitements et leurs liaisons. Le graphe portable les applique par GraphValues. Le lecteur de test temporaire reçoit les entrées indépendamment de la session.

Références audio utilisées avec la base SCMixer f9d12cb : engine/src/contract/file-player.js (filePlayerDefinition et filePreparationDefinition), portable/Graph.h (Executor::process) et Faust 2.95.5 architecture/faust/dsp/dsp.h (dsp::compute, buffers séparés). Les deux lecteurs locaux réutilisent ces définitions. Le flux duplex fournit des blocs bornés au même exécuteur. Le banc test_audition.py vérifie 12 800 trames, la clé externe et la parité fichier/entrée. L’exécution PortAudio avec ALSA virtuel ne qualifie pas le matériel Windows. Les outils de compilation de développement sont nécessaires.

### Variable globale VST3

Le catalogue décrit une macro de 0 à 100 % à signal inchangé. Chaque instance
conserve son identité de paramètre dans le graphe existant. Les liaisons de
GraphValues.h appliquent les variations aux cibles. Le test circuit-model couvre
deux variations opposées et la relecture. Le rappel et l’automation en hôte
restent à qualifier.

### Suivi des PR #374 et #375

La [PR #374](https://github.com/timox/SCMixer/pull/374) porte la bibliothèque. La [PR #375](https://github.com/timox/SCMixer/pull/375) ajoute le parcours et corrige les cas de perte du brouillon, de sauvegarde concurrente, de décrochage PortAudio et de délai de compilation. Le test du superviseur Linux vérifie la disparition du compilateur et de son enfant. Le test d’écoute injecte les deux avertissements PortAudio et un refus du graphe.

Le banc de lecture de la #375 a échoué sur un départ Link expiré. Dans Ableton/link fd3cc125, Link.ipp (commitAudioSessionState) date le changement à la microseconde réelle et link/Controller.hpp (selectPreferredStartStopState) exige une date strictement croissante. Les commandes simulées consécutives du banc sont désormais séparées d’un tic de cette horloge. Le contrôle des allocations est local au fil de rendu, car les autres fils de Link peuvent allouer en parallèle. Le lecteur de production reste inchangé. Le banc natif a réussi vingt répétitions Linux après correction.

### Intégration #376

Le contrôle de la [PR #376](https://github.com/timox/SCMixer/pull/376) distingue un brouillon absent confirmé par NOT_FOUND d’une perte de transport. Une erreur réseau conserve la carte, son identifiant et le dialogue pour réessayer. La commande « Quitter sans le moteur » avertit que le nettoyage reste sans confirmation. Le moteur communique par défaut sur la boucle locale 127.0.0.1, sans accès Internet. Le test Qt couvre les deux chemins.

### Écoute directe des circuits VST3

Le brouillon de circuit fait autorité. Le moteur adapte son graphe portable dans
`engine/src/sc/circuit-audition.js`. SuperCollider joue les deux lecteurs dans un
groupe temporaire avant le Master. Référence SuperCollider 3.13, Buffer.cueSoundFile,
VDiskIn et Server.makeBundle. Les modules du catalogue utilisent l’architecture
`supercollider.cpp` de Faust 2.95.5 lors de l’assemblage de SCMixer.
Le client Qt ne lance plus de processus de compilation. Essai Linux sur JACK
virtuel avec deux WAV, LowEnd, compresseur et LPF, coupure de la commande et arrêt.
La sortie physique et le rappel dans un hôte Windows restent à qualifier.

### Navigation pendant la conception des circuits

Sur la base 93f6afe, la barre spécifique aux circuits masquait les familles et les espaces personnels. Elle empêchait notamment de rejoindre Diagnostic pour démarrer SuperCollider. La maquette 10 Couloirs et les règles de navigation ont été vérifiées. La correction réutilise la barre commune et le panneau Moteur existant.

- `MixerWindow.qml` conserve le circuit et la disposition. `OngletsEspaces.qml` renomme uniquement le libellé Couloirs en Circuit. L’accueil et le menu SCMixer ouvrent le même panneau Moteur, y compris si celui-ci est replié ou détaché. La prise Master reste disponible dans Session.
- `EngineBar.qml` répartit les commandes sur plusieurs lignes quand la navigation manque de place. Les tests à 320 et 355 px reproduisaient la disparition du sélecteur avec une prise active.
- `tst_espace.qml` vérifie les sept familles, les deux cibles, la reprise, l’accueil, un espace personnel et la fenêtre détachée. Le clic sur Démarrer émet une seule commande avec une ressource simulée. La navigation seule ne démarre pas le moteur.
- Les outils de mesure par câble, de détection de tempo et de rendu du mixeur restent spécifiques à sa session. La préécoute du circuit utilise ses propres bus. Aucun changement de DSP ou de pilote. Test Qt hors écran, sans validation physique ASIO.

### Dosage Wet/Dry dans le couloir

SuperCollider 3.13.0 définit le fondu linéaire à deux entrées dans `SCClassLibrary/Common/Audio/Pan.sc` et `HelpSource/Classes/LinXFade2.schelp` (LinXFade2). Les deux gains complémentaires conservent le niveau de deux signaux identiques au centre. SCMixer réutilise le prélèvement du sélecteur A/B puis la somme pondérée de `engine/sc/lane-splitters.scd`. Dans le graphe portable, `Graph.h` applique les deux gains de Sum aux mêmes bus. Le contrôleur transmet le pourcentage au moteur, qui dérive les deux gains ensemble. Aucun effet n’est dupliqué. Le point direct occupe un bus privé de la largeur du couloir.

Essai scsynth hors ligne, WAV flottant à 48 kHz, quatre canaux. L’entrée vaut (2, −2, 3, −3). Après copie et inversion de la première paire, les valeurs mesurées sur le premier canal à 0 %, 25 %, 50 % et 100 % Wet sont 2, 1, 0 et −2. Le deuxième canal donne les valeurs opposées et la seconde paire reste à (3, −3). Aucun test de latence sur matériel externe.

### Commandes du graphe dans l’atelier graphique

Le dosage Wet/Dry est une valeur unique en pourcentage. Le lecteur et le moteur portable en déduisent les deux gains complémentaires. Le contournement rétablit 100 % Wet sans écraser la valeur. Le sommateur de branches garde ses gains indépendants.

Dans un circuit VST3, l’entrée expose un seul interrupteur Sidechain. Comme pour un bus auxiliaire inactif dans le processeur VST3 de SCMixer-Builder au commit `6eefce98` (`Plugin.cpp`, traitement des pointeurs d’entrée), la coupure fournit du silence. `Graph.h` met à zéro la copie privée des deux canaux avant la lecture des détecteurs. L’écoute utilise le lecteur de clé de `engine/sc/circuit-audition.scd`. Les anciens modèles à couloir hôte unique conservent leur contrat de bus.

Le banc `test_host_graph.cpp` exécute deux branches sur dix transits à 44,1, 48 et 96 kHz. Blocs de 64, 17, 1 et 29 échantillons, entrées et sorties en place, canal auxiliaire manquant, bus absent, coupure et reprise, puis dosage Wet/Dry et contournement. Écart absolu maximal mesuré de 0 avec et sans bus auxiliaire. Ce banc ne charge pas de plugin dans un séquenceur.

### Reprendre les points Wet/Dry

L’inspecteur déduit les deux limites du programme confirmé du couloir, y compris les traitements contournés masqués. La référence Dry est la sortie précédant le premier effet. Le sélecteur suit le dernier effet. Le moteur valide la référence dans le même couloir et applique les déplacements avec la révision du couloir. Le remplacement d’un effet auquel Dry était attaché réaffecte la référence dans la même transaction. Aucun changement de formule audio.

Le test de circuit vérifie le refus de deux prises confondues, le déplacement de Wet, la modification de Dry et le remplacement successif des deux effets. Après relecture, le prélèvement reste entre les effets, la somme après le second et le dosage à 37 %. Le test Qt hors écran vérifie les deux commandes de l’inspecteur.

## 31 décembre 2026 — Unification de la fabrication et étape Compilation

Décisions utilisateur : conserver le graphe, l'atelier graphique et les
standalones à côté des VST3 natifs Steinberg ; CLAP hors périmètre. Une seule
autorité de fabrication dans SCMixer, sans migration progressive des
exécutables distribués. SCMixer-Builder conserve ses versions, modèles
publiés et preuves historiques jusqu'à qualification du remplacement.
Liberté audio : aucun traitement implicite, inconnu ou caché ; un limiteur
choisi, explicite et paramétrable est admissible.

### Plan de travail et dépendances

| Lot | Périmètre | Condition de passage |
|---|---|---|
| 1 — Regroupement de la fabrication | Reprendre le générateur Studio VST3 de Builder, les outils de distribution et de mesure utiles ; réutiliser le workflow standalone et ses scripts. Conserver les produits historiques et leur provenance, sans les recompiler à domaine de paramètres différent. | Qualification des deux cibles depuis une seule révision. Validator Steinberg sur le vrai plugin et installateur Windows. Le premier sous-lot reprend le générateur VST3 et ses fixtures, sans basculer la destination ni distribuer de produit. |
| 2 — Plan et contrat uniques de fabrication | Graphe, valeurs, maquette, révisions et options explicites (réutiliser portable-graph, portable-values, portable_defs, graph_data, compile-options.json, build.json). Un seul plan et une validation à la frontière de confiance ; dépendances résolues avant génération. Conserver le mode dépôt privé via un appelant minimal au workflow canonique épinglé, aucun envoi public implicite. | Tests de contrat déplacés dans la CI ; pas de double compilation ni de validation miroir. Manifestes et profils cohérents, SHA et empreintes des artefacts. |
| 3 — Étape Compilation dans l'interface | Remplacer les raccourcis opaques Exporter/Builder par une étape de l'atelier. Réutiliser la commande model/build, le réglage de destination, l'association des artefacts et les diagnostics ; compléter les données manquantes au contrat. | Tests Qt de navigation, état, erreurs, identité et confidentialité ; tests de commande unique. Après 1–2. |
| 4 — Bibliothèque Faust native | Réutiliser sources SC-DSP (Mix3, Low End), Direct/Acid existants et bibliothèques de compatibilité. Convertir une fois hors fabrication les définitions historiques restantes, garder les identités et réglages. | Parité numérique, transitions, phase, latence, profils ; arbitrage si les variantes personnelles ne peuvent être conservées. Après 2. |
| 5 — Écoute unique | Réutiliser Audition.h/.cpp, audition.py, Graph.h, GraphValues, lecteurs et routage ; abandonner l'audition SC après parité de l'écoute, des modulations et du signal livré. | Paramètres à chaud, source et auxiliaire stéréo, Master et monitoring, sans recompilation pour un réglage. Après 2 ; qualification finale avec 4. |
| 6 — Services indépendants de SC | Extraire les responsabilités utiles de ScEngine sans recopier son codec ; garder contrôles Faust MIDI/OSC, mesures, lecteur et Link existants. | Contrats de transport, événements, pilotes, sondes et CPU. |
| 7 — Exécution éditable Faust | Même graphe et exécuteur ; édition de topologie hors callback. Préserver VST externes, pistes et enregistrement, rendu, analyse/beat et variantes/diagnostic. | Démontrer les services et l'édition dynamiques, ASIO/TimoxVasio/PipeWire réels ; aucune perte fonctionnelle, pas de moteur secondaire livré. |
| 8 — Bascule et nettoyage | Intégrer la branche qualifiée, supprimer les chemins devenus morts, changer la destination par défaut, mettre à jour documentation/paquets. Builder en archive de maintenance uniquement après preuve. | Artefacts identifiés et essais réels DAW/standalone Windows et Linux selon cibles ; historiques accessibles. Aucun changement dans FaustCollision. |

Les lots sont des responsabilités de PR, pas des versions de production.
Une branche d'intégration isole la bascule. Les travaux concurrents sont
revérifiés avant chaque PR et avant intégration.

### Contrat de l'étape Compilation

Parcours : **Conception du circuit → Atelier graphique → Compilation**.
Le circuit détermine la cible et la topologie figée ; l'atelier ne change
que la présentation. Le moteur de fabrication indépendant de Qt consomme
le modèle exporté et son profil, non une seconde description du graphe.

- Afficher la cible, la plateforme, la destination et sa confidentialité,
  la révision du graphe et de la maquette, les versions et options réellement
  utilisées ainsi que le statut de la qualification. Ne proposer que les
  cibles/profils supportés ; pas de recompilation déclenchée par un changement
  de réglage, ni de remplacement silencieux d'un profil.
- Réutiliser les réglages GitHub, la commande de compilation et le menu
  d'association de build de MaquetteEditor/MixerPreview ; déplacer les
  commandes, ne pas maintenir deux interfaces de fabrication.
- Distinguer demande envoyée, exécution identifiée, file/en cours, résultat
  terminal, rapport de tests et artefact. Un HTTP 204 de dispatch prouve
  seulement l'acceptation de la demande, pas une compilation réussie.
  Exposer les journaux et erreurs à l'endroit de l'action.
- Le moteur/procédé de fabrication est propriétaire des faits ; l'UI
  consomme les événements existants ou une lecture demandée explicitement
  par l'utilisateur lorsqu'aucun flux d'événements GitHub n'est disponible.
  Pas de polling, retry, acquittement ni nouvelle lecture à la suite d'un
  événement. Ne jamais inventer un état de progression. Une nouvelle
  demande exige une action explicite après erreur.
- Associer le résultat aux identifiants de modèle, révisions, cible, commit
  et empreintes concernés ; une modification du modèle ne transforme pas
  l'ancien résultat en réussite du nouveau. La publication reste distincte
  et explicite, sans transfert automatique d'un modèle privé vers le public.
- La compilation n'est pas exécutée dans le processus graphique. Le choix
  actuel est de conserver Actions comme exécuteur et une commande de
  fabrication utilisable indépendamment ; ni deuxième compilateur local
  ni nouveau service de surveillance n'est introduit par défaut.

### Lot 1a — reprise du générateur Studio VST3

Source : SCMixer-Builder `b540a0f19d0feec666b39cd9369a72663d536dbf`
(`generator/`, `.github/workflows/vst3.yml`), base SCMixer
`20814bed7179ca6460c9d3bb2dbecef1cc213db6`.
Le générateur et les tests existants sont repris dans
`experiments/qt-faust/vst3/`. Il consomme `portable_defs.generate_dsps`,
`graph_data.write_graph_data`, `Graph.h`, `GraphValues.h`,
`MixerSurface.h` et `Probe.h` du checkout unique. Aucun deuxième
checkout SCMixer ni révision de sondes séparée. Le format d'identité du
VST3 et les traitements DSP repris ne sont pas modifiés.
Le SDK reste épinglé à `3cdf9ca5d1f5b1b21e0a86832aa4abe55607bd96`
et FaustCollision à `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`.
La dépendance à ce dernier est explicite pour les deux fixtures reprises :
la première est native, la seconde en a besoin. La résolution générale des
dépendances appartient au lot 2.

Le workflow ne fabrique que les deux fixtures historiques de CI (inserts
parallèles et circuit stéréo avec auxiliaire), sans sauvegarde de modèles ni
publication. Les modèles publics restent à importer après vérification de
leur provenance. Le banc de sondes indépendant du modèle et les tests de
staging passent dans la CI existante ; les refus de contrat sont exercés sur
le circuit stéréo, la vérification positive appartient à la génération.
Le SDK Validator et les tests d'intégration du plugin sont conservés.
Les rapports du pipeline Windows restent nécessaires ; aucune compilation
Windows, qualification matérielle, mesure de gain CPU ni validation DAW
n'est revendiquée dans ce sous-lot.

Essais locaux (Linux, Node 24.24.0, Python 3.12.16) : staging 2/2,
les deux exports de fixture et leurs contrats (validité + refus), sondes
C++ à 44,1/48/96 kHz, 57/57 gardes statiques desktop. Le premier sous-lot
n'expose pas encore le workflow aux modèles de production ; aucune
modification du réglage par défaut ou du dépôt Builder.
