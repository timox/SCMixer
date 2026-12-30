# Écouter un circuit VST3 en développement

Ouvrez un circuit VST3 depuis l’accueil, puis utilisez **Écoute de test** sous la carte des circuits. Pour simuler le signal principal, choisissez un fichier WAV, AIFF ou FLAC ou l’entrée audio par défaut. En mono, le canal 1 alimente les deux côtés. En stéréo, les canaux 1 et 2 restent distincts. Avec un micro, utilisez un casque pour éviter le larsen. L’entrée et la sortie doivent accepter la même fréquence et fonctionner en duplex avec PortAudio. Pour tester une commande externe, ajoutez au préalable un compresseur à sidechain externe ou une enveloppe auxiliaire et sélectionnez un second fichier. Un circuit sans bus auxiliaire refuse ce second fichier.

**Écouter en direct** ou **Lecture** compile localement le circuit courant, charge les éventuels fichiers et démarre les sources ensemble. La sortie stéréo par défaut utilise sa fréquence annoncée par PortAudio. Les fichiers bouclent indépendamment. Décochez **Envoyer le sidechain** pour déconnecter le bus sans interrompre le lecteur. La clé reste synchronisée quand vous la reconnectez. **Arrêter** ou quitter la carte termine l’écoute. Une modification du circuit interrompt l’essai. Relancez une écoute pour compiler la nouvelle version. Un arrêt en cours de compilation empêche la lecture à la fin de la compilation.

Quitter la carte efface la sélection des fichiers et de l’entrée de test. Les lecteurs, les chemins et le choix d’entrée restent hors de la session et du plugin. Le plugin exporté continue à recevoir ses deux bus de son hôte.

## Poste de compilation

Cette fonction demande une installation de développement locale. L’installeur standard ne fournit pas la chaîne de compilation. Préparez le dépôt SCMixer de même révision que l’éditeur avec Node 22 et les dépendances npm du moteur, Python, Faust 2.95.5 avec ses en-têtes et bibliothèques, g++ avec C++20 et les threads POSIX, libsndfile et PortAudio. Les variantes traduites demandent en plus SuperCollider et FaustCollision comme pour la fabrication VST3. Les bibliothèques dynamiques doivent être accessibles au lancement.

Définissez la variable d’environnement `SCMIXER_VST_AUDITION` avant de lancer SCMixer. Elle indique le chemin absolu d’un fichier JSON local de confiance. Exemple Linux à adapter au poste de compilation.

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

Depuis la racine, `python experiments/qt-faust/portable/test_audition.py /chemin/outils.json` compile le lecteur et exerce les mêmes sources sans périphérique. Le test vérifie l’effet d’une clé présente uniquement à droite, l’absence de sommation audible de la clé et la déconnexion AUX. Le test porte sur le graphe Faust de conception. La validation Steinberg du plugin fabriqué reste distincte.

Architecture sur SCMixer f9d12cb. Le plan vient de `portableModel`. L’hôte de test ajoute dans sa seule compilation les définitions de `filePlayerDefinition(2, 'source')` et de préparation. `loadFileResource` et les lecteurs Faust assurent le décodage, la préparation, la lecture et les boucles. `graph::Executor::process` reçoit le même ordre de pointeurs que le processeur du Builder 6eefce9. Le callback reprend les buffers non entrelacés de [Faust 2.95.5, portaudio-dsp.h](https://github.com/grame-cncm/faust/blob/ba7873735a7168ae2a7492f3a75312c6cbccd917/architecture/faust/audio/portaudio-dsp.h) avec [PortAudio](https://github.com/PortAudio/portaudio/blob/147dd722548358763a8b649b3e4b41dfffbcfbb6/include/portaudio.h) déjà utilisé par SCMixer. Il ouvre uniquement deux sorties, sans capture matérielle. Aucun mécanisme de repli.
