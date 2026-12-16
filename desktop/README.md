# Interface Qt du moteur de SCMixer

Application native Qt 6.12 (QML et C++) qui pilote, à la souris, tous les réglages du moteur SC par son API HTTP/WebSocket, affiche le routage TimoxVasio et fournit un onglet API basé sur le contrat OpenAPI.

## Architecture

```mermaid
flowchart LR
    subgraph Desktop[Interface Qt]
        QML["Espaces QML<br/>Mixage, Traitements, Dictionnaire DSP,<br/>Mesures, Session, Diagnostic, Effets VST3"]
        RES["Ressources C++ par domaine"]
        API["ApiClient<br/>(Api)"]
        STORE["StateStore<br/>(Engine)"]
        CURVES["CurveMath"]
        VASIO["TimoxVasioClient<br/>(Vasio)"]
    end
    QML -- "intentions" --> RES
    RES -- "opérations OpenAPI" --> API
    API -- "réponse au demandeur" --> RES
    API -- "instantané initial, catalogue, événements" --> STORE
    STORE -- "état confirmé" --> QML
    QML --> CURVES
    API -- "HTTP + WebSocket" --> ENGINE["Service moteur<br/>127.0.0.1:3100"]
    VASIO -- "GET /api/v1/state<br/>(lecture seule)" --> TV["API TimoxVasio"]
```

- **Point d'entrée des réglages : l'API du moteur.** L'interface ne lit aucun fichier de session ou preset. Dans l'installation, elle démarre le service Node déjà fourni avec SCMixer; en développement, le service reste lancé séparément. L'adresse de l'API est `SCMIXER_ENGINE_URL` (défaut `http://127.0.0.1:3100`). L'adresse de TimoxVasio vient de `GET /api/engine` ; son routage configuré (`configuredRoutes`) est lisible même quand le moteur SCMixer est arrêté. TimoxVasio identifie scsynth par application (`app:scsynth.exe`), pas par PID.
- **Pas d'état optimiste.** `StateStore` n'est modifié que par une réponse de l'API ou un événement WebSocket. Pendant un glissement, un contrôle affiche sa position ; au relâchement, il revient à la valeur confirmée.

