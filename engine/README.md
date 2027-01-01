# Moteur de SCMixer

Le moteur regroupe les canaux ASIO en sources. Une application stéréo comme Renoise peut alimenter une source avec deux canaux. SuperCollider traite ces signaux et les mélange vers les sorties, notamment le Master et le Cue. TimoxVasio relie ces canaux virtuels aux applications et au matériel.

Le service SCMixer expose son état par HTTP et WebSocket sur `127.0.0.1`. Le [contrat OpenAPI](openapi.yaml) décrit les commandes et les événements.

## Architecture

```mermaid
flowchart LR
    QT["Interface Qt<br/>(ou tout client de l'API)"] -- "HTTP + WebSocket<br/>127.0.0.1:3100" --> API["Service Node<br/>src/main.js"]
    API -- "commandes sclang<br/>(file sérielle, acquittement /mx/ack)" --> LANG[sclang]
    LANG -- OSC --> SYNTH["scsynth<br/>256 entrées, 4 sorties"]
    SYNTH -- "vumètres, runtime" --> LANG
    LANG -- "relais OSC" --> API
    API -- "horloge audio, hôte" --> TV["API TimoxVasio<br/>127.0.0.1:52525"]
    SYNTH <-- "ASIO : TimoxVasio" --> TV
```

- Les mutations sont validées (corps stricts), sérialisées, exécutées dans sclang, puis la session confirmée est enregistrée et diffusée (`stateChanged`).
- Au démarrage, SCMixer lit l'horloge du pilote TimoxVasio, même si le transport est arrêté. Il lance scsynth, attend son attachement ASIO, puis déclare ses entrées ainsi que les paires Master et Cue. TimoxVasio applique le routage externe.
- scsynth est dimensionné au démarrage à partir des besoins calculés (`src/runtime/server-options.js`).

## Prérequis

