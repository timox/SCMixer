# Reprise — mise à niveau de l’installeur SCMixer

## État courant — 11 novembre 2026

- Installation réelle toujours en SCMixer `0.1.17`, SuperCollider embarqué `3.14.1`. Le service HTTP local est arrêté, `scmixer.exe`, `sclang.exe` et `scsynth.exe` ne tournent pas. La session `%LOCALAPPDATA%\SCMixer\session.json` contient 3 sources ; son SHA-256 avant mise à niveau est `8B150877AAA9015DABF064CB8E02A1C88DB33391135A3128E7DE285F5386B1A3`.
- Candidat `0.1.22` construit : `installer/dist/SCMixer-0.1.22-Setup.exe` (145 335 173 octets), `SCMixer-0.1.22-UpdateRepo.zip` (102,4 Mo), `SCMixer-0.1.22-Silent.cmd` (2 768 octets). Le dépôt contient Desktop, Engine et SuperCollider 3.14.1 ; le Maintenance Tool existant lit le dépôt sans erreur et annonce uniquement Desktop/Engine `0.1.17 → 0.1.22`.
- Le helper `0.1.22-Silent.cmd` utilise `cmd`, Node, `reg`, `tar.exe` et le Maintenance Tool. Vérification statique : aucun `powershell`, `pwsh` ou `.ps1` n’est référencé par le helper. Les scripts `.ps1` du dépôt servent uniquement à construire et publier.
- Contrôles passés : 6/6 tests natifs/QML, 67/67 tests moteur ciblés (analyseur, MeterRelay, session et cycle moteur), build Release. Le graphe spectral synthétique a été rendu et inspecté. Aucune mesure audio live n’a été validée ; aucun moteur audio n’a été démarré.
- Un défaut de présentation des routes TimoxVasio est corrigé : les boucles `scsynth output → scsynth input` ne sont plus affichées comme sources/destinations externes, et les destinations physiques configurées sur les 8 sorties restent visibles. Les tests `tst_timoxvasio` passent.
- Les dépôts `0.1.20` et `0.1.21` présents dans `installer/dist` sont des prototypes rejetés : ils omettent la dépendance SuperCollider et ne doivent pas être installés. Le candidat `0.1.22` l’inclut.
- La mise à niveau `0.1.22` dans `C:\Program Files\SCMixer` reste à effectuer. Elle ne doit être lancée qu’après autorisation d’écriture élevée ; elle passe par `update`, sans purge préalable. Ne pas démarrer ni arrêter le moteur audio pour cette mise à niveau.

## Demande en cours

L’utilisateur veut un installeur propre qui **mette à niveau SCMixer déjà installé**, sans demander une désinstallation manuelle. Le setup `0.1.1` refuse le dossier d’installation existant. Ne pas présenter la désinstallation manuelle comme la solution finale.

## État vérifié

- Dépôt : `C:\Users\timo\Documents\GitHub\SCMixer`, branche `fix/scsynth-sans-audio`.
- Dernier commit : `e20c512 fix(desktop): read current TimoxVasio routes`, poussé sur `origin`.
- Vérification actualisée le 9 novembre 2026 : `C:\Program Files\SCMixer\components.xml` indique SCMixer `0.1.0` (installé le 8 novembre 2026), avec `Desinstaller-SCMixer.exe` présent. Cette observation remplace le relevé antérieur `0.0.2` ; vérifier à nouveau avant une mise à niveau.
- `installer/config/config.xml` cible lui aussi `@ApplicationsDirX64@/SCMixer`.
- L’installeur local `installer/dist/SCMixer-0.1.3-Setup.exe` existe (145 203 420 octets, relevé le 9 novembre 2026). Les versions internes du paquet n’ont pas encore été confirmées comme correspondant au nom du fichier.
- `installer/build-installer.ps1` termine actuellement avec `binarycreator --offline-only`.
- L’installation de la 0.1.1 n’a pas été confirmée. L’interaction UI du précédent tour a été bloquée par le contrôle automatique (« Computer Use was not approved to use 1-setup »). L’utilisateur a ensuite signalé le refus de dossier.
- Le seul élément non suivi observé dans le dépôt était `build_sc_catalogue/`, un build local à conserver hors commit.

