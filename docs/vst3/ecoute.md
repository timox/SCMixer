# Écouter un circuit VST3 en développement

Ouvrez un circuit VST3 depuis l’accueil, puis utilisez **Écoute de test** sous la carte des circuits. Pour simuler le signal principal, choisissez un fichier WAV, AIFF ou FLAC ou l’entrée audio par défaut. En mono, le canal 1 alimente les deux côtés. En stéréo, les canaux 1 et 2 restent distincts. Avec un micro, utilisez un casque pour éviter le larsen. L’entrée et la sortie doivent accepter la même fréquence et fonctionner en duplex avec PortAudio. Pour tester une commande externe, ajoutez au préalable un compresseur à sidechain externe ou une enveloppe auxiliaire et sélectionnez un second fichier. Un circuit sans bus auxiliaire refuse ce second fichier.

**Écouter en direct** ou **Lecture** compile localement le circuit courant, charge les éventuels fichiers et démarre les sources ensemble. La sortie stéréo par défaut utilise sa fréquence annoncée par PortAudio. Les fichiers bouclent indépendamment. Décochez **Envoyer le sidechain** pour déconnecter le bus sans interrompre le lecteur. La clé reste synchronisée quand vous la reconnectez. **Arrêter** ou quitter la carte termine l’écoute. Une modification du circuit interrompt l’essai. Relancez une écoute pour compiler la nouvelle version. Un arrêt en cours de compilation empêche la lecture à la fin de la compilation.

Quitter la carte efface la sélection des fichiers et de l’entrée de test. Les lecteurs, les chemins et le choix d’entrée restent hors de la session et du plugin. Le plugin exporté continue à recevoir ses deux bus de son hôte.

## Réglages de l’écoute VST3

Ouvrez **⚙ Réglages → Écoute VST3…** depuis la barre principale ou **Réglages…** dans **Écoute de test**. Avant la lecture, SCMixer indique les outils obligatoires manquants. Cliquez sur **Choisir…** pour corriger un chemin, puis sur **Enregistrer**. Les corrections restent sur ce poste et s’appliquent à la prochaine écoute. **Rétablir la détection** efface les corrections et reprend les chemins trouvés lors de la configuration de l’éditeur.

Sélectionnez le programme pour Python, Faust, le compilateur et SuperCollider (`sclang`). Pour les en-têtes, choisissez les dossiers contenant respectivement `faust/dsp/dsp.h`, `portaudio.h` et `sndfile.h`. Pour les bibliothèques Faust, choisissez le dossier contenant `stdfaust.lib`. Pour PortAudio et libsndfile, sélectionnez les fichiers de bibliothèque à lier. Le dépôt SCMixer doit contenir `experiments/qt-faust/portable/audition.py`. FaustCollision est le dossier contenant `translator/faust/sc.lib`.

La vérification porte sur les chemins. La compilation et l’ouverture du périphérique restent les tests de compatibilité réels. SuperCollider et FaustCollision dépendent du circuit. Certains traitements Faust natifs utilisent aussi les bibliothèques de FaustCollision.

## Poste de compilation

Cette fonction demande une installation de développement locale. L’installeur standard ne fournit pas la chaîne de compilation. Préparez le dépôt SCMixer de même révision que l’éditeur avec Node 22 et les dépendances npm du moteur, Python, Faust 2.95.5 avec ses en-têtes et bibliothèques, g++ avec C++20 et les threads POSIX, libsndfile et PortAudio. Les variantes traduites demandent en plus SuperCollider et FaustCollision comme pour la fabrication VST3. Les bibliothèques dynamiques doivent être accessibles au lancement.

La configuration CMake de `desktop` génère automatiquement `vst-audition.json` à côté de l’exécutable de développement. Aucun fichier à rédiger. CMake recherche les programmes dans le `PATH` et les dépendances dans ses préfixes de recherche (`CMAKE_PREFIX_PATH`). Il cherche aussi FaustCollision dans `fc` à la racine du dépôt et dans `../faustcollision`. Après installation de nouveaux outils, relancez la configuration CMake pour actualiser la détection. Les chemins corrigés dans SCMixer restent prioritaires. Une installation sans fichier généré permet de renseigner les chemins dans les réglages.

## Surcharge facultative pour le développement

Pour imposer une chaîne précise, définissez `SCMIXER_VST_AUDITION` avant de lancer SCMixer, par exemple `export SCMIXER_VST_AUDITION="$HOME/outils.json"` sous Linux. Sa valeur est le chemin absolu d’un fichier local de confiance. Ce fichier désigne des programmes qui seront exécutés. La surcharge remplace tous les réglages locaux et rend la fenêtre accessible en lecture seule. Si elle est invalide, l’écoute indique l’erreur. Retirez la variable et relancez SCMixer pour retrouver vos réglages.

Exemple Linux pour cette surcharge uniquement.

```json
{
  "python": "/usr/bin/python3",
  "scmixer": "/home/musique/SCMixer",
  "faust": "/opt/faust/bin/faust",
  "include": "/opt/faust/include",
  "lib": "/opt/faust/share/faust",
  "sclang": "/usr/bin/sclang",
  "fc": "/home/musique/faustcollision",
  "cxx": "g++",
  "includes": ["/usr/include"],
  "libraries": ["-lportaudio", "-lsndfile"]
}
```

Sous Windows, renseignez les chemins absolus des outils, les répertoires d’en-têtes et les bibliothèques d’import MinGW compatibles. Le programme utilise alors le point d’entrée Unicode. Cette cible reste à qualifier.

## Vérification

Depuis la racine, `python experiments/qt-faust/portable/test_audition.py /chemin/du/build/vst-audition.json` compile le lecteur et exerce les mêmes sources sans périphérique. Ce test utilise directement le fichier indiqué, sans les corrections de l’interface. Il vérifie l’effet d’une clé présente uniquement à droite, l’absence de sommation audible de la clé et la déconnexion AUX. Le test porte sur le graphe Faust de conception. La validation Steinberg du plugin fabriqué reste distincte.

Architecture sur SCMixer f9d12cb. Le plan vient de `portableModel`. L’hôte de test ajoute dans sa seule compilation les définitions de `filePlayerDefinition(2, 'source')` et de préparation. `loadFileResource` et les lecteurs Faust assurent le décodage, la préparation, la lecture et les boucles. `graph::Executor::process` reçoit le même ordre de pointeurs que le processeur du Builder 6eefce9. Le callback reprend les buffers non entrelacés de [Faust 2.95.5, portaudio-dsp.h](https://github.com/grame-cncm/faust/blob/ba7873735a7168ae2a7492f3a75312c6cbccd917/architecture/faust/audio/portaudio-dsp.h) avec [PortAudio](https://github.com/PortAudio/portaudio/blob/147dd722548358763a8b649b3e4b41dfffbcfbb6/include/portaudio.h) déjà utilisé par SCMixer. Il ouvre deux sorties et, en écoute directe, les entrées choisies. Aucun mécanisme de repli.
