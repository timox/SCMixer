# Repères des couloirs et affectation des canaux

Vérification préalable sur `78c5218`, après la mise en œuvre de la proposition B.

| Point | Verdict | Preuve |
|---|---|---|
| Carte individuelle et enchaînement | Vérifié dans le code | Maquettes CarteCouloirSignal et CarteCouloirBus, `LaneMapCanvas.qml` (surface) et `LaneMapLane.qml` (cadre). Le type du couloir est disponible dans les deux cas. |
| Liste et couleurs | Vérifié dans le code | `LaneListTable.qml` groupe déjà les trois types. Les couleurs de catégorie existent dans `desktop/design/tokens.json`. |
| Édition locale | Vérifié dans le code | `engine/src/api/routes/lanes.js` fournit les largeurs. `LaneDestinations.qml` conserve le brouillon jusqu’à validation. `LanePresentation.js` sait proposer les paires et contrôler les doublons. |
| Contrôle dans l’application | À vérifier | Qt 6.12 absent de cet environnement. Vérifier la lisibilité à petite largeur et le parcours clavier des deux dialogues sous Windows. |

**GO** pour les fonds et la saisie locale. Aucun changement de contrat, de traitement audio ou de synchronisation. Les mesures de la somme restent hors périmètre.

## Contrôles après modification

Les 43 tests Node de l’interface passent. Avec Qt 6.12.1 installé temporairement via PySide6, le chargement de `LaneView.qml`, le test des paires extrait de `tst_processing.qml` et le test clavier `tst_lane_destinations.qml` passent hors écran. Le contrôleur du dialogue est simulé. Le test vérifie la proposition stéréo, le refus des doublons et des dépassements, puis un seul envoi à la validation.

Le module natif `SCMixer.Viz` manque pour charger l’onglet Traitements complet dans ce banc d’essai. Le rendu de la carte et de la liste reste à contrôler dans l’application.

## Révision des repères

La maquette `CarteCouloirBus/preview.html` applique `bgSurface` aux blocs de renvoi et réserve la teinte à leur pastille. La direction graphique du 8 décembre conserve `bgCanvas` sur la grille. Les aplats de catégorie à 10 % ont donc été retirés. Les en-têtes et la liste réutilisent `Badge` avec les couleurs du thème. Contrastes texte sur fond de pastille mesurés dans le thème généré, 5,71:1 pour SOURCE, 6,13:1 pour BUS et 5,54:1 pour SORTIE.

Le test clavier vérifie désormais la proposition `1:1, 2:2` et la saisie `1:2, 2:1`. Les trois pastilles et le dialogue ont été contrôlés par capture Qt hors écran.

## Fonds translucides de la carte

Vérification préalable sur la proposition B. Les cartes individuelles et les cadres des enchaînements ont accès au type du couloir. Le canevas et la grille sont indépendants des blocs. GO pour ajouter un voile de catégorie sur ces deux surfaces à la demande de l’utilisateur. Conserver les couleurs des états, les fonds des blocs et la liste.

[Capture Qt 6.12.1 de la vue Couloirs en mode Enchaînement](fonds-couloirs.png), avec une session simulée et les paramètres des fixtures du dépôt. Les deux voiles dérivent de `catSource` et `catBus` à 8 % sur la grille. Ce coefficient est un choix de présentation pour les grandes surfaces. Les sorties conservent le fond neutre.
