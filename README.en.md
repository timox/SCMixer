# SCMixer

[Français](README.md) · **English**

[Get started](docs/guide-demarrage.md) · [Lanes view](docs/guide-couloirs.md) · [Processing](docs/traitements.md) · [Screenshots](docs/captures.md) · [All documentation](docs/README.md)

**SCMixer is a modular graphical environment for designing, routing and processing audio with SuperCollider.**

You can build complex audio signal chains without knowing the SuperCollider programming language.

SCMixer presents SuperCollider processing units (*SynthDefs*) as documented, configurable and reusable graphical components. You can inspect DSP formulas, create your own variants and expand the processing library.

The built-in design workspace can also turn a signal chain into a standalone Windows application with its own graphical interface. This feature is experimental.

[**Download SCMixer 0.2.44 for Windows**](https://github.com/timox/SCMixer/releases/tag/v0.2.44-windows-linux)

**Linux · PipeWire** — On Debian 13 or Ubuntu 26.04 amd64, [enable stable APT](https://timox.github.io/apt/), then run `sudo apt update` and `sudo apt install scmixer`. [Dependencies and manual installation](installer/linux/README.md)

## Key features

- Visual design of multichannel audio signal chains.
- Dynamic routing and automatic creation of SuperCollider buses.
- Serial and parallel processing.
- A library of 41 documented DSP effects.
- Custom DSP variants.
- VST3 plug-in hosting.
- Signal analysis and measurement at multiple points in the graph.
- Tempo detection and MIDI clock synchronization.
- Recording and offline audio rendering.
- Standalone Windows application design (experimental).
- ASIO and WASAPI on Windows, PipeWire on Linux.

## Usage

In the **Couloirs** (Lanes) view, trace the signal from each input to its outputs. Click **+** on a connection in the graph to insert an effect, then adjust it in the **Inspecteur** (Inspector). SCMixer creates the required SuperCollider buses automatically.

An **input** lane receives a source. An optional **transit** lane lets you process several sources together. An **output** lane sends the signal to the audio device.

```mermaid
flowchart LR
    R["Input · Renoise"] --> T["Transit · Music"]
    X["Input · Mixxx"] --> T
    T --> M["Output · Master"]
    P["Input · Mic"] --> M
    P --> C["Output · Cue"]
```

[![Session graph with ten inputs, one transit lane and two outputs](docs/images/scmixer-carte-session.png)](docs/images/scmixer-carte-session.png)

*Session simulated on the Qt test bench.*

Inputs keep the sources separate. Four Mixxx decks occupy four lanes, each with its own compressor, and come together on the Master. [One compressor per deck](docs/mixxx-timoxvasio-scmixer.md#un-compresseur-par-platine)

In the diagram above, Renoise and Mixxx go through the same compressor in **Music**, without affecting the mic.

For [parallel compression](docs/guide-couloirs.md#6-compression-parallèle), split a lane into two branches. Compress one branch, leave the other dry, then mix them back together.

Place probes before and after an effect to compare levels and check for clipping.

SCMixer was first designed to route audio between applications with [TimoxVasio](https://github.com/timox/TimoxVasio), which brings Mixxx and Renoise in on separate inputs. Version 0.2.44 also works without it, in **direct ASIO** or **direct WASAPI**. A Linux version with **PipeWire** is tested on Debian 13 and Ubuntu 26.04. [Audio modes](docs/asio-direct.md)

## Design workspace for standalone audio applications · experimental

Once you have built a signal chain, choose which controls the user can adjust. For example, expose the filter frequencies of four decks and lock the technical settings. Each source lane becomes one channel strip in the application.

Open **Couloirs → Session → Enregistrer comme modèle → Préparer la maquette…**. Arrange the controls, customize their appearance and export the validated JSON to build the module with GitHub Actions.

Extract the entire archive. The Windows x64 application runs without SCMixer or SuperCollider. VST3 plug-ins, the file player and solo prevent export. FaustCollision translation is experimental. Compare the sound with SCMixer and check CPU load on your machine before a show.

**Version 0.2.45 is in development.** The updated editor adds the following options.

- Set a locked control’s value without changing the model or the session audio.
- Choose a palette, control sizes and positions, label fonts and one of ten knob styles.
- Detach the control surface into its own window.
- Enter a token in **Exporter → Réglages GitHub…** to start a build from the editor.

[![Layout editor: structure, properties of a setting and the module surface](docs/images/editeur-maquette-selection.png)](docs/preparer-une-maquette-portable.md)

[Test or publish a model (FR)](models/README.md) · [Build guide in French](docs/preparer-une-maquette-portable.md) · [Interactive example](https://timox.github.io/scmixer/module/) · [Linux measurements and limitations](experiments/qt-faust/README.md#mesures-du-banc-linux)

**Development builds after 0.2.45** add two grids for arranging controls within a panel and strips, bands, buses and outputs within a tab. They also add title variables and new fader and switch styles.

### Build a Windows application with GitHub Actions

**A test build in a public repository is visible.** Signed-in users can download the ZIP, including the model and source files. Set up a private repository first for confidential models.

- **One-off build.** In the public 0.2.44 release, export the JSON and follow the [manual build guide (FR)](docs/console-mix.md#compiler-une-console-windows-depuis-scmixer). From 0.2.45, **Exporter → Lancer la compilation Windows** sends the validated graph and layout as compressed JSON directly to the `portable.yml` workflow of the chosen repository. It commits no files to Git. With no saved setting, the target is the public [SCMixer-Builder](https://github.com/timox/SCMixer-Builder) repository on `main`; up to 0.2.47 it is `timox/SCMixer`. A repository you already chose is kept. A manual run without JSON uses the default four-deck model.
- **Published models.** To version a model, add the exported JSON to [models/](models/README.md). In **Actions → SCMixer · Modèles publiés → Run workflow**, enter one name, several comma-separated names or `all`. Adding the file does not start a build.

After a successful run, download each model’s ZIP under **Artifacts**. Archives expire according to the GitHub Actions retention policy. Neither workflow creates a release or a draft.

**Download a published standalone app.** Apps meant to last are in the [SCMixer-Builder releases](https://github.com/timox/SCMixer-Builder/releases), with no token and no build. An empty list means none has been published yet. In the editor, **Exporter → Télécharger les portables publiés…** opens the releases of the chosen repository.

### Use your own private repository

Choose a private copy for a confidential model, or if you have no write access to the official repository.

1. Open [SCMixer-Builder → Use this template](https://github.com/timox/SCMixer-Builder/generate) and choose **Private**. A fork of a public repository stays public.
2. Check the **Private** badge, enable GitHub Actions and verify that `.github/workflows/portable.yml` is on the default branch.
3. Create a fine-grained token scoped to that repository with **Actions → Read and write**. In **Exporter → Réglages GitHub…**, enter the token, `owner/repository` and branch. [Settings and environment variable precedence (FR)](docs/preparer-une-maquette-portable.md#renseigner-le-jeton-github)
4. Open the **Exporter** menu: it shows the repository and branch before anything is sent. **Lancer la compilation Windows** sends the model there and nowhere else. **Ouvrir la compilation Windows** opens the runs of that repository.
5. Your copy does not follow SCMixer-Builder. Update it with [its guide (FR)](https://github.com/timox/SCMixer-Builder#readme).

## SC-DSP · shared dictionary

SCMixer 0.2.44 ships with all 41 effects from [SC-DSP 1.4.1](https://github.com/timox/SC-DSP/blob/b84defb88763aaeb477c13e8011ffcda027d2548/catalog.json). The five [Mix 3](https://timox.github.io/sc-dsp/#mix3) EQs smooth controls over 12 ms.

The development branch uses [SC-DSP 1.4.2](engine/src/contract/sc-dsp.json). The catalogue lists parameters, sources and licenses for each effect. Thanks to Fredrik Olofsson (GFX) and Mads Kjeldgaard (Sleet) whose work inspired several adaptations.

## Installation

The Windows installer contains SuperCollider and offers Node.js if it is missing. TimoxVasio is installed separately. [Installation guide](docs/guide-demarrage.md) · [Checksums](https://github.com/timox/SCMixer/releases/download/v0.2.44-windows-linux/SHA256SUMS.txt)

**Before upgrading, back up `%LOCALAPPDATA%\SCMixer`.** Sessions and presets in formats that are too old are deleted when read. [Affected formats](engine/README.md#données)

## Versions compatible with SCMixer

| Component | Version and role |
|---|---|
| [TimoxVasio 1.16.4](https://github.com/timox/TimoxVasio/releases/tag/v1.16.4) | **Optional in direct mode.** Latest public version, for routing between applications. The minimum is **1.3.5 with API 2.0**. If your audio interface has no ASIO driver, the TimoxVasio assistant lets you test a Windows output before creating the main WASAPI bridge. |
| [SC-VST 1.2.4](https://github.com/timox/SC-VST/releases/tag/v1.2.4) | **Optional.** To process a track in Renoise or Live, **Timox SC FX Direct** works without TimoxVasio. For routing between applications, **TimoxVasio SC FX** requires TimoxVasio **1.3.5 or later**, API 2.0 and transport v10. |

SCMixer bundles SuperCollider on Windows. On Linux, APT installs SuperCollider from the distribution’s repositories. Both SC-VST effects require a separate installation of **SuperCollider 3.14.1 x64**.

## Architecture

| Component | Role |
|---|---|
| Lanes view | Build the graph and trace the signal path. |
| DSP library | Choose processors to insert. |
| DSP dictionary | Inspect effect formulas and parameters. |
| Inspector | Adjust the selected processor. |
| Probes | Measure the signal at different points in the graph. |
| Design workspace | Create the interface for a standalone application. |
| SuperCollider engine | Run audio processing. |
| HTTP API and WebSocket | Send commands and track state changes. |

### Windows

```mermaid
flowchart LR
    UI["Qt interface<br/>desktop/"] -- "HTTP + WebSocket<br/>127.0.0.1:3100" --> SVC["Node engine service<br/>engine/"]
    SVC -- commands --> LANG[sclang]
    LANG -- OSC --> SYNTH[scsynth]
    SYNTH <-- "Routing between applications" --> TV[TimoxVasio]
    SYNTH <-- "Direct access" --> WIN["ASIO driver or WASAPI device"]
```

## Contents

| Folder | Role |
|---|---|
| `engine/` | Engine service (Node.js): HTTP and WebSocket API, `engine/openapi.yaml` contract, SuperCollider graph `engine/sc/`. See `engine/README.md`. |
| `desktop/` | Qt 6.12 interface (QML and C++): console, lane processing, presets, routing, engine, log. See `desktop/README.md`. |
| `installer/` | Qt Installer Framework installer (interface, service, bundled SuperCollider) and release script. See `installer/README.md`. |
| `docs/` | [Guides, screenshots and technical references](docs/README.md). |

The interface sends audio commands through the engine API. It applies the confirmed state that the engine publishes on the WebSocket.

## Development

```
cd engine && npm ci && npm test
cd desktop && cmake --preset mingw && cmake --build --preset mingw && ctest --preset mingw
engine\engine.cmd start
desktop\build\mingw\scmixer.exe
```

Requirements: Node.js, SuperCollider 3.14.1 in `C:\Program Files\SuperCollider-3.14.1`, Qt 6.12.0 MinGW 64 in `C:\Qt`, direct ASIO driver or TimoxVasio.

## Licenses

SuperCollider is distributed under the GPL version 3 (`COPYING`, copied to the `supercollider` folder of the installation); its sources are published by the SuperCollider project (tag `Version-3.14.1` of github.com/supercollider/supercollider). Qt is used under the LGPL version 3.

## Releases

[Latest published version](https://github.com/timox/SCMixer/releases/latest) · [Automated checks](https://github.com/timox/SCMixer/actions/workflows/ci.yml) · [Build an installer](docs/workflows.md) · [Projects that inspired SCMixer](docs/design/projets-inspiration.md)
