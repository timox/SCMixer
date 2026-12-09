# SCMixer · vérification des maquettes du 5 décembre

## Délai de l’aperçu, du geste à l’image Qt

Le [contrat des réponses SuperCollider](../../assets/design-system/consignes-agents/reponse-sc-agent.md) fixe un objectif de moins de 250 ms **par calcul** et un anti-rebond de 150 ms côté client. Les trois exécutions du banc ont donné les mesures suivantes, en millisecondes, pour quinze aperçus par cible.

| Cible | Traitement HTTP côté moteur, min / médiane / max | Dernier mouvement → image Qt, min / médiane / max |
|---|---:|---:|
| Source mono | 24,6 / 32,2 / 40,7 | 210,4 / 232,6 / 249,4 |
| Master stéréo | 73,0 / 98,3 / 117,0 | 270,9 / 297,1 / 330,1 |

Chaque geste fait varier le volume avec le potentiomètre Qt. Le panneau Mesures utilise le client réseau de l’application et la route HTTP d’aperçu. Le moteur construit la partition dans sclang, rend l’impulsion dans scsynth hors temps réel à 48 kHz, calcule la FFT et renvoie 160 points. Sur le dernier geste de chaque série, trois mouvements rapprochés produisent une seule requête avec la valeur finale. La mesure Qt part du dernier mouvement et s’arrête au premier signal `frameSwapped` suivant la peinture du nouvel aperçu. Le test vérifie le gain reçu et la présence de la couleur du tracé à l’ordonnée attendue dans l’image. Pour Master, les gains Mid et Side sont vérifiés séparément.

Le poste Windows utilise Qt Quick 6.12 hors écran en rendu logiciel. Le relevé OSC des nœuds de session et l’horloge du pilote sont simulés. Les traitements natifs, le transport HTTP local et le rendu de la courbe sont exécutés. Ce banc couvre une variation de volume sur deux chaînes et s’arrête à l’image Qt, avant un éventuel affichage physique. Pour reproduire les trois séries, lancer trois fois `node desktop/tests/response-bench/run.mjs <chemin-vers-tst_qml.exe>` à la racine avec les DLL Qt et MinGW dans le PATH. [Banc moteur](../tests/response-bench/run.mjs) · [Geste et vérification de l’image](../tests/response-bench/tst_preview.qml)

La [comparaison illustrée de seize références](comparaison-maquettes-qt.md) complète les contrôles de la vue Master et des couloirs ci-dessous.

[Comparaison visuelle des seize vues Qt et de leurs références, avec les captures rejouées](comparaison-maquettes-qt.md).

## Vue Master dédiée (maquette 3)

Le parcours de capture du binaire produit 26 PNG avec le banc d’API. Sur le dernier écran, les sept étages affichent leur vignette et le limiteur conserve la sélection effectuée dans Traitements. [Fenêtre de l’application](captures/26-vue-master.png)

Dans Mesures, la vue Master réunit la chaîne cliquable, le spectre Master, les transferts de dynamique, les sorties Master et Cue et la prise en cours. Le scénario Qt vérifie l’accès à l’éditeur du limiteur et la visibilité intégrale de la commande d’arrêt aux trois largeurs. Les mesures de niveau, le spectre et la prise visibles sur ces captures proviennent du scénario Qt. [1280 px](captures/master-3-1280.png) · [1440 px](captures/master-3-1440.png) · [355 px](captures/master-3-355.png) · [Test](../tests/qml/tst_espace.qml)

## Vérification complémentaire de la console, de la chaîne et du graphe

Les lignes 1 et 2 du tableau décrivent la version antérieure. La console ouvre désormais un étage depuis sa pastille, propose l’ajout après la dernière source et affiche crête et RMS gauche/droite sur les sorties. Le test Qt mesure à un pixel près l’alignement du fader à 0,5 et du RMS à −6 dBFS. Dans Traitements, le test clique le contournement du filtre et du compresseur, puis vérifie la commande adaptée au champ publié et le maintien de la valeur confirmée. Un second parcours déplace la poignée d’égalisation et vérifie que fréquence et gain sont transmis ensemble.

