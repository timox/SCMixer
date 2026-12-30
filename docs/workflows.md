# Workflows GitHub Actions

Les workflows de `.github/workflows/` se répartissent par cible :

| Cible | Fichier | Nom dans Actions | Déclenchement |
| --- | --- | --- | --- |
| Contrôles | `ci.yml` | CI | PR, fusion dans `main`, manuel |
| Linux | `linux.yml` | Linux (Debian 13 et Ubuntu 26.04) | PR et fusion dans `main`, version `0.0.0` |
| Linux | `linux-package.yml` | Paquet Linux (une distribution) | appelé par `linux.yml` et `release.yml` |
| Windows | `windows.yml` | Installateur Windows | appelé par `release.yml` ; essai à blanc `0.0.0` sur une PR qui touche l’installateur Windows |
| Versions | `release.yml` | Versions Windows et Linux (manuel) | manuel : Windows, Linux ou les deux à la même version |
| Modèles portables | `portable.yml` | SCMixer · Essai ponctuel | manuel, avec le JSON exporté par SCMixer |
| Modèles publiés | `portable-library.yml` | SCMixer · Modèles publiés | manuel, sélection dans `models/` |

Le client SDK de TimoxVasio se construit et se teste dans le dépôt TimoxVasio.

```mermaid
flowchart LR
    PR["PR ouverte ou mise à jour"] --> CI["CI : style, moteur, interface Qt<br/>(selon les fichiers modifiés)"]
    PR -- "touche installer/ hors linux/ ou windows.yml" --> DRY["Installateur Windows : essai à blanc<br/>(Setup 0.0.0 en artefact)"]
    PR --> DEB["Linux · Debian 13 et Ubuntu 26.04<br/>un paquet 0.0.0 par distribution, installé dans sa distribution"]
    CI --> MERGE["fusion dans main"]
    MERGE -- "touche desktop/" --> WARM["CI : compilation Qt seule<br/>(remplit le cache)"]
    MERGE --> DISPATCH["Actions › Versions Windows et Linux › Run workflow<br/>(version X.Y.Z)"]
    DISPATCH --> CHECK["Windows, Linux (Debian 13 + Ubuntu 26.04) ou les deux · SHA-256"]
    CHECK -- "draft_release activé" --> REL["étiquette par plateforme<br/>+ release en brouillon"]
```

## CI (`ci.yml`)

### Quand elle tourne

| Événement | Ce qui tourne |
|---|---|
| PR ouverte ou mise à jour | Le style toujours. Le moteur et l'interface Qt seulement si leurs fichiers ont changé (voir plus bas). |
| Lancement manuel (Actions › CI › Run workflow) | Tous les blocs. |
| Fusion dans `main` qui touche `desktop/`, `engine/openapi.yaml` ou `engine/package-lock.json` | La compilation Qt seule, sans tests, pour remplir le cache de compilation partagé avec les PR suivantes. Personne n'a à l'attendre. |

Un nouveau push sur une PR annule la CI encore en cours sur cette PR (`concurrency`).

### Blocs

| Bloc | Machine | Contenu | Durée habituelle |
|---|---|---|---|
| Fichiers modifiés | Ubuntu | Compare la PR à sa base et décide des blocs à lancer. | quelques secondes |
| Style | Ubuntu | ESLint et Prettier (`engine/`), clang-format 18 (`desktop/src`, `desktop/tests`), routes Qt générées à jour (`gen-routes.mjs --check`). | ≈ 20 s |
| Moteur | Windows | `npm test` dans `engine/`, avec SuperCollider 3.14.1 (mis en cache) et une carte son virtuelle. | ≈ 3 min |
| Interface Qt | Windows, MSYS2 UCRT64 | Compilation de `desktop/` avec Qt 6 de MSYS2, puis `ctest` : tests C++, tests QML hors écran, gardes Node. | 7 à 10 min, moins avec le cache |

### Choix du bloc selon les fichiers modifiés

| Fichiers modifiés | Moteur | Interface Qt |
|---|---|---|
| `engine/**`, `installer/**` | oui | non |
| `desktop/**`, `engine/openapi.yaml`, `engine/package-lock.json`, `.clang-format` | selon le reste | oui |
| `.github/workflows/ci.yml` | oui | oui |
| Documentation seule | non | non |

Le moteur inclut `installer/` parce que `npm test` lance aussi les tests de l'installateur. L'interface inclut `openapi.yaml`, parce que les tests Qt lisent le contrat.

### Caches

- **SuperCollider** : l'archive Windows 3.14.1, réutilisée par le moteur et par la release.
- **npm** : les dépendances du moteur.
- **Paquets MSYS2** : mis en cache par l'action `setup-msys2`.
- **Compilation Qt (ccache)** : seuls les fichiers modifiés depuis le dernier passage sur `main` sont recompilés. GitHub ne partage entre PR que les caches créés sur `main`, d'où la compilation seule après chaque fusion qui touche l'interface.

### Tests sautés sur la machine virtuelle

`SCMIXER_VIRTUAL_AUDIO=1` saute les tests qui exigent une horloge audio régulière, comme la visualisation en temps réel. Ils se lancent sur un poste avec une vraie carte son.

