# Restructuration du bureau Qt

## Lot 0 · Référence visuelle

Référence de travail locale du 3 décembre 2026 : `57ada86`, dérivée de `59424f8` et incluant les évolutions locales affichées lors de l’audit. Le commit de l’analyse initiale est `0bfcde7`. Les branches des lots peuvent être relues à partir de cette base. Le commit de référence conserve aussi les changements antérieurs du moteur ; le lot 0 porte exclusivement sur le bureau.

### Reproduire

Depuis `desktop`, exécuter `cmake --preset mingw`, `cmake --build build\mingw`, puis `ctest --preset mingw`. Sur la machine de référence, définir `QT_PLUGIN_PATH=C:/Qt/6.12.0/mingw_64/plugins`, `QML_IMPORT_PATH=C:/Qt/6.12.0/mingw_64/qml`, `QT_QPA_FONTDIR=C:/Windows/Fonts` et ajouter les répertoires binaires Qt et MinGW au PATH. Les deux tests graphiques nécessitent les plugins de plateforme de Qt.

Depuis la racine du dépôt, après installation des dépendances du moteur et compilation du bureau :

```powershell
node desktop/tools/capture.mjs desktop/captures/controle
pwsh -File desktop/tools/compare-captures.ps1 desktop/captures/reference desktop/captures/controle
py -3.12 desktop/tools/inventaire.py
```

Le parcours lance le service HTTP/WebSocket du dépôt avec le faux sclang des tests et les trois sources de la fixture. La lecture du routage matériel est servie par une fixture sur un second port local éphémère. Le bureau utilise son point d’entrée habituel `scmixer.exe --capture` en rendu logiciel à échelle 1.

### Inventaire avant migration

| Indicateur | Copie locale |
|---|---:|
| Imports de Theme.js | 60 fichiers |
| Occurrences de couleurs hexadécimales entre guillemets hors Theme.js | 33 dans 8 fichiers |
| pixelSize littéraux | 10 dans 9 fichiers |
| Police littérale de Canvas | 1 |
| Rayons littéraux | 60 dans 37 fichiers |
| Appels HTTP dans QML et JS via client, Api ou api, getLatest inclus | 49 dans 21 fichiers |
| Occurrences de /api/ en QML ou JS, commentaires inclus | 76 dans 23 fichiers |
| Gestionnaires onResponseReceived | 13 |
| Clés du switch de sélection de page | 13 |
| CurveMath.cpp | 376 lignes, 9 méthodes publiques et 1 auxiliaire |
| Contrat OpenAPI | 54 chemins, 65 opérations |

La carte locale ajoute notamment 21 couleurs pour les sept pastilles. Le nombre de gestionnaires compte les déclarations, indépendamment de la manière dont chaque vue filtre sa réponse. Les champs Basic, les caches de vues, les libellés spécialisés et l’expression régulière d’identification de cible restent à traiter dans les lots suivants.

### Vérification

Les sept suites CTest ont réussi sur les sources de référence. Deux parcours du même binaire ont donné 22 images de 1440 × 860 chacun, toutes conformes au seuil de 0,1 % par image. Une image absente, une dimension différente ou un nombre de pixels différents strictement supérieur au seuil fait échouer le comparateur. Les aléas de texte (horodatage du journal) peuvent varier sous ce seuil.

Le parcours actuel ne traverse ni le lissage ni l’explorateur de graphe. Les captures n’attestent pas le rendu de ces vues. L’ajout du lissage au parcours est prévu au lot 3.

## Lot 1 · Thème en rôles

La palette locale Ardoise sert de source aux cinq familles de jetons de `design/tokens.json`. Le générateur Node reproduit `qml/theme/Theme.qml`. Il conserve les noms historiques, les objets de navigation, les fonctions de formatage et les rôles ajoutés pour la refonte. Les 60 imports du script ont été migrés vers le module statique SCMixer.Theme. Les quatre Canvas se redessinent lors d’un changement des propriétés du thème employées pour peindre. Le module SCMixer.Style s’appuie sur Qt Quick Controls Basic et définit les rôles de cinq contrôles.