Les vues du graphe utilisent les colonnes de la topologie quand les indices sont compatibles. Le contrôle 7.6 de la [vérification de restructuration](verification-restructuration.md) couvre les chaînes différentes et les clés sans libellé. Les contrôles 7.9 et 7.10 couvrent les polices réelles au zoom minimum et la présentation des liaisons non rapprochées.


## Complément « Couloirs »

La référence courante est l’archive `SCMixer-design-system-2026-12-05-couloirs.zip`. Les 199 fichiers ont été vérifiés contre l’archive après installation dans la copie de travail. Cette livraison ajoute la [maquette 10](../../assets/design-system/maquettes/maquette-10-couloirs.html), précise la [carte des entrées](../../assets/design-system/consignes-agents/carte-entrees-agent.md) de la maquette 6 et fournit les maquettes autonomes 1 à 4. Le tableau plus bas décrit la passe effectuée sur la livraison immédiatement précédente.

Le correctif livré sous le même nom le 5 décembre à 01 h 26 modifie sept fichiers de référence sur 199. Son empreinte SHA-256 est `B2963277CB497E2757F6C4A11ED77C1DC52ACD2F3212A1B9DBC4D0E5AE5EF157`. Les maquettes HTML et PNG et la consigne de la carte des entrées ont la même empreinte qu’avant le correctif.

La [définition des couloirs](../../assets/design-system/design-system/couloirs.md) fixe désormais trois types dans l’ordre suivant : sources, bus, puis sorties Master et Cue. Ces dernières reçoivent les envois et aboutissent aux canaux physiques. Les étapes et réglages audio existants doivent être préservés à la migration. Les répartiteurs conservent jusqu’à six bandes LR4 et deux niveaux de découpage.

### Vue Qt de la maquette 10

Le banc d’API crée une source stéréo, insère un répartiteur et un passe-haut dans sa bande médiane, puis crée un bus stéréo avec une affectation explicite des canaux. Qt lit les couloirs et les limites retournés. La [vue d’ensemble](couloirs/couloirs-1280.png) affiche une ligne par couloir. Un clic ouvre sa chaîne et ses bandes. Dans la [vue dédiée](couloirs/couloirs-1440.png), la sélection pilote l’inspecteur. Les flèches gauche et droite sur une étape ou les boutons Précédente et Suivante parcourent les étapes et amènent la sélection dans la zone visible. À [355 px](couloirs/couloirs-355.png), l’inspecteur passe sous le graphe. Le bouton Vue d’ensemble ramène au couloir choisi. Les relevés des [captures](couloirs/fixture.mjs) proviennent du banc de test.

Le test de geste dépose un traitement depuis la bibliothèque dans un couloir vide. Les autres parcours contrôlent le refus du moteur, le déplacement au clavier, la révision de l’action inverse, la restauration d’un bus absent, les couleurs des deux niveaux et la validation des couples de canaux. Le test du transport contrôle également le corps JSON de la suppression d’une coupure. [Parcours Qt](../tests/qml/tst_processing.qml) · [Contrat du transport](../tests/tst_resources.cpp)

La barre globale affiche SCMixer et conserve Panic. Diagnostic regroupe Démarrer, Arrêter et Redémarrer. Les fenêtres utilisent Segoe UI et les valeurs techniques Consolas. La marque de l’application et de l’installeur reprend les neuf barres avec la palette Ardoise. Le graphe ouvre son arbre SC au premier affichage. [Console](captures/01-console.png) · [Diagnostic](captures/05-moteur.png) · [Graphe](graphe-audio/noeuds-1280.png)

## Revue des seize maquettes antérieures

**Maquette 6 révisée.** Lors de l’audit de `f19387d`, `SourcePairMap.qml` affichait 128 cases et seize lignes pour 256 entrées. La correction est documentée avec le cas Traktor, les tests de géométrie et les interactions dans le [bilan de la carte canal par canal](sources-paires/carte-entrees.md).