## Diagnostic à conserver

Le conflit de cible est confirmé : l’ancienne installation est toujours enregistrée dans le dossier où le nouvel installeur veut s’installer. Qt Installer Framework identifie ce dossier comme une installation existante. La cause la plus probable est que le nouveau setup est lancé comme une nouvelle installation au même `TargetDir`, au lieu de mettre à jour l’installation enregistrée.

Le setup actuel est construit `--offline-only`. La documentation officielle IFW indique qu’un installeur hors ligne standard installe un outil de maintenance qui permet la désinstallation ; les mises à jour par Maintenance Tool nécessitent un installeur `--hybrid` et des dépôts configurés. Références :

- https://doc.qt.io/qtinstallerframework/ifw-offline-installers.html
- https://doc.qt.io/qtinstallerframework/ifw-use-cases-cli.html
- https://doc.qt.io/qtinstallerframework/noninteractive.html (inclut `TargetDirectoryInUse`)

## Travail précédent pertinent

- Le client SCMixer lit maintenant `configuredRoutes` et les endpoints `virtual:TimoxVasio:app:scsynth.exe:...`, même lorsque le moteur SCMixer est arrêté.
- Le chemin d’hôte vérifié sur la machine est `C:\Program Files\TimoxVasio\resources\backend\TimoxVirtualAsioEngine.exe` ; le défaut SCMixer et les documents ont été corrigés.
- La cible native Release a compilé pendant la génération de l’installeur.
- Ces corrections sont dans les commits poussés `2cbe1da` et `e20c512`.

## Prochaine étape

Étudier le mécanisme IFW qui permet réellement au setup livré de reconnaître et mettre à niveau cette installation existante. Distinguer :

1. la voie native de mise à jour via Maintenance Tool et un dépôt hybride ;
2. la transition depuis l’installation `0.0.2`, créée en mode hors ligne ;
3. la préservation des données de session sous `%LOCALAPPDATA%\SCMixer`.

Puis implémenter la voie la plus simple qui évite à l’utilisateur une désinstallation manuelle, reconstruire un installeur local et faire valider par l’utilisateur. Ne pas supprimer l’ancienne installation ou ses données à l’aveugle.

## Contraintes de travail

- L’utilisateur ne veut pas de suites de tests opaques ou disproportionnées. Ne pas lancer les suites de tests sans demande ; une compilation de production est acceptable.
- Ne pas toucher au moteur audio physique pour ce travail.
- Ne pas automatiser à nouveau la fenêtre `1-setup` : l’outil Computer Use a refusé son contrôle. L’utilisateur peut fournir le message exact ou poursuivre manuellement si nécessaire.
- Ne pas confondre « build de l’installeur réussi » avec « mise à niveau installée et vérifiée ».

## Reprise du 10 novembre 2026

