# SCMixer · vérification des maquettes du 5 décembre

## Complément « Couloirs »

La référence courante est l’archive `SCMixer-design-system-2026-12-05-couloirs.zip`. Les 199 fichiers ont été vérifiés contre l’archive après installation dans la copie de travail. Cette livraison ajoute la [maquette 10](../../assets/design-system/maquettes/maquette-10-couloirs.html), précise la [carte des entrées](../../assets/design-system/consignes-agents/carte-entrees-agent.md) de la maquette 6 et fournit les maquettes autonomes 1 à 4. Le tableau plus bas décrit la passe effectuée sur la livraison immédiatement précédente.

Le correctif livré sous le même nom le 5 décembre à 01 h 26 modifie sept fichiers de référence sur 199. Son empreinte SHA-256 est `B2963277CB497E2757F6C4A11ED77C1DC52ACD2F3212A1B9DBC4D0E5AE5EF157`. Les maquettes HTML et PNG et la consigne de la carte des entrées ont la même empreinte qu’avant le correctif.

La [définition des couloirs](../../assets/design-system/design-system/couloirs.md) fixe désormais trois types dans l’ordre suivant : sources, bus, puis sorties Master et Cue. Ces dernières reçoivent les envois et aboutissent aux canaux physiques. Les étapes et réglages audio existants doivent être préservés à la migration. Les répartiteurs conservent jusqu’à six bandes LR4 et deux niveaux de découpage.

## Revue des seize maquettes antérieures

**Maquette 6 révisée.** Lors de l’audit de `f19387d`, `SourcePairMap.qml` affichait 128 cases et seize lignes pour 256 entrées. La correction est documentée avec le cas Traktor, les tests de géométrie et les interactions dans le [bilan de la carte canal par canal](sources-paires/carte-entrees.md).

**Diagnostic P11.** Le graphe publié par `GET /api/synthdefs/{name}/graph` associe désormais les UGens attestés à leur étage de construction, y compris dans les définitions composites. Dans la [capture du passe-haut latéral](diagnostic-dsp/fiche-graphe-compile.png), 18 UGens appartiennent à l’étage, sur les 355 de la définition complète. Le routage commun et les UGens sans provenance attestée restent sans attribution. La navigation Code rejoint la région de construction publiée par le moteur.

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
| 5 bis · Incidents | Résumé, regroupement par cause et dossier, exclusions et détail | La réanalyse ciblée dépend de la route moteur prévue en P10. |
| 6 · Entrées d’une source | Dialogue, ordre des pistes, entrées physiques et conflits | Les captures à 1280 et 355 px montrent ces parcours avec des données différentes de l’exemple. |
| 7 · Diagnostic moteur | Moteur et journal côte à côte | « Sortie SC » réunit deux flux. Les latences séparées manquent dans les données structurées du moteur. |
| 7 bis · Diagnostic API | Groupes par tag, détail d’opération et schéma | Navigation de 560 px, opérations de 32 px et détail encadré. La barre globale de l’application décale le contenu verticalement. |
| 8 · Dictionnaire | Navigation et fiche intégrée | Le volet de contexte montre le code et les notes. Une région commune à plusieurs étages est signalée sans surlignage trompeur. |
| 8 bis · Aide DSP | Arguments, avertissements et exemples | La capture intégrée à 1280 × 800 conserve le contexte pendant la consultation de HPF. |
| 8 ter · Variantes | Copie, édition, cible et comparaison à l’origine | La comparaison occupe 290 px à droite en grand format et passe sous l’éditeur à 620 et 355 px. |
| 8 quater · Graphe compilé | Vue d’étage, SynthDef entière, ports, contrôles et navigation vers Code et Aide | La sélection suit les indices attestés, y compris lorsque ceux-ci sont discontinus. |
| 9 · Mesures | Acquisition, gel, cadence et modes M/S et G/D | La réponse de la cible et de ses aperçus vient du rendu impulsionnel SuperCollider. La durée d’un rendu neuf dépasse encore le budget interactif de 250 ms. |

Les [captures du graphe](graphe-audio/), les [captures Diagnostic et DSP](diagnostic-dsp/), le [dialogue des sources](sources-paires/README.md) et les [captures des effets](effets-vst3/) documentent les états déjà réalisés. Les verdicts des audits antérieurs portaient sur leurs préalables respectifs.

## Mesure de la réponse par SuperCollider