### Avant de pousser

La CI ne doit révéler que ce qui exige Windows, SuperCollider ou Qt 6.12. Avant chaque push, lancer ce qui tourne ailleurs (voir `AGENTS.md`) :

```
cd engine && npm run format && npm run lint && npm test
node --test desktop/tests/*.mjs
clang-format -i <fichiers C++ modifiés>
```

Hors Windows, `npm test` échoue sur les tests qui appellent sclang ou `reg.exe` : ces échecs sont attendus.

## Versions Windows et Linux (`release.yml`)

Dans **Actions > Versions Windows et Linux (manuel) > Run workflow**, choisir la branche, la plateforme (**Windows** par défaut, **Linux** ou **Windows et Linux**) et une version `X.Y.Z` (obligatoire). `draft_release` crée une release en brouillon avec les mêmes fichiers ; `prerelease` la marque comme préversion. Sans `draft_release`, seuls les artefacts sont créés. Une version ou une release existante n’est jamais remplacée.

Chaque choix possède sa propre étiquette. Les trois brouillons peuvent coexister pour une même version, y compris si une ancienne release utilise déjà `v0.2.18`.

| Plateforme | Titre du brouillon | Étiquette |
| --- | --- | --- |
| Windows | SCMixer 0.2.18 - Windows | `v0.2.18-windows` |
| Linux | SCMixer 0.2.18 - Linux | `v0.2.18-linux` |
| Windows et Linux | SCMixer 0.2.18 - Windows et Linux | `v0.2.18-windows-linux` |

