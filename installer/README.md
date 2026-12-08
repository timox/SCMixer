# Installateur et releases

Installateur Windows construit avec Qt Installer Framework : interface Qt, service moteur et SuperCollider 3.14.1 embarqué.

```mermaid
flowchart LR
    REL["release.ps1 -Version X.Y.Z"] --> TESTS["npm test<br/>ctest"]
    TESTS --> BUILD["build-installer.ps1"]
    BUILD --> SETUP["dist/Setup.exe<br/>+ UpdateRepo.zip<br/>+ Silent.cmd"]
    SETUP --> TAG["étiquette vX.Y.Z"]
    TAG --> GH["release GitHub<br/>(gh release create)"]
```

## Paquets

| Paquet | Dossier installé | Contenu |
|---|---|---|
| `fr.scmixer.desktop` | `desktop\` | `scmixer.exe` et ses bibliothèques Qt (windeployqt), raccourcis directs vers « SCMixer » (menu Démarrer et bureau) |
| `fr.scmixer.engine` | `engine\` | service Node.js (`src`, `sc`, `tools`, `engine.cmd`, `openapi.yaml`) et dépendances de production |
| `fr.scmixer.supercollider` | `supercollider\` | `sclang.exe`, `scsynth.exe`, DLL, plug-ins Qt chargés par sclang, `SCClassLibrary`, `plugins`, `COPYING` |

Prérequis vérifiés au lancement de l'installateur (`config/controlscript.qs`) : Node.js 22 ou plus récent, et la clé `HKLM\SOFTWARE\ASIO\TimoxVasio`. Si Node.js manque ou est trop ancien, le setup propose de télécharger l'installateur officiel Node.js 26.14.0 LTS (`nodejs.org`), vérifie sa somme SHA-256 avec `certutil` et le lance avec `msiexec`. Windows demande alors l'autorisation administrateur. Un prérequis toujours absent arrête l'installation avec un message. Pour changer de version de Node.js, mettre à jour `NODE_VERSION` et `NODE_SHA256` d'après le fichier `SHASUMS256.txt` de la version choisie.

L'interface Qt démarre directement le service moteur avec Node.js et le SuperCollider embarqué. Un service déjà actif est conservé. La désinstallation arrête le service inscrit par le moteur (`engine.cmd stop`). Les données de `%LOCALAPPDATA%\SCMixer` sont conservées.

## Installation et désinstallation silencieuses

Le fichier `SCMixer-<version>-Silent.cmd` et le dépôt `SCMixer-<version>-UpdateRepo.zip` sont livrés à côté du setup. Le helper vérifie que `scmixer.exe` est fermé, Node.js 22+ et TimoxVasio sont présents. Pour une installation existante, il met à jour les paquets Desktop et Engine via le Maintenance Tool et le dépôt local ; il ne purge pas l'installation. Pour une nouvelle installation, il lance le setup hors ligne. En cas d'échec, le code retour et le journal IFW restent disponibles dans `%TEMP%`. Le helper s'appuie sur `cmd`, `node`, `reg`, `tar.exe` (Windows) et l'outil IFW ; il n'appelle pas PowerShell.

```cmd
SCMixer-<version>-Silent.cmd
SCMixer-<version>-Silent.cmd "D:\Applications\SCMixer"
"C:\Program Files\SCMixer\Desinstaller-SCMixer.exe" --confirm-command purge
```

## Mise à jour depuis le setup graphique

Fermer SCMixer, placer `SCMixer-<version>-Setup.exe` et `SCMixer-<version>-UpdateRepo.zip` dans le même dossier, puis ouvrir le setup. Sur la page de choix du dossier, l’assistant propose de mettre à jour l’installation qu’il détecte. Si tu choisis un autre dossier qui contient déjà SCMixer, le lien **Mettre à jour SCMixer** ouvre la même confirmation. Pour une installation neuve, le setup s’utilise seul.

Après confirmation, l’outil de maintenance applique le dépôt local dans le dossier sélectionné. Les sessions `%LOCALAPPDATA%\SCMixer` restent hors du dossier programme et sont conservées. En cas d’échec, la boîte de dialogue indique le chemin du journal de mise à jour dans `%TEMP%`. [CLI Qt Installer Framework](https://doc.qt.io/qtinstallerframework/ifw-cli.html)

PowerShell est uniquement un outil de construction/publication pour les développeurs ; il n'est pas requis pour installer, mettre à jour ou désinstaller SCMixer. Le moteur utilise encore Windows PowerShell fourni par Windows pour certaines vérifications de processus après son lancement.

## Construire

Prérequis : Qt 6.12.0 MinGW 64 et Qt Installer Framework (`C:\Qt\MaintenanceTool.exe`), Node.js, SuperCollider 3.14.1 dans `C:\Program Files\SuperCollider-3.14.1`.

```
powershell -ExecutionPolicy Bypass -File installer\build-installer.ps1 -Version X.Y.Z
```

Résultat : `installer\dist\SCMixer-X.Y.Z-Setup.exe`, `SCMixer-X.Y.Z-UpdateRepo.zip` et `SCMixer-X.Y.Z-Silent.cmd`. Le staging est temporaire ; les builds existants sont conservés et le script refuse d'écraser un artefact de même version.

## Publier une release

```
powershell -ExecutionPolicy Bypass -File installer\release.ps1 -Version X.Y.Z
```

Le script refuse de publier hors de `main`, avec des modifications non commitées, un `main` différent de `origin/main` ou une étiquette existante. Il exécute les tests, construit les artefacts, crée et pousse l'étiquette `vX.Y.Z`, puis publie le setup et sa commande silencieuse en pièces jointes (`gh`, compte authentifié).
