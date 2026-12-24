# Banc Mixxx sous Windows

Ce banc compare le coût du routage à traitements constants sur un cas figé.
Il ne charge aucun VST et n’ouvre ni ASIO ni TimoxVasio. Les mesures portent
uniquement sur le rendu hors ligne. À 48 kHz, le banc groupe quatre blocs de
64 par tampon de 256. Aucune échéance matérielle n’est simulée.

## Reproduction

Le workflow Mixxx Windows installe les outils sur un runner Windows x64.
Il utilise Python 3.12 avec NumPy 2.2.6, g++, 7-Zip, SuperCollider 3.14.1,
Faust 2.95.5 et le commit df1fc95e8ffc453b85e6a56276a56f494c8bd22e de
[FaustCollision](https://github.com/vanderaalle/faustcollision). Les deux
archives binaires sont vérifiées par SHA-256 avant extraction. Pour reproduire
localement, placer ce commit dans fc à la racine d’une copie propre du projet,
installer les prérequis Python, g++ et 7-Zip dans le PATH, puis exécuter
`python experiments/qt-faust/windows.py` depuis la racine. Le script crée
win-bench et refuse de réutiliser un dossier existant. Ne compiler que du code
de confiance. Les binaires ciblés par -march=native sont réservés au processeur
du banc. Aucune distribution des bibliothèques ou des exécutables générés.

## Lecture des résultats

- Les huit entrées contiennent chacune trois fréquences et des phases connues.
  Les quatre tranches alimentent Master. L’envoi Cue de la première tranche
  est ouvert pour tester les deux côtés du casque. L’EQ DJ est neutre.
  Le VCF est contourné puis actif à 1 kHz sur les quatre tranches.
- SC_NRT compare des SynthDefs séparés par des bus à un seul SynthDef audio.
  Les six sondes restent des synthés indépendants. Les calculs du fichier
  lane-spectrum.scd sont conservés avec des sorties de contrôle au lieu
  d’envois OSC. Le chronométrage inclut le démarrage du processus scsynth,
  le chargement du graphe et les entrées/sorties de fichiers.
- WINDOWS compare dans le code C++ le passage par quatre tampons d’envoi
  intermédiaires et la sommation directe. Il ne reproduit pas l’ordonnanceur
  de SuperCollider. Les contrôles Faust restent les mêmes dans les deux cas.
  Le temps CPU du thread concerne la boucle de rendu avec les six sondes,
  hors initialisation et fichiers. Les options standard, fma et local changent
  la cible du compilateur en conservant la même précision et -ffp-contract=off.
- Trois passages par routage sur 8.192 s de son, dans les deux ordres.
  Le contrôle des quatre sorties porte sur la seconde moitié du rendu.
  Le banc vérifie aussi la stabilité des données des six sondes entre
  routages C++ à compilation identique. MAX_DELTA compare les quatre
  sorties entre C++ et SC. L’entrée WAV de SC est quantifiée en PCM 32 bits.
  Un faible écart ne démontre pas une identité numérique.

Comparer les deux routages **au sein de chaque moteur**. Les durées absolues
entre moteurs couvrent des travaux différents. Un gain inférieur à la dispersion
des répétitions ne démontre pas une amélioration. Aucun résultat de ce banc
ne valide les transitions de réglages, la tenue temps réel ou un pilote ASIO.
