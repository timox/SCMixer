# Plug-ins VST3 dans l’interface Qt

## Deux parcours, une seule instance

Depuis **Traitements → Renoise**, « Ajouter un plug-in… » ouvre le catalogue dans le contexte de la source. Le sélecteur montre le fabricant, le nom, les entrées/sorties compatibles et une position lisible, par exemple « Après Compresseur multibande, avant Mix ». L’utilisateur valide cette position. Le premier essai utilise une source stéréo et cet emplacement. Une source à huit canaux affiche la raison de son incompatibilité. La sélection seule laisse le son inchangé.

Depuis **Plug-ins**, rechercher un effet, actualiser explicitement le catalogue ou suivre un lien tel que « Renoise · avant Mix · 2ᵉ effet ». Ce lien ouvre la bonne source et donne le focus à l’instance. Deux exemplaires du même effet peuvent ainsi être retrouvés. Si l’utilisateur choisit d’ajouter depuis le catalogue global, afficher la source et la position avant validation. Réutiliser la liste de sélection pour les deux parcours.

## Raccordement à SCMixer

| Point existant | Évolution proposée |
|---|---|
| `MixerWindow.qml`, `Theme.js`, `OngletsEspaces.qml`, `Panneau.qml` | Déclarer une famille « Plug-ins » et un panneau catalogue à identité stable. Employer la palette Ardoise et les mécanismes de repli, détachement et espaces personnels actuels. Ajouter les nouveaux fichiers au module QML dans `desktop/CMakeLists.txt`. |
| `MixerWindow.qml`, `WorkspaceSettings` | L’ancien format identifie les espaces personnels par nom. À la lecture, conserver un espace personnel déjà appelé « Plug-ins » et sa disposition sous un nom distinct disponible. Protéger la sauvegarde concurrente si deux fenêtres le rouvrent. |
| `ChainStrip.qml`, `ProcessingWorkspace.qml`, `ProcessingTab.qml` | Aujourd’hui `picked(stage)` et `pageOf(stage)` font à la fois la sélection et le choix d’éditeur. Pour un insert, sélectionner l’identifiant d’instance du graphe confirmé et charger une seule page QML commune au type VST3. Les étages natifs conservent leurs clés et le regroupement HP/LP. Suivre l’ordre rendu par le moteur, y compris deux inserts dans le même intervalle. |
| `ApiClient`, `StateStore` | Catalogue, instances, paramètres et erreurs proviennent de l’API. Qt garde la recherche, la sélection, la disposition et les brouillons locaux. Une requête en cours identifie sa cible. Une réponse tardive de Renoise ne doit pas écraser le panneau de VLC. Après reconnexion, relire l’état confirmé. |
| `DspImplementation.qml`, `ParameterControl.qml` | La fiche locale du panneau réunit identité du plug-in, version, entrées/sorties, latence si connue, paramètres exposés et leurs unités disponibles. Lier chaque contrôle à l’identifiant de paramètre de l’instance. Séparer visuellement les arguments documentés du wrapper SuperCollider et les paramètres déclarés par le fabricant. Conserver saisie exacte, surlignage croisé, focus clavier et notes personnelles locales. |

## Panneau de l’instance

Présenter le nom de la source, la position, l’état confirmé et trois actions proches de l’effet : « Ouvrir l’éditeur », « Contourner » et « Retirer de Renoise ». L’ouverture demande au moteur d’afficher l’éditeur natif. Fermer cette fenêtre, masquer le catalogue ou détacher le panneau conserve l’instance et le son. Si le fabricant ne fournit aucun éditeur, proposer les paramètres exposés dans la fiche. Une unité absente reste vide. Quand seule la valeur normalisée est disponible, l’indiquer explicitement. Les changements effectués dans l’éditeur natif et remontés par le moteur mettent également à jour les contrôles génériques.

Pendant le chargement, afficher la demande en cours. Après un rappel avec un plug-in manquant, préserver l’entrée et sa position, afficher la raison reçue et proposer les actions que le moteur autorise. Le texte distingue un contournement confirmé, une panne et un état inconnu. Indiquer l’absence de courbe théorique lorsqu’un effet actif rend la réponse calculée partielle. Les mesures pré/post restent accessibles dans **Mesures**.

