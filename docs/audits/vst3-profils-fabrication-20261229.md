# Profils Faust des modèles VST3 — 29 décembre 2026

## Périmètre et état

La sélection appartient à la fabrication d'un **modèle et d'une cible**, pas
au moteur ni au démarrage du plugin (AGENTS.md). Les mesures ci-dessous ne
modifient aucun DSP, paramètre, identité VST3, maquette, révision historique ou
profil par défaut. Elles ne constituent ni un test ASIO/PipeWire/Renoise, ni une
mesure de callback hôte, ni une publication. Le banc mesure le graphe Faust
sans analyse des sondes, pilote audio ou interface.

## Modèle parallèle modulé

Le vrai export de qualification de #334 (SCMixer
`005063f22bb9f71b0662e4e536055cef844cfeb5`, modèle Builder blob
`40687687e4688def9df5b7fa015283686e00ea6b`, source Faust
`ff3aa6c226eeeeabc24427924eac3043744fec6b61448df247b9ec1ea34b3d69`)
a servi à comparer les options officielles de la CLI Faust 2.95.5. Le
[rapport Linux](https://github.com/timox/SCMixer-Builder/pull/25#issuecomment-8170576198)
distingue les trois tailles vectorielles 16/32/64 et l'option LV1. Les 15
comparaisons multirate de ces candidats ont conservé l'audio, les quatre points
de mesure et les partitions bit à bit. Le scalaire `-scal -mcd 0` avait la
meilleure médiane de ce banc Linux, environ 23 % plus basse. L'API auxiliaire
Faust avait retiré `-vec` lors de la première tentative de comparaison ;
la CLI officielle et ses métadonnées ont permis de vérifier les vraies classes
vectorielles (Faust 2.95.5, dsp_aux.cpp L286–308).

Le [premier passage Windows](https://github.com/timox/SCMixer-Builder/pull/25#issuecomment-8170910911)
a été invalidé **pour la comparaison CPU** : MSVC lisait le même en-tête
candidat depuis le répertoire parent du fichier de mesure, les deux
exécutables avaient la même empreinte. Les tests SDK du vrai candidat étaient
verts, mais ne prouvaient pas la comparaison de profils.

[Contre-épreuve corrigée](https://github.com/timox/SCMixer-Builder/pull/25#issuecomment-8171019784)
— Builder HEAD `8ac4cf8f36cdd6aab7b07cc3eb04edfe6d890333`, arbre
`6be3d36d8f51db6cf50fdc47947d98de5a91bfa7`,
[run 52427988667](https://github.com/timox/SCMixer-Builder/actions/runs/52427988667),
job 162180226041. Compilation des deux cibles dans des étapes séparées et
traces MSVC `/showIncludes` distinctes. Windows Server 2022, EPYC 7763,
MSVC 19.44.35230, /fp:precise, Faust 2.95.5. 48 kHz, blocs 64, 750
blocs d'échauffement, cinq essais alternés de 4500 blocs mesurés.

| Scénario | p50 référence / mcd0 (µs) | p99 (µs) | Médiane des max (µs) |
| --- | ---: | ---: | ---: |
| Fixe | 17,1 / 15,2 | 19,9 / 15,9 | 54,2 / 62,8 |
| Mobile | 17,1 / 15,3 | 17,8 / 15,9 | 56,5 / 54,3 |

Tous les rendus respectifs ont la même empreinte audio ; les SHA des
exécutables sont distincts. SDK 44,1/48/96 kHz, quatre queues de profondeur,
erreur maximale zéro, restauration d'état ; CTest 7/7, Validator 47/0.
Artefact CI 18105342390 téléchargé, ZIP SHA-256
`ab14f03916b52c0316ad6ac0ea426b4edef415571a7f5fb02daecf315a273ff1`,
manifeste, DLL, éditeur, en-têtes et traces contrôlés. SHA-256 du rapport
`110b19ab7dc3a0a959a9b25f763f115883ecb2cd541e0dd69b8e4a182a8841ab`.
Le modèle de qualification et cette branche ne sont pas destinés à fusionner
ni à être publiés. Le gain médian n'est pas une garantie de temps réel.

## Quatre modèles effectivement enregistrés dans Builder

Builder `e6e8160638aa3709e7e1027e529a6904c430a825`, sources et
modèles vérifiés avec les SHA des définitions originales, sans changer les
révisions de fabrication :

| Modèle | Blob du modèle | Révision SCMixer |
| --- | --- | --- |
| LowEnd | `6708d9288b890e476a345bc82f5a049b1f56f97a` | `c09782b82336d3a55439cf3da9f3d4cae9ec289d` |
| LowEnd Boost | `92f10c2527b6e96eeeeb43d413460fce618a0693` | `c09782b82336d3a55439cf3da9f3d4cae9ec289d` |
| LowEnd Extended | `445a0270f231203ce4f0ec5c8c57189a3bbf758d` | `2ec7450fb83b30c63753028942ea7996717efaf4` |
| LowEnd Boost Extended | `fc1c1755a83aa97fe06acbf43d6a2e1ad5bc9c8f` | `0b8bf50a84a56c831c1701df4c8fd605f2ba0bf7` |

`portable_defs.py` est identique sur ces révisions (blob
`a81c7dbf0a2a67041742252be96f4b551f01c8be`), comme Graph.h
(`81ce4f09da511d20e566975ee3cc9b444b761b24`). GraphData et points de
mesure utilisent la version de générateur de chaque révision. La compilation
Faust des neuf options utilise le même préparateur natif et la vraie source
de chaque effet, SHA-256 du descripteur contrôlé. Les trois options qui
n'apportent pas de corps C++ distinct (mcd8, mcd32, mcd0-dlt32) ne sont pas
mesurées une seconde fois.

Les six corps C++ distincts de chacun des quatre modèles (24 cibles) sont
mesurés sous Linux, Faust CLI officiel 2.95.5, g++ 14.2 -O3
-ffp-contract=off -mfma, coeur logique 2 partagé, mêmes 48 kHz/blocs64, 750
et 4500 blocs. Calendrier du banc commun complété par les autres contrôles
continus : 8/3/8/3 commandes simultanées dans leurs domaines, puis restauration
aux valeurs enregistrées. Les 240 rendus (5 essais alternés, 2 scénarios par
cible) sont finis et non nuls, avec des sorties bit-identiques aux références
respectives. Voici les contre-épreuves, **pas** une sélection définitive :

| Modèle | Candidat | p50 fixe réf/cand (µs) | p50 mobile | p99 fixe | p99 mobile | sizeof classe (octets) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| LowEnd | mcd0 | 5,838 / 4,576 | 5,839 / 4,567 | 42,153 / 26,050 | 25,568 / 18,778 | 328 / 336 |
| LowEnd Boost | vec32-LV1 | 2,234 / 1,843 | 2,234 / 1,843 | 5,238 / 4,427 | 5,618 / 6,430 | 152 / 256 |
| LowEnd Extended | mcd0 | 5,829 / 4,547 | 5,829 / 4,547 | 27,902 / 20,311 | 57,657 / 46,099 | 328 / 336 |
| LowEnd Boost Extended | mcd0 | 1,732 / 1,662 | 1,732 / 1,662 | 4,967 / 2,874 | 2,814 / 2,474 | 120 / 120 |

Les maxima varient fortement et des blocs dépassent leur budget théorique
sur ce runner partagé. Le Boost Extended n'a pas de gain médian important.
Le Boost historique ne doit pas être remplacé ni perdre son identité. Une
option avantageuse sur un modèle ne doit pas être imposée aux autres.

La contre-épreuve forte sur les quatre candidats et références utilise
l'exécuteur Graph commun, 1500 blocs, 44,1/48/96 kHz, partitions 64 ou
17+1+29+17, chaque commande continue aux deux extrêmes puis retour. Les 48
rendus sont bit-identiques par modèle et fréquence, erreur maximale zéro ;
crêtes flottantes jusqu'à 88,972641 (Extended) et 19,0339088 (Boost Extended).
Aucun écrêtage ou nouveau bridage introduit. Les différences historiques des
effets sont conservées.

[Preuves détaillées et SHA des rapports](https://github.com/timox/SCMixer-Builder/pull/25#issuecomment-8171255209).
La [contre-épreuve Windows](https://github.com/timox/SCMixer-Builder/pull/25#issuecomment-8171405242)
est terminée : [run 52430200924](https://github.com/timox/SCMixer-Builder/actions/runs/52430200924),
HEAD `bb1a5be295417a375fc02e3771241927b8aa7275`, arbre
`834b101dd0a3768e824fcb98109241e2ca5b007d`. Select et deux jobs verts
(162187543646 Extended, 162187543656 Boost). Les checkouts Builder,
SCMixer, sondes 0b8bf50a, FaustCollision df1fc95 et SDK 3cdf9ca5 sont
attestés dans les logs. Même protocole headless Windows Server 2022,
EPYC 7763, Faust CLI 2.95.5, MSVC 19.44.35230 /fp:precise.

| Modèle / option réelle | p50 fixe réf/cand (µs) | p50 mobile | p99 fixe | p99 mobile |
| --- | ---: | ---: | ---: | ---: |
| Extended / -scal -mcd 0 | 8,1 / 7,1 | 8,1 / 7,0 | 8,3 / 7,4 | 8,3 / 7,3 |
| Boost historique / -vec -vs 32 -lv 1 | 2,5 / 3,8 | 2,5 / 3,8 | 2,6 / 4,0 | 2,6 / 3,9 |

Les 40 rendus ont une empreinte identique par modèle et scénario ; zéro
bloc hors budget sur ces deux runners. Le vectoriel Boost est donc refusé
pour cette cible Windows (+52 % p50), malgré son résultat Linux. Le
scalaire Extended réduit la médiane de 12,35 % / 13,58 %. Aucun profil
n'est sélectionné par cette PR documentaire.

SDK 44,1/48/96 kHz, deux Validator 47/0, CTest 7/7 et 8/8.
Les crêtes Extended 6,30761 / 6,30760 / 6,30761 sont préservées, la
protection du Boost historique est inchangée. Les ZIP de la CI ont été
téléchargés, les modèles comparés aux blobs historiques (CRLF seul),
sources DSP, GraphData, DLL, éditeur, en-têtes et traces vérifiés. Les
empreintes des exécutables de mesure sont distinctes dans chaque rapport ;
leurs binaires de mesure ne sont pas inclus dans le ZIP.

| Modèle | Artefact CI | SHA-256 ZIP | SHA-256 rapport |
| --- | ---: | --- | --- |
| Extended | 18105729926 | `7da8c4675ed8f4871cc73b1c6b3ecaf75f050ed91e6acc111d45b139438a7b87` | `0f630478e3cc8f1d02fd514ef2ebb61d476f08b6acb111bff554060d0e6de5e0` |
| Boost | 18106107840 | `9d8bb8dc2af30cb654290fd68595ac821b191f410df13ccf303765cd18cd6d7c` | `7b60d865f5a9214afb1bfecc43a32daf8465a57b56ea8a5a0e6d8bedbc844caa` |

Save/draft et installation ignorés ; ni publication ni qualification
Renoise. La branche de qualification n'est pas destinée à fusionner.

## Écart restant : manifeste commun par VST3

Le jalon AGENTS.md exige le fichier canonique `compile-options.json`
contenant les invocations réellement exécutées, l'identité du modèle, la
cible, les sources et en-têtes effectifs, la chaîne et le statut de
qualification. Ne pas confondre l'empreinte du binaire avec une preuve des
options effectivement exécutées.

Le ZIP normal de LowEnd (Builder #25, CI 52416760595, artefact 18101106206,
SHA-256 `400a74c0d99df4631dafbf843df04343022e99e73c53874252ca5dd668b8699c`)
a été téléchargé et contrôlé. Le manifeste provenance indique le checkout
`e82314c5e68a991806e3783a7d3c1134222229df` et SCMixer c09782b ;
modèle, source, DLL et éditeur correspondent, Validator 47/0. Ni
`compile-options.json` ni son SHA ne figurent dans ce ZIP. La classe porte
les métadonnées Faust `-mcd 16` par défaut, mais elles ne documentent pas
les invocations ni les options MSVC effectives.

Cause : `generator/generate.py` de Builder main (blob
`bf4fea2d1c01cd69d56f930ee59fed00f5a99b54`) appelle `generate_dsps` sans
record ; le workflow ne publie pas ce fichier. Le module commun
`compile_options.py` a déjà les fonctions `run_faust`,
`record_generated`, `write_record` et `new_record`, ce dernier interrogeant
actuellement le compilateur par `--version` pour g++. Il faut raccorder
la version MSVC réellement utilisée et les commandes natives effectives,
sans second schéma, sans modifier les pins historiques ni réécrire le
wrapper. Cette évolution doit être coordonnée avec le propriétaire du SDK et
les modifications du même module dans #332. Voir
[coordination Builder #26](https://github.com/timox/SCMixer-Builder/pull/26#issuecomment-8171297510).
Pas de correction annoncée tant qu'un ZIP normal ne contient pas ce
manifeste canonique et sa preuve d'identité.

Toute configuration choisie ultérieurement devra conserver l'identité
exacte modèle/cible/générateur et être vérifiée par le procédé commun, sans
recalcul du profil à l'ouverture du plugin ni sélection automatique de
secours.