- **Carte des couloirs.** Sur une connexion, même dans une bande vide, cliquez sur « + » puis « Ajouter depuis la bibliothèque… ». Vous pouvez y déposer une note locale, mesurer le niveau et la sonie ou suivre le spectre dans le temps. Cliquez sur le spectre ou le spectrogramme et cochez les valeurs à afficher sur cette carte. Les dix mesures restent disponibles dans le détail. Pour comparer un effet, placez le sélecteur A/B après cet effet et choisissez comme référence B le point juste avant. A reçoit le son traité.
- **Signal de test.** Passez l’étape à « Actif », choisissez la fréquence puis lancez « Émettre le signal ». La sinusoïde à −30 dBFS s’ajoute au signal sans compensation, sauf si vous cochez « Remplacer le son ». Le fondu de 10 ms est facultatif. Hors émission, le signal passe intact. Contourner l’étape ou recharger la session arrête l’émission. Les sondes en direct suivent le son obtenu. Le calcul hors ligne de la courbe de réponse utilise sa propre impulsion.
- **Spectre Master.** Le panneau repliable affiche M/S ou G/D sur 31 bandes de tiers d’octave, avec niveaux dBFS, légende et repère du passe-haut latéral ; l’analyse se lance à la demande et s’arrête au repli du panneau.
- **Égaliseur.** Les trois bandes grave, médium et aigu gardent leurs réglages Mute et Solo et leurs croisements LR4. Un double-clic sur la courbe (ou « Ajouter un point ») pose jusqu’à huit points, une bande par point. Glissez un point pour régler sa fréquence et son gain, tournez la molette dessus pour sa largeur ou son Q. Le clic droit (ou la touche Menu, ou Maj+F10) ouvre son menu : forme (cloche, coupe-bande, passe-bande, passe-haut, passe-bas, plateau grave, plateau aigu), pente 12 ou 24 dB/oct des passe-haut et passe-bas, largeur ou Q, gain et retrait. Suppr retire le point qui a le focus. Pour une saisie précise, cliquez sur la valeur sous le potentiomètre puis validez avec Entrée.
- **Lissage de l’onde.** Cet étage optionnel de chaque source applique un filtre de Savitzky–Golay sur cinq échantillons avant le compresseur d’entrée. L’intensité règle la proportion du signal lissé. Actif, l’étage ajoute deux échantillons de délai.
- **Plages venant de l'API.** Plages, pas, défauts, unités, échelles, libellés, groupes (principal, avancé), conversions vers la grandeur jouée (Hz, dB) et conditions d'usage (largeur de source, modèle) viennent de `GET /api/parameters`. La chaîne de chaque source et de chaque sortie (ordre, état, modèle, liens vers l'aide SuperCollider des UGens utilisés) vient de `GET …/processing-graph`. Aucune plage n'est écrite dans le QML ou le C++ ; `tests/tst_noranges.cpp` le vérifie.
- **Dictionnaire DSP.** Le bouton « Fiche DSP » ouvre une fiche latérale avec les définitions des arguments, les liens vers l’aide locale de SuperCollider et l’extrait de code coloré. Le survol d’un argument ou d’un potentiomètre met en évidence son correspondant. L’onglet « Notes » conserve du texte libre localement, par traitement et par modèle. Dans API, « Dictionnaire DSP » affiche les données JSON du même catalogue, y compris les SynthDefs techniques du moteur.
- **Regroupement des réglages.** Pendant un PATCH d’étage, les modifications suivantes sont regroupées par champ. La dernière valeur de chaque champ est envoyée après la réponse.
- **Sonde spectrale du graphe audio.** Sélectionner un nœud qui lit et écrit de l’audio dans Traitements → Graphe audio. Dans son inspecteur, choisir le canal avant et le canal après, puis « Sonder avant / après ». Les deux sondes lisent le même bloc de calcul de part et d’autre du nœud. Sur un bus additionné, le spectre après inclut le signal déjà présent. La courbe avant est pointillée et la courbe après est pleine. L’historique conserve les 40 derniers relevés, les plus récents en bas. « Figer le spectre » permet de les parcourir au clavier. Une fenêtre de Hann de 8192 échantillons donne un pas de 5,86 Hz à 48 kHz. Le repère indique la hausse locale la plus énergétique une fois le gain global compensé. L’écart affiché en dB est la différence réellement mesurée. Les captures sont espacées et un effet à latence peut décaler les transitoires entre les deux bus.
- **Connexion.** Sans connexion, un bandeau « API indisponible » s'affiche, les contrôles sont désactivés et une reconnexion est tentée toutes les 2 s. À chaque connexion, l'état complet et le catalogue des paramètres sont relus.

## Construction

Prérequis : Qt 6.12.0 MinGW 64 (`C:\Qt\6.12.0\mingw_64`) avec Qt WebSockets, CMake et Ninja de `C:\Qt\Tools`.

```
cd desktop
cmake --preset mingw
cmake --build build\mingw
ctest --preset mingw
```

Les données de test (`tests/fixtures/state.json`, `parameters.json`) sont des réponses de l'API, produites par `node engine/tools/export-fixtures.mjs`. Elles sont à régénérer après tout changement du contrat.

## Lancement

1. Démarrer le service moteur : `engine\engine.cmd start`.
2. Lancer directement `desktop\build\mingw\scmixer.exe`.
3. Le moteur audio démarre avec l'interface s'il est arrêté. Après un arrêt ou un échec, le relancer depuis l'onglet Moteur.

La console ouvre chaque étage depuis sa pastille. Les volumes se saisissent en dB et la graduation des niveaux est commune aux faders et aux vumètres. Dans Traitements, le volet de la fiche DSP partage son contexte avec les réglages. ↗ le détache et Échap revient au bouton de la fiche.

Option de vérification : `scmixer.exe --capture <dossier>` attend l'état de l'API, enregistre une capture PNG de chaque onglet puis de chaque page d'étage (première source, Master), puis quitte.

## Panneaux

| Panneau | Contenu |
|---|---|
| Console | Une tranche par source (fader, vumètre, coupure, gain, EQ en dB, transposition, balance, envoi Cue), puis les tranches Master et Cue (volume, vumètres L/R, « Copier Master → Cue »). Le bouton « Traitements » d'une tranche ouvre l'onglet Traitements sur l'élément. La boîte de source permet la création, la modification et la suppression (sur confirmation). |
| Traitements | À gauche les sources, Master et Cue. À droite, la chaîne de traitement en blocs reliés dans l'ordre du signal (voyant actif ou contourné, modèle chargé, alerte si le modèle demandé n'est pas chargé) ; un clic ouvre l'étage : son graphe à côté de ses réglages (réponse en fréquence de l'EQ, des filtres, de la répartition multibande et des passe-haut de sortie ; courbes de transfert des compresseurs, du limiteur et de l'écrêteur ; position stéréo ; hauteur). Pendant un glissement, le graphe trace un aperçu en pointillés ; la courbe pleine reste la valeur confirmée par l'API. Chaque étage donne les liens vers l'aide SuperCollider de ses UGens. Les vumètres restent visibles à droite. |
| Effets VST3 | Catalogue des effets et gestion des instances par source. Voir le [guide VST3](../docs/vst3/README.md). |
| Mesures | [Onde avant et après traitement, réponse en fréquence et spectre](../docs/visualisation-onde.md). |
| Presets | Liste, enregistrement de la session ; application et suppression après un second clic de confirmation. |
| Moteur | Démarrage automatique au lancement ; scsynth n'ouvre que les entrées lues par la session (canal le plus haut), nombre déclaré à TimoxVasio comme profil de `scsynth.exe` ; une source au-delà redémarre le moteur. Démarrer, arrêter, redémarrer selon l'état ; horloge audio en lecture seule (réglée dans TimoxVasio) ; indicateurs d'exécution ; arbre des nœuds ; bancs compresseur et EQ. |
| Routage | Choix de la paire physique de Master et de Cue parmi les sorties du pilote sélectionné dans TimoxVasio : SCMixer crée, remplace ou retire lui-même ces routes (identifiants `scmixer-output-…`) sans toucher à celles des autres applications, et les réapplique à chaque démarrage. Une paire disparue est signalée. En lecture : ce qui alimente chaque canal de source (application choisie et entrée en attente de son application), destinations des sorties scsynth. Dans la fenêtre d'une source, chaque entrée peut être alimentée par une application connectée à TimoxVasio : SCMixer crée ces routes (`scmixer-input-…`) et les retire avec l'entrée ou la source. |

Dans Traitements, « Réponse cumulée » superpose la réponse calculée des EQ, filtres et répartiteur ; le tracé en pointillés suit le réglage en cours. Les courbes des compresseurs et limiteurs restent distinctes, car elles dépendent du niveau du signal.

Sous la barre moteur, visible sur tous les onglets, la barre d'enregistrement capte la sortie Master dans un fichier WAV (`POST /api/recording/*`) :
- choix de la précision : 16 bits, 24 bits ou 32 bits flottants ;
- boutons Enregistrer, Pause, Reprendre et Arrêter ;
- durée, taille et nom du fichier, tels que publiés par l'API ;
- motif d'arrêt, s'il n'est pas l'arrêt par l'utilisateur.

## Vérifications

Les [tests de l’interface](tests/) couvrent notamment les échanges avec le moteur, les parcours Qt et la présentation des contrôles. Voir les [commandes et résultats de CI](../docs/workflows.md) et la [galerie de captures](../docs/captures.md).
