# SCMixer

**SCMixer est une console de mixage pour Windows.** Elle permet de régler le volume et les effets de plusieurs sources séparément, puis de choisir ce que le public entend et ce que vous écoutez au casque.

### Exemple · préparer le prochain morceau au casque

Pendant que Mixxx diffuse un morceau dans la salle, vous voulez écouter une boucle créée dans Renoise avant de l’ajouter au mix. **TimoxVasio** amène les deux sons sur des entrées séparées. Dans **SCMixer**, envoyez la boucle uniquement vers la préécoute (Cue), puis vers le mix principal (Master) quand vous êtes prêt.

```mermaid
flowchart LR
    A["Mixxx · morceau"] --> T["TimoxVasio"]
    B["Renoise · boucle"] --> T
    T -->|Morceau| M["SCMixer · Master"]
    T -->|Boucle| C["SCMixer · Cue"]
    M --> S["Enceintes"]
    C --> H["Casque"]
```

Ce montage nécessite deux sorties indépendantes pour les enceintes et le casque. Pour traiter une piste directement dans Renoise, vous pouvez aussi utiliser les effets **SC-VST**.

## Dans la version de développement

- **Écrêter une piste**. Dans Traitements → Couloirs, faites un clic droit sur une liaison de Renoise ou d’une autre source et choisissez **Ajouter ici depuis la bibliothèque… → Écrêteur · franc / doux**. L’étape est contournée à l’insertion. Dans l’inspecteur, réglez le seuil puis cliquez sur **Réactiver**. La carte indique la réduction de crête. Le mode doux arrondit les transitoires. Le ×2 réduit le repliement spectral et ajoute sept échantillons de retard sans compensation des chemins parallèles.
- **Faire baisser la musique quand vous parlez**. Dans la carte des couloirs, sélectionnez le compresseur d’entrée de la musique et ouvrez son inspecteur. Choisissez le micro comme commande, rendez le compresseur actif et réglez le seuil. Le volume et la sourdine du micro ne changent pas la détection. Pour revenir au fonctionnement habituel, choisissez « Détection interne ».
- **Repérer une coupure**. Faites un clic droit sur les liaisons avant et après le traitement, puis choisissez « Mesurer le spectre ici ». Cliquez sur chaque sonde pour comparer les niveaux, la sonie et les anomalies. Si le vumètre bouge sans son audible, vérifiez le décalage continu. Le filtre anti-DC à 5 Hz se trouve dans Entrée et reste désactivé par défaut.

## [SCMixer 0.2.7](https://github.com/timox/SCMixer/releases/tag/v0.2.7)

- **VST3** — Appliquez un effet stéréo aux canaux 3 et 4 d’une source à quatre canaux, par exemple. Le catalogue conserve les entrées et sorties détectées et signale la fin de chaque analyse.
- **Quitter** (Ctrl+Q) — Vous pouvez enregistrer un preset avant de fermer la console. Fermer SCMixer laisse tourner un service lancé séparément.

### Versions compatibles

| Composant | Version et rôle |
|---|---|
| [TimoxVasio 1.3.10](https://github.com/timox/TimoxVasio/releases/tag/v1.3.10) | **Requis.** Utilisez la version 1.3.10. SCMixer 0.2.7 prend en charge TimoxVasio à partir de la version 1.3.5 avec l’API 2.0. |
| [SC-VST 1.2.4](https://github.com/timox/SC-VST/releases/tag/v1.2.4) | **Facultatif.** Pour le routage entre applications, **TimoxVasio SC FX** requiert TimoxVasio 1.3.5 ou supérieur avec l’API 2.0 et le transport v10. **Timox SC FX Direct** fonctionne sans TimoxVasio. |

Les deux effets SC-VST nécessitent une installation séparée de SuperCollider 3.14.1 x64. Si vous avez TimoxVasio 1.3.10, inutile de réinstaller la 1.3.5 proposée par SC FX.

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

Dans **Ajouter un insert**, sélectionnez un effet dans la bibliothèque VST3 et choisissez les canaux de la source à traiter. Les autres canaux restent inchangés. [Détails sur l’extension VSTPlugin](docs/vst3/qualification-hote.md).

## Captures d’écran

La console réunit les sources, les niveaux Master/Cue et leurs contrôles :

![Console SCMixer](docs/images/scmixer-console.png)

Les chaînes de traitement affichent les graphes et réglages de la source sélectionnée :

![Traitements SCMixer](docs/images/scmixer-processing.png)

Dans l’onglet Mesures, le panneau Spectre Master affiche les niveaux par tiers d’octave en M/S ou G/D. « Démarrer l’analyse » et « Arrêter l’analyse » commandent l’acquisition. Le chevron replie ou déplie le graphique pendant la mesure.

Le journal montre l’inventaire audio détecté par SuperCollider pendant le démarrage :

![Journal SCMixer](docs/images/scmixer-log.png)

## Installation

1. Installez **Node.js 22 ou plus récent** dans le `PATH` et **TimoxVasio** avec son pilote ASIO. Configurez le moteur audio de TimoxVasio.
2. Exécutez [SCMixer-0.2.7-Setup.exe](https://github.com/timox/SCMixer/releases/download/v0.2.7/SCMixer-0.2.7-Setup.exe). L’installeur inclut SuperCollider 3.14.1 et VSTPlugin 0.6.2.

Les sessions, presets et journaux restent dans `%LOCALAPPDATA%\SCMixer`, y compris après désinstallation.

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

Consultez [l’historique de la migration vers l’API 2.0](docs/ETAT-SCMIXER.md). Le [workflow manuel](docs/workflows.md) construit un installeur téléchargeable dans les artefacts GitHub et peut créer une release en brouillon.

État des validations et travaux : [suivi vérifié](docs/etat-travaux.md).