Avant de compiler un brouillon, le workflow vérifie les étiquettes et les [releases, brouillons compris](https://github.com/timox/SCMixer/releases). Si le même choix existe déjà, changez de version ou décochez `draft_release` pour produire uniquement les fichiers.

**Linux** construit un paquet par distribution, chacun dans sa distribution avec sa Qt et son Node.js : `SCMixer-X.Y.Z-debian13-amd64.deb` dans l’artefact `SCMixer-X.Y.Z-Linux-Debian13-amd64`, et `SCMixer-X.Y.Z-ubuntu26.04-amd64.deb` dans `SCMixer-X.Y.Z-Linux-Ubuntu26.04-amd64`. Chaque artefact contient aussi `SHA256SUMS` et le guide. Chaque paquet est installé par APT dans un conteneur propre de sa distribution. Son interface est chargée sans écran et son moteur démarré sous PipeWire. Les distributions et leurs limites figurent dans [installer/linux/README.md](../installer/linux/README.md). Le choix **Windows et Linux** exécute les constructions en parallèle, à la même version, et attend leur réussite avant de créer le brouillon commun.

**Windows** conserve la compilation Qt/MSYS2 et l’assemblage Qt Installer Framework existants. Le Setup embarque SuperCollider 3.14.1 et produit `SCMixer-X.Y.Z-Windows-Setup.exe` et `SHA256SUMS.txt`. Télécharger l’archive `SCMixer-X.Y.Z-Windows-<sha>` dans **Summary > Artifacts** du run réussi. La publication d’un brouillon reste une action manuelle.

Les tests complets restent dans `ci.yml` sur les PR. Une PR qui touche `windows.yml` ou l’installateur Windows (`installer/**` hors `installer/linux/**`) lance aussi un assemblage à blanc en version `0.0.0`, sans release. `installer/build-installer.ps1` et `installer/release.ps1` restent disponibles pour le travail local.

### Compatibilité TimoxVasio

SCMixer exige désormais l’API **2.0** (TimoxVasio **1.3.5**). Il conserve l’ouverture des seules entrées nécessaires introduite par la PR #43. L’ancien `/api/v1/application-profiles` n’existe plus : SCMixer ne modifie aucun défaut global ni profil par nom d’exécutable. Les nombres annoncés par TimoxVasio et un éventuel profil explicitement associé au processus doivent permettre les canaux utilisés par la session. Les routes configurées désignent un PID et son `processStart` ; une connexion d’une instance terminée n’est jamais réutilisée par son seul nom.

La distribution embarque aussi VSTPlugin 0.6.2, obtenu depuis l’archive officielle avec une empreinte SHA-256 imposée. Avant de créer le brouillon, le runner installe puis répare la même version dans un dossier temporaire : fichier altéré restauré, session conservée et extension VST présente. Les journaux et `repair-report.json` sont dans l’artefact `SCMixer-repair-<sha>`. Le Setup est conservé séparément, même si cette qualification échoue.

### Modèle, maquette et exécutable

Dans SCMixer, enregistrez le circuit sonore comme modèle, ouvrez **Préparer la maquette…**
et [réglez sa présentation](preparer-une-maquette-portable.md#régler-enregistrer-et-exporter-la-maquette).
Enregistrez la maquette avant d’exporter le JSON ou de lancer la compilation.

L’[OpenAPI SCMixer](../engine/openapi.yaml) décrit l’objet **Modèle** et ses opérations.
Le circuit sauvegardé et sa présentation ont chacun leur révision.
`GET /api/models/{id}` est le point d’accès à ces deux révisions, au profil, aux diagnostics du
circuit et à l’exécutable associé. `PUT /api/models/{id}/layout` reçoit le JSON de la
maquette et les révisions lues. Il vérifie les commandes, les formes, les positions,
les libellés, les couleurs et l’icône. À chaque export ou copie,
`POST /api/models/{id}/export` relit le modèle et la maquette enregistrée, valide leurs
révisions et renvoie le JSON complet à compiler. Une révision concurrente entraîne un
`409 MODEL_LAYOUT_CHANGED`. Rouvrez le modèle pour travailler sur sa dernière maquette.

SCMixer lance la compilation Windows lui-même (`POST /api/models/{id}/build`, jeton
renseigné dans **Exporter → Réglages GitHub…**). La demande porte le dépôt et la branche affichés dans le menu. S’ils ne
correspondent plus aux réglages, le moteur répond `409 GITHUB_TARGET_CHANGED` sans rien envoyer. Sinon, il envoie le modèle compressé (`scmixer.gz64:`), car le formulaire du workflow
limite les entrées à 65 535 caractères. Un JSON brut reste accepté dans `model` s’il tient dans cette limite. Le ZIP contient l’exécutable et son `build.json`. Dans le menu **Exporter**
de la maquette, **Associer un build…** charge ce manifeste et appelle
`PUT /api/models/{id}/executable`. Le moteur vérifie l’identifiant du modèle et les deux
révisions. Il enregistre le nom du fichier, la version Windows et l’identifiant du run.
Un changement de disposition marque l’exécutable précédent comme issu d’une ancienne révision.

### Compiler plusieurs configurations

Pour un essai, le [workflow portable](../.github/workflows/portable.yml) exécute un seul job par demande sans écrire dans Git.
L’éditeur envoie par défaut ses compilations au workflow du même nom de [SCMixer-Builder](https://github.com/timox/SCMixer-Builder), qui
compile une révision fixe de SCMixer. Celui de ce dépôt reste utilisé par les versions installées jusqu’à la 0.2.47, par les
utilisateurs qui l’ont choisi et pour essayer une branche de SCMixer. Il se lance dans **Actions → SCMixer · Essai ponctuel →
Run workflow**.
Il ne se déclenche ni sur un push, ni sur une PR, ni à la sortie d’une version de SCMixer.

- Pour les quatre platines avec DJ VCF, enregistrez le circuit et la maquette, puis exportez le JSON
  `scmixer.mixer.v3`. Passez cet export dans `model`. Pour compiler une autre disposition des mêmes
  filtres, enregistrez-la et lancez une deuxième compilation avec le nouvel export.
- `model_name` nomme le programme et le ZIP. Il ne sélectionne aucun fichier. Si `model` est vide,
  le générateur utilise [default-model.json](../experiments/qt-faust/portable/default-model.json)
  pour une compilation ordinaire. Réservez `request` au suivi de SCMixer et aux bancs de mesure.
- `verify_audio` ajoute un test de signal. Le job compile le graphe et l’interface, teste ses profils CPU, puis dépose le ZIP
  dans **Artifacts**. Un job dépendant le télécharge par son identifiant sur un runner Windows
  distinct et vérifie ses ressources de version, ses références modèle/commit, le reçu des
  options de compilation et les bibliothèques Qt embarquées. Aucun délai ni nouvel essai automatique.
  Attendez la réussite du job avant de l’utiliser. Aucune release ni aucun brouillon ne sont créés.

Pour publier un modèle, déposez volontairement l’export JSON dans [models/](../models/README.md).
Le [workflow des modèles publiés](../.github/workflows/portable-library.yml) lit les fichiers de la révision choisie.
Indiquez un nom, une liste séparée par des virgules ou `all`. Chaque modèle utilise le même job Windows, avec trois compilations simultanées au maximum.
Un dossier vide ou une sélection inconnue arrête la demande avant le démarrage des machines Windows.

Les définitions locales sont dans `presets/preset-<n>.json` (circuit) et
`presets/maquettes/preset-<n>.json` (présentation) sous le dossier de données de SCMixer.
Pour reproduire une compilation, conservez l’export original et le commit indiqué dans `build.json`.
Le ZIP contient le modèle généré (`model.json`), le manifeste (`build.json`) et les sources.
Le modèle généré a un format différent du JSON d’entrée. L’artefact expire selon la rétention GitHub Actions.
Sur un dépôt public, les utilisateurs connectés peuvent le télécharger.


## Publication APT

Les paquets Linux d’un brouillon deviennent **publics** sur le [canal unstable](https://timox.github.io/apt/#unstable). Le workflow [apt-drafts.yml](../.github/workflows/apt-drafts.yml) exporte les fichiers vérifiés et leurs empreintes sur la branche `apt-drafts`. Leur historique demeure public. Incrémentez la version avant de modifier un paquet. Une release publiée hors préversion alimente le canal stable.

Après la compilation, vérifiez l’export puis la [publication signée](https://github.com/timox/timox.github.io/actions/workflows/apt-repository.yml). La détection planifiée complète le déclenchement direct. [Configuration et délais](https://github.com/timox/timox.github.io#public-unstable-channel).