Les huit suites CTest passent, dont le contrôle des littéraux hors thème et le contraste du texte, du placeholder et de la sélection dans un TextField instancié. Le test d’export du spectre utilise maintenant le répertoire temporaire de la suite au lieu d’exiger une compilation Release préalable. Régénérer le singleton donne le même fichier.

Les 22 images du parcours lot 0 respectent le seuil de 0,1 %. À seuil nul, 19 sont identiques. Presets et API diffèrent de 716 pixels chacune (0,0578 %) et le journal de 1 095 pixels (0,0884 %) sur le parcours contrôlé. La saisie dans un dialogue ouvert et le survol d’une infobulle ne sont pas inclus dans ces 22 images.

## Lot 5 · Actions globales

`GlobalActions` partage Panic, pause et arrêt de prise entre les commandes de la barre commune et celles de Session. Il lit le magasin d’état confirmé et émet la commande vers le client API. Le bureau vérifie la connexion avant l’envoi. La durée et le format du WAV s’affichent avec Arrêter pendant la prise ou sa pause. En largeur réduite, la barre commune répartit ses commandes sur plusieurs rangées.

Les deux raccourcis ont la portée application et ignorent l’auto-répétition. Le test Qt Quick les exerce au clavier dans les cinq familles puis dans une fenêtre détachée active. Un deuxième test fixe la barre à 355 px, vérifie les quatre bords du bouton Arrêter et clique dessus. Les tests de transport couvrent aussi la pause, la reprise et la visibilité jusqu’à la confirmation du moteur.

Les huit suites CTest passent et les 22 captures hors prise respectent le seuil de 0,1 % par rapport au lot 0. Les essais de commandes utilisent une prise simulée.

## Lot 2 · Migration en cours

Le générateur lit les opérations et les paramètres de chemin dans OpenAPI. `node desktop/tools/gen-routes.mjs --check` vérifie les 65 opérations et le fichier C++ généré. Les requêtes adressées à une ressource lui renvoient le résultat individuellement. Les tests exercent deux réponses inversées sur le même chemin, un propriétaire détruit, une déconnexion et un identifiant contenant un slash, un espace et le signe pour cent.

La première vue migrée est le panneau des bancs. La ressource C++ Benches possède le résultat du compresseur, l’état confirmé du banc EQ, son rafraîchissement et les commandes de démarrage, d’arrêt et de réglage. Elle lit les défauts dans le catalogue et conserve les modifications de champs distincts arrivées pendant une requête. Le panneau ne contient plus de chemin API ni de filtrage de réponses. Neuf suites CTest passent après cette migration. Les autres vues utilisent encore le transport historique.

Presets est la deuxième vue migrée. La ressource conserve la dernière liste confirmée et écarte les lectures périmées. Elle associe chaque sauvegarde confirmée à la demande d’origine. Un refus ou une saisie plus récente laisse le nom en place. L’application d’un preset demande toujours confirmation. Les tests de la ressource et de la vue exercent ces cas.

Le journal est la troisième vue migrée. EngineLog conserve les 5 000 dernières lignes et réunit l’historique HTTP et les événements WebSocket par numéro de séquence. Après un échec de lecture, la reprise repart de la dernière ligne confirmée. Les tests exercent les doublons, la reconnexion, le bouton Réessayer et la remise à zéro du compteur après redémarrage du service. Les neuf suites CTest passent.

Le diagnostic charge l’arbre scsynth à la demande via NodeTree. La ressource écarte les réponses périmées, efface les données à la déconnexion et signale les instantanés incomplets. Le panneau calcule uniquement l’indentation des nœuds. Les tests de transport couvrent deux réponses inversées et une réponse arrivée après déconnexion.

