# Réutilisation du catalogue SC-VST dans l'atelier SCMixer

L'objectif est de conserver la source DSP dans son dépôt propriétaire, de passer
par la chaîne Faust existante et de ne publier dans le catalogue VST3 SCMixer
que les traitements dont le contrat est vérifié. Ce test n'ajoute ni moteur,
ni deuxième catalogue, ni portage des algorithmes SC-VST.

**Correction du 27 décembre 2026 :** les chiffres historiques des rendus à
contrôles mobiles ci-dessous sont conservés pour retracer les campagnes.
Le verdict actuel est celui de la section « Correction du calendrier NRT »
et des audits JSON mis à jour. Les 34 comparaisons statiques restent inchangées.

## Qualification initiale reproductible

Depuis un environnement contenant les deux dépôts amont et sclang :

```sh
python3 experiments/qt-faust/portable/qualify_sc_vst.py \
  --sc-vst ../SC-VST --faustcollision ../faustcollision > acid-compatibility.json
```

Le script découvre les fichiers Acid dans le dépôt SC-VST, exécute son propre
`direct/compile.scd` sans démarrer de serveur audio, lit le SynthDef via le
parseur FaustCollision et appelle son traducteur. Il renvoie 1 si un traitement
n'est pas compilé ou traduit. Le rapport est un résultat d'essai, pas une
liste positive et ne doit pas être embarqué dans les artefacts. Même une
traduction réussie ne valide pas à elle seule une admission : compiler le DSP
Faust, puis qualifier ports, paramètres, rendu, transitions et coût CPU selon
les règles de SCMixer. Pour un sclang avec configuration particulière, fournir
`--sclang` et `--sclang-config`.

### Résultat mesuré le 27 décembre 2026

- SC-VST : `bc1a4dfa30bc1822dfb346172d1579d138941b46` (sources Acid et
  compilateur direct vérifiés par empreintes Git).
- FaustCollision : `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`, révision
  épinglée par le workflow portable SCMixer. Appel direct au traducteur, sans
  l'override SCMixer du ramping MulAdd (sans incidence sur ces refus de
  catégories de signal).
- sclang 3.13.0, Python 3.12.16, Linux, sans serveur audio ni hôte VST3.

| Test | Résultat |
|---|---:|
| SynthDefs compilés par SC-VST | 24/24 |
| Traductions FaustCollision acceptées | 0/24 |
| Premiers refus : bus serveur `In` | 18 |
| Premiers refus : buffer serveur `MaxLocalBufs` | 6 |
| Graphes avec lectures de bus de contrôle 0 et 16 | 24 |
| Graphes avec FFT, IFFT et LocalBuf (Acid 19–24) | 6 |

Les 24 graphes lisent le bus de macros et un bus de transport (tempo,
phase, validité) propre au plugin SC-VST ; le compilateur direct alimente
le signal par un bus audio serveur. FaustCollision accepte les entrées
audio `SoundIn` mais refuse les autres bus serveur. Pour les six effets
spectraux, le traducteur exclut également les buffers et opérations FFT/PV.
Les nombres ci-dessus sont les premiers refus, non une liste exhaustive
de toutes les incompatibilités restantes.

La modulation de SC-VST (`dsp/Modulation.h`, `dsp/SoundChange.h`) est
une implémentation C++ du plugin : routage vers macros et Dry/Wet, sources
de modulation, séquenceur, exchange d'état et mesures. Ce code n'est pas
un DSP Faust ni un SynthDef. Le présent essai ne qualifie pas sa réutilisation
dans le moteur Faust. Copier les processeurs C++ dans le chemin audio de
SCMixer créerait une deuxième implémentation de modulation, ce qui n'est
pas autorisé.

## Blocages identifiés avant le raccordement

Un raccordement explicite du transport et des macros SC-VST au
contrat de paramètres/bus hôte SCMixer est nécessaire ; le second essai ci-dessous
évalue ce raccordement avec le traducteur existant. Les extensions éventuellement nécessaires
appartiennent à la chaîne commune, pas à une copie des 24 formules.
Pour les six effets FFT, qualifier la disponibilité d'un équivalent
fidèle avant toute admission. Pour la modulation, inventorier les
fonctions Faust déjà disponibles et les paramètres existants, puis
qualifier le comportement sans ajouter de moteur C++ parallèle.

À ce stade, aucune nouvelle entrée Acid ni source de modulation n'est
déclarée admissible dans la bibliothèque SCMixer. L'échec est explicite ;
aucune substitution ni import automatique d'un effet incompatible.

## Raccordement du contrat Direct (deuxième essai)

Le compilateur original SC-VST construit le graphe inchangé. Le raccord
`bind_direct.py` utilise le modèle de données du parseur FaustCollision
pour remplacer exclusivement les trois lectures de bus de l'ABI Direct :
entrée stéréo 2 → SoundIn, seize macros physiques → contrôles nommés,
transport 16..18 → trois contrôles distincts (BPM, phase sur quatre temps,
position valide). Toute autre topologie de bus, largeur ou contrôle caché
est refusée. Les UGens du traitement et leurs connexions sont conservés.
Le traducteur est celui utilisé par SCMixer, avec son réglage MulAdd
partagé par `translate_portable.py`. Aucun changement du code audio original.

L'installateur SC-VST crée les presets dans un répertoire temporaire de
fabrication. Les bornes et valeurs par défaut sont lues par ses propres
`Preset`, `argumentLabels` et `macroRanges` (petit exécutable hors ligne).
Les contrôles réellement utilisés sont vérifiés dans la description JSON
produite par le compilateur Faust. Les DSP et leurs bibliothèques générés
restent hors du dépôt : ils ne deviennent pas des copies à maintenir.

```sh
python3 experiments/qt-faust/portable/qualify_sc_vst.py \
  --sc-vst ../SC-VST --faustcollision ../faustcollision \
  --bind-direct ./acid-build > acid-build-report.json
PYTHONPATH=../faustcollision python3 -m unittest discover \
  -s experiments/qt-faust/portable -p test_bind_direct.py

# Linux : l'architecture de référence FaustCollision instancie le DSP sur
# la pile ; certains délais Acid dépassent les 8 Mio par défaut.
# Limite explicite pour ce processus de qualification seulement.
ulimit -s 262144
python3 experiments/qt-faust/portable/compare_sc_vst.py \
  --generated ./acid-build --report acid-build-report.json \
  --faustcollision ../faustcollision --faust-include /usr/include \
  > acid-fidelity.json
```

Dépendances du dernier essai : numpy, scipy et outils de compilation de
FaustCollision ; fournir les chemins sclang/scsynth et plugins si
nécessaire (voir --help). Le premier script retourne 1 car sept
traitements ne sont pas traduits, même si les autres résultats sont
utilisables par l'essai suivant. Le second script rend chaque traitement
compilé, utilise le comparateur amont et retourne 1 si un seuil est dépassé.

### Résultats mesurés (Faust 2.79.3, même révision des deux dépôts)

| Étape | Résultat |
|---|---:|
| SynthDefs directs inchangés | 24/24 |
| Traduction après raccord du contrat | 17/24 |
| Compilation Faust C++ stéréo et vérification des contrôles | 17/24 |
| Fidélité statique : deux scénarios conformes aux seuils amont | 12/24 |
| Traduits mais seuil de fidélité statique dépassé | 5 |
| Refus de traduction (PitchShift à dispersion variable, FFT/PV) | 7 |

Rendu à 48 kHz, blocs de 64, deux secondes de sonde déterministe stéréo
avec deux fréquences distinctes et un bruit faible. Les presets sont à
leurs valeurs par défaut. Deux scénarios : transport indisponible (phase
libre) et transport valide, BPM 140, phase **fixe** 0,125 ; ce dernier
ne simule pas la progression de la position de l'hôte. Certains effets
sont silencieux à cette phase, ce qui ne démontre pas leur fidélité sur
tout un cycle. Le comparateur FaustCollision utilise sa métrique et son
seuil pour chaque graphe, avec ses règles de comparaison de démarrage.

| Effet au-dessus du seuil | Seuil RMS relatif | Phase libre | Phase fixe |
|---|---:|---:|---:|
| 02 Rafale | 0,0005 | 0,00100449 | 0,000000706 |
| 08 Frein | 0,0005 | 0,00077229 | 0,000000644 |
| 09 Puzzle | 0,0003 | 0,00301162 | 0 |
| 12 Gorge | 0,0025 | 0,00333449 | 0,00253194 |
| 15 Orbite | 0,0003 | 0,00256737 | 0,00264097 |

Conformes dans les deux scénarios : Morsure, Trance Gate, Repli, Dub acide,
Robot, Miroir, Ricochet, Squelch, Corde, Metal, Pixels et Hangar.
Prisme reste refusé par le traducteur car `pitchDispersion` est une
entrée variable qui doit être constante nulle dans le port existant.
Les six effets spectraux restent exclus ; aucun n'a été remplacé.

Les trois tests du raccordement vérifient l'immutabilité du graphe
original, la remappabilité des références et le rejet des bus/contrôles
hors contrat. Ce banc n'est pas une admission VST3 : restent notamment
les transitions temporelles du transport, les balayages des macros,
les mesures de coût par cible, et le raccordement des trois contrôles
de transport à l'hôte réel dans le générateur et le moteur Faust communs.
Le test ne transforme pas les contrôles de transport en boutons de
l'atelier. Un seul plan et une seule chaîne Faust restent requis.

## Transport évolutif (troisième scénario)

Le banc existant ajoute un scénario `phase-sweep`, inclus par défaut avec les
deux scénarios statiques (`--scenario static` ou `--scenario phase-sweep`
permettent de sélectionner les essais). Le signal et les paramètres des
presets, la fréquence, le bloc et les seuils restent identiques. La phase
normalisée progresse de 0 à 1 sur quatre temps à 140 BPM et se replie :
1 500 valeurs physiques float32, une par bloc de 64 échantillons, pendant
2 s à 48 kHz. Ce comportement est celui de la phase de SC-VST
(`dsp/Modulation.h`, `phase += seconds*bpm/240.`, révision ci-dessus).
Le même fichier alimente le bus 17 de la référence NRT et la zone Faust
`hostPhase`, et non un deuxième calcul de phase dans le moteur. Le script
NRT existant émet les événements `c_set`; le renderer amont
`tests/arch_render.cpp` (FaustCollision épinglé ci-dessus) est étendu
uniquement sur la lecture de contrôles et les frontières de bloc, dans
le dossier temporaire du banc. Sa boucle audio, ses I/O, sa fabrique Faust
et son comparateur ne sont pas recopiés. Une modification inattendue de
l'architecture amont ou un calendrier invalide provoque un échec explicite.

Qualification locale effectuée sur les DSP déjà générés (mêmes révisions,
Faust 2.79.3, sclang 3.13.0, g++). Les 51 comparaisons ont produit des
sorties stéréo finies, sans erreur d'exécution. Les 34 scores statiques
sont strictement identiques aux résultats précédents. Résultat dynamique :
10 conformes dans les trois scénarios et 7 non conformes parmi les 17
compilés ; les 7 refus de traduction restent inchangés.

| Effet non conforme | Seuil amont | Phase évolutive |
|---|---:|---:|
| 02 Rafale | 0,0005 | 0,00100449 |
| 08 Frein | 0,0005 | 0,00640451 |
| 09 Puzzle | 0,0003 | 0,00301161 |
| 12 Gorge | 0,0025 | 0,00333449 |
| 14 Metal | 0,005 | 0,01642086 |
| 15 Orbite | 0,0003 | 0,63203579 |
| 17 Pixels | 0,0003 | 0,22778483 |

Metal et Pixels, conformes à phase fixe, ne le sont plus en phase
évolutive. Restent conformes : Morsure, Trance Gate, Repli, Dub acide,
Robot, Miroir, Ricochet, Squelch, Corde et Hangar. Ne pas admettre
les autres ni augmenter les seuils pour les faire passer. Le banc retourne
1 pour signaler ces écarts ; il ne s'agit pas d'une panne du test.
Restent à qualifier les changements de tempo, les sauts de position,
le balayage des macros, et le comportement et coût sur la cible hôte
réelle. Aucune entrée supplémentaire n'est admise au catalogue à ce stade.

## Balayage indépendant des macros physiques (quatrième essai)

Le rapport de génération expose désormais `macroSlots` (ordre des seize
emplacements, nom, bornes et défaut extraits par le décodeur SC-VST existant),
en remplacement de `macroDefaults`. Régénérer le rapport de fabrication
avec `qualify_sc_vst.py` avant de lancer ce banc ; les anciens rapports
ne contiennent pas l'identité ni les bornes nécessaires. Aucun second
référentiel de macros. Le calendrier déjà utilisé pour la phase est
étendu à un emplacement physique et à une zone Faust identifiés ; les
mêmes scripts de rendu, le même compilateur et les mêmes seuils servent
aux deux types de contrôles. `--scenario macro-sweep` ne joue que les
macros, `--scenario all` (défaut) conserve les trois essais précédents.

Pour chaque macro effectivement lue par le DSP, un essai indépendant
part du défaut, le tient, rampe jusqu'au minimum, tient le minimum,
rampe jusqu'au maximum, tient le maximum puis revient au défaut. Les six
segments durent chacun 250 blocs de 64 échantillons ; les 1500 valeurs
float32 sont identiques dans les deux rendus. Les autres contrôles sont
aux valeurs du preset ; le transport est libre pour ce scénario. Ces
bornes sont celles de `direct/MacroRanges.h` et du preset SC-VST obtenu
par son propre installateur, pas des limites ajoutées par SCMixer.

