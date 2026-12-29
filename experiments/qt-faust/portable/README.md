# {{modelName}}

Décompresser toute l’archive puis ouvrir le fichier {{executable}}. Dans **Configuration**, choisir le pilote ASIO x64. La console interroge le pilote, y compris TimoxVasio, et affiche sa fréquence et son tampon préféré. Sélectionner de nouveau le pilote pour relire ses capacités.

Le moteur requiert 48 kHz. Si une autre fréquence est en cours et que le pilote accepte 48 kHz, choisir explicitement **Passer à 48 000 Hz au démarrage**. Cela change l’horloge du pilote et peut affecter les autres applications audio. La console utilise alors le tampon préféré à la nouvelle fréquence. À 48 kHz, le tampon est fixe, sélectionnable par puissances de deux ou réglable selon le pas du pilote. Vérifier les entrées et sorties puis cliquer sur **Démarrer l’audio**. Avec TimoxVasio, relier chaque source du logiciel DJ à ses entrées dans la carte audio. Tester à faible volume. Le pilote direct reçoit ses propres entrées physiques.

Banc expérimental GPL-3.0-or-later. Voir GPL-3.txt et les sources jointes. Aucun VST ni installation de SuperCollider nécessaire.

## Choisir la variante du moteur

Le bandeau indique le moteur chargé. Sur un processeur compatible, le lancement normal utilise FMA. Pour essayer les entrées et les fondus vectorisés, lancer `{{executable}} --avx2`. Cette option exige AVX2 et FMA. `--fma` impose explicitement FMA et AVX. Si le processeur ne les accepte pas, la console signale l’erreur et s’arrête (code 36). L’option `--generic` impose la version x64 ; les deux options ne peuvent pas être combinées. Comparer les variantes sur le même ordinateur avant une utilisation en direct.

## Mesurer le modèle compilé

L’archive contient `compile-options.json` : les appels Faust et C++ effectivement exécutés, versions de la chaîne, empreintes des DSP et du code C++ généré, moteur utilisé, cible et empreinte de model.json. Le manifeste build.json en porte l’empreinte : ne pas recopier les options. `qualification: null` signifie que le fichier est un constat de fabrication et non un profil d’optimisation qualifié.

Pour un modèle exécuté exclusivement avec Faust, ouvrir une console dans l'archive et lancer, par exemple :

```powershell
.\{{executable}} --test --benchmark-audio --generic
```

Choisir explicitement `--generic`, `--fma` ou `--avx2`, jamais plusieurs. Tout profil incompatible ou modèle joué par SuperCollider est refusé. Lancer chaque mesure dans un dossier de travail distinct ou conserver son JSON avant la mesure suivante (nom `benchmark-audio.json`). L'option GitHub Actions `benchmark_audio` du workflow ponctuel ou bibliothèque exécute les trois profils compilés et conserve les trois rapports dans l'artefact sans second lancement de la console pour vérifier l'audio.

Le banc existant de vérification audio mesure alors le moteur de l'archive (DSP, calcul des sondes, émission de leurs notifications), à 48 kHz, blocs de 64 échantillons, 750 blocs de chauffe et 4500 mesures par scénario. Scénarios : valeurs enregistrées, chemins ouverts, fader au minimum et fader en mouvement si la maquette fournit un chemin et un fader directs. Les 4500 durées brutes de chaque scénario sont conservées en nanosecondes dans blockTimesNs, dans leur ordre d'acquisition, puis moyenne, P50, P99, P99,9, maximum et dépassements du budget théorique du bloc ; fréquence, CPU/OS et empreintes du modèle, des options et de la DLL. L'interface consomme synthétiquement les sondes entre blocs, hors temps mesuré. Aucune mesure de pilote, de callback matériel, de latence MIDI, de continuité numérique ou de xrun ; un résultat ne qualifie pas encore un profil de production. Les bancs de transitions et de référence restent distincts.

## Piloter en MIDI ou en OSC

MIDI et OSC pilotent les paramètres du modèle sans changer le moteur audio. Pour les modèles Faust, les ports physiques MIDI utilisent RtMidi fourni avec Faust et le choix FMA, AVX2 ou x64 s’applique au DSP. Les modèles contenant une source fichier utilisent encore le lecteur historique SuperCollider, embarqué dans le dossier `supercollider` à garder à côté de l’exécutable ; le choix CPU Faust ne concerne pas leur son.

Avec l’option **Se présenter comme un périphérique MIDI**, le dossier `midi` contient `midi-device.exe` et l’interface de Windows MIDI Services (Microsoft, licence MIT). Le programme vérifie le service, publie le périphérique et relaie les messages. S’il échoue, l’onglet **MIDI / OSC** dit pourquoi et le son joue.

Démarrer l’audio, ouvrir **MIDI / OSC**, puis cocher les entrées et les sorties MIDI. Choisir une ligne de la carte et cliquer sur **Apprendre**, ou saisir le message et l’adresse OSC. **Exporter** et **Importer** échangent la carte en JSON. Ces choix sont gardés dans `%LOCALAPPDATA%\SCMixer\Mix\controleurs-….json`, un fichier par modèle. Le Journal signale les erreurs de contrôleurs ; pour les modèles au lecteur historique, il reçoit aussi les messages de SuperCollider.