- L’objectif global reste de préparer une version stable avec visualisation des courbes et mémorisation des sources. L’analyseur Master (M/S ou G/D, 31 tiers d’octave) et les réglages EQ Mute/Solo LR4 sont dans le worktree ; la compilation Qt Release a réussi. Les sessions sont enregistrées atomiquement dans `%LOCALAPPDATA%\SCMixer` et restaurées par le moteur. Ne pas prétendre à une écoute ou à un redémarrage réel vérifiés : aucun moteur audio physique n’a été lancé.
- Le script `installer/build-installer.ps1` a été rendu non destructif : staging temporaire unique, conservation de `installer/build` et `installer/dist`, refus d’écraser un setup de même version. Les builds locaux `SCMixer-0.1.4-Setup.exe`, `0.1.5` et `0.1.6` sont présents dans `installer/dist` (dossier ignoré par Git) ; `0.1.6` est le candidat qui contient le dernier `controlscript.qs`.
- Test IFW temporaire : `0.1.4` s’installe en mode silencieux, mais le premier essai de mise à niveau par `0.1.5` échoue avant le callback de la page cible avec `TargetDirectoryInUse`. L’installation temporaire a été purgée. Elle avait créé des raccourcis sur le bureau et le menu Démarrer ; ils ont été restaurés vers `C:\Program Files\SCMixer\desktop\scmixer.exe`. Vérifier qu’ils restent présents avant toute suite.
- Correction non encore vérifiée : le purge de l’ancienne installation a été déplacé dans `Controller.prototype.IntroductionPageCallback`, avant le contrôle IFW `TargetDirectoryInUse`, et l’installation s’arrête si `scmixer.exe` est ouvert. Le setup `0.1.6` a été construit après cette modification. Il n’a pas encore passé le scénario silencieux installation → mise à niveau → purge.
- Le contrôle silencieux doit d’abord fermer `scmixer.exe` manuellement (l’application actuelle était encore ouverte à la dernière vérification), puis tester un ancien setup dans un répertoire temporaire. Attention : IFW installe les composants `Default` même lorsqu’un seul package est demandé ; le paquet Desktop a créé de vrais raccourcis utilisateur pendant l’essai. Avant de refaire cet essai, sauvegarder/restaurer explicitement ces raccourcis ou préparer un staging IFW qui n’installe pas le composant Desktop. Ne jamais réessayer sur `C:\Program Files\SCMixer` sans autorisation explicite.
- Le premier appel `SCMixer-0.1.4-Setup.exe --help` a ouvert une fenêtre IFW restée active ; le processus créé par cet appel a été arrêté, pas l’application SCMixer. Éviter de lancer `--help` par pipeline. Les options `--root`, `--accept-licenses`, `--default-answer` et `--confirm-command` ont été confirmées dans la sortie, ainsi que les commandes `install` et `purge`.
- Le helper `SCMixer-0.1.17-Silent.cmd` livré ne lance pas PowerShell : il vérifie Node et TimoxVasio avec `node`/`reg`, purge l’ancienne installation via IFW puis installe le setup. Le moteur lancé après installation utilise encore Windows PowerShell pour l’inventaire WMI et la résolution de l’identité des processus ; `documents-dir.js` a été converti à `reg.exe` et son test passe. Ne pas annoncer l’absence totale de PowerShell au runtime avant d’avoir remplacé ces deux requêtes WMI sans affaiblir les contrôles d’identité.
- Audit du 11 novembre : `cmake --build desktop/build/release --target scmixer` confirme le binaire Release à jour ; tests `session-store` + `engine-process` (41/41), `recorder` (15/15) et `tst_qml` passent. Lecture statique de `source-defs.scd`, `CurveMath.cpp` et `EqPage.qml` : graphe EQ et modèles Mute/Solo LR4 suivent les mêmes fréquences de séparation et filtres en cascade. Cela ne valide pas le rendu spectral live : le moteur audio n’a pas été démarré. Aucun nouvel installateur n’a été construit ni essayé.
- Le 11 novembre, ajout de `eqMuteSoloCurvesIsolateBands` à `tst_curvemath.cpp` : valide que Mute supprime sa courbe tout en gardant les autres actives et que Solo affiche uniquement la bande sélectionnée. `tst_curvemath` passe (14/14).
- Candidat `0.1.18` construit le 11 novembre : `installer/dist/SCMixer-0.1.18-Setup.exe` (145 337 585 octets) et `SCMixer-0.1.18-Silent.cmd` (957 octets). Le helper silencieux vérifié contient seulement `node`, `reg`, IFW et `cmd`; aucun appel PowerShell. Le setup a réussi une installation CLI temporaire des trois composants (code 0), puis la purge IFW de test a réussi (code 0). Il n’a pas été installé dans le dossier SCMixer existant, et le helper livré ni l’upgrade ne sont encore validés. La construction locale passe par `build-installer.ps1`; le moteur installé conserve les appels PowerShell WMI signalés ci-dessus. Ce n’est pas encore une version stable qualifiée.
- Essai IFW de fumée en `%TEMP%` : malgré `--no-force-installations install fr.scmixer.engine`, IFW a sélectionné les trois composants et créé les raccourcis vers le dossier temporaire. Désinstallateur de test exécuté avec `purge` (code 0), ce qui a supprimé ces liens ; ils ont été recréés vers `C:\Program Files\SCMixer\desktop\scmixer.exe`. Vérification : dossier de test absent, binaire installé présent, raccourcis Bureau et menu Démarrer présents. Le test ne qualifie donc pas la commande silencieuse fournie, et révèle que les raccourcis partagés rendent l’essai d’installation en `%TEMP%` non isolé.
- Après ce nettoyage, l’installation réelle reste en 0.1.17 / SuperCollider 3.14.1. `session.json` v3 est lisible et contient toujours `src-1` renoise, `src-6` vlc, `src-8` mixxx (`nextSourceSeq=9`) ; le dossier temporaire de test n’existe plus. Les raccourcis recréés pointent vers le binaire installé selon le script de restauration.
- Candidat `0.1.19` reconstruit avec un helper silencieux qui refuse de purger si `scmixer.exe` tourne et enregistre les sorties IFW dans deux journaux `%TEMP%`. Test de garde validé (processus `scmixer.exe` factice, helper retourne 3 avant IFW). Test de journal d’échec également observé avec une cible fichier invalide : code 1 et chemin `SCMixer-0.1.19-install.log`. Le helper lui-même n’a pas exécuté de purge ou d’installation avec une cible valide ; ne pas qualifier l’upgrade comme vérifiée.
- Ne pas toucher aux données préexistantes non suivies `build_sc_catalogue/` et `tmp/`. Aucun test automatisé n’a été lancé et aucun commit n’a été créé.