Qualification locale : 24 SynthDefs recompilés, 17 traductions et sources
DSP/SynthDef strictement identiques aux 17 précédentes. Faust 2.79.3,
sclang 3.13.0, g++ 14.2.0 (Linux x86_64), 187 comparaisons réelles (51 de
transport et 136 de macros), aucune erreur d'exécution ou sortie non
finie. Les 51 résultats antérieurs sont identiques ; 89/136 balayages
respectent les seuils. Sept effets passent les onze scénarios, dix effets
compilés échouent à au moins un seuil, sept ne sont toujours pas traduits.

| Effet | Macros conformes (sur 8) | Macros hors seuil |
|---|---:|---|
| 01 Morsure | 8 | — |
| 02 Rafale | 0 | bpm, sync, divisions, longueur, accent, drive, filtre, niveau |
| 03 Trance Gate | 8 | — |
| 04 Repli | 8 | — |
| 05 Dub acide | 8 | — |
| 06 Robot | 7 | grain |
| 07 Miroir | 5 | bpm, tranches, vitesse |
| 08 Frein | 0 | bpm, sync, cycles, chute, debut, ombre, drive, niveau |
| 09 Puzzle | 0 | bpm, sync, cycles, ordre, largeur, accent, drive, niveau |
| 10 Ricochet | 6 | bpm, pas |
| 11 Squelch | 8 | — |
| 12 Gorge | 0 | bpm, sync, bouche, cycles, largeur, glisse, drive, niveau |
| 13 Corde | 8 | — |
| 14 Metal | 8 | — |
| 15 Orbite | 0 | bpm, sync, centre, excursion, cycles, stereo, drive, niveau |
| 17 Pixels | 7 | bpm |
| 18 Hangar | 8 | — |

