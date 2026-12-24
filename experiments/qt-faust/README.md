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
Les EQ neutres des sorties sont omis. Le premier rendu fixe n'a ni sondes,
ni interface graphique ni chargement automatique de presets. Le banc de
transition ajouté plus bas réutilise les mêmes classes générées, séparément.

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

| Cas | Écart maximal | Durée de calcul pour 8.192 s |
|---|---:|---:|
| EQ neutres, VCF contournés | 7,45 × 10⁻⁹ | 1.58 s |
| Grave à +6 dB sur la première tranche | 1,64 × 10⁻⁷ | 1.67 s |
| Quatre VCF actifs aux valeurs initiales | 1,49 × 10⁻⁸ | 2.23 s |

Aucun des trois rendus n’est identique bit à bit à scsynth. Durées murales
indicatives hors compilation, initialisation et écriture. La compilation générique
-O3 a pris 10.73 s au neutre contre 1.55 s en compilation locale optimisée sur
le premier essai. Les deux compilations ont donné les mêmes octets sur les trois
stimuli. Ne pas diffuser le binaire -march=native sur un autre processeur.
Mesurer les pires temps par bloc sur la cible avant tout usage temps réel.

Pour généraliser, décrire les ports, les gains, les paramètres et le routage
dans un plan commun aux générateurs Qt et DSP. Refuser explicitement les nœuds
inconnus. Garder les bus, les mesures et la sommation dans l’hôte C++.
Préallouer avant lecture et transmettre les changements de paramètres au début
du bloc sans accès direct de QML à la mémoire du DSP. Comparer aussi les
transitoires et les changements de réglage avant d’envisager un remplacement.

## Comparer les moteurs avec six sondes

Le banc JACK est séparé du rendu Qt Core décrit plus haut. Il fonctionne sur
Linux dans un graphe PipeWire/JACK de test **sans connexion matérielle ni autre
application**. Le générateur connecte huit signaux aux ports nommés du client
choisi. Ne jamais le lancer sur la session de travail ou un système de diffusion.

- `native` spécialise les quatre tranches DJ pour les valeurs fixes testées.
  Les coefficients RBJ sont calculés avant le premier bloc. Les quatre bandes
  sont traitées, ainsi que les trois bandes série de chaque sortie. Aux gains
  testés, les branches de coupure extrême, les bandes solo et les huit points
  additionnels désactivés ne contribuent pas au signal. Ils ne sont pas exécutés.
- `translated` réutilise les classes C++ générées de la première expérience pour
  les EQ DJ et VCF. Les sorties et les sondes sont les mêmes qu’en natif.
- `scsynth` exécute la session complète de SCMixer. Pour le test, une copie
  du modèle Mixxx a uniquement l’envoi Cue de la première platine ouvert.
  Les quatre paires alimentent Master. Niveaux unitaires, balances centrales.
  Aucune modification du modèle enregistré.

Cette spécialisation ne prend en charge ni automatismes, ni balayage du VCF,
ni édition en direct, ni VST. Elle conserve le chemin audible dans ces
configurations précises. Elle ne reproduit pas tout le moteur généraliste.

### Procédure

Dans le dossier de construction de la section précédente, avec JACK et ses
en-têtes et un processeur compatible avec les options locales de compilation.

```sh
flags="-std=c++17 -O3 -march=native -ffp-contract=off"
g++ $flags "$EX/drive.cpp" -ljack -o drive
g++ $flags "$EX/live.cpp" -ljack -o native
g++ $flags -DTRANSLATED -Ibuild/faust "$EX/live.cpp" -ljack -o translated
```

Démarrer SCMixer isolé, configurer les entrées 1–8 et sorties 1–4 et vérifier
les six points avec `GET /api/lanes/spectrum`. Les quatre points sont à
l’entrée avant gain et les deux autres après traitement sur Master et Cue.
Vérifier leurs niveaux G/D. Passer le PID du serveur scsynth de la copie
de test. Le mode donné à la commande scsynth sert uniquement à étiqueter
l’essai, il faut régler la session en conséquence. Après l’essai scsynth,
arrêter le moteur de test pour ne pas additionner les charges. Utiliser un
nouveau préfixe pour chaque capture.

```sh
python3 "$EX/measure.py" scsynth flat reference --pid "$SC_PID"
# Après arrêt du moteur de test
python3 "$EX/measure.py" native flat special
python3 "$EX/measure.py" translated flat traduction
python3 "$EX/compare.py" reference.raw special.raw
```

Modes possibles : `flat` pour les EQ neutres et les VCF contournés, `vcf`
pour quatre passe-bas à 1 kHz et Q de 0,707, `off` comme flat sans sondes,
`boost` comme flat avec grave à +6 dB sur la première tranche.