**Diagnostic P11.** Le graphe publié par `GET /api/synthdefs/{name}/graph` associe désormais les UGens attestés à leur étage de construction, y compris dans les définitions composites. Dans la [capture du passe-haut latéral](diagnostic-dsp/fiche-graphe-compile.png), 18 UGens appartiennent à l’étage, sur les 355 de la définition complète. Le routage commun et les UGens sans provenance attestée restent sans attribution. La navigation Code rejoint la région de construction publiée par le moteur.

**Effets VST3.** La [capture des incidents](effets-vst3/incidents-5bis.png) présente la réanalyse groupée et le nouvel essai du fichier sélectionné. Les inserts de source se rouvrent à leur position avec leur programme natif et leurs paramètres normalisés. Le test API couvre le redémarrage, le rappel de preset, le contournement, le fichier manquant, son remplacement et son retrait. Le [banc kHs Gain](../../docs/vst3/qualification-hote.md) vérifie séparément le rappel du paramètre et le rapport d’amplitude.

### Couloirs · contrôle du lot 0

Dans `engine/sc/graph.scd`, sclang crée les groupes dans l’ordre sources, banc, sorties. Master et Cue disposent de bus privés stéréo. Les sources disposent chacune d’un bus de travail de leur largeur. La construction par bundle, le nettoyage après échec et la libération retardée après fondu font partie du comportement à conserver.

La liste `SOURCE_STAGES` de `schemas.js` énumère des clés d’API. Elle commence par `mix` et omet `bandCompressor`. L’ordre logique publié par `chains.js` est entrée, lissage, compresseur d’entrée, égaliseur, passe-haut, passe-bas, transposition, multibande, mixage. Une même SynthDef d’entrée porte les trois premiers traitements. La migration doit reproduire l’ordre et le routage effectivement exécutés, y compris les envois Master/Cue et les composites.

| Lot | Verdict du contrôle sur la branche |
|---|---|
| 1 · Modèle | Le modèle et les tests de migration peuvent démarrer. Les schémas de session, les commandes SC et les routes source dépendent de clés fixes. Tester la restitution de la session et des deux envois avant livraison. |
| 2 · Mutations | Dépend du modèle, des révisions et des identités d’étape. Les routes de couloir et l’événement de confirmation manquent. |
| 3 · Répartition | Le constructeur existant `mxLR4Bands` comprend des cascades et une compensation de phase. Le coût d’une seule cascade ne donne pas celui d’un répartiteur complet. La somme générique à ±0,1 dB reste à valider. |
| 4 · VST3 | L’insert actuel est stéréo et temporaire. Le lot doit négocier la largeur de tout couloir ou bande, signaler une disposition incompatible avec `VST3_LAYOUT` et conserver dans la session l’identité du plugin, son état, sa position et son contournement. Un plugin manquant au rechargement garde sa place avec l’état `missing`. Ces exigences sont confirmées. |
| 5 · Bus | Les destinations multiples et l’ordre des dépendances des bus doivent être portés par le modèle, avec refus des cycles. |
| 6 · Mesures | Les index et bus indépendants des bandes et destinations manquent pour attribuer les valeurs mesurées à chaque couloir. |
| 7 · Interface | La maquette et les rôles sont livrés. L’atelier existant adresse une clé d’étage par cible, ce qui ne distingue pas deux occurrences. La vue dépend d’identifiants stables, de la topologie confirmée et des limites publiées. |

**Coût d’une cascade LR4 par canal.** Essai scsynth 3.14.1 hors temps réel sur i7-1250U, à 48 kHz, blocs de 64 échantillons, coupure à 1 kHz. Une chauffe puis six séries alternées comparent 60 s de 32 canaux avec et sans deux filtres en série, à génération du signal et écriture égales. La médiane de l’écart de temps CPU du processus, par canal et par seconde audio, vaut 0,313 ms pour deux LPF et 0,362 ms pour deux HPF, soit 0,0313 % et 0,0362 % d’un cœur. L’étendue observée est de 0,0269–0,0464 % pour le passe-bas et de 0,0228–0,0781 % pour le passe-haut. L’essai exclut la charge des autres branches, des bus et du pilote. Il ne valide pas les délais temps réel.