La carte et le diagnostic partagent désormais la ressource d’arbre. Une seconde instance de ScGraphResource possède le routage indépendamment. Trois demandes simultanées provoquent une lecture immédiate puis un seul rattrapage. La carte ne connaît plus les deux chemins HTTP. Les neuf suites Qt passent, dont les tests des panneaux redimensionnables, de navigation et de reprise après erreur.

Les quatre commandes WAV passent par Recording. La ressource lit la prise confirmée dans StateStore et transmet les erreurs de sa propre requête. Le raccourci global et le bouton Arrêter rejoignent la même méthode. Les tests contrôlent le format choisi, les chemins de commande, l’absence de changement anticipé et le signalement d’un refus de l’arrêt dans la barre commune.

Le spectre Master utilise Analyzer pour démarrer ou arrêter l’acquisition et lire les mesures de StateStore. Un second clic pendant une commande ne lance aucune requête supplémentaire. Le panneau se déplie après confirmation du démarrage. Le test de ressource couvre un refus, la perte de connexion et l’ordre distinct de réponse HTTP et de publication d’état.

La console accède aux traitements par identifiant de source ou de sortie. Deux vues d’une même cible partagent l’instance sans déclencher de lecture du graphe lors de sa création. Les tranches Master et Cue lui confient le volume, la paire de canaux et la copie Master vers Cue. Le test vérifie les lectures inversées, le retrait d’une source et le regroupement des champs pendant un PATCH.

Les fiches DSP reçoivent explicitement la portée, l’identifiant de la cible et l’étage, y compris depuis l’inspecteur. Le choix de la variante ne dépend plus d’une expression régulière sur une URL. DspNoteKeys conserve le format des clés de dsp-notes.ini, partagé entre les sources pour un même étage. Les tests de la console et de l’éditeur exercent l’ouverture, les notes et les variantes.

StageControls et les pages d’égalisation, de filtres et de dynamique envoient les champs modifiés à la ressource de la cible. Les routes imbriquées des compresseurs de bande et la remise à zéro de la mémoire du filtre passe-bas passent par leurs opérations OpenAPI dédiées. L’aperçu pendant un glissement reste local au contrôle.

La boîte de création, de modification et de suppression d’une source adresse sa réponse à la boîte qui a envoyé la commande. Un double envoi en attente est ignoré. Fermer puis rouvrir le dialogue pour une autre source invalide le rappel précédent. Les tests exercent aussi le refus de chevauchement.

Contrôle visuel après les tranches, les fiches et le dialogue de source : 22 captures conformes au seuil de 0,1 %. Un premier passage dépassait le seuil dans le seul journal (1 255 pixels, tous dans ses horodatages). Le moteur simulé de capture fournit désormais les quatre heures du jeu de référence. Le PNG du journal a ensuite la même empreinte SHA-256 que la référence. Les neuf suites CTest passent.

La vue d’ensemble demande ses états enregistrés à une ressource dédiée. Deux rafraîchissements pendant la lecture sont regroupés. Le test vérifie les cibles quand scsynth est arrêté et écarte une réponse reçue après déconnexion.

La vue API lit le contrat OpenAPI confirmé via ApiDocument. Une erreur de rafraîchissement laisse les opérations déjà publiées consultables. La vue conserve le tri, la recherche et la mise en forme des détails.

Les boutons de démarrage, d’arrêt et de redémarrage du diagnostic et de la barre commune utilisent EngineCommands. Le rappel appartient à la vue qui a envoyé la commande. Panic utilise une opération générée et signale son échec dans la barre commune.

Les opérations d’insert VST3 sont isolées dans VstInserts. La carte et l’égaliseur n’envoient aucune commande de plug-in. L’éjection utilise l’identifiant d’instance et la génération publiée par le moteur. Le test du panneau exerce l’éjection pendant l’ouverture, puis le retrait confirmé.

Chaque fiche demande son graphe compilé et ses pages d’aide à DspLibrary. Deux fiches ouvertes sur la même définition reçoivent chacune leur réponse. L’aide HTML passe par le transport commun. Si la sélection change avant la réponse, la fiche garde la dernière classe demandée.

