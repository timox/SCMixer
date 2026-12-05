# MaquetteCouloirs

Maquette 10 de la section Propositions : vue **Couloirs**, à côté de *Réglages* et *Graphe audio*. Elle sert le mastering multipiste en temps réel. Elle montre les cheminements **source → traitements → sélecteur → VST3 → sortie** dans des couloirs horizontaux, comme les chaînes d'effets d'Ableton : on y dépose des traitements SCMixer et des plugins VST3.

**Ce que la vue montre**
- **Un couloir par source.** L'en-tête du couloir (176 px) porte le nom, la source et ses entrées (« renoise910 · 9–10 »), le gain d'entrée, un vumètre stéréo, et Mute / Solo. La carte « Entrée » disparaît : l'en-tête en tient lieu.
- **La chaîne se lit de gauche à droite, dans l'ordre d'exécution.** Chaque étape est une carte de 126 px : forme et couleur de pastille du graphe audio (traitement en carré arrondi `nodeSynth*`, VST3 en hexagone `nodeVst*`, sélecteur en losange `nodeMerge*`, répartition et somme en gélule `nodeBus*`), nom, une ligne d'état en `fontMono` (réglage clé, réduction de gain…), voyant actif / contourné. Une carte contournée a un contour pointillé et l'état « contourné » en `warn`.
- **Découpage en bandes.** Déposer un « Répartiteur de bandes » dans un couloir ouvre autant de **sous-couloirs** que de bandes, en retrait sous le couloir. Chaque sous-couloir a son liseré `bandLow`, `bandMid` ou `bandHigh`, sa plage de fréquences et son vumètre. Les traitements s'y déposent comme dans un couloir. Une carte « Somme » referme les bandes sur le couloir parent ; les rails de bande y arrivent avec leur couleur. La suite (limiteur, sélecteur) continue sur le couloir parent.
- **Sortie** en gélule `nodeOutput*` à droite de chaque couloir (Master 1–2, Cue 3–4).
- **Rail** : le trait qui relie les cartes suit la règle du graphe audio. Son détecté : trait plein épais `ok` ; silence mesuré : trait fin ; non mesuré : pointillé.
- **Bibliothèque** à gauche (170 px) : traitements SCMixer (égaliseur, compresseur, limiteur, gain, transposition, répartiteur de bandes, somme, sélecteur A/B) et VST3, avec recherche. On glisse un élément dans un couloir. Pendant le glissement, une barre d'insertion `accent` marque la position et une vignette suit le pointeur. Une zone « Déposer » termine chaque couloir.
- **« + Nouveau couloir »** sous la liste : glisser une source, ou créer un couloir vide.

**Règles**
- **Déposer, déplacer ou retirer une carte modifie le traitement SuperCollider.** C'est une mutation : aperçu, état « Insertion demandée » sur la carte, puis la vue est recalculée depuis la topologie confirmée par le moteur, et le mouvement inverse annule. C'est la règle déjà fixée pour le graphe audio.
- **La vue ne dessine que ce que le moteur confirme.** Aucune carte n'est affichée comme active si le moteur ne l'a pas installée ; un écart de modèle s'écrit en toutes lettres, comme dans la chaîne.
- **Sélection** : un clic sur une carte la sélectionne (contour `accent`, fond `panel2`) et ouvre ses réglages dans le panneau de réglages existant, avec la fiche DSP.
- **Texte jamais sous 11 px** ; une valeur trop longue est tronquée avec infobulle.

**Ce qui nécessite du code (moteur et contrat, non fourni)**
- **Chaînes libres par source.** Aujourd'hui, chaque source a une chaîne d'étages fixe et le multibande n'existe qu'à l'intérieur du compresseur. Il faut des étapes ordonnées, insérables, déplaçables et supprimables, avec un identifiant stable par étape.
- **Répartiteur de bandes générique.** Fréquences de coupure et pente réglables ; chaque bande est un bus privé qui porte sa propre chaîne d'étapes. Il faut aussi une étape « Somme » qui réunit les bandes, avec compensation de phase si la pente l'exige, à documenter dans le dictionnaire des paramètres.
- **VST3 partout dans la chaîne**, y compris dans une bande. Aujourd'hui, l'insert est réservé aux sources de deux canaux.
- **Sélecteur A/B générique** (par exemple traité / direct) sur n'importe quel point de la chaîne. Le sélecteur de retour VST3 existe déjà comme cas particulier.
- **Mutations** d'insertion, de déplacement et de retrait avec aperçu des conséquences, confirmation, état intermédiaire et annulation, publiées par l'API.
- **Mesure par couloir et par bande** (vumètres, réduction de gain) et indice `instrumented` pour l'état du rail.

**Décidé** (4 et 5 décembre 2026)
- **6 bandes au maximum par répartiteur.** Le répartiteur propose de 2 à 6 bandes ; au-delà, l'ajout d'une coupure est désactivé avec l'infobulle « 6 bandes au maximum ».
- **Filtres LR4 par défaut** (Linkwitz-Riley 4ᵉ ordre, comme le répartiteur actuel du compresseur multibande).
- **Une bande peut être redécoupée** : un répartiteur déposé dans un sous-couloir ouvre des sous-couloirs de second niveau, en retrait supplémentaire.
- **Un couloir peut aller vers plusieurs sorties à la fois** (Master et Cue) : la colonne Sortie empile une gélule par destination (exemple : Platines → Master 1–2 et Cue 3–4).
- **Couloirs de bus** : un couloir peut recevoir d'autres couloirs au lieu d'une source (groupe de sources), avec sa propre chaîne.
- **VST3 multicanal** (5 décembre) : sur tout couloir ou bande, quelle que soit la largeur.
- **Inserts VST3 enregistrés dans la session** (5 décembre).
- **Master et Cue deviennent des couloirs de sortie** (5 décembre), placés après les couloirs de bus ; dans la maquette, ils sont sous la partie visible et apparaissent comme destinations dans la colonne Sortie.

Définitions qui font foi : section **Couloirs** (`couloirs.md`). Consigne d'agent : `couloirs-agent.md`.

Données d'exemple : Mix stéréo (renoise910) découpé en 3 bandes, stems mixxx sur 8 canaux, platines traktor sur 4 canaux.