Restent conformes aux onze scénarios : Morsure, Trance Gate, Repli, Dub
acide, Squelch, Corde et Hangar. Robot (grain), Miroir (bpm, tranches,
vitesse) et Ricochet (bpm, pas) ne répondent plus à la qualification une
fois leurs macros parcourues. Metal passe ses huit macros mais échoue
toujours à la progression du transport. Aucun seuil n'est modifié.
Les résultats bruts et les empreintes des programmes/calendriers sont
conservés dans [le rapport d'audit JSON](../../../docs/audits/sc-vst-acid-macro-20261227.json),
qui n'est pas une liste positive ni une source de fabrication. Le code de
sortie 1 du banc signale les écarts mesurés. Les séquences trop courtes
pour établir le régime permanent d'un effet long, les macro-mouvements
simultanés, les changements et sauts de transport et l'exécution hôte
VST3 réelle restent des limites ; aucun DSP n'est admis à ce stade.

## Admission de sept sources au catalogue natif de l'atelier

Après la campagne précédente, les sept effets conformes aux onze scénarios
sont importés dans le fichier existant `engine/src/contract/faust-dsp.json`,
à côté de Low End, sous des identifiants stables `scvst.acidNN`. Le
générateur hors ligne `sync_sc_vst.py` consomme le rapport de traduction,
les sources Faust générées et l'audit complet, vérifie les empreintes des
programmes et refuse toute admission incomplète. Les auteurs restent dans
SC-VST ; aucune nouvelle formule ni bibliothèque DSP d'exécution.
Exemple après régénération du rapport par `qualify_sc_vst.py` :

```sh
python experiments/qt-faust/portable/sync_sc_vst.py \
  --catalogue engine/src/contract/faust-dsp.json \
  --generated /path/to/generated --report /path/to/generated.json \
  --evidence docs/audits/sc-vst-acid-macro-20261227.json \
  --sc-vst /path/to/SC-VST
```

Les empreintes de provenance des textes versionnés sont calculées avec
les fins de ligne LF canoniques (checkout Windows CRLF accepté) ; celles
des programmes générés restent des empreintes octet pour octet.
Utiliser le commit SC-VST et FaustCollision consignés dans l'audit ;
`--check` vérifie la reproductibilité du snapshot. La synchronisation
SC-DSP préserve ces imports externes (PR SC-DSP #11).
Les huit macros physiques lues sont les seuls paramètres éditables ;
les trois zones de transport sont écrites par l'hôte à chaque bloc
avec les valeurs issues de `Transport::write` de SC-VST, pas via Values.
Le graphe refuse un transport absent pour un effet qui l'exige.
Les librairies FaustCollision et les options de compilation de la
qualification sont réutilisées par le compilateur natif existant.

Essai local du graphe hôte : 7 effets en série, 48 kHz, blocs de 64,
1500 blocs (transport libre, puis 140 BPM et position négative, puis
170 BPM avec saut de position, deux modifications de macro). Les 7
sorties d'étage sont finies, non nulles, et identiques à la chaîne
de classes Faust correspondantes avec le mixage d'insert existant.
Écart maximum : 0 ; deux mesures locales successives : moyenne
56,547 à 70,544 µs/bloc, maximum 397,668 à 2913,948 µs/bloc sur
l'environnement partagé (pas une garantie temps réel ; 1,333 ms par bloc). Le banc compile aussi les sources mixtes
et Low End, vérifie le refus mono et les paramètres internes non
automatisables. Ce test n'est pas une validation VST3 dans Renoise ni
une qualification de toutes les combinaisons de macros.

## Interaction des macros physiques (balayage simultané)

L'essai `--scenario macro-joint` est une qualification complémentaire,
pas une nouvelle liste d'admission. La campagne historique `--scenario all`
conserve ses scénarios et ses valeurs. La correction du calendrier NRT ci-dessous
modifie uniquement les instants des commandes de la référence.
Avec les mêmes révisions de SC-VST et FaustCollision, le même signal, les
mêmes bornes physiques et seuils, le calendrier existant accepte maintenant
plusieurs colonnes : chaque ligne représente un bloc de 64 échantillons.
Les deux lecteurs consomment les mêmes valeurs float32 ; le score NRT
applique les huit contrôles en un seul message `c_set` au même instant,
et l'architecture FaustCollision les écrit avant l'appel `compute`.
Le générateur du calendrier reste seul responsable des bornes, valeurs
initiales et identités. Aucun chemin d'exécution audio n'est modifié.

Chaque macro évolue sur les six segments de 250 blocs déjà définis
(défaut, minimum, maximum, retour au défaut) ; les trajectoires des slots
impairs sont parcourues en sens inverse pour éviter que toutes les macros
atteignent simultanément le même bout de leur plage. Transport libre.
Une seule trajectoire combinée par effet : ce n'est pas une exploration
exhaustive des combinaisons. Reproduction, en réutilisant les artefacts
de la compilation précédente :

```sh
ulimit -s 262144
python3 experiments/qt-faust/portable/compare_sc_vst.py \
  --generated ./acid-build --report acid-build-report.json \
  --faustcollision ../faustcollision --faust-include /usr/include \
  --output ./acid-joint --scenario macro-joint > acid-joint.json
```

Qualification locale sur les 17 programmes compilés, dont les SHA-256
DSP et SynthDef sont strictement identiques à ceux de #282 : 17 sorties
stéréo finies et d'énergie non nulle pour les deux rendus, 5 conformes,
12 au-dessus de leur seuil. Les sept refus de traduction restent hors
périmètre. Rejeu des onze scénarios historiques de Morsure : scores
strictement identiques. Les premiers échecs de six instanciations sous
une pile Linux de 8 Mio sont dus à la pile du renderer de référence
(AddressSanitizer : stack-overflow à l'entrée de main pour Dub acide),
pas à une transition DSP ; les six rendus ont été exécutés avec la
limite de pile du protocole existant, 256 Mio.

| Effet déjà admis | Seuil | Score simultané | Résultat |
|---|---:|---:|---|
| Morsure | 0,034 | 0,000542748 | conforme |
| Trance Gate | 0,0003 | 0,000684588 | hors seuil |
| Repli | 0,034 | 0,001495977 | conforme |
| Dub acide | 0,034 | 0,005429373 | conforme |
| Squelch | 0,02 | 0,003905952 | conforme |
| Corde | 0,0003 | 0,000806222 | hors seuil |
| Hangar | 0,0003 | 0,000147766 | conforme |

Résultats complets, empreintes des programmes et calendriers, énergie
des sorties : [audit JSON](../../../docs/audits/sc-vst-acid-macro-joint-20261227.json).
Les deux effets hors seuil ne sont pas qualifiés pour cette interaction ;
les autres effets restent soumis aux limites du scénario et du transport.
Aucune admission supplémentaire, modification du DSP, suppression
d'identifiant de modèle existant ni relaxation de seuil dans ce lot.
Une correction des écarts et une décision explicite sont nécessaires
avant toute évolution de leur admission (le générateur refuse déjà la
perte silencieuse d'une admission). Pas de mesure CPU, ni de test hôte.

## Correction du calendrier NRT — qualification actualisée

Le diagnostic Trance Gate / Corde a identifié un défaut du **banc**, pas du
moteur Faust : sur SuperCollider 3.14.1, [SC_World.cpp:687–718](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/scsynth/SC_World.cpp#L687-L718)
(blob `25682d4997de10c0333a5b409f3b74a89674ea3a`), la boucle NRT
exécute les bundles dont `schedTime <= nextTime` avant `World_Run`.
Une commande horodatée exactement à la frontière peut donc affecter le
bloc précédent. Les zones de l'architecture Faust étaient, elles, écrites
avant le bloc prévu. Le premier bloc de la sonde de niveau recevait
0,4215261 au lieu de 0,419999987. La dérive d'arrondi des horodatages
produisait aussi des décalages isolés plus tard.

Correction unique dans `render_direct_reference.scd` : envoyer le
`c_set` au milieu du **bloc de contrôle visé**, `(index*64 + 32)/48000`.
Le moteur NRT applique toute la commande avant la computation du bloc,
indépendamment du sample offset : [meth_c_set](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/scsynth/SC_MiscCmds.cpp#L1466-L1484)
écrit directement dans mControlBus (blob `03a3277902b96a273dd0a933346b5c72db989414`). Aucune interpolation, DSP, valeur ou seuil modifié.
Le test dédié réutilise le calendrier physique existant et les UGen
officiels In.kr / K2A pour constater le bloc effectivement reçu :

```sh
python3 experiments/qt-faust/portable/test_direct_timing.py
```

Local, SC 3.13 à 48 kHz / bloc 64 : avant, **17/1500 blocs** dépassent
2e-6 (erreur max 0,00152613223), après **0/1500**, max 2,34693289e-7.
Le maximum après correction est une erreur d'interpolation float32
du contrôle, pas un changement du seuil de comparaison des effets.

Réexécution ciblée : 170 références NRT rejouées sur les mêmes calendriers
et signaux (17 phases, 136 macros individuelles, 17 macros simultanées).
Les sorties Faust précédentes restent octet pour octet identiques ;
les 170 scores avant correction ont été recalculés strictement identiques
aux rapports précédents avant de comparer au nouveau rendu. Pour les
fichiers unitaires historiques, le même déplacement est appliqué à leur
ancien format de calendrier ; conversion d'une phase Metal au format
matriciel actuel et rejeu : référence audio identique à chaque échantillon.
Les 34 références statiques, sans calendrier, ne sont pas recalculées.
Faust 2.79.3, SC 3.13.0, g++ 14.2, mêmes programmes et métrique
FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`.
Toutes les 170 références corrigées et sorties Faust sont finies.
147 scores sont strictement inchangés ; quatre verdicts changent,
tous de non conforme à conforme :

| Effet/scénario | Seuil | Ancien score | Score corrigé |
|---|---:|---:|---:|
| Trance Gate, macros simultanées | 0,0003 | 0,000684588 | 0,000000582884 |
| Metal, phase mobile | 0,005 | 0,01642086 | 0,00119585 |
| Metal, macros simultanées | 0,005 | 0,01850190 | 0,000793447 |
| Pixels, phase mobile | 0,0003 | 0,22778483 | 0,000000615347 |

Bilan : **12/24** passent les trois scénarios de transport, **8/24** les
onze scénarios précédents, **7/24** passent aussi le scénario interaction.
Les 89/136 macros indépendantes conformes restent 89/136. Sept effets
non traduits, neuf effets traduits hors seuil sur les onze scénarios ;
Corde passe toujours les onze mais pas les macros simultanées
(0,000806222, inchangé, seuil 0,0003). Les tests ciblés d'interaction
isolent le couple freq/queue (0,000345523, seuil 0,0003), et retirer
freq du calendrier complet ramène le score à 0,0000125507 : piste
à étudier dans le port existant de Pluck, pas preuve d'une cause au
niveau UGen. Pixels reste hors seuil sur bpm et l'interaction.
Aucune suppression des identifiants existants.

Le générateur hors ligne existant `sync_sc_vst.py` consomme le rapport
corrigé des onze scénarios, sans règle d'admission dupliquée. Metal
(`scvst.acid14`) est la seule entrée supplémentaire : les douze
scénarios sont conformes. Les sept précédentes sources, descripteurs,
paramètres et identifiants sont inchangés ; seule leur empreinte de
preuve est actualisée. Corde conserve son admission historique à onze
scénarios et sa limite d'interaction est consignée. Rapport historique
et rapport simultané conservent les scores précédents, les empreintes des
calendriers, des sorties Faust identiques et des anciennes/nouvelles
références.

Preuve complémentaire locale via `test_native_faust.py::check_acid` existant :
huit DSP natifs stéréo dans le graphe Faust commun, dictionnaire et
8 macros par effet, 1500 blocs de 64 à 48 kHz, transport et automation,
écart maximal 0, huit énergies non nulles. Temps moyen 62,795 µs/bloc,
max 784,489 µs sur machine partagée : pas de garantie temps réel ni de
comparaison CPU avant/après. Quatre tests Direct verts,
`sync_sc_vst.py --check` vert. Aucun wrapper VST3 modifié, aucun plugin
VST3 chargé dans Renoise ni qualification multi-fréquence revendiqués.


## Corde — écart du délai interpolé dans Pluck (28 décembre 2026)

La correction du calendrier #290 ne changeait pas le score conjoint
0,000806222. Le diagnostic isole maintenant une cause dans la traduction
commune (pas dans le routage, la maquette ou la sonde).

Sources vérifiées :

- SC 3.14.1 [DelayUGens.cpp, Pluck_next_kk](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/DelayUGens.cpp#L5851-L5943),
  blob `4dbdc61e73bc936b8495abd12e388b71b31881e8` : lorsque délai,
  décroissance ou coefficient changent, le délai en échantillons est
  incrémenté **en float à chaque échantillon** (`dsamp += dsamp_slope`),
  puis la valeur réellement accumulée est conservée. Le bloc suivant
  repart de cette valeur, pas du délai cible mathématique.
- FaustCollision
  [sc.lib à df1fc95](https://github.com/vanderaalle/faustcollision/blob/df1fc95e8ffc453b85e6a56276a56f494c8bd22e/translator/faust/sc.lib#L1179-L1181),
  blob `8fd419c0c478179bf689a7550bef09e0170e4e40` :
  `pluck_g` appelle `dsampm_k`, qui calcule directement la rampe
  du précédent objectif vers le nouveau. Cette formule ne conserve pas
  l'arrondi accumulé du délai SC. Le fichier sur la branche amont
  consultée le 28/12 contient encore cette formule.

Diagnostic local, SC 3.13 NRT / Faust 2.79.3 / g++ 14.2 -O2,
48 kHz, blocs 64, 96000 échantillons/canal, mêmes calendriers, entrées,
comparateur FaustCollision et seuils que #290. Uniquement pour localiser
l'écart, une copie de la source Corde expose la sortie de Pluck avant
drive/LeakDC/tanh/niveau et passe par le compilateur Direct et le
traducteur existants. L'écart est déjà présent à la sortie de Pluck.
Avec une correction **locale** de l'expression de délai dans la
fonction existante `pluck_g` (accumulateur float et pente conservés,
cible et pente recalculées à la frontière de bloc uniquement si les
contrôles kk changent, initialisation à la valeur de départ), les trois
comparaisons de cette sortie donnent :

| Calendrier | NRMSE avant | NRMSE après |
|---|---:|---:|
| freq + queue | 0,000201626186 | 0,000045481289 |
| freq + amorti | 0,000093178684 | 0,000011074643 |
| freq + pulses | 0,000138090989 | 0,000014214711 |

Le même changement local, sans modifier le **programme Corde original**
ni les références SC de #290, ramène le scénario conjoint de
0,000806222254 à **0,0000310447705** (seuil inchangé 0,0003,
max absolu 0,000056135934, tous les échantillons finis).
Les onze scénarios historiques ont également été rejoués avec cette
seule modification : 11/11 conformes, score maximal 0,000009714633
contre 0,000113430950 avant ; le scénario positioned donne toujours 0.
Les références statiques sont les WAV historiques, les références
automatisées les WAV corrigés de #290 ; les calendriers unitaires
sont lus par le format matriciel déjà vérifié, en ajoutant l'en-tête
d'une colonne. Les sorties Faust, et non les références, sont recalculées.

Empreintes SHA-256 du scénario conjoint :

| Élément | SHA-256 |
|---|---|
| Programme Corde original | `ba579fe891d0ffb62614678992372195f434dd0e09552c4e4e9a3dd1d12d045d` |
| sc.lib épinglée, inchangée dans SCMixer | `dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892` |
| sc.lib modifiée localement pour la mesure kk | `f90748b1b9061f14eca9d26917e91d2520e83982fcc717978c1d89eefd10a04f` |
| Calendrier conjoint | `66cc065046e33f74539597dbd836e6582894a92897c786a4b3bcc2a25368e7b9` |
| Référence corrigée | `d6be76d61d7a24a796c7d3a2cc463fffd4430110cdd7e8390acfbd2e784a45f8` |
| Sortie Faust précédente | `5a79917d2dcf14c7b7e21ce857461780338e658bf96e3579d339f4b3ee689807` |
| Sortie avec la correction locale | `71c47f81ca9df1851fb6f621dac2bde63201a7a8f9d8d1f9d049292b1a99fa2b` |

Conclusion : la sémantique du délai accumulé explique une part
déterminante de l'écart de Corde (réduction du score d'un facteur ~26),
mais pas toute l'erreur résiduelle. **Aucune modification de sc.lib
n'est intégrée à SCMixer**, aucune seconde implémentation ou règle
d'admission. La correction doit être portée et qualifiée dans
FaustCollision, notamment avec ses tests existants `case_Pluck`
pour les quatre taux trigger/coef, avant épinglage d'une révision
corrigée et requalification des seuls DSP affectés. Le résultat
local ne qualifie ni ces quatre variantes ni les autres fréquences
d'échantillonnage, le CPU ou un VST3. Le catalogue et les rapports
d'admission restent inchangés : Corde demeure qualifié sur onze
scénarios et non conforme au douzième avec la dépendance actuelle.


## Pixels — division arrondie et déclenchement de Latch (28 décembre 2026)

Pixels reste exclu après #290 sur bpm et macros conjointes (seuil commun
0,0003). Le banc corrigé n'est pas en cause dans cet écart restant.

Sources et versions :

- [Pixels SC-VST à bc1a4dfa](https://github.com/timox/SC-VST/blob/bc1a4dfa/examples/direct/Acid%20-%2017%20Pixels.scd),
  blob `effdc1af165032ec792ffbd734b9fe1f12c89181` : le pas de Phasor
  est `ControlDur.ir * tempo / 240`. La phase détermine la fréquence
  d'Impulse.ar, qui déclenche le Latch.
- [SC 3.14.1 BinaryOpUGens.cpp:1182](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/BinaryOpUGens.cpp#L1182),
  blob `40a639f844e274d0602ca33adfceed69b41d4ef2` : div_1 effectue
  la division des deux entrées float.
- [FaustCollision mapping.toml:93–98](https://github.com/vanderaalle/faustcollision/blob/df1fc95e8ffc453b85e6a56276a56f494c8bd22e/translator/mapping.toml#L93-L98),
  blob `8e797b9f5a7feea32f637c8cd9c5f2ad8a23dc86` : l'opérateur
  Direct / est traduit en division Faust ordinaire. Le C++ émis par
  Faust 2.79.3 en simple précision pour ce programme contient
  `0.004166667f * fRec33[0]` au lieu d'une division float par 240.

Diagnostic local : SC 3.13 NRT / Faust 2.79.3 / g++ 14.2 -O2,
48 kHz, blocs 64, 96000 échantillons par canal. Même banc Direct,
calendriers corrigés, entrées et comparateur FaustCollision que #290.
Des copies du programme, uniquement pour observer les variables,
remplacent une sortie par K2A.ar du produit, de l'incrément, de la
phase, du taux, ou par Impulse.ar avant Latch. Aucune modification
du DSP d'origine dans le dépôt. La première valeur d'un bloc K2A
représente la valeur du contrôle du bloc précédent ; on compare
les 1499 frontières accessibles, sans confondre l'interpolation
audio K2A avec le contrôle.

Sur le calendrier bpm, le produit ControlDur * tempo est
**identique aux 1499 frontières**. Sur les mêmes valeurs float32,
la division par 240 reproduit exactement les 1499 incréments SC ;
la multiplication par le réciproque float32 reproduit exactement
les 1499 incréments Faust. 463 incréments diffèrent entre les deux
évaluations (max 1,1641532e-10), puis 431 phases diffèrent (max
5,9604645e-8). Les taux d'Impulse diffèrent au plus de 0,004150391 Hz
aux frontières bpm et de 0,01440430 Hz aux frontières conjointes.
Cette faible différence numérique déplace **exactement une impulsion
d'un échantillon** sur chacun des deux rendus :

| Calendrier | Front SC | Front Faust |
|---|---:|---:|
| bpm | 32645 | 32646 |
| macros conjointes | 89058 | 89059 |

Indices de frames à partir de zéro ; chacun des deux signaux
Impulse ne diffère que sur les deux frames adjacentes indiquées.
L'écart discontinu est ensuite maintenu par Latch. Un rejeu
numérique de diagnostic des incréments Impulse à partir des taux
observés reproduit les trains d'impulsions complets dans les deux
cas, indépendamment du choix de rampe float ou double essayé.
Cela localise la divergence en amont d'Impulse sur ces calendriers,
sans prétendre qualifier tout le port Impulse.

Contre-épreuve sur le **programme Pixels original**, compilé par le
traducteur et le banc existants : dans une copie locale du C++ déjà
généré par Faust et utilisé pour #290, remplacer uniquement
`0.004166667f * fRec33[0]` par `(fRec33[0] / 240.0f)`, compiler
les deux fichiers avec g++ -O2, les jouer avec les calendriers
existants et comparer aux références NRT corrigées. Les scores
avant substitution reproduisent strictement #290. Résultats
sur les deux canaux :

| Calendrier | Score avant | Score après (diagnostic) | Erreur absolue max après |
|---|---:|---:|---:|
| bpm | 0,002770399387280541 | 0,000000641925965 | 9,4622374e-7 |
| macros conjointes | 0,005087366640551314 | 0,000000633745928 | 1,6093254e-6 |

Les échantillons sont tous finis. Reproduction : reprendre la
fabrication Direct et le rendu matriciel de #289/#290, ajouter
l'en-tête matriciel une colonne au calendrier bpm comme pour
Corde, conserver le calendrier conjoint, les valeurs par défaut
et le transport, puis comparer la classe Faust générée inchangée
et sa copie avec cette unique substitution. SHA-256 :

| Élément | SHA-256 |
|---|---|
| Source SC-VST originale | `e23387162b338ec795cbaf7f0295e1e2d2d3dfb9393cf6dbd717d94798feb3bb` |
| sc.lib épinglée, inchangée | `dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892` |
| Calendrier bpm matriciel | `cf96ad7275eb21e2d4ab2c598c6e2d0cc7ed171009d1ca56d0d4db78f312622f` |
| Calendrier conjoint | `7ca48e2a638e511e0ddc7829ac07751a119248fb4475c9ede9b69cb95cbbd91d` |
| Sortie Faust bpm avant | `5f7e4dbc79b7ce4064caaa71562e19e94572909ffb75cfe818de380ba196c859` |
| Sortie Faust bpm diagnostic | `a96b3d3c08cc769a4848d80af7da197bc78c178d8a814b02ad55408bb113808b` |
| Sortie Faust conjointe avant | `7c4de813b637fc53b43c0d351ff266a50f62fde4d5c2e18f2948e41a8b7f025a` |
| Sortie Faust conjointe diagnostic | `48eb69bfdb238910085704ed62615ed95014a6ff7c02d049c70aa0a1b0a9a893` |

La substitution locale n'est pas une solution à intégrer dans le
générateur : elle démontre la cause de ces deux échecs numériques
avec Faust 2.79.3. Il faut une solution commune dans Faust /
FaustCollision, avec vérification des versions de Faust et des
cas de division existants, puis requalification des seuls effets
affectés. Aucun post-traitement du C++ généré, changement global
de précision ou nouveau DSP n'est introduit ici. Les dix autres scénarios n'ont pas été
rejoués sur cette copie C++, ni la version Faust 2.95.5 de la CI,
ni les autres fréquences ou les hôtes. Le contrôle complémentaire
ci-dessous les traite avec une option officielle du compilateur. **Pixels reste exclu** ;
les rapports d'admission et le catalogue ne changent pas.


### Option officielle du compilateur : contrôle complémentaire

Faust expose `FAUST_OPT=FAUST_SIG_NO_NORM` dans son aide (2.79.3 ;
aussi déclarée dans
[global.cpp:3035 de Faust 2.95.5](https://github.com/grame-cncm/faust/blob/2.95.5/compiler/global.cpp#L3035),
blob `5675f5f48b8b1d90e47ac680c19f83d367d5290d`) pour désactiver
la normalisation des signaux. Avec cette option seule, le C++
généré par 2.79.3 pour la source Faust originale contient une
division par `2.4e+02f`, au lieu d'un réciproque multiplié.
D'autres expressions sont également générées différemment ;
ce n'est donc pas une correction ciblée à activer globalement.

Reprise de la fabrication Faust sans aucune substitution C++ :
mêmes -single -ftz 2, architecture Direct existante, g++ -O2,
mêmes sources et calendriers, variable d'environnement limitée à
l'invocation de qualification. Les deux références bpm et conjointes
du diagnostic précédent sont comparées à cette nouvelle classe.
Le banc `compare_sc_vst.py --scenario all`, rapport limité à la ligne
Pixels, est également exécuté avec cette option pour qualifier les
onze scénarios usuels sur cette classe ; code retour 0.

| Scénario | Score avec FAUST_SIG_NO_NORM |
|---|---:|
| free | 2,112804128e-7 |
| positioned | 1,970577604e-7 |
| phase-sweep | 2,076479535e-7 |
| macro bpm | 2,065171511e-7 |
| macro sync | 2,112804128e-7 |
| macro bits | 2,094335360e-7 |
| macro horloge | 2,031881554e-7 |
| macro cycles | 2,104467606e-7 |
| macro profondeur | 1,995165641e-7 |
| macro drive | 1,934146273e-7 |
| macro niveau | 2,566861283e-7 |
| macros conjointes | 2,685902224e-7 |

**12/12** conformes au seuil inchangé de 0,0003 dans ce contrôle
local sur Faust 2.79.3. Les maxima absolus bpm et conjoint sont
3,427267e-7 et 5,811453e-7. SHA-256 des sorties f32 bpm
`b89aed0af995f3211fd0ff1cb9bff6acd2edc1402a33ef8b1da14a5db19274d7` et
conjointe `728a5e268532212ec79c3f515d2ac216a282754809b348ad12ae7264f3257a7a`.
Le score bpm de l'exécution indépendante du banc est strictement
identique au contrôle ciblé.

Ce résultat établit un moyen existant de qualifier la source
sans édition de C++ ni duplication DSP. Il n'établit pas le
coût ou le comportement des autres DSP quand la normalisation est
désactivée, ni la qualification avec Faust 2.95.5, d'autres
fréquences ou un hôte. Il faut vérifier cette option sur le compilateur
épinglé et mesurer finement son périmètre et ses conséquences avant
toute intégration au profil de compilation concerné ; aucune
modification du générateur ou des options actuelles ici. Les
rapports d'admission distribués n'ont pas changé : Pixels reste exclu.

### Vérification avec Faust 2.95.5 et scsynth 3.14.1 (28 décembre 2026)

Le banc Direct de SCMixer (scripts compare_sc_vst.py et
render_direct_reference.scd au commit f7a928d) a été rejoué pour Pixels
avec la libfaust Linux x86-64 officielle 2.95.5 (LLVM 23.1.3).
L'API C publique generateCAuxFilesFromFile a émis le C++ à partir du
programme traduit inchangé, avec -lang cpp -single -ftz 2, l’architecture
du banc, les bibliothèques de la version 2.95.5 et les sc.lib/sctables.lib
épinglées. Les programmes de rendu ont été compilés avec g++ 14.2 -O2.
Les deux fabrications diffèrent par FAUST_OPT=FAUST_SIG_NO_NORM.

Les SynthDefs et calendriers du banc Direct ont été produits avec
sclang 3.13.0. Leur rendu NRT a été rejoué avec scsynth 3.14.1 compilé
depuis le tarball officiel et les modules d'origine utilisés par Pixels,
à 48 kHz, blocs 64, sur 96 000 frames stéréo par scénario. Les douze
références audio 3.14.1 sont identiques échantillon par échantillon aux
références 3.13.0. Le sclang 3.14.1 compilé depuis le même paquet a
échoué à l'initialisation sur getifaddrs() (EPERM dans l'environnement
d'exécution). La compilation du SynthDef avec sclang 3.14.1 reste à
vérifier sur le runner Windows.

| Mesure (seuil 0,0003) | Par défaut | FAUST_SIG_NO_NORM |
|---|---:|---:|
| Scénario BPM | 0,002770399385 | 2,065171511e-7 |
| Macros conjointes | 0,005087366642 | 2,685902224e-7 |
| Scénarios conformes | 10/12 | 12/12 |

Les douze scores obtenus avec l'option sont exactement ceux de la
qualification locale 2.79.3 ci-dessus. Les SHA-256 des deux sorties
f32 BPM et conjointes correspondent également au contrôle 2.79.3.
Le programme Faust effectif a pour SHA-256
ae64dc8372903dc41c45e0b9e142dd1736c98d23beccf19d892254d8ab033134.
Le SynthDef de référence issu de sclang 3.13.0 a pour SHA-256
f81e065f8390a614583d2237d4c92719d485855d6a0bc62c986f6697ad7f4743.
Le SHA-256 de la libfaust.so utilisée est
6a383966f2c6b32014b5fde561fa646d02777cdcd5c767172a56f0d6c0cbb402.

Coût indicatif sur Pixels seul avec l’architecture officielle Faust
bench.cpp et son banc dsp-bench.h, ajustés localement à 48 kHz et à
une seconde par mesure. Le mode variation transmet le paramètre
control au constructeur du banc. g++ 14.2 -O3 -ffp-contract=off,
AMD EPYC 9V74, affinité logique 2, blocs 64, ordre ABBA et deux
mesures par invocation. Priorité ordinaire sur ce runner partagé.
Les valeurs médianes de débit (Mframes/s) sont calculées sur quatre
mesures par configuration.

| Contrôles | Par défaut (min–max) | Option (min–max) |
|---|---:|---:|
| Fixes | 12,730 (12,713–12,754) | 12,622 (12,598–12,662) |
| Aléatoires par bloc | 11,879 (11,843–11,997) | 11,572 (11,546–11,615) |

Le débit médian observé baisse de 0,85 % à contrôles fixes et de
2,59 % avec variations. Cette mesure porte sur le DSP isolé et
ne mesure ni le callback complet du mixeur ni les xruns.

Pour intégrer Pixels, l'option doit cibler sa compilation et être
consignée dans la preuve et l'identité de fabrication. Le contrat
actuel compilerOptions n'accepte que des arguments CLI, et le
FilePlayer modifie déjà le générateur commun dans la PR #294.
Pixels reste absent du catalogue dans ce lot documentaire.

- [Librairie officielle Faust 2.95.5](https://github.com/grame-cncm/faust/releases/tag/2.95.5)
- [Sources officielles SuperCollider 3.14.1](https://github.com/supercollider/supercollider/releases/tag/Version-3.14.1)

### Raccordement ciblé de Pixels (Faust 2.95.5)

Le programme Acid 17 et les bibliothèques du traducteur restent inchangés.
La preuve par compilateur dans le rapport de macros conserve les résultats
historiques par défaut et les douze résultats qualifiés avec
`FAUST_OPT=FAUST_SIG_NO_NORM`. Le générateur de catalogue existant sélectionne
cette preuve explicite, et le descripteur de Pixels transmet l'environnement
au seul processus Faust qui compile ce programme. Une valeur ambiante de
FAUST_OPT est refusée : aucune normalisation globale implicite. Le manifeste
de compilation consigne l'environnement effectif et le contrôle de profil
le compare au modèle préparé. Les profils antérieurs ne sont pas déclarés
requalifiés après modification du générateur.

Vérification locale du compilateur commun, avec libfaust officielle 2.95.5
et un adaptateur local C API reproduisant le nom du descripteur JSON de la CLI :
séquence réelle Morsure / Pixels / Morsure, en compilation par défaut puis
avec l'option du seul Pixels. Les deux classes Morsure restent identiques
octet pour octet ; seule la classe Pixels change (division flottante par 240
au lieu de la multiplication par le réciproque). Les deux sorties de la
classe intégrée, tempo mobile et macros conjointes, 96 000 frames stéréo à
48 kHz par blocs de 64, sont identiques octet pour octet aux sorties de la
qualification précédente (SHA-256 respectifs
`b89aed0af995f3211fd0ff1cb9bff6acd2edc1402a33ef8b1da14a5db19274d7` et
`728a5e268532212ec79c3f515d2ac216a282754809b348ad12ae7264f3257a7a`).
Les dix autres scénarios déjà qualifiés ne sont pas rejoués sans changement
du programme. Les bibliothèques sc.lib et sctables.lib ont les mêmes hashes
que ceux de la qualification.

Le test de graphe Acid existant compile neuf classes, vérifie les contrôles
et le dictionnaire, exécute 1 500 blocs à 48 kHz / 64 frames et confirme un
écart maximal de zéro entre le graphe hôte et les mêmes classes directes,
neuf énergies non nulles. Temps indicatifs de 63,770 µs/bloc de moyenne et
2 914,322 µs maximum sur le runner partagé ; aucun gain, délai garanti ou
qualification temps réel revendiqué. La génération du snapshot et son
`--check` utilisent les sources et les rapports existants. La CI avec la
CLI distribuée reste requise ; pas de VST3 fabriqué, Validator, essai hôte
ou qualification matérielle dans cette étape.

## Modulation native du compilateur Faust — qualification des primitives (28/12/2026)

Base SCMixer `9572459b09c088061d2443328787265fae9742ef`, snapshot
`engine/src/contract/faust-dsp.json` blob Git
`45fff5d0ae2a8c27af0012035332563e6c093a4c`. **Aucun DSP, catalogue,
contrat, mécanisme de commande ou graphe de fabrication modifié.** Ce
diagnostic qualifie la composition locale de classes Faust et non une
nouvelle fonctionnalité de l'atelier.

### Réutiliser le compilateur, pas moduler les zones en C++

Faust 2.95.5 fournit déjà la syntaxe de composition
`[ "chemin" : circuit -> composant ]` :
[grammaire officielle](https://github.com/grame-cncm/faust/blob/2.95.5/compiler/parser/faustparser.y)
(modentry, modlist, LCROC/LAPPLY ; blob Git vérifié a794f2534336492e2c76c56d9144ffdaaebdfcb8), et
[`BoxModulationImplanter::implantWidgetIfMatch`](https://github.com/grame-cncm/faust/blob/2.95.5/compiler/transform/boxModulationImplanter.cpp)
(blob Git vérifié 85e35618d57906fdf22c289378876927e4e7b62f ; SHA-256 du fichier extrait
`5558d9220ca03ca6a8b88fe5b462ef55e04fe32ed10020ab9c3ee58075cb9063`).
Le circuit à zéro entrée remplace le contrôle ; à une entrée il
transforme la valeur du contrôle ; à deux entrées il reçoit également
un signal externe. La syntaxe courte `["mix" -> composant]` multiplie
le contrôle par une entrée. Le contrôle original et son domaine restent
dans l'UI générée lorsque le circuit le consomme. Il n'est pas nécessaire
de recopier le DSP ou de faire tourner un modulateur dans un second
moteur. En revanche le compilateur peut accepter un chemin inexistant :
`["inexistant" -> component("LowEnd.dsp")]` produit 3→2 sans effet de
cette entrée. **Il faut sélectionner et vérifier le paramètre dans le
descripteur canonique existant**, avant fabrication, et non inférer son
existence de la largeur compilée. Les chemins de transport ne sont pas
des contrôles utilisateur.
Déclaration du nom original dans l'enveloppe (`declare name "Low End"`
ou `declare name "timoxDirect"`) : comparaison JSON des libellés,
adresses, minima, maxima, valeurs initiales et pas à la classe non
modulée exactement identique pour les 8 contrôles Low End et 11
contrôles chacun de Morsure et Pixels (dont trois zones transport
réservées). Sans le nom original, le préfixe d'adresse change :
la génération doit donc conserver l'identité des contrôles.


Inventaire des bibliothèques officielles distribuées avec Faust 2.95.5 :

| Source | Primitives existantes | Qualification dans ce passage |
| --- | --- | --- |
| oscillators.lib 1.9.6 | `os.osc`, `os.lf_triangle(pos)`, `os.lf_saw(pos)`, `os.lf_pulsetrain(pos)`, `os.lf_sawpos_phase_reset` | `os.osc(2)` seulement |
| analyzers.lib 1.6.5 | `an.amp_follower_ar(att,rel)` (suit déjà la crête dans Low End), `an.rms_envelope_tau` | `amp_follower_ar` seulement |
| envelopes.lib | `en.asr`, `en.adsr` | inventaire statique |
| basics.lib | `ba.sAndH` (maintien sur commande), `ba.period` | inventaire statique |
| signals.lib | `si.smoo`, `si.onePoleSwitching` | existant Low End, pas de nouveau banc |
| routes.lib / langage | `route` (ordre et distribution des entrées) | testé ci-dessous |

### Essais exécutés

Sources **originales** extraites du snapshot sans modification, SHA-256
Low End `af7f1aac02a80eff5356ac36e030999cc2a702c2da1c6496b1022d29b77664e7`,
Morsure `0220a1f4fb21878ce453fb4cd5b6744c59040709d8447d14d227e8f79fe2239e`,
Pixels `ae64dc8372903dc41c45e0b9e142dd1736c98d23beccf19d892254d8ab033134`.
Compilation réelle via libfaust officielle Linux 2.95.5 (génération C++
et JSON), C++17 g++ 14.2 `-O2 -ffp-contract=off`. Pour les deux Acid :
FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`,
`sc.lib` SHA-256
`dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892`,
`-ftz 2` et seulement pour Pixels
`FAUST_OPT=FAUST_SIG_NO_NORM`. Pas de modification de la preuve d'admission.

Compositions distinctes, chacune compilée par Faust :

```faust
// 3→2 : entrée de modulation puis signal stéréo
process = ["mix" -> component("LowEnd.dsp")];
```

```faust
// 2→2 : LFO dans le DSP lui-même
import("stdfaust.lib");
process = ["mix" : *(0.5 + 0.5*os.osc(2)) -> component("LowEnd.dsp")];
```

```faust
// 3→2 : détecteur natif à partir d'une source externe
import("stdfaust.lib");
process = ["mix" : *(an.amp_follower_ar(0.01,0.1)) -> component("LowEnd.dsp")];
```

```faust
// 4→2 : deux contrôles distincts avec deux entrées de modulation
process = ["mix","punch" -> component("LowEnd.dsp")];
```

Référence locale : les **mêmes** classes Faust originales (non une
réimplémentation du traitement) reçoivent à chaque échantillon les valeurs
des mêmes fonctions officielles ou de l'entrée applicative. Référence
par contrôle `mix = 100 × facteur`, `punch = 6 × facteur2` pour le dernier
cas ; `ratio=3`, `sustain=-3` ; deux secondes par fréquence, blocs ≤64,
comparaison seconde instance découpée 17/1/29/17. Signal stéréo synthétique
0,45 sin(40 Hz), 0,36 cos(57 Hz), deux modulations normalisées 2 Hz sin et
1 Hz cos. Les valeurs sont des paramètres DE TEST, non un modèle de
modulation imposé à l'utilisateur.

| Fréquence | Entrée externe | LFO | Détecteur | Deux paramètres |
| --- | ---: | ---: | ---: | ---: |
| 44,1 kHz | 1,19209e-7 | 1,78814e-7 | 2,23517e-7 | 1,19209e-7 |
| 48 kHz | 1,3411e-7 | 1,49012e-7 | 1,19209e-7 | 1,63913e-7 |
| 96 kHz | 4,17233e-7 | 2,98023e-7 | 3,57628e-7 | 4,47035e-7 |

Écarts maximaux des sorties à la référence ; partitions 0 dans les 12
cas, sorties finies, énergie positive et différente du réglage fixe.
Chemin inexistant : sortie exactement identique au non-modulé sur les
trois fréquences malgré une troisième entrée.

Même opération `["niveau" -> component("scvst.acidNN.dsp")]` sur
Morsure et Pixels : 1500 blocs de 64 à 48 kHz, tempo 140 et phase mobile,
facteur 0,5 + 0,5 sin(0,0005 × index), données principales 0,3 sin(0,009 ×
index), 0,4 cos(0,013 × index) ; référence par zone `niveau` mise à jour
à chaque échantillon, même transport par bloc. Écart de sortie **0** et
écart partitions **0** pour les deux, énergies 7663,35 et 8222,16. Ce
n'est ni un nouveau scénario d'équivalence SC ni une qualification de
tous les paramètres Acid ; le scénario conjoint et les seuils précédents
ne sont pas modifiés.

### Bus auxiliaire existant, neutralité et ordre

Le compilateur place les entrées de modulation **avant** les entrées
audio. Ne pas connecter naïvement cette classe au contrat existant
main puis aux. Le routage fourni par Faust permet de conserver l'ordre
main L, main R, aux, même lorsque ce dernier module plusieurs
contrôles. Exemple local sur Low End :

```faust
process = route(3,4,(3,1),(3,2),(1,3),(2,4))
 : ["mix" : ((_,*(20)) : + : min(100) : max(0)),
    "punch": ((_,*(3)) : + : min(9) : max(-6)) -> component("LowEnd.dsp")];
```

Ce sont des profondeurs de test, pas des valeurs par défaut. Auxiliaire
commun bipolaire : addition au paramètre de référence, domaine existant
par contrôle. L'analogue à un contrôle utilise
`route(3,3,(1,2),(2,3),(3,1))`. Tous deux donnent 3→2. Signal stéréo
distinct, 1500 blocs 48 kHz/64, `mix=80`, `punch=6`, `ratio=3`,
`sustain=-3`, aux actif 1,5 sin(0,0005 × index) (dépasse volontairement les
bornes d'essai) ou exactement zéro. Référence même classe avec
réglages bornés par échantillon. Écarts 0 pour les quatre cas, partitions
0, énergie 3032,82 sans modulation dans les deux cas, 3347,34 avec un
contrôle, 3390,01 avec deux. Le flot auxiliaire nul est naturellement
neutre grâce à l'expression additive, sans signal de substitution.

Coût indicatif sur le runner Linux partagé, sans affinité réservée :
même Low End, g++ 14.2 `-O3 -ffp-contract=off`, 48 kHz/64,
1 000 blocs d'échauffement suivis de 100 000 blocs par variante,
six passages alternés par variante. Médianes (min–max) µs/bloc :
original 12,695 (12,074–13,295), un contrôle 13,259 (12,694–15,786),
deux 11,716 (11,236–13,331). Signal synthétique répétitif, classe
isolée, pas de mesure callback, pas de gain revendiqué ; la variante
deux contrôles présente une structure de code générée différente.
La qualification du modèle et du périphérique reste à faire.

### Raccordement restant, frontières

Le graphe actuel attribue une clé auxiliaire uniquement à
`inputCompressor` (`graph_data.py`), la classe ne peut recevoir qu'une
entrée de plus que sa largeur (`Graph::Executor`). Le descripteur
existant contrôle la largeur et les contrôles effectivement compilés
(`portable_defs.py::compile_prepared`, `faust_ui.verify_faust_ui`).
Le générateur commun doit rester responsable de la composition et du
manifeste. Le même flux auxiliaire pourra alimenter plusieurs cibles
avec `route`, aucune deuxième zone de référence, aucun bouton hôte,
aucune réécriture C++ du DSP. Ne pas rendre éligibles les zones transport,
les ressources ou les paramètres structurels uniquement parce que
Faust accepte une expression. La qualification des bornes, continuité,
coût et des contrôles effectivement visés est nécessaire lors du
raccordement au modèle.

Arbitrage utilisateur du 28 décembre : modulation additive signée en unité
du paramètre, valeur de base conservée, résultat borné à son domaine ; LFO
bipolaire et enveloppe unipolaire. Un bus auxiliaire absent conserve la
valeur de base sans fallback. La première configuration LFO native est
décrite dans [l'audit](../../../docs/audits/architecture-standalone-linux.md#modulation-native--première-configuration-lfo-dans-le-contrat-de-fabrication).
La fréquence est choisie à la conception, la profondeur est un réglage
de l'instance. Commande de création via API pour ce lot ; sélecteur
graphique et enveloppe/entrée auxiliaire restent à raccorder. Ne pas
développer le SDK VST3 ou un second moteur en parallèle de leur propriétaire.
Aucun plugin construit, aucun hôte/Renoise testé, aucune admission
supplémentaire ni qualification matérielle.

## Acid à 44,1 et 96 kHz — qualification de l'horloge interne (28/12/2026)

Le passage de la fréquence du graphe à Faust (#297) ne suffit pas à
qualifier les neuf programmes Acid du catalogue. Sur main
`80840a64e2323f5757940a3551039db4a86922a6`, les neuf sources et leurs
SynthDefs originaux correspondent exactement aux SHA-256 du catalogue et
du rapport Direct historique. Les 54 comparaisons ci-dessous portent sur
ces mêmes programmes et seuils, à 44 100 et 96 000 Hz, non sur une version
corrigée ou sur un hôte. Aucun effet nouvellement admis.

### Banc Direct existant

Même révision SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46`,
FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`, bibliothèques
`sc.lib` et `sctables.lib` d'origine, libfaust officielle Linux 2.95.5
(adaptateur CLI local de l'API C), sclang/scsynth 3.13.0 réellement exécutés,
g++ 14.2.0 `-O2 -std=c++17`, Faust `-single -ftz 2` ; uniquement pour Pixels,
`FAUST_OPT=FAUST_SIG_NO_NORM` comme dans son descripteur. Pas de modification
ambiante de cette option pour les autres effets. Les 96 000 frames stéréo
(1 500 blocs de 64) sont générées avec le signal déterministe du banc à la
fréquence demandée ; la durée en secondes diffère entre fréquences.
Trois scénarios : `free`, phase imposée `phase-sweep` (140 BPM, phase calculée
avec la fréquence du rendu), et `macro-joint` (trajectoires conjointes du
banc existant). Calendriers et métriques inchangés. Les 54 rendus de
référence et les sorties Faust sont finis, d'énergie non nulle.

L'option `--sample-rate` du banc unique propage désormais la même fréquence
au fichier WAV d'entrée, à la phase, à scsynth NRT et à `d.init` de
l'architecture Direct existante. Le calendrier NRT reçoit le nombre entier
de frames et la fréquence, plutôt qu'une durée reconvertie à 48 kHz ;
l'intérieur du bloc visé et le quantum 64 restent inchangés. `--scenario`
peut être répété, `free` permet d'isoler le test non positionné. Sans option,
la campagne historique `all` à 48 kHz reste distincte du scénario conjoint.
Pour reproduire, utiliser la génération Direct existante, un rapport filtré
aux sources concernées et les arguments habituels de chemins/outils, puis
ajouter `--sample-rate 44100 --scenario free --scenario phase-sweep
--scenario macro-joint` (puis 96000 dans un nouveau dossier de sortie).
Exécuter séparément Pixels avec son environnement de compilateur déclaré.
L'essai de calendrier existant `test_direct_timing.py --sample-rate 44100`
et sa version par défaut à 48 kHz ont réellement passé chacun 1 500 blocs,
aucun déplacé, erreur max 2,34693289e-7. Après l'adaptation du banc, la
commande Direct ci-dessus pour Pixels à 44,1 kHz reproduit exactement les
3 sorties f32, les 3 références (96 000 frames) et les 3 scores de la
première mesure ; code 1 attendu car deux scores dépassent le seuil.
Pas de relâchement des critères ni de substitution DSP.

### Cause et contre-épreuve locale

Résultat sur les sources **actuellement dans main : 18/54 conformes**.
La phase imposée est conforme pour les 18 cas ; les 36 cas non positionnés
et conjoint échouent. Dans la source officielle SC 3.14.1
[`DelayUGens.cpp`, `ControlDur_Ctor`](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/DelayUGens.cpp#L440)
(blob `4dbdc61e73bc936b8495abd12e388b71b31881e8`), `ControlDur` retourne
`BUFDUR`. Dans le traducteur épinglé, `translator/mapping.toml` mappe
`ControlDur` sur `{cdur}` calculé dans `derive.py` avec `SR=48000`.
Chaque source Acid contient donc le littéral `0.0013333333190530539`,
indépendamment de la fréquence réellement passée à la classe Faust.
La bibliothèque commune épinglée contient déjà `sc.blocksize=64` et
l'expression de durée `float(sc.blocksize / ma.SR)` (dans `lfpulse_kr`).
`ma.SR` renvoie à la fréquence de l'instance par le `fconstant` de la
bibliothèque officielle Faust `platform.lib` (borné à 50–192000 Hz ;
blob `2e63b9795a9107f765e2e6210cd2937542de7b6f`).

Une contre-épreuve strictement locale change **uniquement** la règle
`table["ControlDur"]["faust"]["ir"]` en `float(sc.blocksize / ma.SR)`
dans la table du traducteur utilisé par `translate_portable.py`, à partir
des mêmes SynthDefs et liaisons Direct. La traduction sans modification
reproduit d'abord chaque source octet pour octet ; la traduction modifiée
ne change qu'une ligne de définition par programme, mêmes contrôles et
seuils, aucune retouche C++ généré. Une même classe candidate par effet
est initialisée successivement aux deux fréquences. Les références et les
calendriers initiaux sont réutilisés, leurs empreintes vérifiées.

Scores maximaux des trois scénarios (original → diagnostic ; seuil par effet) :

| Effet | Seuil | 44,1 kHz | 96 kHz |
|---|---:|---:|---:|
| Morsure | 0,034 | 0,5741212 → 0,0004912581 | 0,534942 → 0,0006812761 |
| Trance Gate | 0,0003 | 1,17111 → 7,070067e-7 | 1,18124 → 6,907538e-7 |
| Repli | 0,034 | 1,274172 → 0,0002655461 | 1,190746 → 7,882017e-5 |
| Dub acide | 0,034 | 0,5523779 → 0,004322236 | 0,6823219 → 0,008084764 |
| Squelch | 0,02 | 0,9961869 → 0,004957656 | 1,067414 → 0,003569351 |
| Corde | 0,0003 | 1,422865 → 0,0004824326 | 1,440902 → 0,0007333907 |
| Metal | 0,005 | 1,558392 → 0,001248253 | 1,116939 → 0,002425778 |
| Pixels | 0,0003 | 0,2849028 → 2,86998e-7 | 0,2990871 → 2,955121e-7 |
| Hangar | 0,0003 | 0,7298466 → 0,000279685 | 0,8206357 → 0,0001101451 |

**52/54** conformes avec cette expression. Les 18 sorties `phase-sweep`
sont octet pour octet identiques à celles du programme original. Corde
reste hors seuil en conjoint aux deux fréquences, cohérent avec le blocage
Pluck déjà documenté (#292) mais sans nouvelle preuve de correction de Pluck
à ces fréquences. A 48 kHz, original et candidat ont été initialisés à 48 kHz
avec les mêmes octets d'entrée du premier essai (44,1 kHz) et les mêmes
contrôles free/conjoint : **18/18 sorties strictement identiques**, erreur max
0 ; ce contrôle d'identité ne prétend pas refaire les références SC à 48 kHz.
Les [données mesurées et empreintes](../../../docs/audits/sc-vst-acid-rate-20261228.json)
conservent les scores individuels, SHA sources/programmes candidats,
calendriers, entrées, références et sorties.

La correction de `ControlDur` et celle de `Pluck` appartiennent au traducteur
commun amont : autorisation de modification du dépôt externe et qualification
de ses usages nécessaires avant épinglage et régénération du catalogue. Ce
lot n'édite pas les programmes distribués, ne crée aucune seconde règle dans
SCMixer, ne modifie aucun contrôle de transport et ne touche ni Graph ni SDK.
Les huit résultats candidats passent ces trois scénarios aux deux fréquences,
pas les douze scénarios complets à chaque fréquence. Le catalogue actuel
garde ses neuf Acid et ses qualifications historiques à 48 kHz (Corde 11/12).
Aucune qualification de débit, hôte, VST3, matériel ou fréquence supérieure
à 96 kHz n'est revendiquée.

### DelayC : fidélité du délai interpolé à contrôle mobile (28/12/2026)

Le traducteur commun épinglé `vanderaalle/faustcollision` (`df1fc95e8ffc453b85e6a56276a56f494c8bd22e`)
produit `sc.delayc` pour cinq programmes Direct encore exclus : Rafale,
Miroir, Frein, Puzzle et Ricochet. Dans `translator/faust/sc.lib`
(blob `8fd419c0c478179bf689a7550bef09e0170e4e40`), la fonction
`dsampm_k` calcule le délai à chaque échantillon à partir des cibles aux
frontières du bloc, par multiplication de la pente par le rang. Elle ne
conserve pas la valeur flottante effectivement atteinte en fin de rampe.

Dans la source officielle SuperCollider 3.14.1
[`server/plugins/DelayUGens.cpp`, `DelayX_perform`](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/DelayUGens.cpp#L3490-L3527)
(blob `4dbdc61e73bc936b8495abd12e388b71b31881e8`), le délai de départ est
l'état `m_dsamp`. Lorsque le contrôle change, une pente est calculée
une seule fois et accumulée en flottant à chaque échantillon ; la dernière
valeur est conservée. Quand le contrôle ne change pas, cette dernière
valeur est utilisée telle quelle. L'écart d'arrondi est donc observable,
en particulier quand le délai dépasse plusieurs milliers d'échantillons.
C'est distinct du cas `Pluck` (#292), où d'autres contrôles interviennent
dans la décision de recalculer la rampe.

Contre-épreuve locale uniquement : dans une copie isolée de la bibliothèque
amont, remplacer l'appel de `dsampm_k` **dans `delayc` seulement** par
le même calcul de cible `dsampm(a2k(dt), maxdt, 1.0)`, à état de délai
et pente persistants. Au premier échantillon, initialiser avec la cible
courante ; au début des blocs suivants, si le contrôle de délai change,
calculer la pente à partir du délai effectivement atteint ; sinon pente
nulle. Entre les frontières, accumuler la pente en simple précision.
Conserver `delayc_d` (interpolation cubique), `delayc_ar`, `delayc_kr`,
`dsampm_k`, les combs, allpasses et Pluck inchangés. Aucun changement de
source Acid ni de programme Faust généré. La preuve complète en données,
empreintes et diff de diagnostic est
[sc-vst-acid-delayc-20261228.json](../../../docs/audits/sc-vst-acid-delayc-20261228.json).
Ce diff documente un candidat amont, **n'est ni embarqué ni appliqué** par
SCMixer.

**Campagne Direct.** Faust officiel libfaust 2.95.5 Linux, g++ 14.2
`-O2 -std=c++17`, Faust `-single -ftz 2` ; deux versions compilées
avec ces mêmes options. 48 kHz, 1500 blocs de 64 échantillons, les mêmes
60 références SC 3.13 (NRT, timestamps corrigés #290), les mêmes entrées,
macros, calendriers et seuils historiques. Les fichiers de calendrier
mono-colonne historiques ont été lus par l'architecture existante
multi-colonnes en ajoutant une en-tête d'une colonne, sans changer les
valeurs. Les SHA des références corrigées et calendriers historiques ont
été vérifiés ; les références statiques sont les fichiers originaux
dont les scores historiques sont identiques avec l'ancien rendu Faust.
Le code source généré a les empreintes des rapports existants ; aucune
nouvelle référence Acid n'a été calculée. Les verdicts mêmes du nouveau
baseline correspondent tous aux 60 verdicts historiques. Toute sortie
est finie ; les essais `positioned` de Miroir et Puzzle sont des silences
stricts identiques à leur référence historique (score 0), les 58 autres
sont non nuls.

| Effet | Seuil waveform | Baseline /12 | Candidat /12 | Score maximal avant → après |
|---|---:|---:|---:|---:|
| Rafale | 0,0005 | 1 | 12 | 0,0017991169 → 5,887171e-6 |
| Miroir | 0,0005 | 8 | 11 | 0,0018762312 → 0,0009646930 |
| Frein | 0,0005 | 1 | 12 | 0,0012340314 → 0,0004807475 |
| Puzzle | 0,0003 | 1 | 12 | 0,0043505123 → 7,412287e-6 |
| Ricochet | 0,0005 | 9 | 11 | 0,0012287294 → 0,0005314293 |

**20/60 → 58/60**, aucun verdict précédemment conforme devenu non
conforme, 13/60 sorties des deux versions bit-identiques. Les cinq
scénarios conjoints passent (scores respectifs 4,239239e-6,
0,0002284388, 0,0001795346, 7,412287e-6, 5,784229e-5).
Les échecs résiduels sont Miroir `macro-00-bpm` et Ricochet
`macro-02-pas`. Pour Miroir, avec le même candidat DelayC, l'option
officielle `FAUST_OPT=FAUST_SIG_NO_NORM` (déjà étudiée pour Pixels, #299)
fait passer le BPM à 2,875945e-7 ; la comparaison des douze scénarios
avec cette seule option supplémentaire donne **12/12**, pire
5,411014e-6. Sur le cas résiduel Ricochet, la même option ne change pas
le verdict (0,0005314316, seuil 0,0005). Aucune désactivation générale
de la normalisation ni nouvelle option de modèle dans le catalogue.
Ne pas assimiler l'essai de Miroir à une preuve d'admission.

**Contrôle de portée amont.** Réutilisation de la vraie SynthDef
`case_DelayC` du traducteur (fichier `tests/cases/case_direct.scd`,
blob `d5eea107ae6ec00abe432f51b8ffe983ac73a92c`) et du batch de
référence : 15 scénarios (5 signaux existants × 3 durées fixes, sorties
durée constante, durée contrôlée et durée audio). SynthDef et traduction
inchangées, même architecture C++ officielle du banc du traducteur,
`-single -ftz 2 -inpl`, g++ 14.2 -O2. **15/15 conformes avant et après**
au seuil 1e-5, sorties strictement bit-identiques, pire score
1,359966e-7. Un cas distinct avec les mêmes trois voies et le calendrier
mobile de 1500 blocs utilisé pour le diagnostic Pluck (#292) (durée
0,001 à 0,04 s, événements NRT au milieu de chaque bloc) mesure sur la
voie durée contrôlée 0,001691629 → 1,027468e-7, seuil 1e-5. Les deux autres
voies sont bit-identiques avant/après, sous le seuil. Cela établit la
cause sur la primitive existante sans changer son interpolation.
Ce n'est pas la suite amont complète, ni une qualification de comb,
allpass ou des autres variantes de DelayC qui ne sont pas modifiées.

Les neuf Acid présents dans SCMixer restent ceux du catalogue actuel.
Rafale, Miroir, Frein, Puzzle et Ricochet restent exclus ; le diagnostic
ne les ajoute pas. La modification correcte doit être faite et qualifiée
dans le traducteur commun amont avec autorisation d'étendre le périmètre,
puis épinglée et régénérée ; pas de deuxième implémentation DSP ou
correction C++ locale dans SCMixer. Ricochet conserve son blocage même à
48 kHz ; Frein est proche du seuil et les candidats ne sont pas qualifiés
à 44,1/96 kHz. Pas de nouveau profil de compilation, de qualification
matérielle, de VST3/hôte ou de livraison.

**Coût isolé.** Réutilisation du banc officiel Faust 2.95.5
`architecture/bench.cpp` avec l'adaptation à 48 kHz du banc #299
(`BENCH_SAMPLE_RATE` à 48000 dans son en-tête, vérifié à la compilation ;
durée demandée 1 s, trace et mode contrôle explicites), g++ 14.2 -O3,
EPYC 9V74, affinité logique 2, bloc 64. Sur Rafale uniquement, deux
passages alternés par version et trois relevés par passage :
médianes du débit à contrôles fixes 15,67745 → 15,75180 Mframes/s
(+0,47 %), à contrôles aléatoires 15,75330 → 15,66790 Mframes/s
(−0,54 %). Le premier lancement qui avait utilisé l'en-tête 44,1 kHz
au lieu de celui du banc 48 kHz a été écarté. La demande de priorité
temps réel a été refusée par le système (code 1) ; ce microbenchmark
sur runner partagé n'établit ni gain global ni garantie temps réel.
Aucun autre programme ou profil de fabrication n'est qualifié par
cette mesure.

## Lag.kr — précision d'état et déclenchement de Robot (28/12/2026)

Robot (Acid 06, encore exclu) traduit le contrôle Grain notamment par
`sc.lag_kr`, puis utilise la fréquence lissée dans `sc.impulse`. Dans le
traducteur commun épinglé `vanderaalle/faustcollision`, commit
`df1fc95e8ffc453b85e6a56276a56f494c8bd22e`,
`translator/faust/sc.lib` emploie `rec1_kr(lagstep, x, x, dec60k(t))`
pour `lag_kr`, avec état simple précision. La source officielle
SuperCollider 3.14.1,
[`server/plugins/FilterUGens.cpp`, Lag_next_1](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/FilterUGens.cpp#L547-L577)
(blob `6279bed29513cb4e3b6e32252e1b5a2988976a3b`) conserve au contraire
`m_y1` et `m_b1` en double ; elle calcule la récurrence en double et ne
convertit la sortie qu'en flottant.

**Isolation.** Même calendrier historique Grain de Robot, 1500 blocs de
64 à 48 kHz, événements NRT SC 3.13 au milieu des blocs, vraie SynthDef
`Lag.kr(grain, 0.01)` avec trois voies K2A du résultat, Impulse du résultat,
Impulse directement contrôlé. Traduction commune, Faust officiel 2.95.5,
g++ 14.2 -O2, `-single -ftz 2`. La comparaison des cibles K2A aux
frontières (1499 après l'initialisation) dénombre 66 valeurs différentes,
écart maximal 0,001953125 ; cinq impulsions décalées d'un échantillon
(10 frames différentes sur 96 000). La voie Impulse non lissée est
identique à la référence. En alimentant cette même voie du programme
traduit avec les cibles Lag réellement lues aux frontières SC (valeurs du
bloc précédent), les 96 000 échantillons de la voie Impulse sont identiques à
la voie Lag→Impulse de SC : le défaut observé n'est pas isolé à Impulse.

**Contre-épreuve numérique, pas une solution à intégrer telle quelle.**
Dans une copie locale du seul fichier amont, remplacer uniquement
`lag_kr` en réutilisant ses fonctions existantes de double-single
(`daddfB`, `dmulf`, `dval`) et ses primitives de cadence/initialisation
et dénormalisation ; ne modifier ni `lag2_kr`, ni `lag3_kr`, ni les autres
familles. Le candidat conserve le résidu de l'état ; le coefficient
`dec60k(t)` reste en simple précision. Il n'est donc pas une reproduction
intégrale du calcul double de SC. Les 1499 cibles et les déclenchements
du probe deviennent identiques, la voie directe reste identique.
Le signal K2A entre frontières n'est pas bit-identique : son écart max
est 0,013671875 avant, 0,015625 après ; l'essai de déclenchement ne
qualifie pas son interpolation.

**Portée Direct.** Les 17 programmes traduits utilisant ce symbole,
12 scénarios historiques chacun, 204 comparaisons nouvelles avant/après
la seule modification amont locale. Même source Faust, SynthDef,
entrée de référence et calendriers, scores et seuils historiques,
48 kHz et blocs de 64. Les 204 verdicts baseline concordent avec les
preuves antérieures une fois l'option officielle de Pixels (#307)
prise en compte dans les deux versions. Les rendus non terminés dus
à la pile du renderer offline (8 Mio) ont été effectués avec la pile
documentée à 256 Mio ; les sorties déjà obtenues ont été conservées.
Aucun changement des sources Acid ni nouveau rendu des références Acid.
Toutes les sorties sont finies ; 3 scénarios silencieux de référence
strictement nuls, 201 autres énergies non nulles.

- 137/204 → 139/204 conformes, aucun verdict dégradé, 76 sorties
  avant/après bit-identiques.
- Robot : 10/12 → 12/12. Grain 0,00623548136 → 9,33850193e-7 ;
  macros conjointes 0,00460252782 → 1,09850510e-6 (seuil historique
  0,0003). Les autres 10 scénarios passent déjà avant et après.
- Les neuf DSP du catalogue gardent exactement leurs verdicts
  (huit 12/12, Corde 11/12) ; aucun autre effet exclu ne change de verdict
  sur un scénario. Les candidats DelayC/Pluck/ControlDur des précédentes
  preuves ne sont pas combinés ici.

**Contrôle de portée amont.** Vraie SynthDef `case_Lag_kr` de
`tests/cases/case_direct.scd` (blob
`d5eea107ae6ec00abe432f51b8ffe983ac73a92c`), batch officiel : 5 signaux ×
3 valeurs de Scale, 8 voies, dont le doublement du temps à 1 s.
Même traduction et architecture C++ officielle, `-single -ftz 2 -inpl`,
g++ 14.2 -O2. Les 15/15 jobs sont conformes avant et après au seuil
0,0003 ; pire score sur les huit voies 7,28203910e-6 dans les deux
versions. Pire score de la seule voie Lag 2,52421279e-6 → 2,45664203e-6 ;
les scores des sept autres voies sont strictement identiques dans
chaque job (pas une assertion sur leurs octets). Ce n'est pas la suite
complète amont, ni une preuve générale à d'autres fréquences.

**Coût bloquant du candidat.** Banc officiel Faust 2.95.5
`architecture/bench.cpp` avec l'en-tête 48 kHz de #299,
g++ 14.2 -O3, EPYC 9V74, affinité logique 2, bloc 64, deux passages
alternés et trois relevés par passage. Robot seul : débit médian à
contrôles fixes 6,09948 → 3,09796 Mframes/s (−49,21 %), et à contrôles
aléatoires 5,84767 → 2,982115 Mframes/s (−49,00 %). La priorité temps
réel est refusée par le système (code 1) ; ce microbenchmark sur runner
partagé mesure le coût du DSP isolé, pas celui d'un graphe ou d'un hôte.
Le correctif d'état doit être étudié dans le traducteur commun en
maîtrisant aussi ce coût, et non être déployé sur la base de cette
contre-épreuve.

[Résultats, empreintes, calendrier/probe et diff strictement diagnostique](../../../docs/audits/sc-vst-acid-lag-20261228.json).
Aucun ajout au catalogue, aucun changement de compilation ou
dépendance de SCMixer ; Robot reste exclu, les neuf DSP présents sont
inchangés. Autorisation externe nécessaire pour traiter Lag dans le
traducteur amont, en plus de ControlDur, Pluck et DelayC. Aucune
qualification multirate, matérielle, VST3/hôte ou livraison.

### LeakDC — valeur du constructeur distincte du premier échantillon (28/12/2026)

Gorge et Orbite restent exclus (0/12 scénarios historiques chacun).
Leurs erreurs libres diminuent exponentiellement : à 64, 256, 1024
échantillons, le problème n'a pas la même allure qu'une divergence
persistante de fréquence ou de filtre. Les confronter au chemin
réel avant de modifier le traducteur.

**Cause observée.** Dans SuperCollider 3.14.1, [FilterUGens.cpp,
`LeakDC_Ctor`, `LeakDC_next_1`, L1244–1276](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/FilterUGens.cpp#L1244-L1276),
le constructeur mémorise la valeur d'entrée disponible à sa
construction, puis le premier calcul produit la différence avec cette
valeur. Les constructeurs de BPF (L2290–2305) et FreqShift
(L3779–3831) exécutent déjà un calcul avant leur premier bloc audio.
Le `leakdc` audio de `sc.lib` (FaustCollision épinglé `df1fc95`)
initialise au contraire `x1` avec le premier échantillon du traitement
courant, donc force le premier résultat à zéro. Ces deux valeurs
ne sont pas nécessairement identiques.

Probe NRT SC 3.13.0 / Faust officiel 2.95.5, 48 kHz, blocs 64,
96000 frames, même entrée et valeurs libres historiques, g++ 14.2 -O2.
Sur des copies de diagnostic seulement, rendre les deux voies du
signal existant **avant** LeakDC, les deux voies **après**, puis les
deux sorties habituelles. Le compilateur Direct et le corps musical
restent identiques ; pour ce rendu six voies, l'entrée physique est
déplacée de 2 à 6 selon le nombre de sorties du serveur. L'instrumentation
SC et Faust reproduit chacune sa sortie originale bit pour bit
(96000 frames stéréo). Rien n'est ajouté au graphe livré.

| DSP | Signal avant LeakDC, première frame G/D (SC) | État précédent inféré de SC, G/D | Première frame après LeakDC, G/D (SC) |
| --- | --- | --- | --- |
| Gorge | 0,02449968 / −0,08242396 | 0,00851656 / −0,02865215 | 0,01598312 / −0,05377181 |
| Orbite | −0,01679718 / 0,05732794 | 0,00207166 / −0,00707047 | −0,01886884 / 0,06439841 |

L'état inféré est la différence du premier signal d'entrée et de
sortie de LeakDC, pas une lecture directe de sa mémoire interne.
Dans les deux cas, la première frame avant LeakDC correspond à Faust
à 7,46e-9 près ; après LeakDC, Faust émet zéro sur les deux voies.
Sur tout le rendu libre, erreur absolue maximale avant/après LeakDC :
Gorge 0,00012809038 / 0,05377180874 ; Orbite 2,20537186e-6 /
0,06439840794. En retranchant analytiquement à l'erreur observée sa
composante initiale décroissante `erreur[0] * float32(0.995)^n`,
RMS résiduelle 2,27188502e-5 et 6,78105068e-7, contre RMS brute
0,00128204 et 0,00153339 respectivement. Cela isole le transitoire
dominant ; ce n'est pas un traitement de correction du signal.

**Contre-épreuve et refus.** Dans une copie locale du seul
`leakdc` audio du traducteur, remplacer son historique initial
forcé au premier échantillon par le retard déjà existant (initialisé
à zéro). Aucun programme Acid ni seuil changé, mêmes 24 références
et calendriers historiques vérifiés, sorties de référence et
Faust initiales réutilisées, compilation du seul candidat avec
Faust 2.95.5 `-single -ftz 2`. Résultat : Gorge 0/12 → 12/12
(pire 0,00185259451, seuil 0,0025) ; Orbite 0/12 → 12/12
(pire 0,00029602829, seuil 0,0003). Cela ne rend pas cet historique
nul correct : les états inférés ci-dessus sont non nuls.

Le cas amont existant `case_LeakDC` du
`tests/cases/case_direct.scd` (entrée + 0,3) est précisément
un contre-exemple. 15 rendus réels (5 signaux × 3 réglages) du
batch de référence SC 3.13.0, même définition traduite, architecture
C++ officielle, Faust 2.95.5 `-single -ftz 2 -inpl`, g++ 14.2 -O2.
15/15 conformes avant (max 3,69662327e-6), seulement 3/15 après
(max 302,72517731, seuil 0,0001). L'entrée silencieuse avec offset
constant produit un transitoire erroné ; référence et original restent
silencieux. **Ne pas intégrer ce changement global**, ni le spécialiser
par effet ou masquer le transitoire dans les seuils. Pas de benchmark
de coût d'un candidat déjà refusé numériquement. Il faut modéliser la
valeur réelle de construction dans le traducteur commun (notamment
BPF/FreqShift) sans dupliquer les calculs ; ce correctif n'est pas
qualifié ni autorisé hors du périmètre actuel.

[Preuves structurées, empreintes et contre-exemple](../../../docs/audits/sc-vst-acid-leakdc-20261228.json).
Neuf Acid présents inchangés, Gorge et Orbite toujours exclus,
aucun nouveau DSP/catalogue, profil, moteur, modification amont,
qualification multirate, matérielle, hôte ou VST3.


## ControlDur — correctif amont proposé le 28/12/2026

L'utilisateur autorise les corrections du traducteur commun. Le fork
[FaustCollision](https://github.com/timox/faustcollision) est créé, base
amont `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`. La branche
[`codex/control-duration-sample-rate-20261228`](https://github.com/timox/faustcollision/tree/codex/control-duration-sample-rate-20261228),
commit `537b4c41f90b3be913954c9f2e8ce204564ca830`, modifie exclusivement
le mapping ControlDur et le banc C++ existant (fréquence explicite, 48 kHz
par défaut). Les 9 sources Acid générées correspondent exactement au
candidat de #310. SC3.13 NRT / Faust officiel 2.95.5 / g++ 14.2 -O2,
1024 frames actives par fréquence : l'erreur brute de ControlDur passe
de 0,0001179138198 à 0 à 44,1 kHz et de 0,0006666666595 à 0 à 96 kHz ;
48 kHz déjà exact. Les six sorties du vrai case_ServerInfo à 48 kHz
sont toutes bit-identiques avant/après et à SC. Son canal 3 (ControlDur × 750)
donne 1,088435411 et 0,5 aux nouvelles fréquences (ancien : 1 dans les deux cas).
Le chemin C++ réel et les assertions de la nouvelle épreuve passent,
pas la suite pytest/DawDreamer complète (dépendances absentes).
Le connecteur refuse la création de PR sur le dépôt amont (403) ;
la branche du fork est publiée, mais aucun changement d'épingle de
SCMixer ni fusion du fork n'est effectué. La correction doit être
qualifiée et acceptée en amont avant régénération du catalogue.

## Banque Direct

Les exemples de SC-VST `bc1a4df` utilisent les deux entrées à partir du bus
2 et les 16 emplacements de macros à partir du bus de contrôle 0, sans
le bus de transport Acid. Seules les commandes présentes dans le DSP sont
exposées. Le modèle hôte exige une paire stéréo. Les sources proviennent de
`direct/compile.scd` et de la table portable existante de FaustCollision
`df1fc95`, sans remplacement local des UGen. Les sources, identifiants
et paramètres du catalogue existant restent inchangés.

Le banc reprend les mesures Linux 48 kHz de SuperCollider 3.13 et FAUST
2.79.3 sur 96 000 trames, avec les mêmes seuils. Coupe-bande utilise la
double précision interne de FAUST pour la récurrence de BRF, comme
`BRF_next` dans `server/plugins/FilterUGens.cpp` de SuperCollider.
La mesure à paramètres fixes passe de 0,004846 en simple précision à
moins de 1e-8 en double pour un seuil de 0,004. Les bus restent en float.

Depuis la racine avec les deux dépôts voisins aux révisions indiquées,
les outils sur le PATH et les modules SC standard installés, reproduire
le rapport et vérifier le catalogue avec les commandes suivantes.

```bash
p=experiments/qt-faust/portable
work=$(mktemp -d)
audit=docs/audits/sc-vst-direct-native.json
python3 "$p/qualify_sc_vst.py" --sc-vst ../SC-VST --faustcollision ../faustcollision --bank Direct --campaign "$audit" --bind-direct "$work/direct" > "$work/direct.json"
python3 "$p/sync_sc_vst.py" --catalogue engine/src/contract/faust-dsp.json --sc-vst ../SC-VST --generated "$work/direct" --report "$work/direct.json" --evidence "$audit" --check
python3 "$p/compare_sc_vst.py" --generated "$work/direct" --report "$work/direct.json" --faustcollision ../faustcollision --faust-include /usr/include > "$work/scores.json"
```

Le dernier appel mesure le son. Il signale les refus par le code 1.
Le catalogue exclut les quatre délais 4–10 ms, la chaîne Guitare,
Diffusion, Flanger, le passe-bas quatre pôles et Repliement.
Les comparaisons couvrent chaque macro isolée et les balayages simultanés
des effets à plusieurs macros. Les douze correspondances SC-DSP sont
consignées dans `equivalents`.


## Acid 19–24 : contrat de trames spectrales (28/12/2026)

Le refus FFT/PV de FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`
ne doit pas être levé sur la seule présence de FFT dans Faust. Les six
SynthDefs originaux SC-VST `bc1a4dfa` utilisent `FFT(LocalBuf(1024), channel)`
et `IFFT`, avec fenêtre sinus et hop 512 par défaut. Les opérateurs
intermédiaires diffèrent : MagFreeze/MagSmear (Banquise), BinScramble/MagSmear
(Éclats), BinShift (Portail), MagSmear/RectComb (Peigne), MagSmear (Brume),
LocalMax/MagSmear/BinShift (Silhouette). Le traducteur exclut aussi les
buffers serveur. Aucun remplacement par un autre effet n'est valide.

### Analyse FFT : qualification locale du principe, pas de nouveau DSP

Sources officielles : [Faust 2.95.5, `analyzers.lib`](https://github.com/grame-cncm/faustlibraries/blob/master/analyzers.lib)
(l'exemplaire local exact, fonctions `rtocv_chrono`, `fft`, `c_select_pos_freqs`,
`ifft`) ; [SC 3.14.1, FFT_UGens.cpp](https://github.com/supercollider/supercollider/blob/Version-3.14.1/server/plugins/FFT_UGens.cpp),
`FFT_next` et `IFFT_next`, ainsi que
[`SC_fftlib.cpp`](https://github.com/supercollider/supercollider/blob/Version-3.14.1/common/SC_fftlib.cpp)
(fenêtre sinus `sin(pi*i/N)`). Les analyseurs Faust glissants calculent
une FFT par échantillon. SC conserve l'historique à chaque bloc de
64 frames, ne transforme que tous les 512 échantillons, puis applique
l'IFFT avec recouvrement dès le bloc de réception de la trame.

Une condition `control` seule autour des sorties FFT ne suffit pas :
dans le C++ effectivement généré, l'écriture du tampon d'entrée est
elle aussi conditionnée. Contre-épreuve avec la primitive officielle
`attach` pour maintenir le délai d'entrée actif ; le tampon unique de
1024 valeurs est alimenté **avant** la condition, les papillons restent
conditionnés. Prototype local mono uniquement, 1026 sorties de mesure
(513 paires complexes, DC et Nyquist inclus), sans IFFT/PV ni chemin audio
SCMixer :

```faust
import("stdfaust.lib");
N=1024;
tick=(ba.time%512)==511;
spectrum(x)= an.rtocv_chrono(N,x)
 : par(i,N,(*(sin(ma.PI*i/N)),_))
 : an.fft(N)
 : (par(i,N/2+1,(_,_)), par(i,N/2-1,(!,!)))
 : par(i,N+2,control(_,tick));
process(x)=spectrum(x) : (attach(_,x@(N-1)), par(i,N+1,_));
```

La sélection des fréquences positives est celle de
`an.c_select_pos_freqs(N)` ; utiliser la fonction officielle lors d'une
éventuelle extension du traducteur. Génération réelle Faust 2.95.5
`-single -scal -cn framed`. Le header de 5,3 Mio a été généré, mais
g++ 14.2 `-O2 -ffp-contract=off` a été tué par l'environnement
(`cc1plus: Killed`). Compilation diagnostique à `-O0` réussie, instance
de 127120 octets ; **aucune conclusion de performance ou d'aptitude
temps réel**, aucune modification des options de fabrication distribuée.

Entrée mono 16384 frames, 48 kHz, bruit synthétique déterministe
`np.random.default_rng(20261228).uniform(-.5,.5,16384).astype("float32")`,
1024 premiers échantillons nuls puis échantillon 1024 à 0,5.
Faust traite les mêmes entrées par blocs de 64 puis par appel
17+1+29+17. SC 3.13 NRT : SynthDef de mesure `SoundIn.ar(0)`,
`FFT(LocalBuf(1024), x)`, `BufRd.kr` sur les indices packed
0,1,2,3,46,47,200,201,1022,1023, `K2A.ar` puis `IFFT`.
L'ordre du graphe est assuré par la dépendance au chain FFT.
Le dernier échantillon de K2A est interpolé à 63/64 : extrapolation
depuis le premier et dernier échantillons de chaque bloc de mesure,
hors boucle audio. Oracle indépendant NumPy rfft avec la fenêtre sinus,
zéro avant le début de l'entrée ; ce n'est pas un moteur de fabrication.

| Épreuve exécutée | Résultat |
|---|---:|
| Trames SC et Faust (indices 511, 1023, …, 16383) | 32/32 |
| FFT Faust vs NumPy, toutes les 513 paires par trame, erreur complexe max | 1,258761e-5 |
| FFT SC vs NumPy, dix composantes par trame, erreur absolue max | 2,800864e-6 |
| FFT Faust vs SC, dix composantes, erreur absolue max | 1,074776e-5 |
| Faust 64 vs 17+1+29+17, aux trames | 0 |
| Valeurs maintenues entre trames, erreur max | 0 |
| FFT/IFFT SC sans modification spectrale, erreur max après délai 960 frames | 1,788139e-7 |

Le dernier test concerne uniquement le vrai SC (impulsion d'entrée à
1024, crête 0,5 à 1984, préfixe 960 nul). Aucun IFFT Faust encore qualifié.
SHA-256 de l'entrée f32 `fd9196c7750658bf4b26d3543628f4dc8b15f837ff4b28f691ebbc69d8300a8a`,
du WAV SC de mesure `e85ee7cd5c9dc8d4ef0187384bad03cde74a27f6d859d070585df3eaef2c29c1`,
des 32 trames Faust f32 `d61f0c7b1f5c91ef4d02c17d92dd30984ed83c5f0baa3c2f88ef36f5a492ad99`.

### Obstacle causal démontré avec les six effets d'origine

Réutilisation du renderer existant `render_direct_reference.scd`,
avec les SynthDefs originaux de `qualify_sc_vst.py`, 16 valeurs de
macros par défaut du rapport, transport libre [0,0,0].
Deux rendus NRT de 2048 frames stéréo, 48 kHz, bloc 64, par effet :
entrée silencieuse contre la même entrée avec seule modification
à l'indice 511 (+0,5 / -0,5). Le préfixe des entrées est donc identique
jusqu'à 510 inclus. Pour Silhouette, le premier couple sur silence
ne produit pas de différence avant 511 ; second couple avec préfixe
commun de 511 valeurs stéréo déterministes
`default_rng(20261228).uniform(-.1,.1,(511,2)).astype("float32")`
et même modification à 511. Les rendus réutilisent le même score par
couple, pile 256 Mio du banc offline, pas de changement des sources.

| Effet | Première sortie différente > 1e-7 (indice zéro-based) | Écart max avant la modification à 511 |
|---|---:|---:|
| Banquise | 451 | 1,796321e-6 |
| Éclats | 449 | 2,172956e-5 |
| Portail | 449 | 5,528558e-6 |
| Peigne | 450 | 2,333939e-5 |
| Brume | 449 | 6,355876e-6 |
| Silhouette (préfixe non nul) | 449 | 3,006316e-4 |

Les six sorties sont finies ; les six références silencieuses sont
nulles. Éclats utilise un opérateur aléatoire : la comparaison sur
silence ne constitue pas une preuve de parité du tirage aléatoire.
Les indices démontrent une dépendance au futur **dans le bloc SC** :
un processeur causal appelé sur des partitions arbitraires ne peut
restituer exactement ces échantillons aux mêmes indices sans avoir
déjà reçu la fin du bloc. Ce n'est pas une nouvelle valeur de seuil
d'admission (1e-7 est seulement le seuil de détection de ce probe).
Un alignement temporel explicitement défini serait nécessaire ; la
suite doit qualifier un contrat de latence et de partitions commun
avec l'hôte et le traducteur avant tout portage, puis l'IFFT et les
opérateurs PV sur les sources originales. Ne pas ajouter un tampon
de repli, une compensation silencieuse, une seconde implémentation,
ni décaler les références pour faire passer les tests sans contrat.

**Bilan :** l'analyse FFT est une piste numériquement vérifiée dans
cet essai local, pas une traduction de chaîne PV. Six Acid FFT et
Prisme restent exclus, neuf Acid présents (catalogue inchangé,
29 natifs au total). Pas de modification du moteur, du traducteur,
des paramètres, du wrapper, de la fabrication, ni qualification VST3,
hôte, matériel ou temps réel. Aucun test de qualification historique
déjà acquis n'a été rejoué.

## 29 décembre 2026 — Composition des contre-épreuves, FreqShift à la fréquence réelle

Ce bilan est établi sur le catalogue SCMixer `4f1cb89bff0982057c3e1c0641c04852a63e3a2c`. **Aucun DSP nouveau n'est admis par ce rapport.** Les cinq correctifs du traducteur commun
[ControlDur](https://github.com/vanderaalle/faustcollision/pull/1),
[DelayC](https://github.com/vanderaalle/faustcollision/pull/2),
[Pluck](https://github.com/vanderaalle/faustcollision/pull/3),
[LeakDC/constructeur](https://github.com/vanderaalle/faustcollision/pull/4) et
[Lag](https://github.com/vanderaalle/faustcollision/pull/5) restent ouverts en amont.
Les diagnostics FreeVerb2 et Ringz ont été consignés dans
[#310](https://github.com/timox/SCMixer/pull/310#issuecomment-8157489588) et
[la mesure Ringz R2](https://github.com/timox/SCMixer/pull/310#issuecomment-8167673003).
Le correctif FreeVerb2 n'a pas de PR amont ; une tentative d'ouverture a été refusée.
Ne pas embarquer une bibliothèque divergente, ni contourner ce refus.

### Orbite : une classe pour les trois fréquences

Les coefficients Hilbert de FreqShift étaient calculés en Python à la fréquence
de traduction. Le diagnostic utilise les mêmes douze constantes `_HILBERT_K`,
la paire `_pair(15*pi)` du dérivateur existant, les opérations double-single
`ddivf`, `dmulf`, `daddB`, `fadd` et `fsub` de la bibliothèque commune, et
`ma.SR` dans le calcul des coefficients du constructeur. Aucun remplacement
du filtre ni du décalage de fréquence : on calcule le même
coefficient (gamma - 1)/(gamma + 1), avec le même arrondi float.
Le résultat est calculé dans `instanceConstants` de la classe Faust, pas dans
une boucle de contrôle ajoutée au graphe.

Faust officiel libfaust 2.95.5, g++ C++17 -O2 : 96/96 coefficients strictement
identiques aux valeurs f32 du dérivateur historique pour 22,05, 32, 44,1,
48, 88,2, 96, 176,4 et 192 kHz (12 chacun). La première tentative avait
inversé l'ordre d'application des arguments des primitives Faust ; elle a
été corrigée avant qualification et ne constitue pas un résultat audio.

La même classe Orbite, compilée une seule fois avec `FAUST_SIG_NO_NORM`,
est initialisée aux trois fréquences par le renderer offline existant
(seul `d.init` reçoit le taux choisi pour ce banc). Les 36 sorties f32
sont **bit-identiques** aux 36 rendus qualifiés précédemment avec
les coefficients calculés séparément pour chaque fréquence : mêmes références,
calendriers et seuil .0003. Pire écart 2,49560979e-6.

Le banc Faust de débit isolé O3, 48 kHz/blocs de 64, cœur logique 2,
deux passages alternés par version et trois mesures par passage,
compare les mêmes classes à coefficients figés 48 kHz et à coefficients
calculés à l'initialisation, toutes deux avec la même option NO_NORM :
médianes 0,2966795 → 0,2958095 Mframes/s à contrôles fixes (-0,29 %),
0,2925765 → 0,2934555 Mframes/s à contrôles aléatoires (+0,30 %).
Les variations entre passages sont plus importantes ; aucun gain CPU
ni garantie temps réel revendiqués.

### Vérification de composition sans requalifications redondantes

Composition locale sans conflit des deux diffs Ringz R2 et FreeVerb2
sur les cinq correctifs communs, plus le calcul runtime de FreqShift indiqué
ci-dessus. Pour les seize autres sources traduites, le C++ généré à 48 kHz
est byte à byte celui de leurs contre-épreuves individuelles (16/16).
Les 32 comparaisons aux deux autres fréquences sont identiques en dehors
du chemin de l'architecture du banc (en-tête et métadonnée compile_options)
et de la valeur passée à d.init ; aucune différence de classe ou de calcul.
Options FAUST_SIG_NO_NORM limitées à Miroir, Frein, Orbite et Pixels sur
cette composition. La qualification de ces options et modifications reste
distincte de leur admission au catalogue. Les seuils de chaque effet
et les douze scénarios Direct historiques sont strictement conservés.

Le tableau est une **consolidation de preuves**, pas 612 nouvelles exécutions :
36 nouveaux rendus Orbite, 576 résultats antérieurs réutilisés grâce à
l'identité des classes et des conditions de mesure (1500 blocs de 64,
12 scénarios par taux et effet). Chaque cellule indique le nombre de
scénarios conformes, puis le pire score, dans la métrique historique de
l'effet.

| Effet | Seuil historique | 44,1 kHz | 48 kHz | 96 kHz |
| --- | ---: | ---: | ---: | ---: |
| 01 Morsure | 0.034 | 12/12 (0.00055565506) | 12/12 (0.00057024766) | 12/12 (0.001266907) |
| 02 Rafale | 0.0005 | 12/12 (2.3758583e-06) | 12/12 (5.8774482e-06) | 12/12 (7.0919433e-06) |
| 03 Trance Gate | 0.0003 | 12/12 (7.2030197e-07) | 12/12 (6.5071978e-07) | 12/12 (7.0533001e-07) |
| 04 Repli | 0.034 | 12/12 (0.00039548049) | 12/12 (0.00034111699) | 12/12 (0.00010593135) |
| 05 Dub acide | 0.034 | 12/12 (0.0043199906) | 12/12 (0.0054226279) | 12/12 (0.0079224551) |
| 06 Robot | 0.0003 | 12/12 (8.8051108e-07) | 12/12 (1.0985051e-06) | 12/12 (1.0200029e-06) |
| 07 Miroir | 0.0005 | 12/12 (1.9114287e-06) | 12/12 (5.4105069e-06) | 12/12 (8.7744153e-06) |
| 08 Frein | 0.0005 | 12/12 (6.473978e-07) | 12/12 (5.9275508e-07) | 12/12 (1.0710483e-06) |
| 09 Puzzle | 0.0003 | 12/12 (9.3341998e-06) | 12/12 (7.4134063e-06) | 12/12 (4.5612878e-06) |
| 10 Ricochet | 0.0005 | 12/12 (2.1186312e-05) | 12/12 (6.7094965e-06) | 12/12 (0.00016760437) |
| 11 Squelch | 0.02 | 12/12 (0.0049575512) | 12/12 (0.0037887738) | 12/12 (0.0035695336) |
| 12 Gorge | 0.0025 | 12/12 (8.6259126e-05) | 12/12 (0.00012684228) | 12/12 (0.00046036311) |
| 13 Corde | 0.0003 | 12/12 (3.4133896e-05) | 12/12 (3.1045287e-05) | 12/12 (5.5790105e-05) |
| 14 Metal | 0.005 | 12/12 (0.0012492684) | 12/12 (0.0011935511) | 12/12 (0.002551416) |
| 15 Orbite | 0.0003 | 12/12 (9.2626016e-07) | 12/12 (2.4956098e-06) | 12/12 (1.0745806e-06) |
| 17 Pixels | 0.0003 | 12/12 (2.6415043e-07) | 12/12 (2.6181751e-07) | 12/12 (2.5818495e-07) |
| 18 Hangar | 0.0003 | 12/12 (1.1115557e-06) | 12/12 (7.634939e-07) | 12/12 (8.0543904e-07) |

Total : 612/612 sur cette composition de contre-épreuves locales (17 effets
traduisibles). La preuve de composition et les empreintes des programmes
compilés sont disponibles dans le dossier local `freqshift-runtime-proof`.
Empreintes SHA256 :

- bibliothèque composée : `56d666c05c80e6907d672b114409d8c4c685584778bf9136a958d4bddfa9ee69` ;
- programme Orbite runtime : `a6dc075c4fef57eab5806cc2d62a498ecb4fdcf2a1f7a24176fcd5421e912ca1` ;
- résultats Orbite (36) : `78ef613e743585dda20c78eec51fd2b50a8e4794a92e8f90d19274d73a0d601d` ;
- identités 16 C++ : `a5db8d520bf78b050c1e09d44916af029610c8b7b58387087d80ebf136c06f59` ;
- identités 32 multirate : `1813d9e502edb9d1df05c5c110241f5228cbd96cbc153126d70a6993287ce175` ;
- synthèse 17 × 3 : `f73ae3344b682f18c6057112ec60891efffeafcbff60ddb313164df6d99b39d8` ;
- débit Orbite : `d2ab77721904f2d87827a4e400d80a2f51c4b78232d8ae81a5d59096e235545e`.

**Périmètre réel inchangé :** 30 DSP Faust natifs dans le catalogue
(9 Acid, 19 Direct, Low End et LowEnd Boost Extended). Corde reste admis
sur sa preuve historique 11/12 à 48 kHz et sa fréquence modulée a encore
une divergence sur le traducteur épinglé
[qualification des 118 cibles](https://github.com/timox/SCMixer/pull/328#issuecomment-8167711025).
Huit Acid traduisibles supplémentaires demeurent exclus, tout comme les
six FFT/PV et Prisme (sept non traduisibles dans le chemin actuellement
admis). Les preuves locales ne valent ni fusion des correctifs amont,
ni qualification de l'ensemble des modèles avec SDK/Validator, ni
qualification d'hôte ou matérielle. Aucun changement de source originale,
d'identité, de seuil, de bibliothèque épinglée, de runtime ou de catalogue
dans cette PR.