La [livraison du 5 décembre](../../assets/design-system/LISEZMOI.md) contient seize maquettes nommées, ainsi qu’une planche de glyphes. Les constats ci-dessous rapprochent leurs rendus des captures Qt disponibles sur la branche et du code qui construit les vues. Les captures historiques utilisent des fixtures différentes des données illustrées par les maquettes.

| Maquette | Éléments déjà présents | Écart observé ou limite de la vérification |
|---|---|---|
| 1 · Console | Tranches, faders, vumètres et commandes Master/Cue | Ajout dans l’en-tête, sections repliées et absence de la grille chiffrée crête/RMS gauche et droite sur les sorties. |
| 2 · Chaîne | Sélection de cible, cartes d’étage et courbe EQ | Les cartes manquent de vignettes de réponse. Le signal de contournement de la carte n’est pas émis. |
| 3 · Master | Les sept étages sont disponibles dans Traitements | La capture « master » ouvre Volume dans Traitements. La composition des sept cartes, de l’analyseur, des transferts et de la colonne sorties/prise reste à vérifier dans une vue dédiée. |
| 4 · Graphe audio | Carte, rails, inspecteur, lecteurs et écrivains de bus | Le placement progresse groupe par groupe. L’alignement entre des sources ayant des chaînes différentes reste à établir. |
| 4 bis · Groupes | Rails, groupes et inspecteur reconnaissables | La capture Qt laisse un grand espace vide sous les rails. |
| 4 ter · Nœuds | Navigation entre niveaux et rendu des nœuds | Les cartes et leur texte sont sensiblement plus petits sur la capture Qt. |
| Planche GraphBadge | Sept glyphes, trois tailles, rendus couleur et niveaux de gris | La comparaison porte sur les formes et leurs rôles, sans mesure pixel par pixel. |
| 5 · Effets VST3 | Catalogue segmenté, table, cartes d’inserts | La barre supérieure et la disposition des commandes diffèrent. |
| 5 bis · Incidents | Résumé, regroupement par cause et dossier, exclusions, détail et réanalyse ciblée | Le moteur annonce les incidents réanalysables. Qt envoie leurs fichiers dans une requête `POST /api/plugins/catalog/rescan`, puis suit l’analyse dans le catalogue. |
| 6 · Entrées d’une source | Dialogue, ordre des pistes, entrées physiques et conflits | Les captures à 1280 et 355 px montrent ces parcours avec des données différentes de l’exemple. |
| 7 · Diagnostic moteur | Moteur et journal côte à côte | « Sortie SC » réunit deux flux. Les latences séparées manquent dans les données structurées du moteur. |
| 7 bis · Diagnostic API | Groupes par tag, détail d’opération et schéma | Navigation de 560 px, opérations de 32 px et détail encadré. La barre globale de l’application décale le contenu verticalement. |
| 8 · Dictionnaire | Navigation et fiche intégrée | Le volet de contexte montre le code et les notes. Une région commune à plusieurs étages est signalée sans surlignage trompeur. |
| 8 bis · Aide DSP | Arguments, avertissements et exemples | La capture intégrée à 1280 × 800 conserve le contexte pendant la consultation de HPF. |
| 8 ter · Variantes | Copie, édition, cible et comparaison à l’origine | La comparaison occupe 290 px à droite en grand format et passe sous l’éditeur à 620 et 355 px. |
| 8 quater · Graphe compilé | Vue d’étage, SynthDef entière, ports, contrôles et navigation vers Code et Aide | La sélection suit les indices attestés, y compris lorsque ceux-ci sont discontinus. |
| 9 · Mesures | Acquisition, gel, cadence et modes M/S et G/D | La réponse de la cible et de ses aperçus vient du rendu impulsionnel SuperCollider. À 48 kHz, six aperçus avec lecture des nœuds ont pris entre 36,6 et 92,2 ms hors HTTP. |