## Mise à jour du 10 novembre 2026 — candidat 0.1.12

- La note précédente est dépassée sur les essais d’upgrade : IFW n’appelle pas `IntroductionPageCallback` avant `TargetDirectoryInUse` en CLI, et `setup --confirm-command update` est refusé pour un installateur hors ligne. Le purge dans ce callback ne constitue donc pas une mise à niveau silencieuse fiable. La commande séparée `SCMixer-0.1.9-Silent.cmd` purge d’abord l’ancienne racine puis installe le nouveau setup.
- Le lancement raté a été reproduit par Qt Quick Test : `OutputStrip.qml` utilisait `ComboBox` sans importer `QtQuick.Controls`, ce qui empêchait la création de la fenêtre. L’import est ajouté ; le test ConsoleTab passe (11/11), le test visuel du spectre passe (4/4), et la suite QML complète passe (66/66).
- La capture du vrai exécutable a ensuite révélé quatre défauts d’initialisation QML : des bornes numériques lues avant le chargement des descripteurs, un accès prématuré au Side HPF, un tooltip `Toggle` lié à `MouseArea.hovered` (inexistant) et un tooltip de modèle sans liste `args`. Ils sont corrigés ; `tst_qml` passe et la capture des 22 vues avec l’API locale ne signale plus d’erreur QML.
- `SCMixer-0.1.12-Setup.exe` (145 322 139 octets) et `SCMixer-0.1.12-Silent.cmd` (957 octets) ont été construits après ces corrections. Le statut affiche explicitement `Qt`, `Node/API` et `SuperCollider`. Ces artefacts locaux ne sont pas publiés.
- Le scénario helper silencieux a été validé sur 0.1.10 dans `%TEMP%` : installation, vérification de l’exécutable Qt, du module d’analyse et du stockage de session, puis purge réussie. Les raccourcis Bureau et menu Démarrer ont été restaurés vers `C:\Program Files\SCMixer\desktop\scmixer.exe`. Le service SCMixer utilisateur n’a pas été arrêté : le test a isolé son dossier de données. Le scénario d’installation/purge 0.1.12 reste à exécuter.
- Vérification en lecture seule des données utilisateur : `%LOCALAPPDATA%\SCMixer\session.json` est en version 3 et contient trois sources (`src-1`, `src-6`, `src-7`) avec réglages et sorties ; la route `/api/analyzer` répond et signale `stopped`. La session est hors de la racine d’installation et survit donc au purge/install du helper.
- L’installation réelle sous `C:\Program Files\SCMixer` reste en version 0.1.4 ; le candidat 0.1.9 n’y a pas été appliqué. Les raccourcis Bureau et menu Démarrer ciblent tous deux `C:\Program Files\SCMixer\desktop\scmixer.exe`. Le service Node existant répond sur le port 3100 ; le moteur audio est arrêté.
- Le lanceur Qt inscrit les étapes de démarrage et les erreurs QML dans `%LOCALAPPDATA%\SCMixer\startup.log`; un échec de création de fenêtre affiche un message avec le journal. La barre de statut identifie séparément l’indisponibilité du service Node/API et l’état du moteur SuperCollider.
- Vérifications réalisées : build Release Qt 0.1.12, `windeployqt`, `npm ci --omit=dev`, `binarycreator`, test QML après corrections et tests de session (26/26). Le lancement offscreen a capturé 22 vues ; le journal confirme la fenêtre chargée, la connexion Node/API et zéro erreur QML. L’API conserve trois sources (`src-1`, `src-6`, `src-7`), moteur et analyseur arrêtés ; le service Node PID 7620 est resté actif. La demande d’ouverture visible via Computer Use a expiré en attente d’approbation. Le test d’installation/purge silencieuse porte sur 0.1.10, pas 0.1.12. Le test de graphe confirme le rendu synthétique, mais pas une mesure audio en direct. L’installation réelle reste en 0.1.4. Aucun commit ni publication. Conserver `build_sc_catalogue/` et `tmp/`.