L’éditeur de variantes dispose de sa propre ressource par fiche. Les brouillons et la sélection restent dans la vue. La liste confirmée, la duplication, le test de syntaxe, l’application et la suppression passent par le client C++. Le test QML utilise ce client avec un transport simulé et vérifie aussi la conservation du brouillon après un refus du moteur.

La comparaison visuelle a détecté la disparition du compteur dans Diagnostic → API. Le compteur lit de nouveau la liste des opérations et son libellé est testé. Un autre écart vient de la référence du lot 0 : 19-master-mix.png affiche l’écrêteur alors que son nom désigne le volume Master. La comparaison de cette page reste à établir sur une capture du bon étage du code de référence.

### Clôture du lot 2

Le dernier écran migré est ProcessingWorkspace. L’API publie 65 opérations HTTP. Aucun appel de transport ni chemin HTTP subsiste dans le code exécutable QML. Les réponses aux lectures et commandes reviennent au demandeur. Le magasin reçoit les événements WebSocket, le catalogue et, avant la synchronisation, l’état initial. Le test api_contract contrôle les routes générées et inspecte tous les fichiers QML et JS de la vue. Les dix suites CTest passent.

Les minuteries simultanées du parcours pouvaient photographier la page suivante. Les captures sont désormais séquentielles. Les cinq références incorrectes ont été reprises sur le code du lot 0 (6fe1e0f), avec le même pilote de capture. Le passage source → Master garde le volume sélectionné pendant la lecture du graphe. Les 22 captures du lot 2 respectent le seuil de 0,1 %. Les tests moteur donnent 358 succès et un test VST3 ignoré faute de plug-ins réels configurés.

## Lot 6 · Composants communs

Les faders de volume source et sortie exposent la conversion en décibels du catalogue. Leur texte conserve sa présentation. ScaleAxis fournit les coordonnées aux vumètres et aux graphes de fréquence. Console et Traitements partagent désormais un MeterModel par cible, avec mesures RMS et crête par canal. Le maintien de crête est local à la présentation, désactivé par défaut et remis à la valeur courante dès sa désactivation. La suppression d’une source retire son modèle. ChainStage expose le contournement pour les étages qui publient enabled et transmet la commande à la ressource de traitement. AGENTS.md fixe la règle d’extraction au deuxième usage.

Les dix suites Qt passent. Les tests QML couvrent les coordonnées, la conversion du volume nul et du gain unitaire, le contournement confirmé, deux vues partageant un vumètre et la recréation d’une source. Les 22 captures respectent chacune le seuil de 0,1 % face au lot 0 et au lot 2. Le moteur donne 358 succès et un test ignoré, celui qui requiert deux VST3 réels.

## Lot 3 · Registre des pages de traitement

Le catalogue décrit les sept familles de pages, le regroupement des filtres, les indicateurs, les courbes et les champs montrés sur les tranches. La ressource de traitement conserve la clé de l’étage pour ses commandes. StagePageRegistry choisit le composant d’après le catalogue. Le test de la vue ajoute une clé inconnue, vérifie son libellé et modifie son gain. Il exerce aussi le repli sur la page compacte pour une famille inconnue. Le gain affiché conserve sa dernière valeur confirmée.

Le parcours de capture lit les deux graphes de traitement et déduplique les pages d’un même groupe. La référence antérieure comptait 22 vues, dont une seule page pour les deux filtres. Le nouveau parcours ajoute le lissage et visite les étages Master dans leur ordre publié.

## Suite de la restructuration et refonte Ardoise

Le lot 4 sur les courbes a reçu l’accord de l’utilisateur après validation technique du lot 3. Le lot 7 sur le graphe s’ajoute après relecture et fusion des lots 1 et 2, sur une branche contenant le graphe VST3. Le code local du lot 2 lit déjà l’arbre et la carte par deux ressources C++ et le lot 1 a extrait les couleurs des pastilles. Le travail restant porte notamment sur le relevé cohérent, les liens orphelins et la sélection après redémarrage.

