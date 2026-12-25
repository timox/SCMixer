# SCMixer

[Démarrer](docs/guide-demarrage.md) · [Carte des couloirs](docs/guide-couloirs.md) · [Traitements](docs/traitements.md) · [Captures](docs/captures.md) · [Toute la documentation](docs/README.md)

**SCMixer est une interface graphique dédiée aux traitement audio qui s'appuie sur Super Collider.** 
SCmixer permet d'alaborer des schémas complexes de traitements soniore en tirant partie de l'architecture Super Collider.
Ce système modulaire modelise les unités de traitement synthdef pour industrialiser lees traitements.
LE code des synthdef est dirtecement modifiable et des définitions DSP peuvent être ajoutées.
SCMiwer est doté d'un atelier de design intégré qui permet de transformer un circuit compexe en application portable

[**Télécharger SCMixer 0.2.44 pour Windows**](https://github.com/timox/SCMixer/releases/tag/v0.2.44-windows-linux)

**Linux · PipeWire** — Sous Debian 13 ou Ubuntu 26.04 amd64, [activez le dépôt APT stable](https://timox.github.io/apt/), puis lancez `sudo apt update` et `sudo apt install scmixer`. [Dépendances et installation manuelle](installer/linux/README.md)

## Usage

LE cheminement du sin est reproduit sous forme de graphe, depuis les entrées en passant par des couloirs intermédiaires jusqu'à la sortie. LEs "bus" super Collider sont générés automatiquement, le code des synthdef est modifiable et documenté

**Une seule carte permet théoriquement de gérer tous les traitements sonores.** Chaque couloir (*lane*) a un rôle. Le couloir d’**entrée** reçoit une source, le couloir de **transit** permet de traiter plusieurs signaux ensemble et le couloir de **sortie** les transmet au périphérique. Le transit est facultatif.

```mermaid
flowchart LR
    R["Entrée · Renoise"] --> T["Transit · Musique"]
    X["Entrée · Mixxx"] --> T
    T --> M["Sortie · Master"]
    P["Entrée · Micro"] --> M
    P --> C["Sortie · Cue"]
```

[![Carte de session avec dix entrées, un transit et deux sorties](docs/images/scmixer-carte-session.png)](docs/images/scmixer-carte-session.png)

*Session simulée sur le banc Qt.*

Les entrées gardent les sources séparées. Quatre platines de Mixxx occupent quatre couloirs, chacun avec son compresseur, et se rejoignent sur le Master. [Un compresseur par platine](docs/mixxx-timoxvasio-scmixer.md#un-compresseur-par-platine)

Le transit les regroupe. Renoise et Mixxx traversent le même compresseur dans **Musique**, sans que le micro soit touché.

Un couloir peut se diviser en branches, puis les réunir.Sur ce principe on peut simuler une [Compression parallèle](docs/guide-couloirs.md#6-compression-parallèle)

Des sondes se posent sur les liaisons de la carte. Placées avant et après un effet, elles montrent s’il sature.

SCMixer a d’abord été conçu pour router le son entre applications avec [TimoxVasio](https://github.com/timox/TimoxVasio), qui amène Mixxx et Renoise sur des entrées distinctes. La version 0.2.44 fonctionne aussi sans lui, en **ASIO direct** ou en **WASAPI direct**. Une version Linux avec **PipeWire** est testée sous Debian 13 et Ubuntu 26.04. [Modes audio](docs/asio-direct.md)

## Créer un module autonome pour Windows · expérimental

Choisissez les commandes à garder sous la main et celles à figer. Par exemple, pour quatre platines, laissez les fréquences des filtres accessibles et fixez les réglages techniques. Le nombre de tranches suit les couloirs de source du modèle.

**Couloirs → Session → Enregistrer comme modèle → Préparer la maquette…** Après validation, exportez le JSON ou lancez la compilation GitHub Actions depuis l’éditeur. L’archive contient une application Windows x64 et ses dépendances. Elle fonctionne sans SCMixer ni SuperCollider. La traduction par FaustCollision reste expérimentale. Vérifiez le son et la charge sur votre machine avant un concert.

À partir de la version 0.2.45, l’éditeur permet aussi de :

- donner sa valeur à un réglage figé, sans toucher au modèle ni au son ;
- choisir des palettes de couleurs, la taille et la place des commandes, la police des libellés et dix formes de potentiomètre ;
- détacher la surface dans sa propre fenêtre ;
- renseigner le jeton GitHub dans **Exporter → Réglages GitHub…**

[![Éditeur de maquette : structure, propriétés d’un réglage et surface du portable](docs/images/editeur-maquette-selection.png)](docs/preparer-une-maquette-portable.md)

[Préparer une maquette et tester le module](docs/preparer-une-maquette-portable.md) · [Voir la démonstration interactive](https://timox.github.io/scmixer/module/) · [Banc Linux et limites](experiments/qt-faust/README.md#mesures-du-banc-linux)

## SC-DSP · dictionnaire partagé

SCMixer embarque les 41 effets de [SC-DSP 1.4.2](https://github.com/timox/SC-DSP) : filtres, dynamique, saturation, modulation et traitements DJ. Les cinq égaliseurs [Mix 3](https://timox.github.io/sc-dsp/#mix3) lissent les réglages sur 12 ms. Merci à Fredrik Olofsson (GFX) et à Mads Kjeldgaard (Sleet), dont plusieurs effets sont adaptés. [Sources et licences](https://github.com/timox/SC-DSP/blob/b84defb88763aaeb477c13e8011ffcda027d2548/catalog.json)

## Installation

L’installeur Windows contient SuperCollider et propose Node.js s’il manque. TimoxVasio s’installe à part. [Guide d’installation](docs/guide-demarrage.md) · [Empreintes](https://github.com/timox/SCMixer/releases/download/v0.2.44-windows-linux/SHA256SUMS.txt)

**Avant une mise à niveau, sauvegardez `%LOCALAPPDATA%\SCMixer`.** Les sessions et presets de formats trop anciens sont supprimés à la lecture. [Formats concernés](engine/README.md#données)

## Versions compatibles avec SCMixer

| Composant | Version et rôle |
|---|---|
| [TimoxVasio 1.16.4](https://github.com/timox/TimoxVasio/releases/tag/v1.16.4) | **Facultatif en mode direct.** Dernière version publique, pour le routage entre applications. Le minimum est **1.3.5 avec l’API 2.0**. Si votre carte son n’a pas de pilote ASIO, l’assistant de TimoxVasio permet de tester une sortie Windows avant de créer le pont WASAPI principal. |
| [SC-VST 1.2.4](https://github.com/timox/SC-VST/releases/tag/v1.2.4) | **Facultatif.** Pour traiter une piste dans Renoise ou Live, **Timox SC FX Direct** fonctionne sans TimoxVasio. Pour le routage entre applications, **TimoxVasio SC FX** requiert TimoxVasio **1.3.5 ou supérieur**, l’API 2.0 et le transport v10. |

SCMixer inclut SuperCollider. Les deux effets SC-VST nécessitent une installation séparée de **SuperCollider 3.14.1 x64**.

## Architecture

```mermaid
flowchart LR
    UI["Interface Qt<br/>desktop/"] -- "HTTP + WebSocket<br/>127.0.0.1:3100" --> SVC["Service moteur Node<br/>engine/"]
    SVC -- commandes --> LANG[sclang]
    LANG -- OSC --> SYNTH[scsynth]
    SYNTH <-- "Routage interapplications" --> TV[TimoxVasio]
    SYNTH <-- "Accès direct" --> WIN["Pilote ASIO ou périphérique WASAPI"]
```

## Contenu

| Dossier | Rôle |
|---|---|
| `engine/` | Service moteur (Node.js) : API HTTP et WebSocket, contrat `engine/openapi.yaml`, graphe SuperCollider `engine/sc/`. Voir `engine/README.md`. |
| `desktop/` | Interface Qt 6.12 (QML et C++) : console, traitements en couloirs, presets, routage, moteur, journal. Voir `desktop/README.md`. |
| `installer/` | Installateur Qt Installer Framework (interface, service, SuperCollider embarqué) et script de release. Voir `installer/README.md`. |
| `docs/` | [Guides, captures et références techniques](docs/README.md). |

L’interface envoie les commandes audio par l’API du moteur. Elle applique l’état confirmé que le moteur publie sur le WebSocket.

## Développement

```
cd engine && npm ci && npm test
cd desktop && cmake --preset mingw && cmake --build --preset mingw && ctest --preset mingw
engine\engine.cmd start
desktop\build\mingw\scmixer.exe
```

Prérequis : Node.js, SuperCollider 3.14.1 dans `C:\Program Files\SuperCollider-3.14.1`, Qt 6.12.0 MinGW 64 dans `C:\Qt`, pilote ASIO direct ou TimoxVasio.

## Licences

SuperCollider est distribué sous licence GPL version 3 (`COPYING`, copié dans le dossier `supercollider` de l'installation) ; ses sources sont publiées par le projet SuperCollider (étiquette `Version-3.14.1` de github.com/supercollider/supercollider). Qt est utilisé sous licence LGPL version 3.

## Livraisons

[Dernière version publiée](https://github.com/timox/SCMixer/releases/latest) · [Vérifications automatisées](https://github.com/timox/SCMixer/actions/workflows/ci.yml) · [Construire un installeur](docs/workflows.md) · [Projets d’inspiration](docs/design/projets-inspiration.md)