## Reprise du 10 novembre 2026 — candidat 0.1.17

- La version 0.1.13 installée manquait de quatre DLL alors qu’elles étaient présentes dans le paquet IFW : `D3Dcompiler_47.dll` et les trois runtimes MinGW. Le staging seul ne permettait donc pas de valider l’installation. Le paquet Desktop les livre maintenant avec l’extension `.payload`, puis son script IFW les copie vers leurs noms finaux et supprime les payloads.
- `SCMixer-0.1.17-Setup.exe` et `SCMixer-0.1.17-Silent.cmd` ont été construits localement. Installation effectuée par `cmd.exe /c` et le helper `.cmd` ; les trois composants sont en 0.1.17 (SuperCollider embarqué 3.14.1). Les quatre DLL sont présentes dans `Program Files\SCMixer\desktop`, aucun `.payload` ne reste. Aucun PowerShell n’est lancé pendant l’installation.
- Pour démarrer le service sans dépendre d’une installation de PowerShell 7 ni d’un `PATH` particulier, les requêtes WMI et le chemin Documents utilisent le Windows PowerShell fourni par Windows, via son chemin système absolu. Le helper d’installation reste indépendant de ce mécanisme.
- L’interface 0.1.17 s’ouvre et reste réactive sans MinGW ni PowerShell 7 dans le `PATH`. L’API répond sur le port 3100, l’état moteur est `stopped`, aucun `sclang`/`scsynth` n’a été lancé. La session v3 est intacte (hash SHA-256 identique au relevé avant installation), avec `src-1` Renoise, `src-6` VLC et `src-7` Mixxx.
- L’API expose 31 bandes de spectre à 15 Hz. Le graphe QML `SpectrumGraph` est livré ; une capture réelle du binaire installé avec le backend Windows produit 22 vues, textes lisibles et réponse EQ visible. La capture hors écran échoue avec `0xC0000602`, car le plugin QPA `offscreen` n’est pas déployé dans le paquet ; ce n’est pas un échec du lancement normal. Le rendu synthétique du graphe montre deux courbes et un marqueur. Le spectre Master reste désactivé tant que le moteur est arrêté ; aucune courbe d’analyse audio live n’a encore été vérifiée.
- Pendant l’installation, le premier passage silencieux a été annulé par IFW et le second a réussi ; la cause de cette intermittence n’est pas encore établie. Comme le helper purge l’ancienne installation avant le setup, il faut résoudre ou réduire ce risque avant de qualifier une version de stable. Aucun commit ni publication. Ne pas toucher à `build_sc_catalogue/` ni à `tmp/`.
