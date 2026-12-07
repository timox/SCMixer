# SCMixer : captures de l'interface pour Claude Design

Ce dossier contient 54 captures de l'application de bureau SCMixer 0.1.43.3. Il sert de point de départ pour retravailler son interface. Le détail de chaque image est dans [INDEX.md](INDEX.md).

## Le produit

SCMixer est une console de mixage multi-source pour Windows, construite sur SuperCollider. Elle reçoit le son d'autres applications (VLC, Mixxx, Firefox, Renoise, Traktor…) par le pilote ASIO virtuel [TimoxVasio](https://github.com/timox/TimoxVasio). Elle applique à chaque source une chaîne de traitements (égaliseur, compresseurs, transposition…), puis mixe le tout vers deux sorties : **Master** (diffusion) et **Cue** (pré-écoute au casque).

Architecture : interface Qt 6 / QML (`desktop/`) → service Node sur `127.0.0.1:3100` (`engine/`) → sclang → scsynth. L'interface ne lit que l'API du service.

Publics : une personne qui mixe en direct (console, Cue, coupures) et une personne qui règle le son (chaînes de traitement, mesures, graphe SuperCollider). Une même personne passe souvent d'un rôle à l'autre.

## Organisation actuelle

- Sept onglets en haut, un par famille : **Mixage**, **Traitements**, **Dictionnaire DSP**, **Mesures**, **Session**, **Diagnostic**, **Effets VST3**.
- Chaque onglet est un espace fait de panneaux. Le bouton « + » crée un espace, et « Panneaux ▾ » choisit les panneaux affichés. Un panneau peut se détacher en fenêtre.
- Barre d'état en bas : état de scsynth (orange à l'arrêt, vert en marche avec la fréquence) et de TimoxVasio.

## Lecture des captures

- 01–14 : moteur arrêté. 15–48 : moteur en marche. 49–54 : dialogues et menus.
- Session de 5 sources (vlc, mixxx, firefoxwasapi, renoise910, traktor), Master sur 1/2 et Cue sur 3/4.
- **Aucun son ne passait.** Les vu-mètres, l'onde et le spectre sont au repos : en usage réel, ils bougent en continu.
- Windows 11 à 125 %, images de 1800 × 1075 px (fenêtre de 1440 × 860 en unités logiques), sans barre de titre.

## Règles à respecter

- **Le routage appartient à TimoxVasio.** SCMixer affiche les routes en lecture seule ; elles se modifient dans l'interface TimoxVasio.
- **Chaque réglage affiché donne accès à sa fiche DSP** depuis le panneau qui le présente : fonctions SuperCollider appelées, arguments, effet sur le signal et limites. Le survol relie le réglage et l'argument dans les deux sens.
- **L'affichage reflète l'état réel du moteur.** Un réglage non appliqué ou une valeur inconnue sont signalés comme tels, et rien n'est simulé.
- Règles d'interface du projet : [règles pour les agents](https://github.com/timox/SCMixer/blob/main/docs/audits/interface-onglets/regles-pour-les-agents.md) et [audit des cinq familles](https://github.com/timox/SCMixer/blob/main/docs/audits/interface-onglets/README.md).

## Points relevés pendant les captures

- Le clic droit sur une tranche de la console n'ouvre aucun menu. Le seul menu contextuel trouvé est celui d'un nœud du graphe, avec une seule entrée grisée (« Déplacer… »).
- La fenêtre « Destinations · vlc » a un bouton « Cancel » en anglais, alors que le reste de l'interface est en français.
- Moteur arrêté, plusieurs panneaux n'affichent qu'une mention (« Disponible quand le moteur tourne », « Démarrer le moteur pour insérer un effet ») à la place de leur contenu.

## Non capturé

Signal audio réel, panneaux détachés, et les actions qui modifient le moteur ou l'état enregistré : analyse, PANIC, presets, enregistrement, nouveau couloir, insertion d'un effet VST3. Voir la fin de [INDEX.md](INDEX.md).
