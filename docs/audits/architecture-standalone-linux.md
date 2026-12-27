# Rapport de suivi — architecture SCMixer / TimoxVasio

**27 décembre 2026 — audit en cours.** Finalité : produire depuis SCMixer un standalone natif Linux et Windows sans fork de logique, sans traitement de secours et sans redondance. Les constats ci-dessous constituent un registre de suivi, non une attestation de conformité.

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
| ARC-03 | P0 | `portable/profile_data.py:42–128` reproduit le validateur JS ; un ordre inverse des sorties et sources a été accepté lors du test Python ; `graph_data.py:125–126` transforme `laneRecord` en Skip | Réutiliser le validateur et le plan existants aux frontières d'entrée ; refuser les opérations non prises en charge. [PR #257](https://github.com/timox/SCMixer/pull/257) : refus à la frontière JSON et ordre vérifié sans replanifier. Le validateur miroir reste à unifier ; refus en atelier à instruire, sans dupliquer le contrôle. |
| ARC-04 | P0 | `portable/portable_defs.py:43–110` (base) : paramètres non numériques → 0 ; échec du chemin biquad natif → seconde compilation FaustCollision, déclenchée pour d6 dans un journal du banc DJ | [PR #260](https://github.com/timox/SCMixer/pull/260) : chemin sélectionné avant compilation, refus en cas d'échec, une lecture des contrôles et sources ; compatibilité syntaxique Faust corrigée. Tests Linux OK ; qualification Windows et transitions ouverte. |
| ARC-05 | P0 | `.github/workflows/portable.yml` Windows 2022, `windows.py`, MinGW ; `portable-layout.js:348` exige .exe ; `portable-build.js` pas de cible OS ; `presets.js:255` seul artefact conservé | Définir fabrication native multi-OS sans dupliquer la logique du modèle. Nom et manifeste de l'artefact découplés du modèle. À traiter après ARC-01–04. |
| ARC-07 | P0 | 98 modules JS/MJS (espree), 343 imports relatifs : cycles `contract/lanes.js ↔ contract/schemas.js` et `session/session-model.js ↔ session/lane-steps.js` | [PR #261](https://github.com/timox/SCMixer/pull/261) : 336 arêtes, zéro SCC cyclique ; parse unique dans errors.js, composition du schéma des couloirs après Snapshot, retrait des deux z.lazy de contournement. 198 tests passés ; CI Windows/Linux verte ; analyse des dépendances de dossiers/C++ reste à qualifier. |
| ARC-06 | P0 | `portable/Audio.h:6,29` contient windows.h et HANDLE jusque dans Data ; `Audio.cpp:49`, `Driver.h`, `DevicePanel.h`, `Mix.cpp` mêlent primitives système et orchestration | Isoler IO/processus/notifications dans la frontière système existante ; garder le code DSP et le plan indépendants. À traiter. |
| EVT-01 | P0 | Standalone `Timox.h` GET automatique à 100 ms et à la réception de client.routing.changed ; `PortableWindow.h` GET après arrêt/erreur | Retrait des GET après publication, événement de refus consommé directement, bouton vérification seul GET de vérification ; test loopback adapté. Proposé #256, compilation Qt Windows à vérifier ; dépend de #164 pour le payload de refus. La sélection du pilote conserve sa lecture initiale d'information, distincte de la publication. |
| EVT-02 | P0 | `portable/Driver.h:237–249`, `PortableWindow.h:100–103`, `Timox.h:139–146` : réservation tardive puis jusqu'à 60 réinitialisations ASIO espacées de 50ms | Non supprimé isolément : la capacité annoncée à l'ouverture doit être fixée par un procédé unique en amont. Définir le contrat des clients de plus de huit entrées sans réinitialisation ni acquittement ; un nombre insuffisant doit refuser l'ouverture. À traiter avec TimoxVasio. |
| EVT-03 | P0 | SCMixer `timoxvasio-client.js:481–505` : reconnexion automatique et republication ; `desktop/src/ApiClient.cpp:23–26` GET d'état déjà envoyé par WS (`engine/src/api/server.js:165`), GET paramètres sur événement moteur | Distinguer interruption d'un flux et demande explicite ; supprimer lectures redondantes. [PR #258](https://github.com/timox/SCMixer/pull/258) : timer de republication supprimé, GET d'état Qt supprimé. Reconnexion du flux Qt et lecture du catalogue sur événements restent à instruire ; Qt Windows et moteur qualifiés en CI. |
| EVT-07 | P0 | `engine-process.js:310–315,573–605` déclenche applyRoutes sur routingReady ; `timoxvasio-client.js:412–428` GET et configuration.apply, :326–332 préparation de capacité soumise à une réponse | Distinguer déclaration et configuration, démontrer nécessité des deux traitements ; formaliser capacité avant ouverture, pas de GET déclenché par événement de publication. À traiter. |
| EVT-04 | P0 | TimoxVasio `src/wasapi_bridge_manager.cpp:135–190,503–535` ouvre/ferme/réouvre et relance pont ; `native_audio_manager.cpp:96–112` réouverture sur notification | Une préparation et une ouverture ; session en erreur jusqu'à nouvelle action, sans arrêter des routes indépendantes. Audit approfondi dans [#164](https://github.com/timox/TimoxVasio/pull/164), refactor bloqué par qualification COM/ownership du FIFO. Modèle single-open local identifié, non implémenté. |
| EVT-05 | P1 | SCMixer `runtime/process-registry.js:60–83` assimile corruption/IO à registre vide ; `engine-process.js:1247,1266–1278` erreurs de libération ignorées ; `desktop/src/ApiDocument.cpp:29–61` demandes perdues/rejouées | [PR #263](https://github.com/timox/SCMixer/pull/263) : seul ENOENT autorise un registre initial vide ; erreur IO/JSON/identité ou PID dupliqué refusés avant inventaire et écriture. Nettoyage et lectures restantes à traiter. |
| EVT-06 | P1 | TimoxVasio `src/vasio_driver.cpp:477–497,645–650` : substitution du régime de priorité et de l'exécuteur de nettoyage | Choix RT explicite ; analyser durée de vie du nettoyage avant de supprimer la seconde méthode. À qualifier. |
| DSP-01 | P0 | `portable/Graph.h:248–269,349–355,431–449` fondu dépendant de la taille de bloc ; SC A/B VarLag 20 ms, envoi 5 ms, bypass immédiat dans `scengine/player.scd:151–154` | Définir sémantique de transition unique en temps/échantillons ; refuser l'export d'une sémantique différente. Banc existant de transitions à compléter. |
| DSP-02 | P1 | `graph_data.py:200–201`, `sc_plan.py:27–30`, `build.py:48–50` reconstruisent tables/sondes pour deux exécuteurs | Abaisser le plan une fois pour le moteur retenu. À traiter avec ARC-01. |
| DSP-03 | P1 | `engine/sc/lane-spectrum.scd:4,81–91`, `viz.scd:3–23`, `vst-host.scd:4–19,187–198` : registres de présence parallèles à la bibliothèque ; sondes déplacées en série et toutes libérées lors d'échec | Réutiliser SynthDescLib global, déplacer uniquement les ancres modifiées ; erreur observable. À traiter. |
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

### Réutilisation des références libres et preuves

- ARC-03 : computeOrder existant et validate_graph, SuperCollider 3.13 SHA `31885032db394f4d2b7d39eaf90e17927383e39d`, `server/scsynth/SC_Group.cpp:65` Group_Calc, `SC_Graph.cpp:537` Graph_Calc parcourent l'ordre établi. Aucun code amont copié ; pas de généralisation sur les cycles SC. Conserver plan existant, refuser ordre invalidé. La validation miroir JS/Python reste un chantier.
- EVT-03 : état WS existant server.js et client TimoxVasio ; PipeWire 1.4.9 SHA `fd60e04525f3a04d90bf50085222e0cc9139b4a4`, `src/tools/pw-cat.c:672,728` on_core_error/on_state_changed : EPIPE/erreur/déconnexion interrompent le procédé. Pas de nouveau protocole. Une modification effective de session peut émettre une nouvelle déclaration ; ce n'est pas une reprise de la précédente.
- DSP-04 : SuperCollider 3.13 même SHA, `server/plugins/TriggerUGens.cpp:2374–2564` SendPeakRMS, next_a/next_k, SendNodeReply : mesure explicite avec consommateur ; garder Audio.cpp et points existants, pas de banque concurrente. Le benchmark réutilise la fixture test_graph.py.
- EVT-04 : TimoxVasio `src/wasapi_clock_host.cpp:85–118` modèle single-open déjà existant, PortAudio v19.7.0 (Pa_OpenStream/Pa_GetStreamInfo/Pa_StartStream, PaWasapi_GetFramesPerHostBuffer), Mixxx 2.5.0 `src/soundio/sounddeviceportaudio.cpp:339–385` même PaStream. En création 2 Open + 1 Start par pont (4 ouvertures pour 2 ponts) contre cible 1+1 (2 pour 2) ; décompte statique, non mesure d'un patch. Réutiliser le worker propriétaire pour allouer FIFO après Open et publier via ready existant ; pas de transfert inter-thread COM. Voir [rapport #164](https://github.com/timox/TimoxVasio/blob/codex/quick-fail-routing-20261227/docs/audits/quick-fail-2026-12-27.md). Pas de patch non qualifié ni nouvelle PR pour EVT-04.

### Prochain ordre de travail

P0 restant : EVT-02 (capacité ASIO établie avant l'ouverture ; ne pas supprimer la boucle en cassant les clients >8 canaux), EVT-04 (lifecycle WASAPI à qualifier), EVT-07 (déclaration et configuration du routage), ARC-01/02 (moteur et plan uniques, choix à qualifier et soumettre), ARC-05/06 (cible Linux et frontières système). Aucune revendication d'absence de décrochage, de gain d'insertion DSP complet ou de standalone Linux fini.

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

**EVT-02/07** : décision utilisateur : l'allocation dynamique de canaux au-delà de 8 est intentionnelle et ne doit pas être supprimée. Éliminer la boucle de réinitialisation ASIO sans exiger une configuration manuelle ni transformer un événement d'état en acquittement de publication. La négociation et le fait observable « capacité disponible » sont distincts de la déclaration des canaux effectivement ouverts. Modélisation interprojets en cours ; aucun remplacement arbitraire par 8 ou 256, aucun gain revendiqué avant mesure.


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

**Cible proposée à valider avant modification du contrat** : étendre la déclaration existante `client.routing.publish` pour porter, si l'ouverture n'a pas encore eu lieu, la capacité planifiée et l'identité du processus propriétaire (self ou prochain descendant scsynth). Réutiliser le registre de déclarations et le mécanisme de réservation existants, sans second registre/cache ; une consommation de réservation lie la déclaration au processus réel, avant d'annoncer l'attachement. L'événement réel d'inventaire `devices.changed` expose la capacité disponible, jamais l'acquittement d'une demande. Les buffers sont ouverts une seule fois après capacité effective ; capacité insuffisante, identité changée ou refus → erreur terminale. Le mode futur est explicite et non inféré de l'échec d'une publication attachée. Aucune nouvelle commande prepare, aucun renvoi automatique après le démarrage, aucun GET de vérification automatique. Conserver l'allocation dynamique au-delà de 8 (jusqu'à la capacité effectivement prise en charge), sans imposer 256 ni profil manuel. Pas de coexistence durable de deux procédés d'allocation.

Contraintes à qualifier avant implémentation : propriété PID + création, annulation lors de fermeture/fin du processus, détection des réservations ambiguës ou consommées, ordre d'installation effective avant signal, intégrité de liaison de la déclaration unique, et absence de réentrée sous le mutex du manager. Adapter les tests existants `application_profiles_api_tests.cpp`, `TestPublish.h`, `timoxvasio-client.test.js`, `api-sources.test.js`; un publish par ouverture, un init, un createBuffers, aucun GET automatique, refus sans création de buffers, capacité 10/16/256 et indices non contigus. Essai matériel Windows obligatoire. Aucun patch de ce procédé encore proposé.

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

### Protocole de benchmark des modèles Faust (suite)

Voir [le protocole de qualification](../../experiments/qt-faust/portable/BENCHMARK.md).
Le banc NRT DJ existant est distinct de la qualification du binaire distribué (#262).
Lot proposé : identité et conditions reproductibles du banc DJ, signal généré une seule
fois, empreintes et arguments réellement utilisés. Le calcul audio n'est pas modifié.
L'exploration via faustbench amont et la mesure du moteur réel de chaque modèle restent
à qualifier ; ARC-01 et la qualification ASIO/PipeWire restent ouverts.

Preuves locales du lot : 24/24 tests Python existants (profil, sélection du modèle,
catalogue) après récupération des fixtures du dépôt, syntaxe Python et diff --check OK.
Le contrôle du manifeste et du stimulus partagé est exécuté avec les processus audio
simulés. NumPy 2.3.5, Python 3.12.16 : préparation du signal de 12 s, sept essais
alternés 2 contre 1 génération, médiane 42,357 → 18,634 ms ; 1 génération supprimée.
Il s'agit du coût de préparation du banc, pas du CPU DSP. Aucune exécution Faust,
scsynth ou ASIO/PipeWire de ce lot (outils et matériel absents) ; qualification Windows ouverte.
