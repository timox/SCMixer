# Protocole de qualification des standalones Faust

Proposition du 27 décembre 2026, audit à partir de `ea97cfc30f3ff0a05423b6070419f49579b2882f`.
Le but est de sélectionner des options de compilation **par modèle et cible CPU** à partir de
mesures audio et CPU reproductibles, pas d'optimiser le délai de fabrication ou de changer le moteur.

## Existant et limites

- `build.py` produit les DLL x64 (`-march=x86-64`), FMA (`-mfma`) et AVX2
  (`-mfma -mavx2 -mprefer-vector-width=256`), avec `-O3 -ffp-contract=off`.
  La qualification synthétique du paquet réel (PR #262) ne mesure pas leurs performances.
- `bench_model.py`, `bench.py` et `Headless.cpp` constituent le banc NRT DJ existant :
  8 entrées, 4 sorties, 30 opérations, 48 kHz, blocs de 64, deux cas fixes et en mouvement.
  Les identifiants OSC, la topologie et la chronologie sont imposés. Une autre maquette
  est refusée ; ne pas la transformer pour la faire entrer dans ce banc.
- Le banc compare les exécutables headless baseline/dj/graph/avx2 avec scsynth NRT.
  Il chronomètre les **processus** (initialisation, rendu et E/S fichier comprises).
  Il n'exerce ni le pilote, ni Qt, ni les sondes de la DLL distribuée.
  En mode benchmark, `build.py` n'utilise pas les mêmes réglages de spécialisation
  (`narrow`, `vectorize`) qu'à l'export ordinaire. Ne pas publier ces résultats comme
  gain CPU du standalone distribué.
- Le moteur réellement sélectionné pour les modèles MIDI/OSC ou fichier est actuellement
  SuperCollider. Ces modèles ne sont pas qualifiables comme Faust tant que ARC-01
  n'est pas résolu. Pas de substitution silencieuse.
- Le répertoire `models/` ne contient que son README au SHA audité : pas de catalogue de
  modèles publiés à benchmarker. Utiliser la fixture DJ ou un export utilisateur explicite.

## 1. Exploration des options Faust, hors production

Réutiliser l'outil amont [faustbench](https://github.com/grame-cncm/faust/blob/ba7873735a7168ae2a7492f3a75312c6cbccd917/tools/benchmark/faustbench)
(Faust 2.95.5) plutôt que réécrire un explorateur d'options. Le script teste les variantes
scalaires `-mcd` et vectorielles `-vec -lv -vs`, et
[faustbench.cpp, bench()](https://github.com/grame-cncm/faust/blob/ba7873735a7168ae2a7492f3a75312c6cbccd917/tools/benchmark/faustbench.cpp)
mesure le débit de chaque classe DSP. Le meilleur débit n'est qu'un candidat : l'outil
compare des classes isolées et rapporte le meilleur essai, pas le pire cas d'un graphe SCMixer.
Voir aussi la [documentation Faust](https://faustdoc.grame.fr/manual/optimizing/).

Depuis un environnement Linux avec les outils de benchmark de la **même version Faust**
installés et les sources générées par `portable_defs.py`, exemple de première exploration :

```sh
export FAUST=/chemin/vers/faust
export CXX=g++
export CXXFLAGS='-O3 -ffp-contract=off -march=x86-64'
faustbench -fast -bs 64 -run 7 -I /chemin/vers/faust/libraries d0.dsp
```

Pour explorer avec les contrôles, ajouter explicitement `-control`. Ce mode aléatoire
n'est pas une qualification des transitions du modèle. Enregistrer toute la sortie.
Le script amont emploie, par défaut, des options telles que `-ffast-math` et
`-march=native` : les remplacer par les flags explicites du profil étudié.
Ne pas changer la précision, les règles de contraction ou les seuils de comparaison par défaut.

Le code généré SCMixer fait aussi l'objet de transformations C++ (biquads natifs,
split contrôle/audio, EQ stéréo, `lean.once_per_block`). Les candidats Faust doivent
être évalués sur le procédé exact `compile_faust`, pas sur une version sans ces traitements.
Si une variante ne permet pas leur liaison, refuser cette variante ; aucune seconde compilation
sur une autre voie. Ne pas tenter d'imposer au split EQ un choix de vectorisation non qualifié.

## 2. Rejouer le banc DJ existant

Dans [le workflow SCMixer · Essai ponctuel](../../../.github/workflows/portable.yml),
lancer manuellement la branche à tester, champ `request` = `stages` ou `generic`.
Laisser `model` vide pour prendre `bench-model.json`.
`stages` : 12 s de signal, FMA et AVX2 ; `generic` : 20 s, x64, sans AVX2.
Ces deux demandes diffèrent en durée et profils : ne pas comparer leur temps brut.
Comparer les variantes de chaque demande sur le même runner.

Le ZIP contient `build.json` (commit, modèle), `full.json`, `motion.json` et
`benchmark.json` (périmètre, ordinateur, toolchain, dimensions, graine, empreintes,
commandes headless réellement invoquées, référence des résultats).
Les chemins de fabrication sont informatifs : adapter les chemins au poste de reproduction,
pas les arguments d'optimisation. Le score OSC et le signal sont reconstruits à partir
des sources, de la version NumPy, de la graine et de la durée ; vérifier leurs empreintes.
Un seul signal est généré pour les deux cas. Les six mesures ordonnées/rotatives
existantes sont conservées. Les résultats restent des temps de processus hors ligne ;
ils ne constituent pas une qualification de l'audio temps réel.
La comparaison numérique existante publie les erreurs, elle ne suffit pas à qualifier
les transitions ni à imposer une équivalence scsynth.

## 3. Qualification par modèle, à implémenter après ce lot

Un seul propriétaire du rendu : le graphe exporté existant et la DLL ou le moteur natif
du binaire assemblé. Étendre le dispositif de qualification existant (`Mix.cpp:testAudio`,
`Audio::process`) pour mesurer directement ce moteur, sans construire un nouveau moteur
ni réécrire un runner DSP. Générer les scénarios depuis les contrôles existants
et les canaux du modèle canonique ; aucune topologie DJ imposée aux autres modèles.

Conditions proposées à confirmer :

| Axe | Conditions |
|---|---|
| Réglages | Modèle inchangé, réglages fixes puis chronologie déterministe des paramètres réellement éditables |
| Entrées | Bruit multicanal déterministe, impulsions par canal, signaux sinusoïdaux, silence après excitation |
| Fréquence | 48 kHz (contrat actuel), puis autres fréquences uniquement si supportées |
| Blocs de calcul | 64, inclure les fragments réels si supportés par l'exécutable |
| Tampons pilote | 64, 128, 256, 512 trames, seulement ceux effectivement acceptés |
| Répétitions | Un échauffement exclu et sept essais alternés par comparaison, sur la même machine |
| CPU | x64, FMA et AVX2 explicites ; ne pas annoncer un profil matériel non supporté |
| Sondes | Identiques au modèle et consommées de la même façon pour chaque variante |

Conserver les versions de la toolchain, le modèle, le plan, les stimuli, la chronologie
et la machine. Fixer la charge de fond, l'affinité lorsque possible, le mode d'alimentation,
les paramètres du pilote et le sens des comparaisons. Ne pas supprimer un essai défavorable
ni confondre dispersion et gain. Une erreur terminale est enregistrée, sans relance automatique.

Mesurer séparément :
- Temps de compilation (hors rendu).
- Temps CPU du calcul offline, nombre de trames et coût par trame ; débit et médiane des essais.
- Temps par callback réel (médiane, P99, P99.9 et maximum), échéances manquées,
  xruns et décrochages constatés par enregistrement, sur ASIO puis sur PipeWire natif.
  À 48 kHz, le budget d'un callback de 64/128/256/512 trames est respectivement
  1,333/2,667/5,333/10,667 ms. Distinguer callback pilote et sous-blocs de calcul.
  Préallouer le stockage des mesures ; ne pas journaliser dans le callback.
- Parité des sorties et des canaux inutilisés, gain, phase, réponse impulsionnelle et
  continuité aux événements ; réutiliser les comparateurs du laboratoire
  (`transition_compare.py`, `bench.py`, `compare.py`), avec leurs périmètres respectifs.
  La qualification n'est acquise que lorsque les seuils par invariant applicables sont
  validés ; ne pas élargir les seuils existants pour valider un candidat.

## 4. Décision et conservation

Les mesures sont des preuves, pas des options imposées au modèle musical.
Une variante est éligible uniquement si elle satisfait la compatibilité CPU, les invariants
de signal et les échéances temps réel sur la cible étudiée. Départager les variantes éligibles
sur leur coût audio et la dispersion ; refuser une différence inférieure au bruit de mesure.
Un essai sans équipement compatible reste non qualifié, jamais « OK ».

Pour le lot futur de sélection des options : associer au modèle et à sa révision
un seul fichier de profil de fabrication, avec options Faust par DSP, flags C++ par cible,
empreinte des sources/plan, versions de compilateurs et lien aux résultats de qualification.
Ne pas dupliquer ces paramètres dans la maquette, l'interface et le générateur. Le choix
est explicite, et tout écart de révision exige une nouvelle qualification ; pas de fallback.
Le manifeste de ce lot trace les mesures existantes, il ne sélectionne aucun profil et
n'est pas encore ce fichier d'options de production.


## Campagne expérimentale des options Faust, par modèle

`bench_faust.py` accepte un export `scmixer.mixer.v3` de la bibliothèque SCMixer-Builder
(`--model ... --model-name ...`) ou la fixture interne explicitement demandée avec `--reference`.
Il utilise les mêmes `profile_data.generate`, `lean.narrow`, traduction FaustCollision, plan de
compilation et `Graph::Executor` que le générateur. La traduction et la préparation des sources
et des tables du graphe sont faites une fois par modèle. L'exécution du banc historique DJ reste
soumise à ses propres préconditions de topologie.

Ce lot compare la configuration courante, `-scal -mcd 0`, `-scal -mcd 8`, `-scal -mcd 32`
(candidats de [Faust 2.95.5, faustbench.cpp](https://github.com/grame-cncm/faust/blob/2.95.5/tools/benchmark/faustbench.cpp#L333-L350))
et `-scal -mcd 0 -dlt 32` (stratégie de délai).
Le script officiel faustbench ne peut exécuter directement les sources abaissées contenant
`mxNativeBQ*` / `mxRead` : leur liaison au C++ est effectuée par le générateur SCMixer.
On ne teste pas `-vec` globalement : `native_biquads.bind`, `eq_controls.bind` et
`lean.once_per_block` dépendent des boucles scalaires. La précision, `-sts` selon les sources,
`-O3 -ffp-contract=off` et le profil CPU demandé restent inchangés.

Le banc génère le signal PCM déterministe existant, 48 kHz, blocs 64, chauffe 750, 4500 mesures
par essai ; deux scénarios (état enregistré, changement et retour des faders et d'un contrôle
continu déclaré par opération), trois passages par défaut en alternant l'ordre. Seul
`Graph::Executor::process` est chronométré. On conserve les temps bruts dans l'ordre et
l'empreinte du rendu audio (égalité bit à bit au rendu de référence pour chaque scénario).
Le classement expérimental privilégie les dépassements de budget, puis le P99, puis la moyenne ;
une différence numérique est signalée, jamais compensée. Il ne s'agit pas de sélection de
production : `qualification: null` dans chaque fichier d'options et dans le rapport.
Le coût des sondes, la fidélité à SuperCollider, les blocs variables, la mémoire résidente,
les pilotes, le MIDI/OSC et la lecture de fichiers ne sont pas qualifiés.

Pour un modèle MIDI/OSC encore joué par SC, la mesure porte **seulement** sur son composant
Faust compilé, sans modifier la maquette ni le moteur annoncé. Fileplayer est refusé avec un
rapport de blocage : aucune injection audio de secours. La bibliothèque VST3 sera une liste
positive de DSP qualifiés pour les bus/événements de l'hôte, sans Fileplayer ni périphériques
physiques ; la fabrication standalone reste distincte.

Exemple sur une chaîne explicitement préparée (les chemins du JSON outils correspondent au
compilateur, à ses headers et bibliothèques, et à sclang) :

```sh
python experiments/qt-faust/portable/bench_faust.py \
  --model /chemin/vers/model.json --model-name Modele --output /chemin/neuf/resultats \
  --tools win-bench/tools.json --fc fc --source-commit "$(git rev-parse HEAD)" \
  --target windows-x64-experiment --host-processor "CPU mesuré" --cpu fma --trials 3
```

Le répertoire de résultats contient les entrées de compilation, les manifestes
`<candidat>/compile-options.json`, les exécutables headless, les empreintes des modèles,
et `report.json`. Ne pas consommer automatiquement le meilleur candidat dans le build.
