# Banc autonome Qt Core et FaustCollision

Ce programme expérimental hors ligne teste la conversion de deux effets de la
console Mixxx avec quatre tranches stéréo. Il ne fait partie ni de l’installation
ni du moteur SCMixer. Aucun VST. Aucune ouverture du pilote audio.

Le générateur lit uniquement les deux définitions connues du dictionnaire du dépôt.
Les expressions correspondent à celles du modèle testé après substitution de
`dry` par `input`. Pour chaque effet, un SynthDef stéréo reçoit deux entrées
SoundIn et écrit un seul Out. FaustCollision traduit le binaire en Faust. Faust
produit une classe C++ par effet. Qt Core exécute quatre instances indépendantes
avec une sommation Master et un envoi Cue sur la première tranche pour la mesure.
Le facteur 1/√2 reproduit Balance2 au centre. Les gains sont unitaires.
Les EQ neutres des sorties sont omis. Pas de sondes, de transitions, d’interface
graphique ni de chargement automatique de presets dans ce banc.

## Reproduire sur Linux

Utiliser un dossier de travail vide et la variable EX contenant le chemin absolu
de ce dossier de sources. Installer Qt 6 Core, Python 3, SuperCollider, Faust avec
ses en-têtes et un compilateur C++17. FC désigne le dépôt local de
[FaustCollision](https://github.com/vanderaalle/faustcollision/tree/df1fc95e8ffc453b85e6a56276a56f494c8bd22e).
Sa bibliothèque sc.lib est sous GPL-3.0-or-later. Ne pas redistribuer un binaire
sans examiner les obligations des dépendances et des effets. Aucun code généré
n’est versionné. Utiliser uniquement des sources de confiance, sclang exécute le
script produit depuis le dictionnaire.

```sh
set -eu
python3 "$EX/prepare.py"
sclang "$PWD/build/pair.scd"
PYTHONPATH="$FC" python3 -m translator.build --project . --no-sclang
(
  cd build/faust
  for n in deckEq deckVcf
  do
    faust -lang cpp -single -cn "$n" "$n.dsp" -o "$n.hpp"
  done
)
g++ -std=c++17 -fPIC -O3 -march=native -ffp-contract=off -Ibuild/faust \
    "$EX/main.cpp" $(pkg-config --cflags --libs Qt6Core) -o qtDeck
./qtDeck flat.raw
./qtDeck bass.raw --boost
./qtDeck vcf.raw --filter
python3 "$EX/compare.py" reference.raw flat.raw
```

Le rendu produit quatre plans float32 natifs successifs Master G/D puis Cue G/D.
Pour la référence, injecter les huit signaux périodiques de main.cpp dans SCMixer
à la même phase. 48 kHz, blocs SC de 64, période JACK de 1 024, 196 608 échantillons
de chauffe puis autant enregistrés par canal. Comparer les mêmes réglages.
Le comparateur exige des canaux non silencieux et finis. Il renvoie 1 dès que
les fichiers diffèrent, même d’un bit. Aucun gain ni décalage ajusté.

## Résultats locaux et limites

Qt 6.8.2, SC 3.13, Faust 2.79.3. Écarts absolus maximum sur quatre sorties,
par rapport aux captures de scsynth avec la première écoute Cue ouverte.

| Cas | Écart maximal | Durée de calcul pour 8,192 s |
|---|---:|---:|
| EQ neutres, VCF contournés | 7,45 × 10⁻⁹ | 1,58 s |
| Grave à +6 dB sur la première tranche | 1,64 × 10⁻⁷ | 1,67 s |
| Quatre VCF actifs aux valeurs initiales | 1,49 × 10⁻⁸ | 2,23 s |

Aucun des trois rendus n’est identique bit à bit à scsynth. Durées murales
indicatives hors compilation, initialisation et écriture. La compilation générique
-O3 a pris 10,73 s au neutre contre 1,55 s en compilation locale optimisée sur
le premier essai. Les deux compilations ont donné les mêmes octets sur les trois
stimuli. Ne pas diffuser le binaire -march=native sur un autre processeur.
Mesurer les pires temps par bloc sur la cible avant tout usage temps réel.

Pour généraliser, décrire les ports, les gains, les paramètres et le routage
dans un plan commun aux générateurs Qt et DSP. Refuser explicitement les nœuds
inconnus. Garder les bus, les mesures et la sommation dans l’hôte C++.
Préallouer avant lecture et transmettre les changements de paramètres au début
du bloc sans accès direct de QML à la mémoire du DSP. Comparer aussi les
transitoires et les changements de réglage avant d’envisager un remplacement.
