# SCMixer

[Démarrer](docs/guide-demarrage.md) · [Carte des couloirs](docs/guide-couloirs.md) · [Renoise](docs/renoise-timoxvasio-scmixer.md) · [Mixxx](docs/mixxx-timoxvasio-scmixer.md) · [Mixxx et Renoise](docs/mixxx-renoise-scmixer.md) · [Galerie de captures réelles](docs/captures.md)

**SCMixer est une console de mixage et de traitement audio conçue d’abord pour Windows.** On y décrit les circuits sonores canaux par canaux en s'appuyant sur les bus supercollider et en affectant des traitements dsp ou vst3. Il s'agit donc d'une surcouche graphique qui permet de manipuler des définitions Supercollider en facilitant le routage.

SCMixer a d’abord été conçu pour router le son entre applications avec **TimoxVasio**. La branche de développement propose aussi **ASIO direct** et **WASAPI direct**, en mode partagé ou exclusif. Une version Linux avec **PipeWire** est testée sous Debian 13. [Choisir le mode audio](docs/asio-direct.md) · [Suivre les builds Linux](docs/workflows.md#installeurs-windows-et-linux-releaseyml)

**Une seule carte permet théoriquement de gèrer tous les traitements sonors.** Chaque couloir (*lane*) a un rôle. Le couloir d’**entrée** reçoit une source, le couloir de **transit** permet de traiter plusieurs signaux ensemble et le couloir de **sortie** les transmet au périphérique. Le transit est facultatif.

```mermaid
flowchart LR
    R["Entrée · Renoise"] --> T["Transit · Musique"]
    X["Entrée · Mixxx"] --> T
    T --> M["Sortie · Master"]
    P["Entrée · Micro"] --> M
    P --> C["Sortie · Cue"]
```

Centrez la carte sur **Renoise** pour régler ses effets. Dézoomez pour voir comment Renoise et Mixxx rejoignent **Musique**. Cliquez sur **Tout voir** pour ajuster la session à la fenêtre. [Naviguer sur la carte](docs/guide-couloirs.md#cadrer-plusieurs-couloirs)

[![Carte de session avec dix entrées, un transit et deux sorties](docs/images/scmixer-carte-session.png)](docs/images/scmixer-carte-session.png)

*Session simulée sur le banc Qt.* [Voir la même carte centrée sur Master](docs/images/scmixer-carte-master.png) · [Suivre le signal pas à pas](docs/guide-couloirs.md)

## Générer un outil audio autonome pour Windows

SCMixer permet de tester une chaîne audio, de l’enregistrer comme modèle, puis de la préparer pour un exécutable autonome. Le premier gabarit, **Mixer**, impose quatre entrées stéréo, deux sorties Master et Cue et six sondes. Il couvre un ensemble documenté de traitements et de réglages SuperCollider, sans plug-ins VST3. [Préparer une maquette portable](docs/preparer-une-maquette-portable.md)

LA compilation d'un modèle le fige en un écxécutable, en principe plus performant. LA génération du code s'appuis sur FaustCollision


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

**Exemple · quatre platines Mixxx.** Le portable reçoit les huit canaux des platines, traite chaque paire et produit les sorties Master et Cue. Il tourne sans installation de SuperCollider sur le poste de lecture. [Modèle de référence](experiments/qt-faust/portable/model.json) · [Guide du portable](docs/console-mixxx.md#compiler-une-console-windows-depuis-scmixer) · [Compilation Windows du modèle Mixxx](https://github.com/timox/SCMixer/actions/runs/50924805418)

Sur le banc Mixxx à six sondes et réglages fixes, le graphe C++ spécialisé a réduit d’environ 75 à 78 % le temps CPU du processus audio dans les deux configurations mesurées. Le résultat inclut le routage spécialisé, le précalcul de coefficients et les différences de télémétrie. [Protocole, chiffres et limites](experiments/qt-faust/README.md#mesures-du-banc-linux)

## SC-DSP · dictionnaire partagé (branche de développement)

[Parcours illustré de Renoise au Master et publication d’une variante DSP](docs/renoise-carte-et-dsp.md)

Les 26 effets de [SC-DSP 1.2.0](https://github.com/timox/SC-DSP/tree/6b90f2d451ba05dc8447a29c63b2f8fdec7ae1e1) sont embarqués et utilisables hors connexion. Merci à Fredrik Olofsson pour les six effets GFX (GPL) et à Mads Kjeldgaard pour les quatre adaptations de Sleet (GPLv3). Le [catalogue](https://github.com/timox/SC-DSP/blob/6b90f2d451ba05dc8447a29c63b2f8fdec7ae1e1/catalog.json) indique les sources originales et les licences. La version 1.1.0 ajoute neuf traitements SuperCollider, un trémolo et un filtre à trois formants inspirés de SuperDirt, ainsi que Cubic Drive adapté de Faust (Julius O. Smith III, [licence STK](engine/src/contract/STK-4.3.0.md)). La version 1.2.0 ajoute quatre traitements DJ : DJ EQ 4, DJ VCF, DJ Crossfader et DJ Monitor. Ce sont des [approximations numériques documentées](engine/README.md#traitements-dj). La version publique 0.2.28 embarque SC-DSP 1.1.0, avec 22 effets.


=>>> non vire ces exemples triop didatctiques

1. Ouvrez **Dictionnaire DSP** et cherchez `SC-DSP` pour parcourir les 26 fiches, même sans signal.
2. Dans **Couloirs → Bibliothèque**, cherchez `SC-DSP` et insérez par exemple **SC-DSP - Sleet DC** sur un couloir.
3. Sélectionnez la carte. Réglez `coef` dans l’inspecteur. La fiche DSP présente la formule, les arguments, leurs bornes, leur effet et la provenance. Chaque insertion conserve sa formule et ses réglages dans la session.

Pour l’API, utilisez le `variantId` et le `stage` de la bibliothèque de couloir. L’enveloppe de variante `source.lp` fournit les entrées, la sortie et le contournement. L’expression remplace entièrement le filtre natif. Les fiches sont indexées par `variant.def` sous `source.lp.scDsp` dans `GET /api/parameters`. L’import de scripts libres reste exclu. Pour actualiser le catalogue depuis les sources, exécutez `python3 sync.py --mixer ../SCMixer` dans SC-DSP puis régénérez les fixtures Qt.

**Niveau d’écoute** — Commencez à faible volume. Les filtres GFX conservent leurs gains initiaux de +3 ou +6 dB, avec une borne basse de −120 dB au lieu de −∞. Le RQ initial des filtres résonants est de 0,1. Surveillez les crêtes et gardez la fréquence de coupure sous la moitié de la fréquence d’échantillonnage.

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

## SCMixer pour Windows

[Télécharger SCMixer 0.2.28 pour Windows · version publique](https://github.com/timox/SCMixer/releases/tag/v0.2.28-windows) · [Installer les prérequis](#installation)

Dans **Couloirs**, suivez les paires entre la source et le Master. Le [guide des couloirs](docs/guide-couloirs.md) explique comment exporter une source fichier après le Master, vérifier la grille de tempo sur Cue et envoyer une horloge MIDI.

**Vous passez de 8 à 16 entrées ?** Si la demande augmente pendant l’attente de TimoxVasio, SCMixer 0.2.28 relance son serveur audio `scsynth`. [Régler les entrées 9–16 et reconnecter Mixxx](docs/guide-demarrage.md#inputs16).

### Fonctionnalités

- **Écrêteur franc ou doux.** Limitez les crêtes d’une piste et lisez la réduction en dB sur sa carte. Le suréchantillonnage ×2 facultatif réduit le repliement spectral et ajoute sept échantillons de retard.
- **Commande externe (*sidechain*).** Pour baisser la musique quand vous parlez, sélectionnez le micro dans l’inspecteur du compresseur d’entrée de la musique. La détection précède le fader et la sourdine du micro.
- **[Mesures par étape](engine/README.md#diagnostic-dun-couloir).** Comparez le spectre et le niveau RMS avant et après un effet. En mono et stéréo, les sondes affichent aussi la sonie en LUFS et une estimation du *True Peak*. La corrélation stéréo aide à repérer les oppositions de phase. Dans la branche de développement, vous pouvez aussi [enregistrer les mesures](docs/guide-couloirs.md#enregistrer-les-mesures), [comparer deux sondes](docs/guide-couloirs.md#comparer-deux-sondes) et établir un [bilan de qualité](docs/guide-couloirs.md#bilan-de-qualité-du-signal).
- **Protection du mix.** Un signal invalide sur une piste, notamment à la réactivation d’une bande du compresseur multibande, ne coupe plus les autres pistes sur le Master et la préécoute. Le filtre anti-DC à 5 Hz de l’étape **Entrée** élimine les décalages continus. Il est désactivé par défaut.
- **Réglages en direct.** Les potentiomètres restent manipulables pendant les réglages. L’inspecteur donne accès aux paramètres et à l’éditeur des effets VST3.

### Choisir le mode audio

Dans la branche de développement, ouvrez **Diagnostic → Moteur et journal**, arrêtez le moteur et sélectionnez le mode :

| Mode | Trajet du signal |
|---|---|
| **TimoxVasio** | Entre les applications et leurs périphériques via le routage TimoxVasio. |
| **ASIO direct** | Vers le pilote ASIO de l’interface, sans TimoxVasio. |
| **WASAPI direct** | Entre l’entrée et la sortie de la même interface Windows, en mode **Partagé** ou **Exclusif**, sans TimoxVasio. |

Enregistrez le périphérique choisi et démarrez le moteur. [Guide des modes audio](docs/asio-direct.md)

### Versions compatibles avec SCMixer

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

## Références graphiques et maquettes

[Projets d’inspiration : SIDbase, ZestBay, études et maquettes](docs/design/projets-inspiration.md).

## Carte des traitements

Ouvrez **Couloirs**. La bibliothèque et l’inspecteur utilisent les panneaux communs : redimensionnement par séparateur, repli par onglet latéral et détachement. Les boutons − / + / 100 % et Ctrl + molette règlent le zoom de la carte. Glisser le corps d’une carte change sa position visuelle dans son couloir. Glisser son icône vers un point **+** change l’ordre audio ; Alt et les flèches gauche/droite restent disponibles. Depuis la bibliothèque, déposer un traitement sur un point **+** autorisé ; un dépôt ailleurs ne modifie pas la chaîne.

Sur la carte d’un couloir, faites un clic droit sur une liaison pour choisir une action.

- **Ajouter depuis la bibliothèque… → Écrêteur · franc / doux** insère une étape contournée. Réglez son seuil dans l’inspecteur puis cliquez sur **Réactiver**. En mode **Doux**, **Début de saturation** indique la part du plafond en amplitude jusqu’à laquelle la courbe reste linéaire. Les nouvelles insertions proposent 80 % (environ 1,94 dB sous le plafond). Les anciennes sessions conservent 0 % (tanh dès les faibles niveaux). À 100 %, l’écrêtage est franc. Le retard du ×2 n’est pas compensé sur les chemins parallèles.
- **Spectre et mesures ici** place une sonde. Cliquez dessus pour lire les mesures détaillées. Pour localiser une coupure, placez une sonde de chaque côté du traitement suspect.

Une **source fichier** lit un WAV, un AIFF ou un FLAC comme n’importe quelle source, sans application externe : **+ Ajouter une source** → **Fichier audio**. [Lire un fichier audio](docs/guide-couloirs.md#5-lire-un-fichier-audio)

Le **Répartiteur parallèle · copie** envoie le signal entier à chaque branche. Il sert à mélanger une version très traitée d’un son avec sa version propre, avec un niveau par branche. [Mode d’emploi](docs/guide-couloirs.md#6-mélanger-une-version-traitée-et-une-version-propre)

L’**Enregistreur de fichier** enregistre en WAV le son d’un couloir à l’endroit choisi, sans le modifier. Dans **Couloirs**, [Rendu hors ligne](docs/guide-couloirs.md#rendre-un-fichier-hors-ligne) applique les traitements de la source choisie puis du Master à un fichier. Choisissez l’interpolation et la précision du WAV stéréo. Aucune lecture préalable ni bloc à placer. [Enregistrer le son d’un couloir](docs/guide-couloirs.md#7-enregistrer-le-son-dun-couloir)

Un répartiteur ouvre un sous-couloir par bande. Chaque bande possède ses traitements SC ou VST3 ; les branches rejoignent obligatoirement une somme avant la suite du couloir parent. Déplacer les cadres sur la carte conserve les envois et l’ordre des traitements. Les traitements de sortie sont des nœuds indépendants : les insertions ne sont plus limitées à l’après-écrêteur.

[Suivre le signal dans un couloir](docs/guide-couloirs.md) · [Comprendre l’ordre de traitement](docs/modele-traitement-audio.md)

## Traitements des sources

Dans **Couloirs**, les étapes **Passe-haut** et **Passe-bas** d’une source proposent les modèles simples SuperCollider `HPF` et `LPF`. Leur réglage est la fréquence de coupure. Dans **Égaliseur**, un double-clic sur la courbe pose un point (huit au plus, une bande par point). Chaque point prend l’une des formes cloche, coupe-bande, passe-bande, passe-haut, passe-bas (12 ou 24 dB/oct), plateau grave ou plateau aigu. La forme **Passe-bande (BPF)** conserve la région autour de la fréquence centrale et atténue les deux extrémités du spectre. Sa largeur se règle en octaves. Les points traitent le signal en série.

Dans **Ajouter un insert**, sélectionnez un effet dans la bibliothèque VST3 et choisissez les canaux de la source à traiter. Les autres canaux restent inchangés. [Détails sur l’extension VSTPlugin](docs/vst3/qualification-hote.md).

## Variables de SynthDef

Pour régler une formule sans la réécrire à chaque essai, ouvrez **Fiche DSP → Variantes** sur un modèle modifiable. Par exemple, pour doser la sortie d’un filtre à la main, procédez ainsi.

1. Cliquez sur **Créer une variante pour modifier**, puis sur **Ajouter une variable**.
2. Nommez-la `niveau`. Pour cet exemple, choisissez 0 comme minimum et 1 comme maximum et valeur par défaut.
3. Entourez la formule existante de parenthèses et ajoutez ` * niveau` à la fin. À 1, le résultat de la formule est inchangé. À 0, la formule produit du silence.
4. Cliquez sur **Vérifier**, puis **Enregistrer**. Choisissez la cible et appliquez la variante.
5. Réglez **niveau** dans les réglages de l’étape. Chaque instance conserve sa valeur dans la session et les presets. Modifier cette valeur laisse la définition de la bibliothèque intacte.

## Captures d’écran

La console réunit les sources, les niveaux Master/Cue et leurs contrôles :

[![Console SCMixer avec une source Renoise et le Master actifs](docs/images/scmixer-console.png)](docs/images/scmixer-console.png)

*Boucle réelle Renoise, reçue sur les entrées 1/2. Le Cue reste silencieux. Le manifeste de l’installation photographiée déclare 0.2.13 ; la galerie historique prend la 0.2.14 comme référence. [Provenance et limites des captures](docs/captures.md).*

Sur la carte du couloir de sortie **Master**, faites un clic droit sur **Égaliseur**, puis choisissez **Réglages…**. Les traits épais montrent la réponse mesurée de toute la chaîne pour le centre et les côtés. Les traits fins isolent la contribution théorique de chaque bande de l’égaliseur.

[![Réponse en fréquence du Master et réglage de la bande médium à 1 kHz](docs/images/scmixer-egaliseur-master.png)](docs/images/scmixer-egaliseur-master.png)

<details>
<summary>Voir aussi les traitements d’une source</summary>


![Couloir Renoise en trois bandes dans une version antérieure](docs/images/scmixer-renoise.png)

</details>

Dans **Mesures → Vue Master**, vérifiez les traitements actifs, le spectre du mix et les niveaux des sorties Master et Cue. Le trait plein de l’analyseur suit le spectre instantané. Le pointillé indique les crêtes maintenues.

[![Vue Master avec la chaîne de traitements, l’analyseur, les courbes de transfert et les niveaux de sortie](docs/images/scmixer-vue-master.png)](docs/images/scmixer-vue-master.png)

*Capture d’une boucle réelle Renoise. Le compresseur et le limiteur Master sont contournés, même si leurs courbes de transfert restent visibles. L’enregistrement est arrêté. Les valeurs sont celles de la session photographiée.*

Pour examiner une source, ouvrez **Mesures → Mesures par cible**. [Comparer l’onde avant et après les effets et lire le spectre du Master](docs/visualisation-onde.md).

Le journal montre l’inventaire audio détecté par SuperCollider pendant le démarrage :

![Journal SCMixer](docs/images/scmixer-log.png)

## Installation

1. Pour le [pilote ASIO direct](docs/asio-direct.md), passez à l’étape 2. Pour relier plusieurs applications, installez [TimoxVasio 1.16.4](https://github.com/timox/TimoxVasio/releases/tag/v1.16.4) avec son pilote ASIO virtuel. [Configurez la sortie audio](https://github.com/timox/TimoxVasio/blob/v1.16.4/README.md) via le pilote ASIO de la carte ou un pont WASAPI. Les options TimoxConsole et SDK sont facultatives.
2. Téléchargez [SCMixer-0.2.28-Windows-Setup.exe](https://github.com/timox/SCMixer/releases/download/v0.2.28-windows/SCMixer-0.2.28-Windows-Setup.exe) et vérifiez son empreinte dans le fichier [SHA256SUMS.txt](https://github.com/timox/SCMixer/releases/download/v0.2.28-windows/SHA256SUMS.txt) avant de le lancer. L’installeur inclut SuperCollider 3.14.1 et VSTPlugin 0.6.2.
3. Si Node.js 22 ou supérieur manque, acceptez le téléchargement de Node.js 24 LTS proposé par l’assistant. Conservez « Add to PATH ». Hors connexion ou en ligne de commande, installez [Node.js](https://nodejs.org/fr/download) au préalable.

Les sessions, presets et journaux restent dans `%LOCALAPPDATA%\SCMixer` après désinstallation. **Avant de mettre à niveau une ancienne installation, sauvegardez ce dossier.** À la lecture, le moteur supprime sans migration les [sessions de format antérieur à 5 et les presets de format antérieur à 3](engine/README.md#données).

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

[Télécharger la dernière version publiée](https://github.com/timox/SCMixer/releases/latest) · [Consulter les vérifications automatisées](https://github.com/timox/SCMixer/actions/workflows/ci.yml) · [Construire un installeur](docs/workflows.md)

### Mixxx en mixage externe

1. Dans Mixxx, choisir le mixage externe et affecter les platines 1 à 4 aux paires 1–2, 3–4, 5–6 et 7–8. Acheminer séparément ces huit canaux vers les entrées correspondantes de SCMixer. Éviter un second trajet direct au Master.
2. Choisir les sorties Master et Cue dans SCMixer. Dans **Session**, cliquer sur **Créer le modèle de départ Mixxx**. Le modèle garde ces sorties. Cette création laisse le mix en cours intact.
3. Baisser le niveau d’écoute avant de confirmer **Appliquer**. Les quatre faders démarrent à 0 dB et la somme peut saturer. Tester une platine à la fois, puis les quatre ensemble.
4. Ajuster les cartes dans **Couloirs**. Pour conserver le résultat, donner un nom et choisir **Enregistrer comme modèle**. Le modèle conserve les sondes de la carte, le mode spectre ou spectrogramme, les canaux et les indicateurs affichés. Les mesures repartent à zéro au rappel. Les anciens modèles sans ces informations laissent les sondes locales en place. L’application remplace la session et rétablit aussi les destinations physiques, y compris les déconnexions. Si la paire manque, vérifier le routage TimoxVasio. **Sauvegarder la session** conserve le fonctionnement des presets classiques, qui laissent les destinations physiques actuelles en place au rappel.

Chaque platine reçoit DJ EQ 4 neutre puis DJ VCF contourné. Le Cue est à zéro et suit le volume de la voie une fois ouvert. Le crossfader est sans affectation. DJ Crossfader et DJ Monitor sont des gains par branche disponibles en bibliothèque. Le modèle ne lie pas leurs commandes et ne fournit ni préécoute indépendante du fader ni deux filtres partagés. Il ne configure pas Mixxx ou son contrôleur. Les traitements sont des approximations numériques [documentées et testées séparément](https://github.com/timox/SC-DSP/blob/f391f7b543b6db098a3f8578ec3b7834394a93e7/DJ.md). Aucune équivalence sonore avec une Xone:92 matérielle n’a été mesurée.

[Guide des quatre platines, du rappel et de l’API](docs/mixxx-timoxvasio-scmixer.md#mixage-externe-sur-quatre-platines) · [Étude comparative DJM-600](docs/essai-djm600.md)