Les [captures du graphe](graphe-audio/), les [captures Diagnostic et DSP](diagnostic-dsp/), le [dialogue des sources](sources-paires/README.md) et les [captures des effets](effets-vst3/) documentent les états déjà réalisés. Les verdicts des audits antérieurs portaient sur leurs préalables respectifs.

## Mesure de la réponse par SuperCollider

Les routes `GET …/response` et `POST …/response/preview` sont disponibles pour les sources et pour Master et Cue. Le moteur lit les valeurs et les noms de SynthDefs sur les nœuds du groupe sélectionné. Il rend la chaîne avec scsynth en mode hors temps réel, dans un répertoire temporaire privé. Un aperçu remplace des réglages dans la copie. Le score de mesure n’est jamais envoyé au serveur audio de la session.

À la fréquence de la session, l’excitation à −20 dBFS donne 16 384 échantillons par réponse. La mesure d’une source excite simultanément les entrées et combine l’énergie des deux sorties du mixeur. Master et Cue utilisent deux impulsions stéréo, l’une en phase et l’autre en opposition, pour séparer leurs réponses Mid et Side. La FFT est normalisée par l’amplitude d’excitation, lissée au 1/24 d’octave et échantillonnée entre 20 Hz et la plus petite valeur entre 20 kHz et Nyquist. Un silence mesuré conserve un gain nul en amplitude, représenté par une absence de valeur finie en dB.

Le moteur indique les étages exclus de la mesure de réponse linéaire. Un insert VST3 actif dont le traitement ne peut pas être reproduit en NRT rend la mesure de la source indisponible. Les chemins de télémétrie et de transposition exclus de la copie de mesure sont conservés dans le graphe en direct. La session émet `response.changed` pour la cible modifiée. Les demandes identiques partagent le rendu et un nouvel aperçu annule le précédent.

Le graphe de chaîne et son aperçu utilisent les mesures de SuperCollider. Les contributions théoriques d’une bande isolée restent disponibles depuis l’API dédiée. Les trois courbes de transfert statiques de dynamique conservent leur calcul partagé. Le module client `ChainResponse.js` a été retiré.

Avant réutilisation de scsynth, le banc à 48 kHz a mesuré 360,9 ms pour BHiPass, 416,2 ms pour sa variante et 318,8 à 426,7 ms pour les sorties. Ces durées couvrent le rendu et la FFT sur un score déjà préparé.

Sous Windows, le moteur prépare un scsynth hors ligne pendant la restauration de session. Chaque aperçu crée une copie neuve de la chaîne dans ce processus. Une partition terminée libère ses nœuds avant le démarrage de la suivante. Après 16 partitions, le moteur prépare le processus qui prendra la relève après la 32e. Le tube nommé transporte les partitions OSC en binaire, y compris les horodatages contenant l’octet `0x1A`. L’excitation et la capture utilisent des fichiers privés.

Sur la même machine, trois aperçus successifs avec des réglages différents de la variante chargée ont pris **50,2, 36,6 et 45,3 ms**. Les trois aperçus alternés du filtre Side de Master ont pris **92,2, 76,7 et 82,6 ms**. Le chronomètre part de la demande au serveur de test et inclut la lecture des nœuds, la construction du score, le rendu des 16 384 échantillons et la FFT à 160 points. Ce relevé précède le remplacement de stdin par le tube binaire. Les temps HTTP et Qt restent à mesurer.

La vérification finale du tube binaire a exécuté 35 partitions à 48 kHz avec le seul processus `scsynth -N`, sans pilote audio ni port réseau. Le banc alterne passage stéréo et silence, vérifie les 160 points Mid/Side à chaque calcul, provoque un refus de SynthDef puis vérifie la récupération. Le préchauffage séparé a pris 141,6 ms. Du dépôt de la partition à la FFT, le premier calcul a pris 19,1 ms, la médiane 8,8 ms, le maximum 23,7 ms et le premier calcul après la relève 8,8 ms. Les résultats caractérisent ces chaînes à 48 kHz sur Windows. Une modification qui dépasse le dimensionnement préparé ou nécessite le chargement d’une extension supplémentaire peut relancer un processus. [Banc réel de réponse](../../engine/tests/impulse-render.test.js)