## Graphe de signal dans Traitements

Le [rendu de la vue et ses essais de redimensionnement](qualification-interface.md) montrent une bifurcation vers Master et Cue, avec un insert VST3 simulé.

Une connexion a une origine, une destination et un bus. La vue associe les identifiants de nœuds de l’API aux ports des cartes. Les sections nomment les groupes d’exécution et les lignes identifient les bus. La proximité de deux cartes ne crée aucune connexion. Une même sortie peut donc alimenter Master et Cue. Un trait signifie que le chemin existe, même si le niveau d’envoi est à zéro.

SCMixer utilise Qt Quick. Un chemin vectoriel `ShapePath` et une courbe `PathCubic` conviennent à un câble dont les deux extrémités suivent les ports. Qt assure le dessin. La vue reste responsable du placement et le moteur reste responsable des connexions. Cette distinction permet de replier ou de redimensionner un panneau sans modifier le son. [Qt Quick Shapes](https://doc.qt.io/qt-6/qml-qtquick-shapes-shapepath.html) · [PathCubic](https://doc.qt.io/qt-6/qml-qtquick-pathcubic.html)

Pour un futur éditeur, l’exemple officiel *Diagram Scene* illustre les déplacements, la sélection et la création de connexions dans Qt Widgets. Intégrer une deuxième scène Widgets demanderait aussi de traiter son focus et son intégration aux panneaux QML. Un geste de recâblage devra d’abord soumettre la modification au moteur et attendre un nouveau graphe confirmé. [Qt Diagram Scene](https://doc.qt.io/qt-6/qtwidgets-graphicsview-diagramscene-example.html)

## Preuves attendues

Lors d’un crash confirmé par le moteur, afficher une alerte visible depuis l’onglet courant et inscrire l’incident dans le journal. Nommer le plug-in et la source, y compris si plusieurs instances utilisent le même effet. Exemple pour Renoise avec un seul insert concerné « kHs Gain a planté sur Renoise. Reprise audio en attente. » Indiquer « Signal direct rétabli » après confirmation du moteur. Pour un processus encore vivant qui ne répond plus, afficher « Ne répond plus » et proposer l’éjection ciblée. Le rechargement du plug-in reste une action de l’utilisateur.

Tester un crash depuis un autre onglet, puis une confirmation de reprise retardée. Vérifier que l’alerte arrive dès le signalement du crash, que le journal identifie l’instance et que l’interface attend la confirmation avant d’annoncer la reprise.

- **Qt Quick** — tester dans `tst_parcours.qml`, `tst_processing.qml` et `tst_espace.qml` la navigation entièrement au clavier, le choix explicite de la cible, les homonymes, deux instances du même effet et le retour du focus après retrait. Détacher, replier et changer d’onglet doit produire zéro mutation audio. Recharger aussi une ancienne disposition contenant un espace « Plug-ins ».
- **Transport simulé** — dans `tst_apiclient.cpp`, retarder ou refuser une commande de contournement, éditer un paramètre dans deux instances, changer de source puis recevoir les réponses dans le désordre. Vérifier la cible, l’état final et une seule commande par geste. Exporter les données de test depuis le contrat moteur.
- **Poste Windows** — tester l’éditeur natif de Fuse Compressor, la propagation d’une modification dans les deux sens, le rappel de la session et la fermeture lors du retrait. Contrôler le retour du focus, la lecture avec Narrateur, le panneau en colonne de 355 px et le déplacement entre deux écrans à échelles différentes. Ces essais restent à réaliser.

[Règles de l’interface SCMixer](../audits/interface-onglets/regles-pour-les-agents.md) · [Audit et plan de non-régression](../audits/interface-onglets/README.md)

## À reprendre lors de la refonte Ardoise

Prévoir un emplacement distinct pour les inserts VST3 et pour l’égaliseur dans l’interface. Le choix de l’emplacement précis reste ouvert. Cette consigne concerne la présentation des traitements ; leur ordre dans la chaîne audio relève du routage.