Les sondes reprennent engine/sc/lane-spectrum.scd. Deux BPF en série sur le
signal médian par bande, 31 bandes lissées à 8 Hz, crête et crête interpolée
×4 à 16 coefficients par phase, détection de signal invalide, RMS, composante
continue, corrélation, niveaux stéréo et pondération K. Fenêtres de 400 ms et
3 s. Spectres à 15 Hz et puissances à 10 Hz. Le calcul du LUFS intégré et
du LRA dans Node et l’affichage Qt sont hors du périmètre des deux mesures.
Le C++ stocke les trames en mémoire, scsynth inclut ses envois OSC et ses
autres télémétries. Pour contrôler les sondes, enregistrer les événements
laneSpectrum sur le plateau de la capture SC, dans un objet JSON indexé par
point contenant une liste d’événements par clé. Donner les six clés dans
l’ordre du signal à la commande suivante.

```sh
python3 "$EX/probe_diff.py" reference.json special.txt \
  lane-src-9@entry lane-src-10@entry lane-src-11@entry lane-src-12@entry lane-master lane-cue
```

Les trames des deux moteurs ne sont pas synchronisées. Ce contrôle compare
les moyennes en régime établi, avec le plancher API de −120 dBFS. La
comparaison audio stricte porte sur chaque échantillon des quatre sorties.

### Mesures du banc Linux

AMD EPYC 9V74 virtualisé, PipeWire/JACK 48 kHz, périodes de 1 024, blocs
internes de 64. Mesure des temps utilisateur + système du processus audio dans
/proc après 4.13 s, sur 3.85 s, résolution 10 ms (~0,26 point). Trois passages
par mode et moteur, ordres variés, références SC puis C++. La charge de la
machine partagée varie. Les chiffres sont des % d’un cœur, hors Qt, Node et
générateur. Entre parenthèses figurent les trois valeurs brutes.

| Configuration | scsynth 3.13 | C++ traduit | C++ spécialisé |
|---|---:|---:|---:|
| Neutre sans sondes | 9,35 (9,35 / 9,35 / 15,06) | non mesuré | 1,30 (1,30 / 1,30 / 1,30) |
| Neutre avec six sondes | 23,64 (23,63 / 23,64 / 32,98) | 27,20 (25,63 / 35,44 / 27,20) | 5,94 (7,25 / 5,94 / 5,69) |
| Quatre VCF avec six sondes | 28,83 (28,56 / 28,83 / 28,83) | 36,82 (46,88 / 34,49 / 36,82) | 6,47 (6,74 / 5,45 / 6,47) |

La baisse médiane de 74.9 % et 77.5 % inclut la spécialisation du graphe,
des coefficients précalculés et la différence de télémétrie. scsynth est
lui-même écrit en C++. Le test ne permet pas d’attribuer ce gain au langage.
La traduction automatique de ces deux effets coûte davantage que la référence.

Sur les 2 600 blocs chronométrés par passage en C++ spécialisé, les médianes
des p99 sont 0.328 ms et 0.337 ms avec les six sondes. Les maxima atteignent
8.65 ms et 17.19 ms, temps de désordonnancement inclus. Pas de garantie
à 64 échantillons de tampon matériel. Aucun bloc perdu observé sur les sorties
spécialisées. La première capture traduite avec filtres a perdu 2 048
échantillons par canal. Son temps CPU reste indiqué, sa sortie est invalide.

L’écart absolu maximal du C++ spécialisé sur les quatre sorties face à
scsynth est de 7,45 × 10⁻⁹ aux réglages neutres, VCF actifs et lors d’un
contrôle supplémentaire avec grave à +6 dB. Les trois captures par mode
sont reproductibles sur ce signal périodique, sans identité bit à bit entre
moteurs. Les mesures comparées aux premières références neutre et VCF donnent
moins de 0.003 dB d’écart entre moyennes spectrales et 0,001 LU sur les
moyennes de sonie momentanée et courte. Vérifier séparément les transitoires,
modulations et changements de paramètres avant toute intégration.

Les mesures initiales précèdent le contrôle des interruptions JACK. Un signal
de période 1 024 peut masquer une période répétée. Le lanceur actuel refuse la
capture si le générateur ou l’enregistreur relève un xrun ou une rupture du
compteur de trames JACK pendant l’enregistrement. Il ne valide pas les anciens
fichiers rétroactivement. Même en cas de succès, cela ne garantit pas la
continuité à l’intérieur d’un moteur ou sur un autre système.

### Tampon JACK de 256 échantillons

Régler le graphe JACK isolé à 48 kHz avec une période de 256 avant le démarrage.
Le banc lit la taille effective du serveur, accepte 256 ou 1 024 et affiche
la taille observée. Il ne reconfigure aucun pilote. À 256, un rappel audio
dispose de 5.33 ms pour traiter quatre blocs DSP de 64. La fréquence des sondes
reste identique. Le générateur parcourt le motif de 1 024 échantillons sur
quatre rappels consécutifs, en calant la capture sur la même origine de phase.
Une interruption invalide le passage, même si les niveaux semblent corrects.

## Transitions de paramètres face à scsynth