La refonte utilise une branche par étape et des références visuelles de fin de restructuration. Les étapes A à F couvrent palette, barre commune, console, traitements, Master et finitions. L’étape G du graphe en rails exige la fusion du lot 7. Le modèle de vumètre expose une seule mesure par source et des mesures gauche et droite pour les sorties. La console présentera la mesure effectivement publiée.

Validation du lot 3 sur Windows et Qt 6.12 : 10 suites CTest réussies, 359 tests moteur réussis et un test ignoré qui exige deux VST3 réels. Les 22 captures antérieures, associées par nom de vue pour tenir compte du nouvel ordre, respectent le seuil de 0,1 %. Vingt ont la même empreinte, les deux autres sont Presets et API. La vingt-troisième montre le lissage sélectionné avec son réglage d’intensité. Les 23 PNG sont dans `desktop/captures/reference-restructuration`. Ce jalon sert à contrôler les lots suivants avant la refonte.

### Révision des consignes du 3 décembre, 20 h 33

Le document consolidé conserve le texte des lots 0 à 6. L’accord donné pour la route de courbes après validation du lot 3 reste acquis. Les consignes révisées prennent comme référence les captures du graphe publiées sur main au commit 57c4af2.

Pour le lot 7, la géométrie doit se déduire des groupes, de l’ordre des nœuds, des plages de bus lues ou écrites et des sorties matérielles. Les indices de présentation sont facultatifs. Les positions locales et la sélection doivent survivre à une renumérotation des nœuds. Un dépôt sur un bloc occupé doit trouver une place libre. Vérifier notamment une carte sans indices, un type inconnu, vingt sources, trois sommes, deux dérivations, un cycle, un groupe vide, les liens orphelins et l’absence de mutation lors des gestes de navigation.

Après les lots 0 à 7, le rapport desktop/docs/verification-restructuration.md doit apporter une preuve par contrôle et un verdict par étape A à G. Le système de design accompagne toutes les étapes. Les choix du mode de déplacement, de l’ouverture de l’arbre, des commandes moteur, de la police et de la marque restent à soumettre à l’utilisateur.

Point de relecture pour G4 et G5 : la comparaison prescrite depuis 0bfcde7 inclut du travail antérieur à la restructuration, dont cinq fichiers dans engine/sc et les modules VST du runtime. La comparaison de la branche du lot 3 à la référence locale 6fe1e0f présente zéro différence dans engine/sc. Conserver les deux comparaisons dans le rapport. Le lot 7 autorise la lecture de topologie dans runtime alors que G5 restreint les répertoires admissibles. Tout écart à G5 doit être soumis à l’utilisateur avant la refonte.

## Lot 4 · Courbes confirmées et aperçu de glissement

La route GET de réponse des sources et des sorties lit les réglages de la session et la fréquence disponible. Elle sert les points des étages, des bandes du compresseur, de la paire de filtres et de la réponse cumulée. La ressource Qt distribue le résultat à la vue qui l’a demandé. Une réponse arrivée après un changement de cible, un repli ou une déconnexion est écartée. Pendant un glissement, Qt calcule le tracé provisoire avec le même module de présentation que le serveur. Le calcul audio reste dans SuperCollider.

La comparaison numérique couvre 15 cas mesurés sur le calcul Qt du lot 3. L’écart pour chaque valeur testée est inférieur à 0,000001. Le test HTTP vérifie aussi la sélection des champs, les unités et les plages du catalogue pour sept familles. Les dix suites CTest réussissent. Les 23 captures de la vraie application contre l’API de test respectent le seuil de 0,1 %. Parmi elles, 21 PNG sont identiques aux références. La vue API diffère sur 47 pixels (0,0038 %) et le compresseur multibande sur 115 pixels (0,0093 %).