La comparaison de la mesure BHiPass avec la référence Qt sur 13 fréquences donne un écart maximal de 0,202 dB. Les écarts maximaux sont de 0,200 dB pour le passe-haut de sortie, 0,004 dB pour la cloche, 0,101 dB pour le passe-bande et 0,057 dB pour les plateaux. Près de 622 Hz, le creux de réjection lissé atteint −26,83 dB, contre −28,20 dB pour la référence ponctuelle. L’isolation de bande atteint −149,29 dB à 20 kHz, sous le plancher historique de −120 dB. La variante atténuée mesurée s’écarte de son origine de −6,02 dB. Le test vérifie la séparation des réponses Mid/Side et relit les contrôles du serveur après un aperçu. Le rendu isolé de 256 canaux aboutit avec un chargement des définitions par fichier. Le démarrage de la session de test complète de cette largeur a atteint son délai de 120 s.

### Vérification des solos de l’égaliseur

Avant correction, la synthèse pouvait produire du silence en solo grave alors que scsynth continuait de fonctionner. L’expression de sommation de la chaîne isolée multipliait le résultat partiel par la porte de la bande suivante. Chaque multiplication entre une bande et sa porte est maintenant parenthésée avant la somme. La fiche du réglage décrit aussi la priorité de la coupure lorsqu’une même bande est en solo.

Mesures sur le serveur de test à 48 kHz, en dB, par rapport à l’impulsion d’entrée.

| Sélection | 40 Hz | 1,1 kHz | 16 kHz |
|---|---:|---:|---:|
| Solo grave | −0,01 | −51,59 | −151,20 |
| Solo médium | −62,81 | −0,07 | −65,34 |
| Solo aigu | −147,87 | −45,61 | 0,00 |

La coupure aiguë seule laisse passer 20 Hz à 0,00 dB et atténue 20 kHz à −91,29 dB. En relâchant les solos, le test retrouve tous les points de la réponse initiale. [Test d’intégration de la réponse](../../engine/tests/impulse-render.test.js)

## Vue Mesures 9

La recette des parties 14 à 16 rejouée le 5 décembre confirme l’indépendance de l’échelle ajustée pendant un aperçu. Une mesure absente interrompt le trait et son survol affiche « — ». Le scénario Qt Mesures et les 22 tests ciblés des routes de réponse et de la référence numérique passent. Le banc réel de parité confirme un écart maximal de 0,202 dB pour BHiPass. Les mesures de latence figurent dans la section précédente.

À 1280 × 800, la fenêtre Qt conserve 250 px pour l’onde et 420 px pour la colonne Spectre Master et Sorties. La cible reste indépendante de Traitements tant que le suivi est désactivé. À 355 px, les quatre panneaux s’empilent et un défilement vertical donne accès aux sorties. Le scénario vérifie la largeur des panneaux et l’absence de défilement horizontal. La barre commune Qt contient les commandes de démarrage et décale les panneaux vers le bas par rapport à la maquette. [Maquette 9](../../assets/design-system/maquettes/maquette-9-mesures.png)

Les deux captures proviennent de la fenêtre Qt exécutée avec le rendu logiciel. Le test applique les états arrêté puis en marche au magasin de l’application. La courbe du passe-haut utilise 256 points mesurés dans scsynth hors temps réel à 48 kHz, avec un repère de −3 dB à 80,38 Hz. L’onde passe par un WebSocket local. Ses échantillons, les niveaux du spectre et les mètres sont des signaux de test déterministes. [Arrêt](captures/mesures-9-arret.png) · [En marche](captures/mesures-9-direct.png) · [Scénario Qt](../tests/qml/tst_espace.qml) · [Réponse de scsynth](../tests/fixtures/measured-bhipass80.json)

