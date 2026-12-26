# SCMixer pour Debian, Ubuntu et PipeWire

Version expérimentale pour Linux x86-64. La session graphique doit utiliser PipeWire. Le paquet installe le client Qt et le moteur Node. APT fournit Qt, Node.js, SuperCollider et la compatibilité JACK depuis les dépôts de la distribution.

## Installer la version publiée

Sur Debian 13 ou Ubuntu 26.04 amd64, [vérifiez la clé et ajoutez la source APT stable](https://timox.github.io/apt/). Le canal unstable est facultatif et donne accès aux brouillons.

```sh
sudo apt update
apt policy scmixer
sudo apt install scmixer
scmixer --check-qml
```

Lancez ensuite `scmixer` dans votre session utilisateur. Pour une installation manuelle, prenez le paquet de votre distribution et `SHA256SUMS` sur la [release 0.2.44](https://github.com/timox/SCMixer/releases/tag/v0.2.44-windows-linux).

## Distributions prises en charge

Le paquet exige Qt 6.8 ou plus récent et Node.js 20.10 ou plus récent.

| Distribution | Qt | Node.js | État |
| --- | --- | --- | --- |
| Debian 13 « trixie » | 6.8 | 20.19 | vérifiée par la CI |
| Ubuntu 26.04 LTS | 6.10 | 22 | vérifiée par la CI |
| Ubuntu 25.04 et 25.10 | 6.8 et 6.9 | 20.18 et 20.19 | essayées le 23 décembre 2026, versions en fin de support |
| Ubuntu 24.04 LTS | 6.4 | 18.19 | non prise en charge : APT refuse l’installation |

Pour chaque distribution vérifiée, la CI installe le paquet dans un conteneur propre. Elle charge la fenêtre sans écran, puis démarre le moteur sous PipeWire par l’API. Elle vérifie ensuite les ports JACK et l’arrêt de scsynth à la fermeture.

## Installation

Pour construire une version précise dans GitHub Actions, ouvrir **Versions Windows et Linux (manuel)**, choisir **Run workflow**, la branche et **Linux** ou **Windows et Linux**, puis saisir la version `X.Y.Z`. Chaque distribution a son paquet, construit et vérifié dans cette distribution : `SCMixer-X.Y.Z-debian13-amd64.deb` dans **SCMixer-X.Y.Z-Linux-Debian13-amd64**, `SCMixer-X.Y.Z-ubuntu26.04-amd64.deb` dans **SCMixer-X.Y.Z-Linux-Ubuntu26.04-amd64**. Installer celui de sa distribution. Laisser `draft_release` décoché pour obtenir uniquement les artefacts.

Pour une compilation de test (version 0.0.0), ouvrir **Linux (Debian 13 et Ubuntu 26.04)**, choisir la compilation de la branche et télécharger **SCMixer-0.0.0-Linux-Debian13-amd64** ou **SCMixer-0.0.0-Linux-Ubuntu26.04-amd64** avec un compte GitHub connecté. Extraire le ZIP puis vérifier le paquet avec `sha256sum -c SHA256SUMS`.

Depuis le dossier du paquet, exécuter `sudo apt install ./SCMixer-X.Y.Z-debian13-amd64.deb` (ou `SCMixer-X.Y.Z-ubuntu26.04-amd64.deb`). Lancer ensuite `scmixer` sans sudo : sclang refuse de démarrer sous root. Pour vérifier seulement le chargement de la fenêtre, utiliser `scmixer --check-qml`.

## Premier signal

1. Dans Mixage, ajouter une source stéréo sur les entrées 1 et 2. Dans Moteur, cliquer sur Démarrer si le moteur est arrêté.
2. Ouvrir qpwgraph ou Helvum. Relier la sortie gauche et droite du lecteur aux ports `SCMixer:in_1` et `SCMixer:in_2`.
3. Vérifier les destinations de Master. Pour les canaux 1 et 2, relier `SCMixer:out_1` et `SCMixer:out_2` à la sortie d’écoute. Commencer à faible volume. Éviter de renvoyer le signal de sortie dans sa propre entrée.
4. Si nécessaire, couper la liaison directe du lecteur vers les enceintes pour éviter de doubler le son.

SCMixer laisse les branchements externes à PipeWire. Vérifier les liens après un redémarrage ou un ajout d’entrées. L’horloge est lue au démarrage. Relancer le moteur après un changement de fréquence. La session est dans `~/.local/share/scmixer` (ou `$XDG_DATA_HOME/scmixer`), les prises dans `~/Music/SCMixer`. Fermer SCMixer arrête son moteur. L’API utilise la boucle locale sur le port 3100. Un autre scsynth actif peut empêcher le lancement.

Le module FaustRMS Windows est absent du paquet. VSTPlugin 0.6.2 est compilé pour les effets VST3 Linux x86-64. Les paquets timox-sc-probe, timox-sc-analyzer et timox-sc-fx-direct sont recommandés et disponibles séparément dans le canal APT unstable. Dans VST3, relancez l’analyse des dossiers puis choisissez un insert stéréo. Les éditeurs utilisent X11 ou XWayland. Pour la désinstallation, utiliser `sudo apt remove scmixer`. Les sessions personnelles sont conservées.

## Compilation depuis le dépôt

Installer avec APT `build-essential cmake ninja-build qt6-base-dev qt6-declarative-dev qt6-websockets-dev libgl-dev nodejs npm`, puis lancer `installer/linux/build-deb.sh`. Le paquet est produit dans `desktop/build/linux`. La compilation et le téléchargement des dépendances npm s’effectuent sans sudo.

### Tests du moteur sous Linux

Avec Node.js 22 ou 24, les paquets `supercollider-language`, `supercollider-server` et un serveur JACK de test à 48 kHz, lancer depuis la racine du dépôt

```sh
cd engine
npm ci
QT_QPA_PLATFORM=offscreen SCMIXER_TEST_AUDIO_DEVICE=SCMixerTest npm test
```

Dans une session isolée sans matériel audio, lancer au préalable `jackd -r -d dummy -r 48000 -p 256` dans un autre terminal. Les tests exécutent réellement scsynth, y compris le contrôle de continuité des fenêtres pré/post. Pour une installation de SuperCollider hors de la distribution, préciser `SCLANG_PATH`, `SCSYNTH_PATH`, `SCMIXER_SC_CLASSLIB` et `SCMIXER_SC_PLUGINS`, et placer le dossier des exécutables sur le PATH.
