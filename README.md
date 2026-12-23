# SCMixer

[Démarrer](docs/guide-demarrage.md) · [Carte des couloirs](docs/guide-couloirs.md) · [Traitements](docs/traitements.md) · [Captures](docs/captures.md) · [Toute la documentation](docs/README.md)

**SCMixer est une console de mixage et de traitement audio conçue d’abord pour Windows.** On y décrit les circuits sonores canal par canal, en s’appuyant sur les bus SuperCollider et en y affectant des traitements DSP ou VST3. Il s’agit donc d’une surcouche graphique qui permet de manipuler des définitions SuperCollider en facilitant le routage.

[**Télécharger SCMixer 0.2.28 pour Windows**](https://github.com/timox/SCMixer/releases/tag/v0.2.28-windows)

## Usage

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

Un couloir peut se diviser en branches, puis les réunir. Une batterie garde ses attaques dans une branche intacte et prend du corps dans une branche très compressée. [Compression parallèle](docs/guide-couloirs.md#6-compression-parallèle)

Un couloir peut aussi en commander un autre. Mixxx baisse quand quelqu’un parle au micro.

Des sondes se posent sur les liaisons de la carte. Placées avant et après un effet, elles montrent s’il sature.

SCMixer a d’abord été conçu pour router le son entre applications avec [TimoxVasio](https://github.com/timox/TimoxVasio), qui amène Mixxx et Renoise sur des entrées distinctes. La branche de développement fonctionne aussi sans lui, en **ASIO direct** ou en **WASAPI direct**. Une version Linux avec **PipeWire** est testée sous Debian 13. [Modes audio](docs/asio-direct.md)

## Générer un outil audio autonome pour Windows

*Branche de développement.* La compilation d’un modèle le fige en un exécutable Windows, en principe plus performant, qui tourne sans SuperCollider. La génération du code s’appuie sur FaustCollision. Les plug-ins VST3 ne sont pas pris en charge.

Pour les quatre platines, l’exécutable reçoit les huit canaux de Mixxx, traite chaque paire et sort le Master et le Cue.

```mermaid
flowchart TB
    subgraph PREP["1 · Préparer dans SCMixer"]
        direction LR
        CHAIN["Chaîne audio validée<br/>Entrées, routage et traitements"] --> UI["Gabarit Mixer<br/>Aperçu de la fenêtre Qt"] --> JSON["Fichier JSON<br/>Canaux et réglages du modèle"]
    end

    subgraph CI["2 · Compiler sur GitHub Actions"]
        direction LR
        CHECK["Vérifier le profil"] --> BUILD["Compiler le moteur C++ spécialisé<br/>FaustCollision et interface Qt"] --> ZIP["ZIP Windows<br/>Exécutable versionné et dépendances"]
    end

    subgraph PLAY["3 · Utiliser le portable"]
        direction LR
        IN["4 paires stéréo"] --> EXE["Console Mixer<br/>Traitements et 6 sondes"] --> OUT["Master et Cue<br/>2 sorties stéréo"]
    end

    PREP -->|"Envoi manuel du JSON"| CI
    CI -->|"Extraire le ZIP et lancer l’exécutable"| PLAY

    classDef scmixer fill:#e0f2f1,stroke:#06766b,color:#14362f,stroke-width:2px
    classDef build fill:#ece9fb,stroke:#6244a1,color:#32204c,stroke-width:2px
    classDef audio fill:#e7effc,stroke:#325e9c,color:#1f375a,stroke-width:2px
    class CHAIN,UI,JSON scmixer
    class CHECK,BUILD,ZIP build
    class IN,EXE,OUT audio
```

[Préparer une maquette portable](docs/preparer-une-maquette-portable.md) · [Mesures et limites](experiments/qt-faust/README.md#mesures-du-banc-linux)

## SC-DSP · dictionnaire partagé (branche de développement)

SCMixer embarque les 26 effets de [SC-DSP 1.2.0](https://github.com/timox/SC-DSP) : filtres, dynamique, saturation, modulation et traitements DJ. La version publique 0.2.28 en contient 22. Merci à Fredrik Olofsson (GFX) et à Mads Kjeldgaard (Sleet), dont plusieurs effets sont adaptés. [Sources et licences](https://github.com/timox/SC-DSP/blob/6b90f2d451ba05dc8447a29c63b2f8fdec7ae1e1/catalog.json)

## Installation

L’installeur Windows contient SuperCollider et propose Node.js s’il manque. TimoxVasio s’installe à part. [Guide d’installation](docs/guide-demarrage.md) · [Empreintes](https://github.com/timox/SCMixer/releases/download/v0.2.28-windows/SHA256SUMS.txt)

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
