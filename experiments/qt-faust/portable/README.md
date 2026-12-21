# Mixxx · 4 platines

Décompresser toute l’archive puis ouvrir Mixxx.exe. Choisir le pilote ASIO x64 puis Démarrer. Prévoir 48 kHz, tampon de 256, les entrées et sorties affichées sur les tranches (par défaut 1–8 puis Master 1–2, Cue 3–4). Avec TimoxVasio, relier les quatre platines du logiciel DJ aux quatre paires de cette console dans la carte audio. Tester à faible volume. Le pilote direct reçoit ses propres entrées physiques.

Banc expérimental GPL-3.0-or-later. Voir GPL-3.txt et les sources jointes. Aucun VST ni SuperCollider nécessaire.

## Premier essai

- Garder le niveau d’écoute bas. Éviter de renvoyer les sorties dans les entrées de la console. Laisser la sommation à 0 dB et surveiller les crêtes, aucun limiteur n’est ajouté.
- Envoyer une seule platine à la fois sur chacune des paires indiquées. Vérifier la sonde avant gain et la sortie Master. Le centre de la balance applique le facteur 1/√2 du modèle.
- Cliquer sur Cue dans cette tranche pour l’envoyer aussi à la sortie Cue. Le départ suit le fader et Muet. Vérifier les deux sondes après traitement. Clip compte les intervalles de mesure reçus qui atteignent 0 dBFS.
- Essayer le VCF, puis le contourner. Les quatre bandes et la fréquence/résonance sont réglables. Le VCF est ici un passe-bas, sans modulation. Le fader descend jusqu’au silence. Les boutons rotatifs répondent aussi aux flèches du clavier.
- Cliquer sur Arrêter avant de fermer. Les réglages de jeu sont temporaires. Relancer rétablit le modèle. Aucun changement dans SCMixer ni publication des noms de canaux à TimoxVasio.

## Périmètre

Le manifeste model.json décrit les réglages et le routage compilés, sans importer une session arbitraire. Quatre sources de deux canaux, sans VST. Pilotes ASIO x64, échantillons little endian entiers 16/24/32 bits ou flottants 32 bits. Le pilote doit déjà annoncer suffisamment de canaux. Le moteur générique peut être trop lent pour tenir le temps réel. Le titre de la console indique la variante choisie selon le processeur.

La commande Mixxx.exe --test lance un essai synthétique sans matériel et écrit console.png dans le dossier courant. Le code de sortie 0 indique la réussite. Pour reproduire la compilation depuis le dépôt, voir .github/workflows/mixxx-portable.yml. Sources du programme dans sources/portable, DSP générés joints, SC-DSP et FaustCollision sous GPL, Qt 6.8.3 lié dynamiquement (https://download.qt.io/archive/qt/6.8/6.8.3/). L’archive est un prototype non signé.
