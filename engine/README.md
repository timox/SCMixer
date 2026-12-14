# Moteur de SCMixer

LE moteur SCMixer  pilote un moteur SuperCollider. On y défini des inputs que l'on configure par source : une application qui éméet sur deux canaux en stéréo est une source potentielle dotée de 2 inputs.
Les outputs sont regroupées d la m^me façon, en fonctions des possibilités dont ont dispose ; et le plus généralement d'une sortie de carte son
LEs termes source/pare/input/output sont confus. Il faut comprendre que l'on parle ici de canaux asio dont l'usage est le fait de processus ou de matériel. Une entrée stéréo constitue 2 caaux ASIO, c'est une des certitudes sur la quelle on peut se reposer.

SCmixer gère donc des canaux ASIO et les "sources" ou les "Sorties" sont une matérialisation des canaux sonores ASIO.
SCmixer repose en effet sur timoxvAsio qui est un pilote ASIO virtuel. son utilisation nécessite donc que l'on détache les canaux qui véhiculent les signaux sonores de leur matérialité.

Instrument midi/application ->virtualisation->canaux ASIO IN/OUT --rematérialistion-> Haut parleurs, tabl d mixage, etc.

SCMixer est conçu pour fonctionner avec TimoxVasio : celui-ci fournit le pilote ASIO virtuel, son API locale et le routage vers les sorties physiques. Le service SCMixer expose son état par HTTP et WebSocket sur `127.0.0.1`, contrat décrit dans `openapi.yaml`.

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
- Le pilote et l'hôte TimoxVasio. L'hôte doit avoir un pilote physique configuré ; sinon le démarrage du moteur est refusé (409 `TIMOXVASIO_NOT_READY`, avec la cause).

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

## Variables d'environnement

| Variable | Rôle | Défaut |
|---|---|---|
| `SCMIXER_ENGINE_PORT` | Port d'écoute de l'API (loopback) | `3100` |
| `SCMIXER_ENGINE_DATA_DIR` | Dossier de données | `%LOCALAPPDATA%\SCMixer` |
| `SCMIXER_TIMOXVASIO_URL` | API TimoxVasio | `http://127.0.0.1:52525` |
| `SCMIXER_TIMOXVASIO_ENGINE_EXE` | Hôte TimoxVasio lancé s'il est absent | `C:\Program Files\TimoxVasio\resources\backend\TimoxVirtualAsioEngine.exe` |
| `SCLANG_PATH` | sclang à utiliser à la place de celui de `--sc-dir` | — |
| `SCMIXER_RECORDINGS_DIR` | Dossier des enregistrements WAV | `Documents\SCMixer\Enregistrements` (dossier Documents connu de Windows) |

## Données

Dans le dossier de données :

| Fichier | Contenu |
|---|---|
| `session.json` | Session courante (version 4 : sources, couloirs et canaux de sortie ; les réglages sont dans les étapes des couloirs), enregistrée après chaque mutation confirmée et restaurée au démarrage du moteur. Une session de version antérieure est supprimée au chargement, avec une ligne dans le journal |
| `presets\preset-<n>.json`, `presets\sequence.json` | Presets (version 2 : instantanés des sources, couloirs et canaux) et compteur d'identifiants. Les presets de version 1 sont supprimés à la lecture |
| `runtime-processes.json` | Registre des processus lancés : service, sclang, lanceur de scsynth, scsynth, hôte TimoxVasio s'il a été lancé par le moteur |
| `service.log` | Sortie du service lancé par `engine.cmd` |
| `logs\sclang.log` | Sortie de sclang, un bloc horodaté par démarrage |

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

### Variantes de traitement

Les variantes sont disponibles pour les passe-haut et passe-bas des sources, ainsi que le compresseur et le limiteur Master/Cue. Chaque copie reprend la formule et les réglages de son modèle natif ou d'une variante existante. Une copie depuis la cible reprend ses réglages confirmés. Le moteur valide l'expression DSP à partir des arguments de la formule native et construit sa propre SynthDef pour la largeur de la source ou la sortie stéréo. Les modèles natifs sont protégés.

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

## Vérification réelle

Le 6 novembre 2026, sur le poste de développement, avec un dossier de données dédié (`SCMIXER_ENGINE_DATA_DIR=%LOCALAPPDATA%\SCMixer-verify`) :

```
engine.cmd start
node tools/verify-runtime.mjs
engine.cmd stop
```

- Inventaire préalable : aucun processus de l'ancien produit, aucun sclang ni scsynth ; hôte TimoxVasio lancé par son interface (non lancé par le moteur), transport démarré, 48 000 Hz, 512 trames.
- Résultat : `VERIFY OK`. Service PID 11304 ; scsynth PID 22700 puis 7096 après le redémarrage du moteur. Sources de largeurs 1, 2 et 5 ; 38 contrôles retrouvés sur scsynth (`node-tree?controls=true`) ; session et contrôles identiques après redémarrage ; preset appliqué égal à l'instantané. Après `engine.cmd stop`, aucun processus inscrit ne restait actif.
- Défauts trouvés par les deux premiers essais et corrigés : une commande sclang de plus de 8 Ko était tronquée (restauration de trois sources), puis la valeur renvoyée par le chargement du fichier faisait échouer supercolliderjs et arrêtait le service (`src/runtime/command-queue.js`).
- Non couvert : l'écoute réelle à travers TimoxVasio et la sortie analogique.

## Publication des tranches dans TimoxVasio

Les noms, canaux, niveaux et mutes des paires d'entrée sont publiés avec les routes Master/Cue. Les changements de nom et de niveau suivent les mutations confirmées, sans nouvelle attente des buffers audio. Le mixer conserve les entrées multiples et les affectations du moteur existant. Voir [le fonctionnement de l'intégration](../docs/timoxvasio-console-publication.md).

### Diagnostic d’un couloir

Sur la carte, ouvrir le menu du lien après un traitement et choisir **Mesurer le spectre ici**. Cliquer sur la sonde pour lire les mesures détaillées. Placer une seconde sonde après le traitement suivant pour comparer. Une sonde lit le bus sans le modifier. Après le mix d’une source, le bus privé reste en amont des gains d’envoi. Pour contrôler le signal reçu, mesurer également dans le couloir de destination.

- Le spectre analyse la moyenne des canaux. Si elle est silencieuse avec un niveau RMS élevé, contrôler la corrélation stéréo. Une valeur proche de −1 signale une opposition de phase.
- Le niveau RMS, la corrélation centrée et la composante continue sont calculés sur 400 ms. Le pourcentage indique la plus grande moyenne absolue par canal, rapportée à la pleine échelle. Le facteur de crête compare le pic des six dernières trames au RMS.
- En mono et stéréo, la sonie utilise la pondération K par canal. Les fenêtres de 400 ms et de 3 s sont arrondies au bloc audio. Les mesures intégrées utilisent des classes de 0,1 LU, un seuil absolu de −70 LUFS et des seuils relatifs de −10 LU pour la sonie intégrée et −20 LU pour la plage de sonie. La crête vraie est une estimation par interpolation ×4. Ces mesures servent au diagnostic.
- Un tiret indique une valeur absente, indéfinie ou en cours de calcul. Le signalement des échantillons invalides ou dénormalisés reste visible pendant la mesure. Retirer la sonde puis la reposer pour recommencer. Une interruption de la mesure met fin à l’historique.
- Si le vumètre reste élevé sans musique, vérifier les réglages **Décalage**. Le **Filtre anti-DC · 5 Hz** de l’entrée élimine une composante continue avant le vumètre. Il est désactivé par défaut et conserve les réglages de la session.