- Node.js (le service est un module ESM ; dépendances : `npm ci` dans ce dossier).
- SuperCollider 3.14.1, par défaut dans `C:\Program Files\SuperCollider-3.14.1` (option `--sc-dir` pour un autre dossier).
- Le pilote virtuel et l’hôte TimoxVasio avec une sortie configurée. Voir les [versions compatibles](../README.md#versions-compatibles-avec-scmixer) et le [guide de démarrage](../docs/guide-demarrage.md).

## Démarrage et arrêt

```
engine.cmd start [--sc-dir <dossier>]
engine.cmd status
engine.cmd stop
```

- `start` lance `node src/main.js` en arrière-plan, inscrit son PID et sa ligne de commande dans le registre (`runtime-processes.json`, rôle `service`), puis attend que `GET /api/engine` réponde. S'il est déjà démarré, il ne fait rien.
- Le service ne démarre pas SuperCollider : `POST /api/engine/start` le fait, puis la session enregistrée est restaurée.
- `stop` demande l'arrêt du moteur (`POST /api/engine/stop`) puis arrête le service, uniquement si le PID et la ligne de commande correspondent à l'entrée du registre. Un PID réattribué à un autre programme n'est jamais arrêté : l'entrée est retirée et signalée.
- Le service refuse de démarrer si son port est déjà occupé ; il ne réutilise jamais un service existant.
- Le moteur utilise ses propres ports UDP (scsynth 57130, sclang 57131 par défaut) et refuse leur occupation. D’autres instances SuperCollider peuvent fonctionner simultanément sur d’autres ports, sous réserve des capacités du périphérique audio. SCMixer ne s’attribue ni n’arrête leurs processus.

## Variables d'environnement

| Variable | Rôle | Défaut |
|---|---|---|
| `SCMIXER_ENGINE_PORT` | Port d'écoute de l'API (loopback) | `3100` |
| `SCMIXER_ENGINE_DATA_DIR` | Dossier de données | `%LOCALAPPDATA%\SCMixer` |
| `SCMIXER_TIMOXVASIO_URL` | API TimoxVasio | `http://127.0.0.1:52525` |
| `SCMIXER_TIMOXVASIO_ENGINE_EXE` | Hôte TimoxVasio lancé s'il est absent | `C:\Program Files\TimoxVasio\resources\backend\TimoxVirtualAsioEngine.exe` |
| `SCLANG_PATH` | sclang à utiliser à la place de celui de `--sc-dir` | — |
| `SCMIXER_GITHUB_TOKEN`, `SCMIXER_GITHUB_REPO`, `SCMIXER_GITHUB_REF` | Compilation des portables ; l'emportent sur `github.json` du dossier de données (jeton en clair, `PUT /api/github`) | —, `timox/SCMixer-Builder`, `main` |
| `SCMIXER_RECORDINGS_DIR` | Dossier des enregistrements WAV | `Documents\SCMixer\Enregistrements` (dossier Documents connu de Windows) |

## Données

Dans le dossier de données :

| Fichier | Contenu |
|---|---|
| `session.json` | Session courante au format 5. Les couloirs contiennent les réglages des traitements. Le moteur enregistre chaque mutation confirmée et restaure la session au démarrage. |
| `presets\preset-<n>.json`, `presets\sequence.json` | Instantanés au format 3 et compteur des identifiants. |
| `runtime-processes.json` | Registre des processus lancés : service, sclang, lanceur de scsynth, scsynth, hôte TimoxVasio s'il a été lancé par le moteur |
| `service.log` | Sortie du service lancé par `engine.cmd` |
| `logs\sclang.log` | Sortie de sclang, un bloc horodaté par démarrage |

**Avant une mise à niveau**, sauvegardez le dossier de données. Le moteur supprime à la lecture les sessions de format inférieur à 5 et les presets de format inférieur à 3, sans migration.

Ces fichiers ne sont lus que par le service. Aucun client ne doit les lire.

## Enregistrement

`POST /api/recording/start` (corps `{ "sampleFormat": "int16" | "int24" | "float" }`), puis `pause`, `resume` et `stop`, enregistrent la sortie Master dans un fichier WAV stéréo à la fréquence du serveur audio. L'état est publié par `GET /api/recording` et l'événement `recordingChanged`.

- **Point de captation** : le bus matériel 0/1, en fin de chaîne. C'est exactement ce qui part vers la carte sur Master, y compris le banc EQ s'il est actif.
- **Fichiers** : `AAAA-MM-JJ_HH-MM-SS_master.wav` dans le dossier des enregistrements. Un fichier existant n'est jamais écrasé.
- **Arrêt automatique** :
  - juste avant 4 Go de données (`sizeLimit`) ;
  - quand l'espace libre passe sous 64 Mio (`error`) ;
  - avant l'arrêt du moteur (`engineStopped`, fichier fermé avant celui de scsynth) ;
  - au plantage de scsynth (`error`). Dans ce cas, l'en-tête du fichier peut rester incomplet.

```mermaid
stateDiagram-v2
    [*] --> stopped
    stopped --> recording : start
    recording --> paused : pause
    paused --> recording : resume
    recording --> stopped : stop, sizeLimit, engineStopped, error
    paused --> stopped : stop, engineStopped, error
```

## Analyseur de spectre Master

Le panneau Spectre affiche en direct 31 bandes de tiers d’octave pour M/S ou G/D. Il démarre uniquement à la demande (`POST /api/analyzer/start`) et s’arrête en repliant le panneau ou avec `POST /api/analyzer/stop`. Les niveaux dBFS arrivent à 15 Hz via l’événement WebSocket `masterSpectrum`; la sortie Cue n’est pas analysée.

## EQ 3 bandes

Les EQ de source, Master et Cue offrent Mute et Solo sur les bandes grave, médium et aigu. Ils utilisent une séparation parallèle LR4, avec croisements par défaut à 250 Hz et 4 kHz, dès qu’un Mute ou Solo est actif ; les solos multiples s’additionnent et un Mute reste prioritaire. Sans isolation, l’EQ garde son traitement série existant. Les anciens réglages de session reçoivent ces valeurs par défaut à la lecture.

## Contrat

`openapi.yaml` décrit toutes les routes et les événements WebSocket (`/api/ws`). Points d'entrée principaux :

- `GET /api/state` : état complet ; `GET /api/parameters` : catalogue des paramètres (plages, défauts, unités, conditions d'usage) ;
- `/api/engine` : cycle de vie, runtime, arbre des nœuds ;
- `/api/sources` et `/api/sources/{id}/processing/...` ; `/api/outputs/{master|cue}/...` ;
- `/api/presets` ; `/api/processing-variants` ; `/api/benches/...`.

### API du modèle objet de circuit

[Contrat métier et exercice intégralement réalisable dans Swagger](../docs/circuit-object-api.md).
Le service publie Swagger sur `/swagger` et le contrat JSON sur `/api/openapi.json`.

### Variantes de traitement

Les variantes sont disponibles pour les passe-haut et passe-bas des sources, ainsi que le compresseur et le limiteur Master/Cue. Chaque copie reprend la formule et les réglages de son modèle natif ou d'une variante existante. Une copie depuis la cible reprend ses réglages confirmés. Le moteur valide l'expression DSP à partir des arguments de la formule native et construit sa propre SynthDef pour la largeur de la source ou la sortie stéréo. Les modèles natifs sont protégés.

Les [variables déclarées dans une variante](../docs/traitements.md#variables-de-synthdef) se règlent par instance. Le moteur associe chaque nom à un argument `NamedControl.kr` et vérifie les bornes déclarées.

La bibliothèque est enregistrée dans `processing-variants.json`. Chaque application sauvegarde un instantané autonome dans la session et inclut le nœud dans le graphe. Le contournement et les réglages de traitement de la copie sont reproduits. Une modification de la bibliothèque prend effet sur une cible à sa prochaine application. La suppression d'une copie dans la bibliothèque conserve les instantanés déjà appliqués et ceux des presets. Le retour à un modèle natif et la remise à zéro effacent l'instantané actif de l'étage.

## Niveaux de preuve

1. Acquittement sclang : chaque mutation n'est confirmée qu'après `/mx/ack` de la commande correspondante.
2. Arbre scsynth : `GET /api/engine/node-tree` relit `/g_queryTree` sur le serveur.
3. Écoute réelle à travers TimoxVasio et la sortie analogique : faite par l'utilisateur, consignée séparément.

## Tests

```
npm test
```

Les tests de l'API utilisent un faux sclang. `tests/sc-integration.test.js` démarre de vrais sclang et scsynth sur des serveurs de test (sortie MME, ports dédiés), jamais sur TimoxVasio.

## Vérifier le moteur sur Windows

Utilisez un dossier de données de test (`SCMIXER_ENGINE_DATA_DIR`) et une session dédiée. Le [script de vérification](tools/verify-runtime.mjs) crée des sources, modifie des réglages, redémarre le moteur et teste le rappel d’un preset.

```bat
engine.cmd start
node tools/verify-runtime.mjs
engine.cmd stop
```

## Publication des tranches dans TimoxVasio

Les noms, canaux, niveaux et mutes des paires d'entrée sont publiés avec les routes Master/Cue. Les changements de nom et de niveau suivent les mutations confirmées, sans nouvelle attente des buffers audio. Le mixer conserve les entrées multiples et les affectations du moteur existant. Voir [le fonctionnement de l'intégration](../docs/timoxvasio-console-publication.md).

### Diagnostic d’un couloir

Sur la carte, ouvrir le menu du lien après un traitement et choisir **Mesurer le spectre ici**. Cliquer sur la sonde pour lire les mesures détaillées. Placer une seconde sonde après le traitement suivant pour comparer. Une sonde lit le bus sans le modifier. Après le mix d’une source, le bus privé reste en amont des gains d’envoi. Pour contrôler le signal reçu, mesurer également dans le couloir de destination.

- Le spectre analyse la moyenne des canaux. Si elle est silencieuse avec un niveau RMS élevé, contrôler la corrélation stéréo. Une valeur proche de −1 signale une opposition de phase.
- Le niveau RMS, la corrélation centrée et la composante continue sont calculés sur 400 ms. Le pourcentage indique la plus grande moyenne absolue par canal, rapportée à la pleine échelle. Le facteur de crête compare le pic des six dernières trames au RMS.
- En mono et stéréo, la sonie utilise la pondération K par canal. Les fenêtres de 400 ms et de 3 s sont arrondies au bloc audio. Les mesures intégrées utilisent des classes de 0,1 LU, un seuil absolu de −70 LUFS et des seuils relatifs de −10 LU pour la sonie intégrée et −20 LU pour la plage de sonie. La crête vraie est une estimation par interpolation ×4. Ces mesures servent au diagnostic.
- Un tiret indique une valeur absente, indéfinie ou en cours de calcul. Le signalement des échantillons invalides ou dénormalisés reste visible pendant la mesure. Retirer la sonde puis la reposer pour recommencer. Une interruption de la mesure met fin à l’historique.
- Si le vumètre reste élevé sans musique, vérifier les réglages **Décalage**. Le **Filtre anti-DC · 5 Hz** de l’entrée élimine une composante continue avant le vumètre. Il est désactivé par défaut et conserve les réglages de la session.

### Traitements DJ

Le catalogue embarqué [SC-DSP 1.2](https://github.com/timox/SC-DSP/pull/3) ajoute DJ EQ 4, DJ VCF avec oscillateur basse fréquence, DJ Crossfader et DJ Monitor. Les deux derniers règlent le gain d’une branche. Ils ne créent ni départ casque, ni liaison entre deux curseurs. Les limites figurent sur chaque fiche et dans le [protocole de mesure](https://github.com/timox/SC-DSP/blob/f391f7b543b6db098a3f8578ec3b7834394a93e7/DJ.md). Les mesures portent sur le calcul numérique, sans comparaison à une console physique.

## Mixage externe sur quatre platines

Le modèle **Mix · 4 platines** prépare quatre entrées stéréo dans SCMixer. Il conserve les paires de sortie choisies et crée des traitements Master et Cue avec leurs réglages initiaux. Pour garder votre mix précédent avec ses réglages et ses sorties physiques, donnez-lui un nom dans **Session** et choisissez **Enregistrer comme modèle** avant de continuer.

1. Dans Mixxx, ouvrez **Préférences → Matériel sonore**. Affectez une sortie à chaque platine en mixage externe. Vérifiez que le pilote choisi expose huit canaux. Évitez de doubler le trajet en envoyant aussi le Master de Mixxx aux enceintes.
2. Dans TimoxVasio, reliez chaque paire de Mixxx aux entrées correspondantes de SCMixer. Le modèle ne crée pas les connexions de Mixxx dans le pilote.

| Sortie Mixxx | Entrées SCMixer | Couloir |
| --- | --- | --- |
| Platine 1 | 1–2 | Platine 1 |
| Platine 2 | 3–4 | Platine 2 |
| Platine 3 | 5–6 | Platine 3 |
| Platine 4 | 7–8 | Platine 4 |

3. Choisissez les sorties physiques Master et Cue dans SCMixer. Dans **Session**, cliquez sur **Créer le modèle de départ Mix**. Le nouveau modèle apparaît dans la liste. La session active continue de jouer.
4. Baissez le niveau d’écoute avant de confirmer **Appliquer**. Les quatre faders démarrent à 0 dB et la somme peut saturer. Le rappel remplace toute la session. Si une paire physique mémorisée manque, vérifiez le routage et choisissez à nouveau la sortie.
5. Lancez une seule platine. Contrôlez ses canaux gauche et droit, puis le Master. Répétez pour les autres platines. Pour vérifier l’indépendance, ajustez le grave de la platine 2, puis activez son VCF dans **Couloirs**. Utilisez **Afficher** pour retrouver les traitements contournés. Les trois autres voies doivent rester inchangées.

### Ce que fait le modèle

Chaque voie suit le trajet Entrée → DJ EQ 4 neutre → DJ VCF contourné → Mix. Le départ Master est ouvert et le Cue coupé. Le Cue suit le volume de la voie. Descendre son fader coupe donc aussi cette écoute. Pour préécouter indépendamment du fader, utilisez une sortie casque séparée de Mixxx si votre configuration le permet.

Les DSP cherchent à se rapprocher de certaines commandes de la Xone:92. Ici, chaque voie possède son filtre. Les deux filtres partagés de la console, la préécoute avant fader et la commande commune X/Y restent à réaliser. Le crossfader est sans affectation. DJ Crossfader et DJ Monitor agissent chacun sur une branche et se trouvent dans la bibliothèque. Aucune comparaison avec une console physique ni validation de bout en bout avec Mixxx et le pilote de votre poste n’a été effectuée.

### Rappel et API

| Action dans Session | Corps JSON envoyé à POST `/api/presets` | Sorties physiques lors du rappel |
| --- | --- | --- |
| Sauvegarder la session | `{"name":"Répétition"}` | Les destinations du poste restent en place |
| Enregistrer comme modèle | `{"name":"Scène","template":"session"}` | Restaure les destinations enregistrées, même déconnectées |
| [Une tranche par paire](../docs/guide-couloirs.md#créer-un-mixeur-à-partir-des-entrées-existantes) | `{"name":"DJ","template":"pairStrips","sourceId":"src-8"}` | Restaure les sorties de la session copiée |
| Créer le modèle de départ Mix | `{"name":"Mix · 4 platines","template":"fourStereo"}` | Restaure celles choisies à la création du modèle |

Ces trois commandes enregistrent un nouvel élément. `GET /api/presets` indique les modèles par `withOutputs: true`. Pour appliquer un modèle avec le moteur démarré, utilisez `POST /api/presets/{id}/apply` avec son identifiant. Cet appel remplace la session directement. La confirmation en deux temps appartient à l’interface.

[Manuel Mixxx](https://manual.mixxx.org/) · [Fiches SC-DSP, sources et protocole de mesure](https://github.com/timox/SC-DSP/blob/f391f7b543b6db098a3f8578ec3b7834394a93e7/DJ.md)

## Traitements DJ • version 1.2

Calculs originaux sous GPL-3.0. Référence fonctionnelle [Allen & Heath Xone:92, AP5345](https://cdn.algam.net/pub/collections/documents_AE/ALLEN/Manuel%20Xone92.pdf), pages 22–28, 37 et 40. Aucun relevé sur console. Les mesures ci-dessous portent sur les formules numériques. Ni le bruit, ni la distorsion, ni la diaphonie, ni les lois des potentiomètres de la console ne sont modélisés.

## EQ

**DJ EQ 4** • 250, 350, 2 000, 2 500 Hz. Gain maximal +6 dB. Les deux cloches utilisent un Q réciproque interpolé de 1,6 à 0,6 entre −30 et +6 dB. Le manuel indique seulement le sens de cette variation. Sur les bandes externes, −30 est un repère de fin de course. Les six dernières unités mélangent le plateau à −24 dB et un filtre Butterworth à 12 dB/octave. Ce choix numérique peut entraîner des interactions de phase. La coupure ne met pas toute la voie en silence. Vérifier la marge avant de cumuler les gains.

## VCF

**DJ VCF** • Deux biquads de même fréquence et Q fournissent le grave et l’aigu. La bande est la différence entre le signal et leur somme. Les trois poids vont de 0 à 1. À 1/1/1 la reconstruction est directe, y compris en phase, contrairement à un véritable passe-tout déphaseur. À 0/0/0 la sortie est silencieuse. Les poids intermédiaires sont une extension du modèle. La résonance numérique 0,5–6 peut produire des crêtes. Elle ne représente pas les positions MILD et WILD, ni les cavaliers de limitation. Aucun écrêtage analogique.

**LFO intégré** • Sinusoïde libre en Hz, profondeur en octaves. La fréquence instantanée est bornée entre 30 Hz et 10 kHz pour ce modèle. AP5345 indique 20 kHz p. 7 et 10 kHz pour le passe-haut p. 26. Ce choix laisse de la marge à 44,1 et 48 kHz mais ne tranche pas la plage réelle. Les coefficients sont actualisés par bloc. Ni Tap, ni liaison de phase entre instances, ni pilotage par crossfader. Le balayage ne reproduit pas une forme d’onde mesurée.

## Cross

**DJ Crossfader** • Un gain par branche, X = (1 − position) puissance p, Y = position puissance p. Régler sideX sur 1 pour X et 0 pour Y. Le même contrôleur doit écrire les deux positions. La valeur de p varie de 0,66438562 à 0,033219281. Seul le creux de 4 dB au centre de la courbe progressive s’appuie sur la page 23. Le profil rapide est approximatif, sans zone morte. Deux sources corrélées peuvent dépasser le niveau nominal. Couper la branche avant de changer son côté.

## Monitor

**DJ Monitor** • Mélange linéaire en deux instances. Sur le bus casque seulement, sommer Cue × (1 − mix) et copie Master × mix avec le même listenMix. Sélectionner cueSide 1 et 0 respectivement. Aucun branchement implicite. L’hôte doit prélever la voie avant fader, gérer la sélection des voies et acheminer le casque. Pas de Split Cue, d’ampli casque ou de compensation automatique.

## Vérification

Sur un catalogue relu, avec sclang et scsynth dans PATH, lancer `python3 tests/dj_render.py`. Le rendu NRT utilise des sinus à −20 dB crête, 48 kHz, WAV 24 bits. Les 14 points de contrôle acceptent 0.15 dB d’écart aux calculs, avec un plancher d’affichage de −120 dB. Ce seuil est une tolérance de test logiciel. La compilation mono, stéréo et trois canaux se vérifie séparément avec `python3 test_catalog.py --sclang sclang`.

Pour calibrer, relever sur un exemplaire identifié les réponses en amplitude et phase à plusieurs positions, les combinaisons de filtres et la résonance avec cavaliers documentés. Mesurer chaque côté du fondu et le niveau casque séparément. Répéter à plusieurs niveaux avant d’attribuer une coloration au matériel.

## Origine des choix et portée des essais

Nous avons cherché à nous rapprocher du fonctionnement de la Xone:92 pour faciliter le passage du mixage externe à une console logicielle. Le [manuel Allen & Heath AP5345](https://cdn.algam.net/pub/collections/documents_AE/ALLEN/Manuel%20Xone92.pdf) décrit les commandes. Les [notes techniques de Quadro Mixer](https://github.com/lukasvanek/quadro-mixer/blob/85e04232fe27b1a0e46f9b9bb1925af3213146b5/docs/09-research-xone-internals.md) donnent une seconde lecture du circuit. La référence AP5296 y est citée indirectement. Nous n’avons pas vérifié ce schéma de maintenance sur l’original.

| Repère du manuel | Ce que le logiciel reprend | Ce qui reste à mesurer sur la console |
| --- | --- | --- |
| p. 22 | Quatre bandes, largeur variable des médiums et coupure en bout de course | Largeur pour chaque position, phase et interaction entre bandes |
| p. 23 | Affectation X/Y et −4 dB au centre de la courbe progressive | Course complète et profil rapide |
| p. 25–26 et 40 | Combinaisons de filtres et modulation | Résonance, saturation, plage du balayage et effet des cavaliers |
| p. 37 | Séparation du mix et de la préécoute | Niveaux du circuit casque et points de prélèvement réellement câblés par chaque hôte |

### Mesures complémentaires du LFO

Le test de reconstruction à trois poids égaux masque le mouvement de la coupure. Pour l’observer, écouter le passe-bas seul. Dans le banc de rendu, injecter un sinus de 1 kHz à −20 dB crête, avec centerHz à 1 000, filterQ à 0,707 et cycleHz à 2. Mesurer le gain RMS par rapport à l’entrée sur 480 échantillons à 48 kHz autour de chaque instant indiqué. Ces mesures ponctuelles complètent les 14 contrôles automatisés.

| sweepOct | 125 ms | 375 ms | 625 ms | 875 ms |
| --- | ---: | ---: | ---: | ---: |
| 0 | −3.01 dB | −3.01 dB | −3.01 dB | −3.01 dB |
| 1 | −0.26 dB | −12.31 dB | −0.26 dB | −12.31 dB |
| 3 | 0.00 dB | −36.12 dB | 0.00 dB | −36.12 dB |

Les deux cycles montrent la répétition du balayage dans le calcul numérique. La correspondance avec le balayage analogique reste inconnue.

## DJM-600 • essai exploratoire hors catalogue

Cet essai compare une autre approche de l’égalisation pour quatre platines. Le modèle Mix livré utilise DJ EQ 4. Aucune commande DJM-600 n’est disponible dans cette version.

L’[étude de DJ Mantra](https://github.com/markoboskoauroville/djmantra_app/blob/61744091a6652799814989fa6b897ccfc5347e2d/docs/EQ_FILTER_VS_DJM.md) mentionne 100 Hz, 1 kHz et 10 kHz pour la DJM-600. Les auteurs décrivent leurs mesures logicielles et indiquent les limites de leurs sources Pioneer. Le manuel constructeur de ce modèle reste à vérifier. Le [code trois bandes de Mixxx](https://github.com/mixxxdj/mixxx/blob/e3ea9ee3b4a8a623243be03712f42690ba9a2c73/src/effects/backends/builtin/threebandbiquadeqeffect.cpp) cite la Xone:23 et autorise +12 dB. Il illustre une autre conception de filtres numériques.

## Reproduire les mesures

Avec SuperCollider à 48 kHz, envoyer un sinus à −20 dB crête dans cette fonction. Modifier une seule bande à la fois et laisser les autres à zéro. Mesurer le rapport RMS sortie/entrée de 0,50 à 0,95 seconde. Les réglages +6 et −26 dB, le Q de 1 et les pentes des plateaux sont des hypothèses de travail.

```supercollider
{ |input, lo, mid, hi|
    BHiShelf.ar(BPeakEQ.ar(BLowShelf.ar(input, 100, 1, lo), 1000, 1, mid), 10000, 1, hi)
}
```

| Bande isolée | Fréquence | Réglage +6 dB | Réglage −26 dB |
| --- | ---: | ---: | ---: |
| Grave | 30 Hz | +5.95 dB | −25.35 dB |
| Grave | 100 Hz | +3 dB | −13 dB |
| Médium | 1 kHz | +6 dB | −26 dB |
| Aigu | 10 kHz | +3 dB | −13 dB |
| Aigu | 18 kHz | +5.94 dB | −25.20 dB |

À 100 Hz et 10 kHz, ce montage atteint la moitié du gain en décibels. Il faudrait établir si les fréquences citées pour le matériel désignent le milieu des transitions ou des points de mesure. Pour le vérifier, relever la courbe réelle de chaque bande à plusieurs positions sur une DJM-600 identifiée, puis comparer amplitude, phase et interaction des bandes.
