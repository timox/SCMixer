# Réutilisation du catalogue SC-VST dans l'atelier SCMixer

L'objectif est de conserver la source DSP dans son dépôt propriétaire, de passer
par la chaîne Faust existante et de ne publier dans le catalogue VST3 SCMixer
que les traitements dont le contrat est vérifié. Ce test n'ajoute ni moteur,
ni deuxième catalogue, ni portage des algorithmes SC-VST.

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

## Décision nécessaire avant intégration

Définir un raccordement explicite du transport et des macros SC-VST au
contrat de paramètres/bus hôte SCMixer et vérifier ce raccordement avec
le traducteur existant. Les extensions éventuellement nécessaires
appartiennent à la chaîne commune, pas à une copie des 24 formules.
Pour les six effets FFT, qualifier la disponibilité d'un équivalent
fidèle avant toute admission. Pour la modulation, inventorier les
fonctions Faust déjà disponibles et les paramètres existants, puis
qualifier le comportement sans ajouter de moteur C++ parallèle.

À ce stade, aucune nouvelle entrée Acid ni source de modulation n'est
déclarée admissible dans la bibliothèque SCMixer. L'échec est explicite ;
aucune substitution ni import automatique d'un effet incompatible.