Le scénario exerce également le gel de l’onde, la reprise, la crête maintenue du spectre, l’échelle ajustée, les limites fixes et la disparition de l’aperçu à la fin du geste. Une réponse de test dédiée déclenche les cas de chaîne neutre et de point hors cadre. Le test de ressources vérifie les routes GET et POST et l’invalidation sur événement de la cible. [Ressources Qt](../tests/tst_resources.cpp)

## Historique des essais M3 antérieurs à l’intégration

La reconstruction complète de l’application avec Qt 6.12 et MinGW réussit. CTest passe les 12 suites en 46,70 s, dont la suite Qt Quick en 46,69 s.

### État des préalables Qt avant la vue 9

Après reconstruction, les douze suites CTest passent et l’outil de capture produit 24 vues sur fixtures. La [capture de l’espace Mesures](captures/mesures-prealables.png) montre la cible source mono, le suivi désactivé et l’échelle ajustée à +6/−12 dB. Elle montre également que le spectre démarre encore replié et que la colonne des sorties reste à construire pour la maquette 9.

Les panneaux `WaveformPanel` et `ResponsePanel` appartiennent maintenant à leur espace. Le modèle `MeasuresContext` propose une cible indépendante et un suivi facultatif, désactivé à l’ouverture. La suite Qt exerce le changement de cible, le suivi, le retour à la cible précédente et l’absence de commande audio. Les révisions de configuration des sources actualisent la liste des cibles.

La réponse utilise `ResponseScale` sur les données confirmées et les aperçus. Les tests couvrent la réponse plate, la coupure avec bosse, un pic à +14 dB, le plancher, les trois modes fixes et les graduations aux deux extrémités. Les dimensions du panneau de réponse et les deux épaisseurs de l’onde viennent du thème. Le tracé pointillé de l’onde avant traitement et la composition finale de la maquette restent à vérifier.

Le calcul de la courbe en production et le résumé des étages (M3 et M6) restent ouverts. La sonde spectrale avant/après installée sur le signal réel et la réponse impulsionnelle de la copie de chaîne répondent à deux questions différentes.

### Résultats sur le banc hors temps réel

L’essai avec la SynthDef mono native `mx_hpBHiPass_1`, construite depuis `engine/sc/source-defs.scd`, confirme la disponibilité de sa définition compilée pour un rendu NRT. Une source d’impulsion et la SynthDef du projet partagent le bus privé 16 dans le serveur hors ligne. À 80 Hz, avec Q = 1/√2 et une impulsion après stabilisation, le fichier rendu donne −3,01 dB à 80 Hz, −24,10 dB à 20 Hz et −0,00018 dB à 1 kHz. Ce lancement a pris 2319 ms pendant la compilation Qt. À ce stade du premier essai, le temps des aperçus interactifs restait à vérifier.

L’essai a également révélé un transitoire au démarrage du filtre. Une seconde mesure avec 20 ms de stabilisation avant l’impulsion et un coefficient réciproque de qualité de √2 donne −24,10 dB à 20 Hz, −3,01 dB à 80 Hz et moins de 0,001 dB d’atténuation à 1 kHz. Ce rendu a pris 2036 ms sur le poste, démarrage de scsynth compris. Ces réglages concernent uniquement le banc d’essai.

Sous Windows, avec SuperCollider 3.14.1, un premier essai hors temps réel a rendu une impulsion à −20 dBFS traversant un BHiPass à 80 Hz, à 48 kHz, dans un fichier WAV mono. Les trois lancements de scsynth ont pris 3966, 4084 et 2382 ms pendant une compilation Qt. Ces temps incluent le démarrage du processus. Cet essai ne représente pas encore le temps de calcul d’une chaîne de session, ne valide ni la parité ni les variantes et ne permet pas de choisir le mode de production. Aucune commande n’a été envoyée au serveur audio de la session.
