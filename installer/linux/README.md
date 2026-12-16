# SCMixer pour Debian 13 et PipeWire

Version expérimentale pour Linux x86-64. La session graphique doit utiliser PipeWire. Le paquet installe le client Qt et le moteur Node. APT fournit SuperCollider et la compatibilité JACK.

## Installation

Pour construire une version précise dans GitHub Actions, ouvrir **Installeurs Windows et Linux (manuel)**, choisir **Run workflow**, la branche et **Linux** ou **Windows et Linux**, puis saisir la version `X.Y.Z`. Le paquet `SCMixer-X.Y.Z-Linux-amd64.deb` est inclus dans **SCMixer-Linux-Debian13-amd64**. Laisser `draft_release` décoché pour obtenir uniquement les artefacts.

Pour une compilation de test, ouvrir **SCMixer Linux**, choisir la compilation de la branche et télécharger **SCMixer-Linux-Debian13-amd64** avec un compte GitHub connecté. Extraire le ZIP puis vérifier le paquet avec `sha256sum -c SHA256SUMS`.

Depuis le dossier du paquet, exécuter `sudo apt install ./SCMixer-0.1.0~pipewire1-Linux-amd64.deb`. Lancer ensuite `scmixer` sans sudo. Pour vérifier seulement le chargement de la fenêtre, utiliser `scmixer --check-qml`.

## Premier signal

1. Dans Mixage, ajouter une source stéréo sur les entrées 1 et 2. Dans Moteur, cliquer sur Démarrer si le moteur est arrêté.
2. Ouvrir qpwgraph ou Helvum. Relier la sortie gauche et droite du lecteur aux ports `SCMixer:in_1` et `SCMixer:in_2`.
3. Vérifier les destinations de Master. Pour les canaux 1 et 2, relier `SCMixer:out_1` et `SCMixer:out_2` à la sortie d’écoute. Commencer à faible volume. Éviter de renvoyer le signal de sortie dans sa propre entrée.
4. Si nécessaire, couper la liaison directe du lecteur vers les enceintes pour éviter de doubler le son.

SCMixer laisse les branchements externes à PipeWire. Vérifier les liens après un redémarrage ou un ajout d’entrées. L’horloge est lue au démarrage. Relancer le moteur après un changement de fréquence. La session est dans `~/.local/share/scmixer` (ou `$XDG_DATA_HOME/scmixer`), les prises dans `~/Music/SCMixer`. Fermer SCMixer arrête son moteur. L’API utilise la boucle locale sur le port 3100. Un autre scsynth actif peut empêcher le lancement.

Le module FaustRMS Windows est absent du paquet et les VST3 ne sont pas validés. Pour la désinstallation, utiliser `sudo apt remove scmixer`. Les sessions personnelles sont conservées.

## Compilation depuis le dépôt

Installer avec APT `build-essential cmake ninja-build qt6-base-dev qt6-declarative-dev qt6-websockets-dev libgl-dev nodejs npm`, puis lancer `installer/linux/build-deb.sh`. Le paquet est produit dans `desktop/build/linux`. La compilation et le téléchargement des dépendances npm s’effectuent sans sudo.
