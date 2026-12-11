# SCMixer

Console de mixage multi-source sur SuperCollider pour Windows, conçue pour fonctionner avec **TimoxVasio**. Le moteur s'appuie sur son pilote ASIO virtuel et son API locale pour l'audio et le routage ; TimoxVasio doit être installé et son moteur audio configuré. SCMixer affiche les routes TimoxVasio et gère ses sources ainsi que ses bus logiques Master/Cue.

```mermaid
flowchart LR
    UI["Interface Qt<br/>desktop/"] -- "HTTP + WebSocket<br/>127.0.0.1:3100" --> SVC["Service moteur Node<br/>engine/"]
    SVC -- commandes --> LANG[sclang]
    LANG -- OSC --> SYNTH[scsynth]
    SYNTH <-- "ASIO : TimoxVasio" --> TV[TimoxVasio]
```

## Contenu

| Dossier | Rôle |
|---|---|
| `engine/` | Service moteur (Node.js) : API HTTP et WebSocket, contrat `engine/openapi.yaml`, graphe SuperCollider `engine/sc/`. Voir `engine/README.md`. |
| `desktop/` | Interface Qt 6.12 (QML et C++) : console, traitements en couloirs, presets, routage, moteur, journal. Voir `desktop/README.md`. |
| `installer/` | Installateur Qt Installer Framework (interface, service, SuperCollider embarqué) et script de release. Voir `installer/README.md`. |
| `docs/` | Spécification, plans de réalisation et maquettes. |

L'API est le seul point de passage entre l'interface et le moteur : l'interface ne lit aucun fichier du moteur et n'affiche que l'état confirmé par l'API.

## Références graphiques et maquettes

[Projets d’inspiration : SIDbase, ZestBay, études et maquettes](docs/design/projets-inspiration.md).

## Carte des traitements

La vue **Traitements** utilise les couloirs ; le parcours d’arbre est abandonné. La bibliothèque et l’inspecteur utilisent les panneaux communs : redimensionnement par séparateur, repli par onglet latéral et détachement. Les boutons − / + / 100 % et Ctrl + molette règlent le zoom de la carte. Glisser le corps d’une carte change sa position visuelle dans son couloir. Glisser son icône vers un point **+** change l’ordre audio ; Alt et les flèches gauche/droite restent disponibles. Depuis la bibliothèque, déposer un traitement sur un point **+** autorisé ; un dépôt ailleurs ne modifie pas la chaîne.

Un répartiteur ouvre un sous-couloir par bande. Chaque bande possède ses traitements SC ou VST3 ; les branches rejoignent obligatoirement une somme avant la suite du couloir parent. Le placement graphique ne change ni les bus ni l’ordre d’exécution SC. Les traitements de sortie sont des nœuds indépendants : les insertions ne sont plus limitées à l’après-écrêteur.

Voir les [règles SC et vérifications](docs/plans/2026-12-11-couloirs-carte-traitements.md) et les [références graphiques et maquettes](docs/design/projets-inspiration.md).

## Traitements des sources

Dans **Traitements**, les étages **Passe-haut** et **Passe-bas** d’une source proposent les modèles simples SuperCollider `HPF` et `LPF`. Leur réglage est la fréquence de coupure. Dans **Égaliseur → Bandes supplémentaires**, la forme **Passe-bande (BPF)** conserve la région autour de la fréquence centrale et atténue les deux extrémités du spectre. Sa largeur se règle en octaves. Les bandes supplémentaires traitent le signal en série.

Le panneau **Inserts VST3** d’une source stéréo charge un effet avant Mix lorsque l’extension VSTPlugin est disponible. L’alerte identifie l’instance en panne et le retour au direct confirmé. Les inserts sont temporaires. [Installation de l’extension et essais de confinement](docs/vst3/qualification-hote.md)

## Captures d’écran

La console réunit les sources, les niveaux Master/Cue et leurs contrôles :

![Console SCMixer](docs/images/scmixer-console.png)

Les chaînes de traitement affichent les graphes et réglages de la source sélectionnée :

![Traitements SCMixer](docs/images/scmixer-processing.png)

Dans l’onglet Mesures, le panneau Spectre Master affiche les niveaux par tiers d’octave en M/S ou G/D. « Démarrer l’analyse » et « Arrêter l’analyse » commandent l’acquisition. Le chevron replie ou déplie le graphique pendant la mesure.

Le journal montre l’inventaire audio détecté par SuperCollider pendant le démarrage :

![Journal SCMixer](docs/images/scmixer-log.png)

## Installation

Télécharger `SCMixer-<version>-Setup.exe` depuis la page [Releases](https://github.com/timox/SCMixer/releases). Prérequis vérifiés par l'installateur :

- Node.js 22 ou plus récent dans le `PATH` ;
- le pilote ASIO TimoxVasio enregistré (`HKLM\SOFTWARE\ASIO\TimoxVasio`).

SuperCollider 3.14.1 est embarqué. Les raccourcis ouvrent directement `scmixer.exe` (interface Qt), qui démarre le service Node.js fourni avec SCMixer. Les sources et leurs réglages sont restaurés au démarrage; sessions, presets et journaux restent dans `%LOCALAPPDATA%\SCMixer`, y compris après désinstallation.

## Développement

```
cd engine && npm ci && npm test
cd desktop && cmake --preset mingw && cmake --build --preset mingw && ctest --preset mingw
engine\engine.cmd start
desktop\build\mingw\scmixer.exe
```

Prérequis : Node.js, SuperCollider 3.14.1 dans `C:\Program Files\SuperCollider-3.14.1`, Qt 6.12.0 MinGW 64 dans `C:\Qt`, TimoxVasio.

## Licences

SuperCollider est distribué sous licence GPL version 3 (`COPYING`, copié dans le dossier `supercollider` de l'installation) ; ses sources sont publiées par le projet SuperCollider (étiquette `Version-3.14.1` de github.com/supercollider/supercollider). Qt est utilisé sous licence LGPL version 3.

## État de la livraison

Voir [l’état de référence SCMixer](docs/ETAT-SCMIXER.md) : version publiée, compatibilité TimoxVasio API 2.0, contrôles effectués et points restant à valider. Le [workflow manuel](docs/workflows.md) construit un installeur téléchargeable dans les artefacts GitHub et peut créer une release en brouillon.

État des validations et travaux : [suivi vérifié](docs/etat-travaux.md).