Ce troisième banc est hors ligne et reste entièrement sous `experiments/qt-faust`.
Il ne modifie ni le moteur distribué, ni ses SynthDefs, ni le modèle de session.
Il compare les mêmes classes Faust C++ à un score NRT scsynth construit depuis
les expressions courantes de `engine/src/contract/sc-dsp.json`.
Le gain CPU de 74,9 à 77.5 % mesuré plus haut reste celui du graphe spécialisé
à réglages fixes ; ce banc de transitions ne le prolonge ni ne l'extrapole.

Le fichier `transitions.tsv` est l'unique chronologie partagée. Les événements
sont appliqués au début d'un bloc de 64 échantillons dans les deux moteurs :
gain grave de la première tranche, coupure grave, fréquence et Q des quatre VCF,
puis retour du VCF à ses valeurs initiales. Le VCF reste inséré pendant tout le
rendu ; ce test ne prétend donc pas valider une transition de topologie ou un
fondu de contournement. Les paramètres scsynth et Faust sont des pas de bloc,
sans lissage ajouté par le banc.

Depuis le dossier de construction déjà utilisé par `prepare.py` :

```sh
python3 "$EX/transition_reference.py" "$ROOT" "$PWD" --plan "$EX/transitions.tsv"
sclang "$PWD/transition-reference.scd"
scsynth -i 8 -o 4 -z 64 -Z 64 -w 2048 -m 131072 -D 0 -N \
  "$PWD/transition.osc" "$PWD/transition-input.wav" "$PWD/sc-transition.raw" \
  48000 RAW float
g++ -std=c++17 -O3 -march=native -ffp-contract=off -Ibuild/faust \
  "$EX/transition.cpp" -o transition
./transition transition-input.wav "$EX/transitions.tsv" cpp-transition.raw
python3 "$EX/transition_compare.py" sc-transition.raw cpp-transition.raw \
  "$EX/transitions.tsv"
```

Les deux fichiers de sortie sont des trames float32 little-endian entrelacées,
Master G/D puis Cue G/D, sans correction de gain, de délai ou de phase. Le
comparateur tolère jusqu'à 256 échantillons de terminaison ajoutés par le rendu
NRT et les exclut de la mesure. Il refuse toute autre taille incorrecte, le
silence et toute valeur non finie.
Il vérifie ensuite :

- l'écart maximal, l'erreur RMS et le rapport signal/erreur sur tout le rendu ;
- la différence des dérivées autour de chaque événement et un résidu de clic
  obtenu face à la même phase des huit périodes précédentes ;
- le gain et la phase complexes sur les raies exactes du stimulus, dans chaque
  plateau entre deux événements.

Les seuils par défaut du comparateur sont des gardes expérimentales, pas une
preuve d'inaudibilité : 2e-5 en crête et sur les dérivées, 2e-6 RMS, 0,05 degré
et 0.005 dB. Le champ `ref_click_over_p99` décrit le saut de scsynth par rapport
au 99e centile de sa dérivée avant l'événement. Il est informatif : reproduire
un saut de scsynth ne rend pas ce saut inaudible. Les seuils peuvent être
resserrés en ligne de commande, mais ne doivent pas être ajustés après lecture
d'un résultat pour transformer un échec en réussite.

### Résultats exécutés le 22 décembre 2026

Debian 13, SuperCollider 3.13.0 et Faust 2.79.3 installés dans un préfixe local,
FaustCollision `df1fc95e8ffc453b85e6a56276a56f494c8bd22e`, compilation GCC 14.2
avec `-O3 -march=native -ffp-contract=off`. Deux rendus complets par moteur ont
produit les mêmes octets entre passages.

| Chronologie | Max absolu | RMS erreur | Phase max | Gain max | Verdict |
|---|---:|---:|---:|---:|---|
| `transitions-control.tsv` | 1,68e-7 | 7,41e-8 | 0,00225° | 0.000572 dB | tous les seuils passent |
| `transitions.tsv` | 1,26e-2 | 7,00e-5 | 0,00225° | 0.000572 dB | échec transitoire à la coupure grave |

Le gain grave à +6 dB et les changements de fréquence et de Q du VCF restent
équivalents aux seuils du banc. Le passage de +6 à -30 dB révèle en revanche
une différence pendant le premier bloc : dérivée différentielle maximale
9,28e-4 et écart audio maximal 1,26e-2. Après 1 024 échantillons, l'écart de
ce changement est redescendu sous 3,06e-7 ; les plateaux conservent les écarts
de phase et de gain indiqués ci-dessus. Le profil mesuré est cohérent avec une
différence de mise à jour intra-bloc lors de la transition vers la branche HPF.
Il ne permet pas de déclarer la traduction équivalente pour cette transition.

Pour reproduire le contrôle positif, reprendre toute la procédure avec
`transitions-control.tsv` à la place de `transitions.tsv`. Chaque plan doit
générer son propre score NRT ; ne pas réutiliser `transition.osc` d'un autre
plan.