## Graphe audio · relever, lire et sélectionner

La vue Traitements lit `GET /api/signal-topology` à l’ouverture, après la reprise du moteur et sur « Actualiser ». La ressource Qt conserve le dernier relevé cohérent et sa date si le serveur s’arrête, se déconnecte ou signale que l’arbre a changé pendant sa lecture. Le diagnostic peut toujours demander son propre arbre SC. La sélection, le repli et le niveau de détail sont locaux à la vue.

- **Topologie.** `engine/src/contract/signal-topology.js` décrit les groupes, leurs enfants dans l’ordre d’exécution, les plages de bus et leurs accès. Les indices facultatifs publiés par le moteur donnent les libellés, les familles de pastilles et les liens vers les réglages. L’absence d’un indice conserve la connectivité.
- **Placement.** `GraphLayout.js` reçoit le relevé et les métriques du thème. `SignalRoutingMap.qml` projette sa géométrie. Les coordonnées appartiennent à cette projection. Un déplacement durable d’un traitement nécessitera un contrat de réordonnancement distinct.
- **Navigation.** `GraphNavigation.js` indexe les identités partagées entre tiroir, carte, fil d’Ariane et inspecteur. Les trois onglets d’outils SC indiquent la provenance prévue des données. La validation de leurs contrats moteur reste ouverte.
- **Style.** Les formes de pastilles, glyphes, familles de couleurs, dimensions et intensités des zones se règlent dans `desktop/design/tokens.json`. Régénérer le thème avec `node desktop/tools/gen-theme.mjs`. Le tiroir démarre fermé comme dans la maquette. Les opacités proposées restent à apprécier sur le poste de mixage.
- **VST3.** La fixture de la maquette comprend une dérivation et un sélecteur. En session, leur représentation dépend du relevé d’exécution. L’onglet **Effets VST3** regroupe le catalogue et les inserts par source. Le graphe peut y ouvrir directement une instance via le lien publié par l’API. Le catalogue présente les dossiers standard et supplémentaires, la liste noire réversible et les incidents de découverte. Un chemin de module peut être exclu avant sa première analyse. La sélection d’un effet prépare son insertion sur une source stéréo. L’insertion attend la commande explicite de l’utilisateur. Le moteur confirme les paramètres de l’instance active et sa capacité à ouvrir un éditeur natif. La capture montre les composants Qt avec un catalogue et une instance simulés. [Capture de la première version de l’onglet Effets VST3](captures/effets-vst3.png)

Les captures proviennent des composants Qt de production alimentés par [le relevé de test](../tests/fixtures/signal-topology.json). Elles permettent de reproduire la disposition sans matériel audio ni plugin installé. Les deux planches montrent les sept familles aux tailles 28, 20 et 16 px. [Couleur](graphe-audio/pastilles-couleur.png) · [Gris](graphe-audio/pastilles-gris.png)

### Comparaison avec les maquettes fournies

L’archive de référence `MAQUETTE GRAPHEAUDIO.zip` contient les versions HTML et PNG de **4 bis** (Groupes), **4 ter** (Nœuds) et de la planche des pastilles. La fixture exerce le même parcours que les dessins. Les numéros de nœuds, le nombre de traitements et les plages écrites restent ceux du relevé utilisé pour chaque capture.

| Lecture | Capture Qt | Point à vérifier |
|---|---|---|
| Groupes, bus 264–265 sélectionné | [1280 × 800](graphe-audio/groupes-1280.png) · [1920 × 1080](graphe-audio/groupes-1920.png) | Suivre les envois des sources jusqu’au lecteur et retrouver les écrivains dans l’inspecteur. |
| Nœuds, égaliseur sélectionné | [1280 × 800](graphe-audio/noeuds-1280.png) | Relier la zone du groupe au fil d’Ariane et aux plages lues et écrites. |
| Bus privé de l’insert | [1280 × 800](graphe-audio/bus-insert-1280.png) | Repérer son écrivain et le sélecteur qui le relit. |
| Détail des nœuds | [1920 × 1080](graphe-audio/detail-1920.png) | Lire les identifiants, les SynthDefs et les ports. |
| Colonne de 355 px | [355 × 800](graphe-audio/bus-355.png) | Parcourir les bus puis lire les sources du bus sélectionné. |

