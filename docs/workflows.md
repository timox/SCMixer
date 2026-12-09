# Workflows GitHub Actions

Deux workflows sont définis dans `.github/workflows/` :

- `ci.yml` vérifie les PR ;
- `release.yml` construit l'installateur Windows et le publie.

```mermaid
flowchart LR
    PR["PR ouverte ou mise à jour"] --> CI["CI : style, moteur, interface Qt<br/>(selon les fichiers modifiés)"]
    PR -- "touche installer/ ou release.yml" --> DRY["Release : essai à blanc<br/>(setup en artefact)"]
    CI --> MERGE["fusion dans main"]
    MERGE -- "touche desktop/" --> WARM["CI : compilation Qt seule<br/>(remplit le cache)"]
    MERGE --> DISPATCH["Actions › Release › Run workflow<br/>(version X.Y.Z)"]
    DISPATCH --> REL["étiquette vX.Y.Z<br/>+ release GitHub avec le setup"]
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

## Release (`release.yml`)

### Lancer une release

Actions › Release › Run workflow, sur `main` :

| Champ | Effet |
|---|---|
| Version | `X.Y.Z`, obligatoire. L'étiquette `vX.Y.Z` ne doit pas exister. |
| Préversion (alpha) | Coche la release comme préversion sur GitHub. |

Le workflow refuse de partir d'une autre branche que `main`, une version mal formée ou une étiquette existante. Il ne relance pas les tests : ceux de la CI sur la PR suffisent.

### Étapes

1. Installation de Node 22 et de Qt 6 (MSYS2 UCRT64). SuperCollider 3.14.1 vient du cache, ou est téléchargé.
2. Installation de Qt Installer Framework par aqtinstall.
3. Compilation de l'interface en Release (`scmixer` seul).
4. Préparation des outils attendus par `installer/build-installer.ps1` : `windeployqt`, `D3Dcompiler_47.dll` et le runtime MinGW de MSYS2.
5. Assemblage : `build-installer.ps1 -SkipBuild` produit `installer/dist/SCMixer-X.Y.Z-Setup.exe`, avec les DLL de MSYS2 embarquées. Le script écrit `qt.conf` à côté de `scmixer.exe`, pour que Qt cherche ses modules QML dans `qml\`. Il vérifie les fichiers indispensables, puis lance `scmixer.exe --check-qml`, qui charge l'interface déployée sans moteur. Un échec arrête la release.
6. Création de l'étiquette `vX.Y.Z`, poussée sur GitHub, puis release GitHub avec le setup en pièce jointe (`gh release create`).

### Essai à blanc

Une PR qui modifie `installer/**` ou `release.yml` lance le même workflow avec la version `0.0.0`. Le setup est déposé en artefact (`SCMixer-setup-essai`, conservé 7 jours), sans étiquette ni release.

### Construire en local

`installer/release.ps1` et `installer/build-installer.ps1` font le même travail sur un poste Windows équipé : Qt 6.12 MinGW, Qt Installer Framework, Node.js et SuperCollider 3.14.1. Voir `installer/README.md`.
