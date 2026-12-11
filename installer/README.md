# Installateur et releases

Installateur Windows construit avec Qt Installer Framework : interface Qt, service moteur et SuperCollider 3.14.1 et VSTPlugin 0.6.2 embarqués.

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

VSTPlugin est acquis depuis l’archive officielle 0.6.2 avec SHA-256 `778767c62f6d1340826fdb9e79d1f623e15104dfa0ba1d6b9c3a5d9ad376a3ef`. Le build et le workflow vérifient l’archive avant extraction, puis les fichiers copiés. Classes, UGen, auxiliaire et licence sont installés sous `engine/vendor/VSTPlugin`. Une distribution locale explicite reste possible avec `-VstExtension` ou `SCMIXER_VST_EXTENSION`.

Résultat : `installer\dist\SCMixer-X.Y.Z-Setup.exe`. Le staging est temporaire ; les builds existants sont conservés et le script refuse d'écraser un artefact de même version.

## Publier une release

```
powershell -ExecutionPolicy Bypass -File installer\release.ps1 -Version X.Y.Z
```

Le script refuse de publier hors de `main`, avec des modifications non commitées, un `main` différent de `origin/main` ou une étiquette existante. Il exécute les tests, construit les artefacts, crée et pousse l'étiquette `vX.Y.Z`, puis publie le setup en pièce jointe (`gh`, compte authentifié).

Depuis GitHub : Actions › **Installeur Windows (manuel)** › Run workflow sur `main`, saisir `X.Y.Z`. Les livrables sont déposés en artefact ; `draft_release` crée un brouillon GitHub et `prerelease` le marque comme préversion. La publication du brouillon reste explicite. Une PR qui touche `installer/` ou le workflow construit un Setup de contrôle 0.0.0, sans tag ni publication.

Le workflow qualifie la réparation à version identique dans un dossier temporaire du runner : installation, altération d’un fichier, retrait par le vrai contrôleur de réparation, réinstallation et contrôle de la session conservée. Le contrôleur externe de test saute uniquement le prérequis matériel ; il ne modifie pas le contrôleur livré. Le test refuse de tourner hors GitHub Actions et ne lance pas le moteur audio. Rapport et journaux sont conservés dans les artefacts.
