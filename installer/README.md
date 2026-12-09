# Installateur et releases

Installateur Windows construit avec Qt Installer Framework : interface Qt, service moteur et SuperCollider 3.14.1 embarqué.

```mermaid
flowchart LR
    REL["release.ps1 -Version X.Y.Z"] --> TESTS["npm test<br/>ctest"]
    TESTS --> BUILD["build-installer.ps1"]
    BUILD --> SETUP["dist/Setup.exe"]
    SETUP --> TAG["étiquette vX.Y.Z"]
    TAG --> GH["release GitHub<br/>(gh release create)"]
```

## Paquets

| Paquet | Dossier installé | Contenu |
|---|---|---|
| `fr.scmixer.desktop` | `desktop\` | `scmixer.exe` et ses bibliothèques Qt (windeployqt), raccourcis directs vers « SCMixer » (menu Démarrer et bureau) |
| `fr.scmixer.engine` | `engine\` | service Node.js (`src`, `sc`, `tools`, `engine.cmd`, `openapi.yaml`) et dépendances de production |
| `fr.scmixer.supercollider` | `supercollider\` | `sclang.exe`, `scsynth.exe`, DLL, plug-ins Qt chargés par sclang, `SCClassLibrary`, `plugins`, `COPYING` |

Prérequis vérifiés au lancement de l'installateur (`config/controlscript.qs`) : `node --version` et la clé `HKLM\SOFTWARE\ASIO\TimoxVasio`. Un prérequis absent arrête l'installation avec un message.

L'interface Qt démarre directement le service moteur avec Node.js et le SuperCollider embarqué. Le lanceur vérifie que le processus actif appartient à cette installation et à cette version avant de connecter l’interface. La désinstallation arrête le service inscrit par le moteur (`engine.cmd stop`). Les données de `%LOCALAPPDATA%\SCMixer` sont conservées.

## Installer ou mettre à jour

Ouvrir `SCMixer-<version>-Setup.exe`. Ce fichier contient les paquets nécessaires aux installations neuves et aux mises à jour hors ligne. L’alpha met à jour SCMixer dans son dossier habituel et installe tous les composants. La mise à jour retire l’ancienne édition parallèle du dossier SCMixer Alpha au moyen de son propre désinstalleur. Le setup compare les versions des trois composants dans `components.xml`. À version identique, il propose « Réparer SCMixer » : l'installation en place est retirée par son outil de maintenance (`purge`), puis l'assistant réinstalle dans le même dossier. Les sessions de `%LOCALAPPDATA%\SCMixer` sont conservées. Pour une mise à jour, fermer SCMixer et confirmer. Les données de session sont conservées.

## Construire

Prérequis : Qt 6.12.0 MinGW 64 et Qt Installer Framework (`C:\Qt\MaintenanceTool.exe`), Node.js, SuperCollider 3.14.1 dans `C:\Program Files\SuperCollider-3.14.1`.

```
powershell -ExecutionPolicy Bypass -File installer\build-installer.ps1 -Version X.Y.Z
```

Résultat : `installer\dist\SCMixer-X.Y.Z-Setup.exe`. Le staging est temporaire ; les builds existants sont conservés et le script refuse d'écraser un artefact de même version.

## Publier une release

```
powershell -ExecutionPolicy Bypass -File installer\release.ps1 -Version X.Y.Z
```

Le script refuse de publier hors de `main`, avec des modifications non commitées, un `main` différent de `origin/main` ou une étiquette existante. Il exécute les tests, construit les artefacts, crée et pousse l'étiquette `vX.Y.Z`, puis publie le setup en pièce jointe (`gh`, compte authentifié).

Depuis GitHub : Actions › Release › Run workflow sur `main`, saisir `X.Y.Z` (case « Préversion » pour une alpha). Le workflow assemble le setup (Qt de MSYS2, ses DLL embarquées), crée l'étiquette et publie la release, sans relancer les tests (ceux de `ci.yml` suffisent). Une PR qui touche `installer/` fait un essai à blanc, avec le setup en artefact.
