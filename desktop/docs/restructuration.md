# Restructuration du bureau Qt

## Lot 0 · Référence visuelle

Référence de travail locale du 3 décembre 2026 : `57ada86`, dérivée de `59424f8` et incluant les évolutions locales affichées lors de l’audit. Le commit de l’analyse initiale est `0bfcde7`. Les branches des lots peuvent être relues à partir de cette base. Le commit de référence conserve aussi les changements antérieurs du moteur ; le lot 0 porte exclusivement sur le bureau.

### Reproduire

Depuis `desktop`, exécuter `cmake --preset mingw`, `cmake --build build\mingw`, puis `ctest --preset mingw`. Sur la machine de référence, définir `QT_PLUGIN_PATH=C:/Qt/6.12.0/mingw_64/plugins`, `QML_IMPORT_PATH=C:/Qt/6.12.0/mingw_64/qml`, `QT_QPA_FONTDIR=C:/Windows/Fonts` et ajouter les répertoires binaires Qt et MinGW au PATH. Les deux tests graphiques nécessitent les plugins de plateforme de Qt.

Depuis la racine du dépôt, après installation des dépendances du moteur et compilation du bureau :

```powershell
node desktop/tools/capture.mjs desktop/captures/controle
pwsh -File desktop/tools/compare-captures.ps1 desktop/captures/reference desktop/captures/controle
py -3.12 desktop/tools/inventaire.py
```

Le parcours lance le service HTTP/WebSocket du dépôt avec le faux sclang des tests et les trois sources de la fixture. La lecture du routage matériel est servie par une fixture sur un second port local éphémère. Le bureau utilise son point d’entrée habituel `scmixer.exe --capture` en rendu logiciel à échelle 1.

### Inventaire avant migration

| Indicateur | Copie locale |
|---|---:|
| Imports de Theme.js | 60 fichiers |
| Occurrences de couleurs hexadécimales entre guillemets hors Theme.js | 33 dans 8 fichiers |
| pixelSize littéraux | 10 dans 9 fichiers |
| Police littérale de Canvas | 1 |
| Rayons littéraux | 60 dans 37 fichiers |
| Appels HTTP dans QML et JS via client, Api ou api, getLatest inclus | 49 dans 21 fichiers |
| Occurrences de /api/ en QML ou JS, commentaires inclus | 76 dans 23 fichiers |
| Gestionnaires onResponseReceived | 13 |
| Clés du switch de sélection de page | 13 |
| CurveMath.cpp | 376 lignes, 9 méthodes publiques et 1 auxiliaire |
| Contrat OpenAPI | 54 chemins, 65 opérations |

La carte locale ajoute notamment 21 couleurs pour les sept pastilles. Le nombre de gestionnaires compte les déclarations, indépendamment de la manière dont chaque vue filtre sa réponse. Les champs Basic, les caches de vues, les libellés spécialisés et l’expression régulière d’identification de cible restent à traiter dans les lots suivants.

### Vérification

Les sept suites CTest ont réussi sur les sources de référence. Deux parcours du même binaire ont donné 22 images de 1440 × 860 chacun, toutes conformes au seuil de 0,1 % par image. Une image absente, une dimension différente ou un nombre de pixels différents strictement supérieur au seuil fait échouer le comparateur. Les aléas de texte (horodatage du journal) peuvent varier sous ce seuil.

Le parcours actuel ne traverse ni le lissage ni l’explorateur de graphe. Les captures n’attestent pas le rendu de ces vues. L’ajout du lissage au parcours est prévu au lot 3.
