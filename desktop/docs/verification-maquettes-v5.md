# SCMixer · vérification des maquettes du 5 décembre

## Complément « Couloirs »

La référence courante est l’archive `SCMixer-design-system-2026-12-05-couloirs.zip`. Les 199 fichiers ont été vérifiés contre l’archive après installation dans la copie de travail. Cette livraison ajoute la [maquette 10](../../assets/design-system/maquettes/maquette-10-couloirs.html), précise la [carte des entrées](../../assets/design-system/consignes-agents/carte-entrees-agent.md) de la maquette 6 et fournit les maquettes autonomes 1 à 4. Le tableau plus bas décrit la passe effectuée sur la livraison immédiatement précédente.

Le correctif livré sous le même nom le 5 décembre à 01 h 26 modifie sept fichiers de référence sur 199. Son empreinte SHA-256 est `B2963277CB497E2757F6C4A11ED77C1DC52ACD2F3212A1B9DBC4D0E5AE5EF157`. Les maquettes HTML et PNG et la consigne de la carte des entrées ont la même empreinte qu’avant le correctif.

La [définition des couloirs](../../assets/design-system/design-system/couloirs.md) fixe désormais trois types dans l’ordre suivant : sources, bus, puis sorties Master et Cue. Ces dernières reçoivent les envois et aboutissent aux canaux physiques. Les étapes et réglages audio existants doivent être préservés à la migration. Les répartiteurs conservent jusqu’à six bandes LR4 et deux niveaux de découpage.

## Revue des seize maquettes antérieures

**Maquette 6 révisée.** Lors de l’audit de `f19387d`, `SourcePairMap.qml` affichait 128 cases et seize lignes pour 256 entrées. La correction est documentée avec le cas Traktor, les tests de géométrie et les interactions dans le [bilan de la carte canal par canal](sources-paires/carte-entrees.md).

**Diagnostic P11.** La dernière consigne demande de réutiliser la route `GET /api/synthdefs/{name}/graph`, déjà déclarée dans `engine/openapi.yaml` et servie par `engine/src/api/routes/engine.js`. Le test de mx_in_2 confirme que le lissage a une plage de nœuds inconnue. La maquette 8 quater exige que le moteur conserve la provenance des UGens lors de la construction des étages composites. Voir [l’association aux étages](../../engine/src/contract/descriptors.js) et le [test d’intégration sclang](../../engine/tests/sc-integration.test.js).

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
| 8 quater · Graphe compilé | Inspection d’un nœud et de ses voisins | La vue du graphe complet avec ports et périmètre d’étage reste à réaliser. Le moteur ne connaît pas toujours ce périmètre. |
| 9 · Mesures | Acquisition, gel, cadence et modes M/S et G/D | Spectre initialement replié, sorties dans Mixage, colonne de 355 px au lieu de 420. La référence exige aussi la réponse impulsionnelle mesurée sur la cible. |

Les [captures du graphe](graphe-audio/), les [captures Diagnostic et DSP](diagnostic-dsp/), le [dialogue des sources](sources-paires/README.md) et les [captures des effets](effets-vst3/) documentent les états déjà réalisés. Les verdicts des audits antérieurs portaient sur leurs préalables respectifs.

## Essai M3

### Préalables Qt de Mesures

Après reconstruction, les douze suites CTest passent et l’outil de capture produit 24 vues sur fixtures. La [capture de l’espace Mesures](captures/mesures-prealables.png) montre la cible source mono, le suivi désactivé et l’échelle ajustée à +6/−12 dB. Elle montre également que le spectre démarre encore replié et que la colonne des sorties reste à construire pour la maquette 9.

Les panneaux `WaveformPanel` et `ResponsePanel` appartiennent maintenant à leur espace. Le modèle `MeasuresContext` propose une cible indépendante et un suivi facultatif, désactivé à l’ouverture. La suite Qt exerce le changement de cible, le suivi, le retour à la cible précédente et l’absence de commande audio. Les révisions de configuration des sources actualisent la liste des cibles.

La réponse utilise `ResponseScale` sur les données confirmées et les aperçus. Les tests couvrent la réponse plate, la coupure avec bosse, un pic à +14 dB, le plancher, les trois modes fixes et les graduations aux deux extrémités. Les dimensions du panneau de réponse et les deux épaisseurs de l’onde viennent du thème. Le tracé pointillé de l’onde avant traitement et la composition finale de la maquette restent à vérifier.

Le calcul de la courbe en production et le résumé des étages (M3 et M6) restent ouverts. La sonde spectrale avant/après installée sur le signal réel et la réponse impulsionnelle de la copie de chaîne répondent à deux questions différentes.

### Résultats sur le banc hors temps réel

L’essai avec la SynthDef mono native `mx_hpBHiPass_1`, construite depuis `engine/sc/source-defs.scd`, confirme la disponibilité de sa définition compilée pour un rendu NRT. Une source d’impulsion et la SynthDef du projet partagent le bus privé 16 dans le serveur hors ligne. À 80 Hz, avec Q = 1/√2 et une impulsion après stabilisation, le fichier rendu donne −3,01 dB à 80 Hz, −24,10 dB à 20 Hz et −0,00018 dB à 1 kHz. Ce lancement a pris 2319 ms pendant la compilation Qt. L’objectif de 250 ms pour les aperçus interactifs reste ouvert.

L’essai a également révélé un transitoire au démarrage du filtre. Une seconde mesure avec 20 ms de stabilisation avant l’impulsion et un coefficient réciproque de qualité de √2 donne −24,10 dB à 20 Hz, −3,01 dB à 80 Hz et moins de 0,001 dB d’atténuation à 1 kHz. Ce rendu a pris 2036 ms sur le poste, démarrage de scsynth compris. Ces réglages concernent uniquement le banc d’essai.

Sous Windows, avec SuperCollider 3.14.1, un premier essai hors temps réel a rendu une impulsion à −20 dBFS traversant un BHiPass à 80 Hz, à 48 kHz, dans un fichier WAV mono. Les trois lancements de scsynth ont pris 3966, 4084 et 2382 ms pendant une compilation Qt. Ces temps incluent le démarrage du processus. Cet essai ne représente pas encore le temps de calcul d’une chaîne de session, ne valide ni la parité ni les variantes et ne permet pas de choisir le mode de production. Aucune commande n’a été envoyée au serveur audio de la session.