Les routes `GET …/response` et `POST …/response/preview` sont disponibles pour les sources et pour Master et Cue. Le moteur lit les valeurs et les noms de SynthDefs sur les nœuds du groupe sélectionné. Il rend la chaîne avec scsynth en mode hors temps réel, dans un répertoire temporaire privé. Un aperçu remplace des réglages dans la copie. Le score de mesure n’est jamais envoyé au serveur audio de la session.

À la fréquence de la session, l’excitation à −20 dBFS donne 16 384 échantillons par réponse. La mesure d’une source excite simultanément les entrées et combine l’énergie des deux sorties du mixeur. Master et Cue utilisent deux impulsions stéréo, l’une en phase et l’autre en opposition, pour séparer leurs réponses Mid et Side. La FFT est normalisée par l’amplitude d’excitation, lissée au 1/24 d’octave et échantillonnée entre 20 Hz et la plus petite valeur entre 20 kHz et Nyquist. Un silence mesuré conserve un gain nul en amplitude, représenté par une absence de valeur finie en dB.

Le moteur indique les étages exclus de la mesure de réponse linéaire. Un insert VST3 actif dont le traitement ne peut pas être reproduit en NRT rend la mesure de la source indisponible. Les chemins de télémétrie et de transposition exclus de la copie de mesure sont conservés dans le graphe en direct. La session émet `response.changed` pour la cible modifiée. Les demandes identiques partagent le rendu et un nouvel aperçu annule le précédent.

Le graphe de chaîne et son aperçu utilisent les mesures de SuperCollider. Les contributions théoriques d’une bande isolée restent disponibles depuis l’API dédiée. Les trois courbes de transfert statiques de dynamique conservent leur calcul partagé. Le module client `ChainResponse.js` a été retiré.

Sur huit lectures consécutives du même score à 48 kHz, le rendu et la FFT ont pris une médiane de 189 ms pour le BHiPass de source (171 à 254 ms) et de 388 ms pour Master (187 à 438 ms). La mesure chronométrée exclut la consultation des nœuds du serveur, la construction du score et le transport HTTP. Sur le dernier banc de cinq rendus, les médianes de préparation plus rendu et FFT sont de 217,1 ms pour la source et 248,9 ms pour Master. Certains passages dépassent 250 ms avant même le transport HTTP. La suite intégrale passe avec 411 tests moteur réussis et deux tests VST3 conditionnels ignorés. Les 12 suites Qt passent. Le chemin en temps réel nécessiterait déjà 341 ms pour acquérir les 16 384 échantillons à 48 kHz. La première lecture lance scsynth avec les extensions de sa distribution. Le moteur réutilise le rendu par cible et révision et relance avec les chemins d’extensions usuels si une UGen manque.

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

L’essai avec la SynthDef mono native `mx_hpBHiPass_1`, construite depuis `engine/sc/source-defs.scd`, confirme la disponibilité de sa définition compilée pour un rendu NRT. Une source d’impulsion et la SynthDef du projet partagent le bus privé 16 dans le serveur hors ligne. À 80 Hz, avec Q = 1/√2 et une impulsion après stabilisation, le fichier rendu donne −3,01 dB à 80 Hz, −24,10 dB à 20 Hz et −0,00018 dB à 1 kHz. Ce lancement a pris 2319 ms pendant la compilation Qt. L’objectif de 250 ms pour les aperçus interactifs reste ouvert.

L’essai a également révélé un transitoire au démarrage du filtre. Une seconde mesure avec 20 ms de stabilisation avant l’impulsion et un coefficient réciproque de qualité de √2 donne −24,10 dB à 20 Hz, −3,01 dB à 80 Hz et moins de 0,001 dB d’atténuation à 1 kHz. Ce rendu a pris 2036 ms sur le poste, démarrage de scsynth compris. Ces réglages concernent uniquement le banc d’essai.

Sous Windows, avec SuperCollider 3.14.1, un premier essai hors temps réel a rendu une impulsion à −20 dBFS traversant un BHiPass à 80 Hz, à 48 kHz, dans un fichier WAV mono. Les trois lancements de scsynth ont pris 3966, 4084 et 2382 ms pendant une compilation Qt. Ces temps incluent le démarrage du processus. Cet essai ne représente pas encore le temps de calcul d’une chaîne de session, ne valide ni la parité ni les variantes et ne permet pas de choisir le mode de production. Aucune commande n’a été envoyée au serveur audio de la session.