Dans cette version, le portable joue en ASIO à 48 kHz. Il utilise les ports MIDI de l’ordinateur sans en créer. Après un branchement, arrêter puis relancer l’audio.

## Premier essai

- Garder le niveau d’écoute bas. Éviter de renvoyer les sorties dans les entrées de la console. Laisser la sommation à 0 dB et surveiller les crêtes, aucun limiteur n’est ajouté.
- Envoyer une seule source à la fois sur les entrées indiquées. Vérifier la sonde de la tranche (après le Mix) et la sortie Master. Le centre de la balance applique le facteur 1/√2 du Mix de SCMixer.
- Cliquer sur Cue dans cette tranche pour l’envoyer aussi à la sortie Cue. Le départ suit le fader et Muet. Vérifier les deux sondes après traitement. Clip compte les intervalles de mesure reçus qui atteignent 0 dBFS.
- Essayer chaque traitement, puis le contourner avec son interrupteur Actif / Contourné. Les réglages affichés sont ceux du modèle ; l’onglet **Notice et infos** liste ceux qui sont figés. Le fader descend jusqu’au silence. Les faders horizontaux répondent aussi aux flèches du clavier. L’onglet **Configuration** réunit le pilote, le tampon et les ports. La console s’ouvre dessus.
- Cliquer sur Arrêter avant de fermer. Les réglages de jeu sont temporaires. Relancer rétablit le modèle. Aucun changement dans SCMixer.

## Périmètre

Le manifeste model.json décrit les réglages et le routage compilés, sans importer une session arbitraire. Quatre sources de deux canaux, sans VST. Pilotes ASIO x64, échantillons little endian entiers 16/24/32 bits ou flottants 32 bits. Le pilote doit déjà annoncer suffisamment de canaux. Le moteur générique peut être trop lent pour tenir le temps réel. Le titre de la console indique la variante choisie selon le processeur.

Le lancement de cet exécutable avec --test lance un essai synthétique sans matériel et écrit console.png dans le dossier courant. Le code de sortie 0 indique la réussite. Pour reproduire la compilation depuis le dépôt, voir .github/workflows/portable.yml. Sources du programme dans sources/portable, DSP générés joints, SC-DSP et FaustCollision sous GPL, Qt 6.8.3 lié dynamiquement (https://download.qt.io/archive/qt/6.8/6.8.3/). L’archive est un prototype non signé.

## Diagnostic de démarrage

Dans **Configuration**, le journal suit les nouvelles lignes de la session. Remonter pour lire un passage et revenir en bas pour reprendre le suivi. Le bouton **Journal** ouvre `%LOCALAPPDATA%\SCMixer\Mix\console.log`. Les lignes datées indiquent le PID, le pilote, les étapes ASIO, les canaux, le format, la réception du premier bloc et les erreurs. Aucun échantillon audio n’est enregistré.

Sélectionner TimoxVasio pour lire son pilote physique, son état, sa fréquence et son tampon via `http://127.0.0.1:52525/api/v1/state`. Après ouverture ASIO, la console publie ses entrées, ses départs et ses sorties sur la connexion WebSocket locale. Le bloc porte le titre **{{modelName}}**. La publication est un envoi unique sans identifiant de requête ni acquittement. Aucun GET automatique ne suit cet envoi. Un événement de refus du registre est affiché directement. Pour vérifier le PID, la date de création, la révision et les canaux ouverts, cliquer sur Vérifier TimoxVasio (un seul GET). Après un refus ou une déconnexion, corriger la cause et cliquer sur Republier pour envoyer une nouvelle révision. La lecture d’état et la publication ne changent ni le format matériel ni les câbles.

Avec un autre pilote ASIO, la console ne contacte pas cette API. Le bouton Arrêter libère le pilote et ferme la connexion de publication.

## Pilote et ports

Avant de démarrer l’audio, sélectionner les entrées et les sorties. Les valeurs du modèle sont des propositions. Pour une seule paire physique, affecter 1–2 à Master ou à Cue et choisir « Non utilisée » sur l’autre bus. Une entrée non utilisée reçoit du silence. Les sondes restent internes au modèle. Pour modifier ces choix en cours de jeu, arrêter le flux. Le réglage « Taille du pilote » utilise la préférence annoncée. Saisir 0 pour y revenir.

Le nombre de canaux logiques est fixé dans SCMixer avant le passage dans l’atelier design et ne change pas dans la console. L’ouverture ASIO sélectionne les canaux physiques affectés, dans les limites déjà annoncées par le pilote. TimoxVasio annonce par défaut 8 entrées et 8 sorties (configuration modifiable dans TimoxVasio, et profil par exécutable). Si le dernier canal demandé dépasse la capacité annoncée, l’ouverture est refusée : la console ne redimensionne pas le pilote. Après une ouverture réussie, la publication TimoxVasio décrit les ports, sans les reconfigurer.

Avec quatre platines Mixxx et un casque WASAPI stéréo, sélectionner TimoxVasio dans la console, puis relier les 8 sorties Mixxx aux 8 entrées de la console et le Master au casque dans TimoxVasio. WASAPI passe ici par TimoxVasio. ASIO4ALL ouvre directement ses canaux et ne fournit pas à lui seul un câble virtuel entre deux applications.
