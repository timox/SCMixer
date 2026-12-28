# VST3 : limites réelles de niveau et de réglage — 28 décembre 2026

Décision utilisateur : aucune protection de saturation ni limitation de réglage non explicite. Le musicien choisit le niveau ; CLIP est seulement un avertissement. Une forme de saturation, un limiteur sélectionné comme effet ou une contrainte de stabilité ne sont pas la même chose qu'une protection implicite.

## Périmètre et preuves

- SCMixer `2ec7450fb83b30c63753028942ea7996717efaf4` (main à la lecture). Catalogues [Faust](../../engine/src/contract/faust-dsp.json), blob `88ff7854e2f54213b11abb690f89b4ae300a47dd` (29 entrées : Low End, neuf Acid, dix-neuf Direct), et [SC-DSP](../../engine/src/contract/sc-dsp.json), blob `b992f2f7d824797392f30e3c5d09029486c0a627` (44 entrées marquées vst3). Cette liste est un inventaire de l'atelier, pas 73 binaires VST3 qualifiés.
- Builder `7a97d82ddea8f62a8cb20f96bd79bc64f79dfb28` (main), [Plugin.cpp](https://github.com/timox/SCMixer-Builder/blob/7a97d82ddea8f62a8cb20f96bd79bc64f79dfb28/generator/Plugin.cpp) : bornage des valeurs normalisées des paramètres, aucune limite de crête générale dans le chemin audio flottant. Le même graphe Faust transporte la sortie. Les trois modèles LowEnd du [README](https://github.com/timox/SCMixer-Builder/blob/7a97d82ddea8f62a8cb20f96bd79bc64f79dfb28/vst/README.md) et le Warm Channel historique sont distincts.
- Lecture des sources et mesures DSP isolées ci-dessous. Pas une nouvelle fabrication/qualification SDK, ni une écoute ou un essai dans Renoise. Aucune modification audio ou admission dans cette PR.

## Modèles existants

| Modèle | Constat et limite |
| --- | --- |
| LowEnd historique | Réduction de compression limitée à 12 dB dans l'ancien DSP. Ce n'est pas un limiteur de sortie. Le contrat historique est conservé. |
| LowEnd Boost historique | Réduction automatique du renfort dès qu'une crête menace 0,98 (−0,18 dBFS), maintien 50 ms : le plugin peut devenir presque inaudible sur une entrée forte. Le README le documente, mais ce mécanisme n'est pas un contrôle indépendant de l'utilisateur. Fréquence 30–200 Hz, Boost 0–12 dB, Q 0,5–4. Nouveau Boost libre attendu, sans modifier l'identité historique. PR SCMixer #322 sous responsabilité de son propriétaire, objection déjà communiquée. |
| LowEnd Extended | Pas de protection de sortie, Punch/Sustain ±36 dB, seuil −72 à 0 dB, ratio 1–100. Les tests SDK antérieurs de [Builder #16](https://github.com/timox/SCMixer-Builder/pull/16) donnent 6,30761 / 6,30760 / 6,30761 (entrée 0,1 à 40 Hz, 44,1/48/96 kHz). Crossover toujours 50–300 Hz : plage déclarée, pas une contrainte de crête. |
| Warm Channel historique | Source [SC-DSP](https://github.com/timox/SC-DSP/blob/8c4eb57e6f095df923cb4a3edf9a76cda2362f4e/Mix3/WarmChannel.dsp) épinglée, blob `b1cf48af2a9dc66980510a1468742c16d97cbfb3`. Pas de limite de sortie des valeurs finies. EQ graves/aigus −30/+10, médiums −25/+10, Output −36/+6 dB ; coupe-haut active bornée à 0,45 Fs (19 845 Hz à 44,1 kHz, position 20 kHz = bypass). Le wrapper historique remplace les valeurs non finies par zéro ; ce n'est pas une protection de niveau. Chemin JUCE ancien distinct, pas une qualification du moteur commun ni un nouveau chemin. |
| EQ3 historique | [DSP](../../renoise/eq3/dsp/Eq3.cpp) blob `0495e1f45c22c6b78d6217bf944cd4b320eb4973` et [contrôleur](../../renoise/eq3/vst3/controller.cpp) blob `ff6bbc55f0e7a4a6f4e56667b0f718e99337929f` : trois gains ±12 dB, fréquence grave 20–500, médium 100–5000, aigu 2000–20000 Hz, Q 0,05–10. Fréquence effective limitée à 0,45 Fs. Pas de limiteur en sortie, ancien DSP autonome hors nouvelle fabrication Faust. |

Mesures nouvelles du DSP Warm (Faust officiel 2.95.5) et du DSP EQ3 historique exact, g++ 14.2 -O2 -ffp-contract=off, blocs 64. Sinus stéréo 1 kHz d'amplitude 0,5, 3000 blocs, crête mesurée après la première seconde. Warm : trois bandes +10 dB, Output +6 dB, HP/LP bypass (positions par défaut). EQ3 : médium +12 dB, 1 kHz, Q 0,7, autres gains à 0.

| Fréquence | Crête Warm | Crête EQ3 |
| ---: | ---: | ---: |
| 44 100 | 3,15478659 | 1,99052525 |
| 48 000 | 3,15463662 | 1,99053526 |
| 96 000 | 3,15390825 | 1,99053907 |

Ces valeurs démontrent l'absence de plafond à 1 pour les conditions testées, pas l'absence de toute contrainte sur les paramètres ni une validation des bundles.

## Catalogue : plafonds et compensations à rendre explicites

- Neuf Acid originaux traduits : la sortie des deux canaux est `sc.ntanh(signal) * niveau`, avec `niveau` au plus 0,800000012 (environ −1,94 dBFS). La saturation est voulue ; le niveau maximal imposé est une restriction distincte. Ne pas supprimer la forme sonore ou modifier les sources générées. Examiner le contrôle de sortie/gain existant, ou une évolution explicite de la source originale avec identité compatible ou nouvelle, après preuve. Le tempo est également borné dans les sources (40–300 BPM pour le tempo sélectionné, réglage interne 60–220 BPM). Examiner l'effet des bornes sur la synchro haute et basse.
- Direct « Saturation compensée » : tanh après drive puis division par racine carrée de drive. À 8, crête maximale théorique 0,3535534 (−9,03 dBFS), aucun contrôle indépendant de la compensation. « Chaîne dub » réutilise la même compensation avant la branche de délai, à drive 5 facteur 0,447214 ; le signal final du délai n'est pas borné à cette valeur. Le nom de la saturation indique la compensation, mais son amplitude réelle doit être visible.
- Direct « Clip après calcul » : c'est le diviseur de contrôle `clip(commande*3,1,4)` qui est borné, non le signal. Commande 0–2, zones plates 0–1/3 et 4/3–2 ; au maximum, gain 1/4 (−12,04 dB). Ne pas confondre avec un clipper.
- GFX Soft et GFX Tanh (redFrik, sources attribuées dans SC-DSP) : `drive.lincurve(1,99,1,0.01,-5)` impose un gain décroissant jusqu'à 0,01 (−40 dB), sans réglage de compensation séparé. La compensation est décrite mais son étendue est importante. Constat de source uniquement.
- Volume seul et Direct « Filtre et niveau » : gain 0–1, donc aucune amplification possible. Écho court : mélange maximal 0,6, donc pas de signal entièrement traité. Chaîne voix : espace 0,02–0,35, ratio compression fixe 1/0,35 (≈2,86). DJ VCF : coupure effectivement bornée à 30–10 000 Hz y compris après modulation. Ces domaines sont des limites de réglage, pas des limiteurs de sortie ; éviter de créer un second gain ou effet concurrent.
- Les limiteurs (Direct « Limiteur de crêtes », Maximiseur) et le clipper explicite exercent par définition la limitation choisie par le musicien. Cubic Drive documente sa courbe plafonnée à 2/3 (−3,52 dBFS). Ne pas désactiver silencieusement ces fonctions ; un gain post-traitement indépendant peut être choisi. Les bornes de stabilité des filtres, délais et boucles et la normalisation 0–1 du protocole VST3 ne constituent pas une protection générale de niveau.

### Mesures nouvelles des DSP traduits

Sources exactes du catalogue, SHA256 de chaque DSP contrôlé avant génération, Faust 2.95.5, g++ 14.2 -O2 -ffp-contract=off, `-single -ftz 2`, option officielle `FAUST_SIG_NO_NORM` uniquement pour Pixels. Bibliothèques du traducteur `df1fc95e8ffc453b85e6a56276a56f494c8bd22e` ; sc.lib SHA256 `dc08ed47aa98b89c47eb9a2fa0f326b86589e9411ce7daffa1eae951ae4ea892`, sctables.lib `a642f8038dada8b2a324d390cf352849192f20a74bea01d0314f7f253cec46e3`. Le test instancie la classe Faust réelle (MapUI, compute), 48 kHz, 3000 blocs 64. Initialisation distincte pour chaque amplitude. L'entrée L est une somme de sinus de 83, 410 et 2071 Hz pondérés 0,55/0,30/0,15, multipliée par 0,1 / 1 / 4 / 16. R = −L, sauf Hangar R = L : le premier essai en opposition annule son excitation de réverbération et reste silencieux ; il ne constitue pas un test de plafond. Paramètres par défaut sauf niveau 0,8 pour les Acid, drive 8 pour la saturation compensée, commande 2 pour Clip après calcul. Crêtes max sur toutes les trames, sorties finies.

| Effet | Entrée 0,1 | Entrée 1 | Entrée 4 | Entrée 16 |
|---|---:|---:|---:|---:|
| Morsure | .775054276 | .799988568 | .799999654 | .799999833 |
| Trance Gate | .53750968 | .792090714 | .796661794 | .796972871 |
| Repli | .778900325 | .796196878 | .790980279 | .763883531 |
| Dub acide | .612080991 | .797471523 | .799891353 | .800000012 |
| Squelch | .783209443 | .799987137 | .799996674 | .799998224 |
| Corde | .591727912 | .800000012 | .800000012 | .800000012 |
| Metal | .795458496 | .800000012 | .800000012 | .800000012 |
| Pixels | .669508874 | .792010605 | .793259025 | .794315219 |
| Hangar | .559570909 | .799999952 | .800000012 | .800000012 |
| Saturation compensée | .234630913 | .353553325 | .353553385 | .353553385 |
| Clip après calcul | .0249776319 | .249776319 | .999105275 | 3.9964211 |

Le cas Clip après calcul démontre une atténuation déterminée par commande sans plafond de signal à 1. Les autres résultats corroborent la borne des sources ; ils ne constituent pas une nouvelle campagne de fidélité SC/Acid ni une mesure CPU.

## Suite

1. Nouveau Boost libre et voyant CLIP exclusivement informatif (lots existants, pas de branche concurrente).
2. Rendre visibles la compensation et les plafonds de sortie, puis qualifier une commande de gain explicite réutilisée par les effets qui en ont besoin. Conserver les identifiants, contrats et sources historiques ; ne pas modifier leur son ou supprimer la saturation créative sans décision. Ne pas étendre des domaines numériques sans vérifier les limites de stabilité, les fréquences et les transitions.
3. Vérifier tout nouveau DSP/modèle en bout de chaîne à fort niveau et aux extrêmes des paramètres, avec les bancs existants et le Validator pour chaque modèle fabriqué. Ne pas imposer de plafond par défaut dans les tests des effets libres. Aucun changement de catalogue, de DSP, de binaire ou de qualification hôte n'est revendiqué ici.

## Correction : domaine de Volume seul choisi à la conception

Le composant existant `scmixer.volume` (catalogue `engine/src/contract/sc-dsp.json`, expression `input * volume`, UUID f208c0ef-8022-4c12-90b2-337aefbb218c) ne limite pas le signal. Le plafond de commande à 1 empêchait cependant toute amplification. La formule et son traducteur restent les mêmes ; l'atelier hôte expose le maximum linéaire choisi par le musicien (`gainMax`, Float32 fini ≥ 1), avec 1 comme valeur de départ et plage explicite 0–maximum. Le domaine fait partie de la définition immuable ; les familles de maquette de domaines différents restent distinctes, et la définition à 1 reste strictement celle des anciens modèles. Aucun changement de source Acid, de compensation artistique, d'identité historique, de wrapper ou de protection de niveau.

Preuve locale du nouveau modèle réellement admis : API et maquette avec trois instances de Volume seul (maxima 1, 8 et 64, valeurs figées indépendantes), 46 tests JS et 52 gardes statiques desktop réussis. Génération réelle avec SC 3.13 (constructeur commun), FaustCollision épinglé, Faust 2.95.5 et g++ -O2 -ffp-contract=off, même exécuteur Faust, 500 blocs de 64 par condition, stéréo, 44,1/48/96 kHz. Crête 0,5 pour entrée ±0,5 à gain 1 ; crête 4 pour entrée ±4 à gain 1 ; crêtes 4 et 32 pour entrée ±0,5 aux gains 8 et 64 respectivement. Erreur maximale 0 aux trois taux. 8/64 sont des valeurs d'essai, pas des plafonds imposés. Aucun coût audio supplémentaire pour un composant déjà présent ; pas de benchmark CPU mesuré. Qt natif et la fabrication/Validator d'un nouveau modèle hôte restent à vérifier. Cette correction permet un gain choisi en aval de n'importe quel effet ; elle ne prétend pas avoir supprimé le tanh ni les compensations internes des DSP originaux.

La qualification #326 est désormais fusionnée (`4e4b38165579de6d1ce64c5098b26c6d6e56b368`, arbre du merge testé identique). CI Windows 52387750692 et Linux 52387750633 : 10 vérifications vertes, Qt 19/19. Fabrication du modèle de gain sur la branche de qualification Builder `d97ff860ac8bf31981c47ba4260697ff0b2e2db1` : run 52388504323, Validator 47/0, automation du processeur aux trois fréquences, erreur 0, crête 32 ; artefact CI 18090205195, non publié. Builder #18 a raccordé la révision fusionnée pour les nouveaux modèles, sans remplacer les modèles historiques.

## Voyant CLIP (atelier et surface portable)

Le Meter existant propose la forme « Clip ». Il exploite le compteur existant des lectures dont `Frame.peak >= 1` ; le rouge reste affiché jusqu'au clic de remise à zéro ou à la réinitialisation de la mesure. L'estimation inter-échantillons seule ne déclenche pas ce voyant. La couleur et le dessin relèvent uniquement du widget : aucun changement de sonde, de graphe, de cadence, de traitement, de gain ou de seuil DSP. Plusieurs représentations du même point conservent une seule sonde. Contrat API, OpenAPI et génération de profil raccordés à la forme du Meter en place. Essais locaux : 34 API, 52 gardes statiques desktop et 22 tests de profil verts. Le test Qt existant est étendu au seuil exact, à la mémorisation, au clic et à l'absence de déclenchement sur true peak seul ; CI Qt requise. Pas de nouvelle télémétrie VST3, de changement du wrapper ni de qualification matérielle.

## LowEnd Boost Extended — une identité distincte, sans protection automatique

Décision utilisateur : conserver les trois modèles historiques et ajouter une version sans compensation de saturation. La source propriétaire est celle de SC-DSP [#13](https://github.com/timox/SC-DSP/pull/13), fusionnée `0201c25461b7e5e2a33064604f4a0594487332eb`, SHA256 `cb00ad270dc0592fa4c40612809c8a148ff5fbbd1602750af6a7ae7bfda6ae2d`. Elle réutilise la même cloche officielle Faust `fi.svf.bell` (`filters.lib`) que le Boost historique, sans calcul de gain requis à partir des crêtes ni correction automatique : Boost 0–36 dB, Frequency 20–500 Hz, Focus 0,5–4. Le modèle historique reste épinglé à sa source et n'est pas réinterprété. Source et descripteur sont importés par le seul `sync.py --mixer` de SC-DSP ; les 29 entrées natives antérieures et le catalogue SC restent inchangés.

Qualification de la source sur le merge CI SC-DSP `1d592c2f8e168ee010683658e06d64240c5a9db5` (arbre final identique) : runs 52399779863 et 52399779811, Faust 2.79.3, 18 cas boost (44,1/48/96 kHz, fréquences 20/80/500 Hz et Q 0,5/4), crêtes jusqu'à 25,277702, unité à 0 dB et indépendance G/D, partition d'automation exacte, 18 cas LowEnd historiques et 6 tests structure conformes. Faust 2.95.5 également testé localement. Pas de nouvelle limite d'amplitude ni de modification des autres effets.

Raccord local SCMixer : 35 API et 52 gardes statiques desktop verts, mono refusé, descripteur et état initial publiés via le dictionnaire commun. Export hôte réel, compilation native Faust 2.95.5 sans sclang ni traducteur, même graphe portable, 500 blocs de 64 à 48 kHz ; réglages transmis aux zones Boost/Focus/Frequency, crête 25,2383614 et écart 0 face à la même classe Faust originale. Ce test porte sur le raccordement des zones et du graphe, pas une seconde qualification de la réponse du filtre. CI SCMixer et modèle SDK/Validator distinct restent à qualifier. Aucun gain CPU, essai Renoise ou release distribuée revendiqué.

La PR SCMixer [#330](https://github.com/timox/SCMixer/pull/330) est fusionnée (`0b8bf50a84a56c831c1701df4c8fd605f2ba0bf7`, arbre CI identique ; 10 vérifications vertes, Qt 19/19, crête 25,2383614 et écart 0). Builder [#22](https://github.com/timox/SCMixer-Builder/pull/22) est fusionnée (`6452e18418456131951cce69787ce5ccacce438a`, merge CI `ab7e01fcccfc42b22898724b6830706361267cec`, arbre identique). Run 52401974249 : quatre modèles, quatre Validator officiels 47/0, CTest 6/6, 7/7, 6/6, 6/6. Nouveau Boost : automation réelle du Processor et domaines physiques du Controller, sinus 500 Hz amplitudes G/D 0,1/0,4 ; crêtes G/D 6,30954/25,2381 (44,1 kHz), 6,30956/25,2383 (48 kHz), 6,30957/25,2383 (96 kHz). Artefact CI 18092589688, SHA256 ZIP `0ae9cb6ffe16316a1800c6d4ae76b48c5474d5e0981cfd06c763eb4ff9a025c1`. Les trois identités historiques restent présentes. Pas de publication ni d'essai Renoise.

## Fiches des effets SC-VST

Le dictionnaire de l'atelier (`GET /api/parameters`, résumé et aide des paramètres déjà affichés dans l'onglet DSP) décrit maintenant les limites effectives des neuf Acid et les six Direct concernés par l'audit. Les descriptions sont explicitement associées à la révision source SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46` : tanh et niveau final, tempo et seuil de synchronisation, fréquences calculées et arrondis, compensation du drive, zones plates du diviseur, gain et mélange maximaux, ratio fixe. Les sources originales ont été relues à cette révision. Pour amplifier en aval, choisir explicitement Volume seul et son domaine ; aucune insertion ni compensation automatique. Aucun changement de programme, de catalogue, de descripteur, de contrôle, de maquette ou de moteur. Les plafonds artistiques internes sont conservés ; leur éventuelle évolution nécessite des sources propriétaires et des identités distinctes. Le test API des fiches démontre l'absence des descriptions avant correction et leur présence après, sans répéter la qualification audio précédente.
