# SCMixer

[Get started](docs/guide-demarrage.md) · [Lane map](docs/guide-couloirs.md) · [Processing](docs/traitements.md) · [Screenshots](docs/captures.md) · [All documentation](docs/README.md)

**SCMixer is an audio mixing and processing console designed primarily for Windows.** You describe audio circuits channel by channel, building on SuperCollider buses and assigning DSP or VST3 processing to them. It is therefore a graphical layer for manipulating SuperCollider definitions that makes routing easier.

[**Download SCMixer 0.2.44 for Windows**](https://github.com/timox/SCMixer/releases/tag/v0.2.44-windows-linux)

**Linux · PipeWire** — On Debian 13 or Ubuntu 26.04 amd64, [enable stable APT](https://timox.github.io/apt/), then run `sudo apt update` and `sudo apt install scmixer`. [Dependencies and manual installation](installer/linux/README.md)

## Usage

**In theory, a single map can handle all audio processing.** Each lane has a role. The **input** lane receives a source, the **transit** lane lets you process several signals together and the **output** lane sends them to the device. The transit lane is optional.

```mermaid
flowchart LR
    R["Input · Renoise"] --> T["Transit · Music"]
    X["Input · Mixxx"] --> T
    T --> M["Output · Master"]
    P["Input · Mic"] --> M
    P --> C["Output · Cue"]
```

[![Session map with ten inputs, one transit lane and two outputs](docs/images/scmixer-carte-session.png)](docs/images/scmixer-carte-session.png)

*Session simulated on the Qt test bench.*

Inputs keep the sources separate. Four Mixxx decks occupy four lanes, each with its own compressor, and come together on the Master. [One compressor per deck](docs/mixxx-timoxvasio-scmixer.md#un-compresseur-par-platine)

The transit lane groups them. Renoise and Mixxx go through the same compressor in **Music**, without affecting the mic.

A lane can split into branches, then bring them back together. On this principle you can simulate [parallel compression](docs/guide-couloirs.md#6-compression-parallèle)

Probes are placed on the map’s connections. Placed before and after an effect, they show whether it saturates.

SCMixer was first designed to route audio between applications with [TimoxVasio](https://github.com/timox/TimoxVasio), which brings Mixxx and Renoise in on separate inputs. Version 0.2.44 also works without it, in **direct ASIO** or **direct WASAPI**. A Linux version with **PipeWire** is tested on Debian 13 and Ubuntu 26.04. [Audio modes](docs/asio-direct.md)

## Build a standalone Windows module · experimental

Design a control surface for a saved model. For example, expose the filter frequency of the four decks and lock technical settings. Each source lane becomes one strip. Buses and outputs follow the model.

Choose **Session → Enregistrer comme modèle → Préparer la maquette…**. Save the layout, then export the validated JSON or start the GitHub Actions build from the editor. Extract the entire archive. The Windows x64 application runs without SCMixer or SuperCollider. FaustCollision translation is experimental. Check audio and CPU load on your machine before a show.

From version 0.2.45, the editor also lets you:

- set the value of a locked setting without changing the model or its sound;
- choose colour palettes, control sizes and positions, label font sizes and ten knob styles;
- detach the control surface into its own window;
- enter the GitHub token in **Exporter → Réglages GitHub…**

[![Layout editor: structure, properties of a setting and the module surface](docs/images/editeur-maquette-selection.png)](docs/preparer-une-maquette-portable.md)

[Build guide in French](docs/preparer-une-maquette-portable.md) · [Interactive example](https://timox.github.io/scmixer/module/) · [Linux measurements and limitations](experiments/qt-faust/README.md#mesures-du-banc-linux)

## SC-DSP · shared dictionary

SCMixer bundles the 41 effects of [SC-DSP 1.4.1](https://github.com/timox/SC-DSP): filters, dynamics, saturation, modulation and DJ processing. The five [Mix 3](https://timox.github.io/sc-dsp/#mix3) EQs smooth controls over 12 ms. Thanks to Fredrik Olofsson (GFX) and Mads Kjeldgaard (Sleet), several of whose effects are adapted here. [Sources and licenses](https://github.com/timox/SC-DSP/blob/b84defb88763aaeb477c13e8011ffcda027d2548/catalog.json)

## Installation

The Windows installer contains SuperCollider and offers Node.js if it is missing. TimoxVasio is installed separately. [Installation guide](docs/guide-demarrage.md) · [Checksums](https://github.com/timox/SCMixer/releases/download/v0.2.44-windows-linux/SHA256SUMS.txt)

**Before upgrading, back up `%LOCALAPPDATA%\SCMixer`.** Sessions and presets in formats that are too old are deleted when read. [Affected formats](engine/README.md#données)

## Versions compatible with SCMixer

| Component | Version and role |
|---|---|
| [TimoxVasio 1.16.4](https://github.com/timox/TimoxVasio/releases/tag/v1.16.4) | **Optional in direct mode.** Latest public version, for routing between applications. The minimum is **1.3.5 with API 2.0**. If your audio interface has no ASIO driver, the TimoxVasio assistant lets you test a Windows output before creating the main WASAPI bridge. |
| [SC-VST 1.2.4](https://github.com/timox/SC-VST/releases/tag/v1.2.4) | **Optional.** To process a track in Renoise or Live, **Timox SC FX Direct** works without TimoxVasio. For routing between applications, **TimoxVasio SC FX** requires TimoxVasio **1.3.5 or later**, API 2.0 and transport v10. |

SCMixer includes SuperCollider. Both SC-VST effects require a separate installation of **SuperCollider 3.14.1 x64**.

## Architecture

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
