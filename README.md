# SCMixer

**Français** · [English](README.en.md)

[Démarrer](docs/guide-demarrage.md) · [Vue Couloirs](docs/guide-couloirs.md) · [Traitements](docs/traitements.md) · [Captures](docs/captures.md) · [Toute la documentation](docs/README.md)

**SCMixer est un environnement graphique modulaire de conception, de routage et de traitement des flux audio, fondé sur SuperCollider.**

Vous pouvez élaborer des circuits audio complexes sans connaître le langage de programmation de SuperCollider.

SCMixer présente les unités de traitement de SuperCollider (*SynthDefs*) sous forme de composants graphiques documentés, configurables et réutilisables. Vous pouvez consulter les formules DSP, créer vos propres variantes et enrichir la bibliothèque de traitements.

Un atelier de conception intégré permet aussi de transformer un circuit audio en une application Windows autonome dotée de sa propre interface graphique. Cette fonction est expérimentale.

[**Télécharger SCMixer 0.2.44 pour Windows**](https://github.com/timox/SCMixer/releases/tag/v0.2.44-windows-linux)

**Linux · PipeWire** — Sous Debian 13 ou Ubuntu 26.04 amd64, [activez le dépôt APT stable](https://timox.github.io/apt/), puis lancez `sudo apt update` et `sudo apt install scmixer`. [Dépendances et installation manuelle](installer/linux/README.md)

## Fonctionnalités principales

- Conception graphique de circuits audio multicanaux.
- Routage dynamique et création automatique des bus SuperCollider.
- Traitements en série et en parallèle.
- Bibliothèque de 41 effets DSP documentés.
- Création et personnalisation de variantes DSP.
- Hébergement de plug-ins VST3.
- Analyse et mesure du signal en différents points du graphe.
- Détection du tempo et synchronisation par horloge MIDI.
- Enregistrement et rendu audio hors ligne.
- Création d’applications Windows autonomes (expérimental).
- Prise en charge d’ASIO et de WASAPI sous Windows, de PipeWire sous Linux.

## Usage

Dans la vue **Couloirs**, suivez le signal de chaque entrée jusqu’à ses sorties. Cliquez sur **+** sur une liaison du graphe pour y insérer un effet, puis réglez-le dans l’**Inspecteur**. SCMixer crée automatiquement les bus SuperCollider nécessaires.

Un couloir d’**entrée** reçoit une source. Un couloir de **transit** permet de traiter plusieurs sources ensemble. Il est facultatif. Un couloir de **sortie** envoie le signal au périphérique audio.

```mermaid
flowchart LR
    R["Entrée · Renoise"] --> T["Transit · Musique"]
    X["Entrée · Mixxx"] --> T
    T --> M["Sortie · Master"]
    P["Entrée · Micro"] --> M
    P --> C["Sortie · Cue"]
```

[![Graphe de session avec dix entrées, un transit et deux sorties](docs/images/scmixer-carte-session.png)](docs/images/scmixer-carte-session.png)

*Session simulée sur le banc Qt.*

Les entrées gardent les sources séparées. Quatre platines de Mixxx occupent quatre couloirs, chacun avec son compresseur, et se rejoignent sur le Master. [Un compresseur par platine](docs/mixxx-timoxvasio-scmixer.md#un-compresseur-par-platine)

Dans le graphe ci-dessus, Renoise et Mixxx traversent le même compresseur dans **Musique**, sans que le micro soit touché.

Pour réaliser une [compression parallèle](docs/guide-couloirs.md#6-compression-parallèle), divisez un couloir en deux branches. Compressez le signal sur l’une, gardez l’autre intacte, puis mélangez les deux.

Placez une sonde avant un effet et une autre après pour comparer les niveaux et repérer une saturation.

SCMixer a d’abord été conçu pour router le son entre applications avec [TimoxVasio](https://github.com/timox/TimoxVasio), qui amène Mixxx et Renoise sur des entrées distinctes. La version 0.2.44 fonctionne aussi sans lui, en **ASIO direct** ou en **WASAPI direct**. Une version Linux avec **PipeWire** est testée sous Debian 13 et Ubuntu 26.04. [Modes audio](docs/asio-direct.md)

## Atelier de conception d’applications audio autonomes · expérimental

Une fois votre circuit audio conçu, choisissez les commandes que l’utilisateur pourra manipuler. Pour quatre platines, par exemple, laissez les fréquences des filtres accessibles et figez les réglages techniques. Chaque couloir de source devient une tranche de l’application.

Ouvrez **Couloirs → Session → Enregistrer comme modèle → Préparer la maquette…**. Organisez les commandes, personnalisez leur apparence, puis exportez le JSON validé pour compiler le module avec GitHub Actions.

Extrayez toute l’archive. L’application Windows x64 fonctionne sans SCMixer ni installation de SuperCollider. MIDI et OSC s’ajoutent dans l’onglet Configuration de la maquette. Les VST3, le lecteur de fichier et le solo empêchent l’export. La traduction par FaustCollision reste expérimentale. Comparez le rendu avec SCMixer et vérifiez la charge sur votre machine avant un concert.

**Version 0.2.45 en développement.** L’éditeur propose les fonctions suivantes.

- Définir la valeur d’un réglage figé sans modifier le modèle ni le son de la session.
- Choisir une palette, la taille et la position des commandes, la police des libellés et l’une des dix formes de potentiomètre.
- Détacher la surface de contrôle dans sa propre fenêtre.
- Renseigner un jeton dans **Exporter → Réglages GitHub…** pour lancer la compilation depuis l’éditeur.

[![Éditeur de maquette : structure, propriétés d’un réglage et surface du portable](docs/images/editeur-maquette-selection.png)](docs/preparer-une-maquette-portable.md)

[Essayer ou publier un modèle](models/README.md) · [Préparer une maquette et tester le module](docs/preparer-une-maquette-portable.md) · [Voir la démonstration interactive](https://timox.github.io/scmixer/module/) · [Banc Linux et limites](experiments/qt-faust/README.md#mesures-du-banc-linux)

**Sur la branche de développement, après la 0.2.45**, deux tableaux permettent de disposer les commandes dans un panneau et les tranches, bandes, bus et sorties dans un onglet. L’éditeur propose aussi un onglet par couloir, des étiquettes, des vumètres et des surfaces X/Y à placer, le choix des moments mesurés, des variables dans les titres et de nouvelles formes de faders et d’interrupteurs.

### Compiler un modèle Windows avec GitHub Actions

**Un essai sur un dépôt public est visible.** Les utilisateurs connectés peuvent télécharger le ZIP, qui contient le modèle et les sources. Pour un modèle confidentiel, préparez d’abord un dépôt privé.

- **Essai ponctuel.** Dans la version publique 0.2.44, exportez le JSON et suivez le [guide de compilation manuelle](docs/console-mix.md#compiler-une-console-windows-depuis-scmixer). À partir de la 0.2.45, **Exporter → Lancer la compilation Windows** envoie directement le circuit et la maquette validés, sous forme de JSON compressé, au workflow `portable.yml` du dépôt choisi. Aucun fichier n’est ajouté à Git. Sans réglage enregistré, la cible est [SCMixer-Builder](https://github.com/timox/SCMixer-Builder), dépôt public, branche `main` ; jusqu’à la 0.2.47, c’est `timox/SCMixer`. Un dépôt déjà choisi est conservé. Sans JSON, un lancement manuel utilise le modèle quatre platines par défaut.
- **Modèles publiés.** Ajoutez volontairement le JSON exporté à [models/](models/README.md). Dans **Actions → SCMixer · Modèles publiés → Run workflow**, indiquez un nom, plusieurs noms séparés par des virgules ou `all`. L’ajout du fichier ne lance aucune compilation.

Après réussite, téléchargez le ZIP de chaque modèle dans **Artifacts**. Ces archives expirent selon la durée de conservation de GitHub Actions. Aucun des deux workflows ne crée de release ni de brouillon.

**Télécharger un portable publié.** Les portables distribués durablement sont dans les [releases de SCMixer-Builder](https://github.com/timox/SCMixer-Builder/releases), sans jeton ni compilation. Une liste vide signifie qu’aucun portable n’y est encore publié. Dans l’éditeur, **Exporter → Télécharger les portables publiés…** ouvre les releases du dépôt choisi.

### Utiliser son propre dépôt privé

Choisissez une copie privée pour un modèle confidentiel, ou si vous n’avez pas d’accès en écriture au dépôt officiel.

1. Ouvrez [SCMixer-Builder → Use this template](https://github.com/timox/SCMixer-Builder/generate) et choisissez **Private**. Un fork d’un dépôt public reste public.
2. Vérifiez le badge **Private**, l’activation de GitHub Actions et la présence de `.github/workflows/portable.yml` sur la branche par défaut.
3. Créez un jeton à grain fin limité à ce dépôt avec **Actions → Read and write**. Dans **Exporter → Réglages GitHub…**, saisissez le jeton, `propriétaire/dépôt` et la branche. [Réglages et priorités des variables d’environnement](docs/preparer-une-maquette-portable.md#renseigner-le-jeton-github)
4. Ouvrez le menu **Exporter** : il affiche le dépôt et la branche avant l’envoi. **Lancer la compilation Windows** envoie le modèle à cette destination et à aucune autre. **Ouvrir la compilation Windows** ouvre les exécutions de ce dépôt.
5. Votre copie ne suit pas SCMixer-Builder. Mettez-la à jour selon [son guide](https://github.com/timox/SCMixer-Builder#readme).

## SC-DSP · dictionnaire partagé

SCMixer 0.2.44 embarque les 41 effets de [SC-DSP 1.4.1](https://github.com/timox/SC-DSP/blob/b84defb88763aaeb477c13e8011ffcda027d2548/catalog.json). Les cinq égaliseurs [Mix 3](https://timox.github.io/sc-dsp/#mix3) lissent les réglages sur 12 ms.

La branche de développement utilise [SC-DSP 1.4.2](engine/src/contract/sc-dsp.json). Ce catalogue détaille les paramètres, les sources et les licences de chaque effet. Merci à Fredrik Olofsson (GFX) et à Mads Kjeldgaard (Sleet) pour les effets adaptés de leurs travaux.

## Installation

L’installeur Windows contient SuperCollider et propose Node.js s’il manque. TimoxVasio s’installe à part. [Guide d’installation](docs/guide-demarrage.md) · [Empreintes](https://github.com/timox/SCMixer/releases/download/v0.2.44-windows-linux/SHA256SUMS.txt)

**Avant une mise à niveau, sauvegardez `%LOCALAPPDATA%\SCMixer`.** Les sessions et presets de formats trop anciens sont supprimés à la lecture. [Formats concernés](engine/README.md#données)

## Versions compatibles avec SCMixer

| Composant | Version et rôle |
|---|---|
| [TimoxVasio 1.16.4](https://github.com/timox/TimoxVasio/releases/tag/v1.16.4) | **Facultatif en mode direct.** Dernière version publique, pour le routage entre applications. Le minimum est **1.3.5 avec l’API 2.0**. Si votre carte son n’a pas de pilote ASIO, l’assistant de TimoxVasio permet de tester une sortie Windows avant de créer le pont WASAPI principal. |
| [SC-VST 1.2.4](https://github.com/timox/SC-VST/releases/tag/v1.2.4) | **Facultatif.** Pour traiter une piste dans Renoise ou Live, **Timox SC FX Direct** fonctionne sans TimoxVasio. Pour le routage entre applications, **TimoxVasio SC FX** requiert TimoxVasio **1.3.5 ou supérieur**, l’API 2.0 et le transport v10. |

Sous Windows, SCMixer inclut SuperCollider. Sous Linux, APT installe SuperCollider depuis les dépôts de la distribution. Les deux effets SC-VST nécessitent une installation séparée de **SuperCollider 3.14.1 x64**.

## Architecture

| Composant | Rôle |
|---|---|
| Vue Couloirs | Construire le graphe et suivre le trajet du signal. |
| Bibliothèque DSP | Choisir les traitements à insérer. |
| Dictionnaire DSP | Consulter les formules et les paramètres des effets. |
| Inspecteur | Régler le traitement sélectionné. |
| Sondes | Mesurer le signal en différents points du graphe. |
| Atelier de conception | Créer l’interface d’une application autonome. |
| Moteur SuperCollider | Exécuter les traitements audio. |
| API HTTP et WebSocket | Envoyer les commandes et suivre les changements d’état. |

### Sous Windows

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