Sous Windows, lancer depuis `desktop` la suite avec `ctest --preset mingw`. Les fichiers de capture peuvent être régénérés avec `build/mingw/tst_qml.exe -input docs/graphe-audio/tst_captures.qml` depuis une session disposant du runtime Qt 6.12.

La comparaison à 1280 px a conduit à dissocier les deux lectures. Au niveau Groupes, les cadres d’organisation cèdent la place aux cartes des sources et aux deux lecteurs, avec un renvoi vers chaque sortie matérielle. Sur le bus 264–265, la capture montre quatre écrivains, un lecteur et aucun passage sans connexion. Au niveau Nœuds, les cadres SC emboîtés restent visibles. Le gris du trait indique une liaison ; la légende de mesure et les couleurs d’activité apparaissent quand « Circuits actifs » est activé.

Les essais automatisés incluent des topologies de 1, 4 et 20 sources, jusqu’à cinq niveaux imbriqués et trois rails partagés, une dérivation supplémentaire entre deux révisions et un retour de signal. Le zoom à la molette a été exercé avec un événement Qt. Le pincement sur écran tactile et le contraste des zones sur le poste de mixage restent à valider sur matériel.

## Effets VST3 · Refonte du catalogue et des inserts

La planche compare la fenêtre Qt complète à **1423 × 881** (format de la maquette), **1280 × 800** et **355 × 881**. La source sélectionnée, le module choisi dans le catalogue et les deux instances sont les mêmes pour chaque paire. Les images « avant » proviennent des sources de la révision `92757e3`. [Planche avant / après](effets-vst3/planche.html) · [Maquette PNG](https://github.com/timox/SCMixer/blob/7ab0bbc91848873c193a39d41d70058eafb450e4/assets/maquette%20vst/maquette-5-effets-vst3.png) · [Instructions de référence](https://github.com/timox/SCMixer/blob/7ab0bbc91848873c193a39d41d70058eafb450e4/assets/maquette%20vst/panneau-vst3-agent.md)

| Fenêtre | Avant | Après | Élément à examiner |
| --- | --- | --- | --- |
| 1423 × 881 | [Capture](effets-vst3/avant-1423.png) | [Capture](effets-vst3/apres-1423.png) | Repérer le même effet dans la liste et dans la zone d’insertion à droite. |
| 1280 × 800 | [Capture](effets-vst3/avant-1280.png) | [Capture](effets-vst3/apres-1280.png) | Lire l’ordre des instances, l’état de panne et la confirmation du chemin direct. |
| 355 × 881 | [Capture](effets-vst3/avant-355.png) | [Capture](effets-vst3/apres-355.png) | Vérifier les intitulés, l’accès aux actions de ligne et l’empilement des panneaux. |

Les douze noms et chemins de la fixture proviennent d’un relevé de `GET /api/plugins/catalog` sur le poste. Le test rejoue la sélection d’AGridder et simule deux instances sur la source stéréo VLC. Antresol est actif. BitterSweet est en panne et le retour direct est confirmé. La date d’analyse et les identifiants d’instance sont des données de test. L’ordre de la chaîne vient de la fixture de graphe du moteur. Ces captures permettent de comparer l’affichage sans charger un plugin. [Scénario Qt](effets-vst3/tst_captures.qml) · [Extrait du catalogue](effets-vst3/Effets.js)

À 1423 et 1280 px, la zone d’insertion à droite reprend la sélection du catalogue. Les lignes ordinaires laissent la place aux noms et aux chemins. La carte en panne montre sa raison et le retour direct dans le même encadré. À 355 px, les panneaux s’empilent, le menu de ligne reste accessible et les deux liens DSP occupent chacun une ligne. Le catalogue et les inserts défilent indépendamment. La vue initiale étroite exige donc de faire défiler les inserts pour atteindre les cartes. Seule la capture étroite **avant** force la largeur minimale de l’ancienne fenêtre afin de montrer son débordement.

Pour régénérer les captures après compilation sous Windows, depuis `desktop`, avec le runtime Qt dans le `PATH` :

```powershell
$env:QT_QPA_PLATFORM = 'offscreen'
$env:QT_QPA_FONTDIR = 'C:/Windows/Fonts'
$env:QT_QUICK_CONTROLS_STYLE = 'Basic'
./build/mingw/tst_qml.exe -input docs/effets-vst3/tst_captures.qml
```


## Console, chaîne et graphe · 5 décembre

Dans Mixage, la carte de chaque tranche ouvre l’étage de la cible. Le volume se saisit en dB. La poignée et le RMS utilisent la même échelle que la crête. Les niveaux de source proviennent des entrées nommées publiées par le moteur, qui agrège le niveau d’une paire stéréo. Les sorties affichent séparément les crêtes et les RMS gauche et droit.

Dans Traitements, chaque carte présente le modèle chargé, les écarts de chargement, le contournement lorsqu’il est disponible et la courbe fournie par le moteur. Les deux champs envoyés à la fin du déplacement d’une poignée EQ concernent la fréquence et le gain de sa bande. La fiche DSP ouverte depuis un réglage reste à côté de l’éditeur. Échap la ferme et rend le focus à son bouton. Le bouton ↗ ouvre la même fiche dans une fenêtre détachée.

Le graphe répartit les nœuds de groupes frères selon les clés d’alignement facultatives. Si des clés imposent des ordres incompatibles, les lignes concernées suivent l’ordre des nœuds relu sur le serveur. Les libellés de colonnes viennent du relevé.

| Vue | Maquette | Capture Qt 1280 × 800 | Autre format Qt |
|---|---|---|---|
| Console | [Maquette 1](../../assets/design-system/maquettes/maquette-1-console.png) | [Sources et sorties](captures/01-console.png) | [1440 × 900](captures/console-1440.png) |
| Chaîne et fiche | [Maquette 2](../../assets/design-system/maquettes/maquette-2-chaine.png) | [Égaliseur et fiche DSP](captures/13-source-eq-fiche.png) | [1440 × 900](captures/chaine-1440.png) |
| Graphe en nœuds | [Maquette 4 ter](../../assets/design-system/maquettes/maquette-4ter-graphe-niveau-noeuds.png) | [Nœuds](graphe-audio/noeuds-1280.png) | [1500 × 920](graphe-audio/noeuds-1500.png), [355 × 800](graphe-audio/bus-355.png) |

Les deux séries de 25 PNG ont été produites avec le binaire Qt et l’API du banc de capture. La console conserve le sélecteur des canaux physiques et le bouton de fiche du mixage. Contrairement aux données illustrées par la maquette 1, ce banc ne produit ni crête audio en direct ni prise en cours. Dans la capture de chaîne, l’API du banc signale « Partition non confirmée » pour la mesure globale. Les poignées et contributions théoriques restent disponibles. La capture de la fiche s’ouvre sur « Réglages et fonctions » ; l’onglet Code reste accessible.

Les essais utilisent des fixtures de graphe et de vumètres. Le placement, les conversions en dB et les commandes de modification sont vérifiés dans `tst_console.qml`, `tst_processing.qml`, `tst_graphactivity.qml` et `graph-layout.test.mjs`.


Pour les parties 9 et 10, les trois cas Node de `engine/tests/source-inputs.test.js`, les onze résultats de `tst_sourcepairs.qml` et les sept résultats de `tst_sourceinputmap.qml` passent. La [carte des entrées](sources-paires/carte-entrees.md) décrit le cas des 256 canaux et les contrôles sur le brouillon.
