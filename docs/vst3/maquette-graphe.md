# Traitements · Lire le graphe audio

## Routage et zoom sur un bus

Dans **Traitements → Graphe audio**, sélectionner la pastille d’un bus sur une liaison. La carte montre ses connexions, l’inspecteur indique les Synths qui y écrivent et ceux qui y lisent, et l’arbre conserve l’ordre d’exécution du serveur. Un traitement qui lit et remplace le signal du même bus intervient à la fois en lecture et en écriture.

| Question | Référence | Application à SCMixer |
|---|---|---|
| Quels ports relie ce câble ? | [Quark Hadron, interface de câblage](https://github.com/supercollider-quarks/downloaded-quarks/blob/master/Hadron/Help/Hadron.html), [gestionnaire de connexions](https://github.com/supercollider-quarks/downloaded-quarks/blob/master/Hadron/HadronConManager.sc) | Hadron permet de retrouver le port de sortie et le port d’entrée associés. Ce modèle est pertinent pour ouvrir directement un bus depuis un connecteur lorsque la liaison l’identifie sans ambiguïté. |
| Où va le signal ? | [Dufeu, JIM 2012, § 2.4–3.3, fig. 7–8](http://jim.afim-asso.org/jim12/pdf/jim2012_20_p_dufeu.pdf), [Quark ddwMixerChannel, MixerSend](https://github.com/supercollider-quarks/downloaded-quarks/blob/master/ddwMixerChannel/MixerSend.sc) | Donner accès aux deux extrémités d’une liaison. Pour un départ auxiliaire, sa position pré/post compte autant que sa destination. |
| Quel Synth s’exécute en premier ? | [Quark NodeSnapshot, TreeSnapshotView](https://github.com/supercollider-quarks/downloaded-quarks/blob/master/NodeSnapshot/HelpSource/Classes/TreeSnapshotView.schelp), [exemple Groups.scd de Bruno Ruviaro](https://github.com/brunoruviaro/SuperCollider_Tutorials/blob/master/Groups.scd) | Lire l’ordre dans un instantané de l’arbre du serveur. Deux voisins dans cet arbre peuvent utiliser des bus différents. |
| Que contient une SynthDef ? | [Quark ServerTools, SynthDefGraph](https://github.com/supercollider-quarks/downloaded-quarks/blob/master/ServerTools/SynthDefGraph.sc), [sc3-dot](https://gitlab.com/rd--/sc3-dot) | Pour un futur zoom depuis un Synth, suivre les entrées de ses UGens. Plusieurs instances de la même définition peuvent utiliser des bus différents. |
| Comment retrouver les paramètres de l’étage sélectionné ? | [Quark JITLibExtensions, ProxyChainGui](https://github.com/supercollider-quarks/downloaded-quarks/blob/master/JITLibExtensions/HelpSource/Classes/ProxyChainGui.schelp), [démonstration de synthèse soustractive de Ruviaro](https://github.com/brunoruviaro/Synthesis_Techniques_Demo/blob/master/Subtractive_Synthesis_GUI_Patch_1.scd) | Associer les commandes au traitement qu’on inspecte et nommer les paramètres sur lesquels agit le geste. |

Höldrich et Vogt (*Augmented Audification*, ICAD 2015) étudient le changement d’échelle temporelle et fréquentielle de données sonifiées. Cette référence concerne davantage l’exploration d’un signal dans **Mesures** que la représentation des connexions.

## Intégration dans Qt

Dans **Traitements → Graphe audio**, l’arbre indique l’ordre d’exécution, la carte représente les bus et l’inspecteur suit la sélection. Les deux séparateurs règlent les trois panneaux. En fenêtre étroite, ils règlent leur hauteur.

| Changement à effectuer | Composant responsable |
|---|---|
| Couleur et glyphe des pastilles | `desktop/qml/panels/GraphBadge.qml` |
| Disposition d’une bifurcation ou d’une somme | `GraphLayout.js` projette les connexions de l’API ; `SignalRoutingMap.qml` les dessine. |
| Navigation, redimensionnement et présentation | `SignalGraphView.qml` conserve une sélection commune à `SignalGraphTree.qml`, à la carte et à `GraphInspector.qml`. |
| État du serveur et routage | `SignalGraphSnapshot.qml` lit les deux ressources API indépendamment. Le moteur identifie les nœuds, leurs bus et les connexions. |
| Détection de signal | `GraphActivity.qml` utilise les événements de vumètre. L’épaisseur d’un câble peut refléter la sortie mesurée du Synth d’entrée. Une mesure Master ou Cue renseigne sur la sortie du Synth d’écriture. Les sections intermédiaires sans mesure restent indéterminées. |
| Lien entre Synth et fiches | `GraphSheets.js` rapproche la définition physique des entrées du catalogue API, y compris les traitements regroupés dans un Synth. |
| Intérieur d’un traitement | `DspGraph.qml` présente les entrées, constantes et destinations de l’UGen choisie. À l’ouverture du graphe, la fiche demande `GET /api/synthdefs/{name}/graph`. Le moteur extrait les nœuds de la SynthDef compilée conservée par sclang. Le fichier d’échange temporaire reste privé au moteur et permet de transporter les grands graphes au-delà de la taille d’un datagramme OSC. |

Sélectionner un bus, un Synth ou un UGen est une opération de lecture. Les géométries, couleurs et niveaux de zoom sont locaux à Qt. Une enveloppe VST3 expose son câblage SuperCollider jusqu’aux ports du plugin.

## Maquette initiale

![Maquette de la source Mixxx dans l’onglet Traitements, avec sa chaîne de huit canaux, ses deux destinations stéréo et l’inspecteur du Synth d’entrée](maquette-graphe.svg)

Le sélecteur **Réglages / Graphe audio** conserve la source courante. Sur la maquette, le cadre supérieur est le groupe de Mixxx. Les sept cartes sont les Synths présents dans le relevé Windows du 2 décembre. Le bus privé transporte huit canaux jusqu’au Mix. Le Mix distribue la stéréo vers les sommes Master et Cue où les autres sources peuvent aussi contribuer. Les deux lignes de sortie appartiennent au même groupe **Sorties** et se lisent de droite à gauche en suivant les flèches. « Somme stéréo » désigne un bus. « Écriture » désigne le Synth qui écrit sur la paire ASIO. [Relevé et schéma du moteur](schema-bus-synths.md)

Cliquer sur **Entrée** ou l’atteindre avec les flèches du clavier révèle son nom technique et ses étapes internes dans l’inspecteur. **Lissage** conduit au réglage de la source sélectionnée. L’inspecteur explique ainsi pourquoi trois sections de réglages correspondent à un seul nœud en 0.1.34. La sélection, le repli, le changement de mode et l’ouverture de la fiche sont des actions locales. Un geste sur le graphe ne recâble jamais la session.

## Ce que l’interface peut afficher

| Information | Provenance et comportement proposé |
|---|---|
| Libellé de la source, canaux d’entrée, paires de sortie, paramètres | L’état confirmé par l’API alimente les libellés et les liens vers les réglages. Le graphe de traitement décrit les étages logiques et les modèles confirmables. |
| SynthDefs chargées, identités des nœuds, ordre dans chaque groupe | Le moteur renvoie son arbre via `GET /api/engine/node-tree`. À la reconnexion, renouveler le relevé et rétablir la sélection depuis une identité logique. Un identifiant de nœud scsynth peut changer au redémarrage. |
| Groupe exact associé à une source ou une sortie, ports de lecture/écriture, numéros et largeurs des bus, liens de sommation, étages logiques contenus dans un Synth | Exposer ces associations dans une projection du moteur corrélée à l’arbre. Le moteur connaît les allocations et les arguments qu’il a confirmés. Inclure la provenance de chaque liaison et un état « inconnu » en cas d’écart. Dans cette maquette, les liaisons et les bus numérotés illustrent le relevé documenté. |

Qt consomme cette projection avec `ApiClient` et `StateStore`. Éviter d’associer un groupe au premier Synth dont le nom contient « 8 » : plusieurs sources peuvent avoir la même largeur. Garder la même sélection et les panneaux de réglages existants dans `ProcessingTab.qml` et `ProcessingWorkspace.qml`. Au repos ou hors connexion, dater le dernier relevé et indiquer « Moteur arrêté » ou « Déconnecté ».

## Projection A/B · alterner entre deux chaînes

Cette seconde vue est une proposition pour un moteur doté d’un sélecteur de route. La maquette ci-dessus représente exclusivement le fonctionnement 0.1.34. Dans la projection, une même entrée dessert deux groupes identifiés **Chaîne A** et **Chaîne B**. Afficher leurs bus, leurs Synths et la jonction vers le Mix. Distinguer « Groupe présent » et « Routé vers le Mix » par du texte et un tracé différent. Une chaîne écartée du Mix peut continuer à calculer.

Garder la navigation indépendante de l’écoute : sélectionner un Synth de B ouvre son inspecteur pendant qu’A reste audible. Placer l’action explicite **Écouter B** auprès de la jonction, dans le panneau de routage. Pendant l’acquittement montrer « Passage vers B demandé » et conserver le dernier chemin confirmé. Éclairer B après confirmation du moteur. Si les deux chemins contribuent pendant un fondu, présenter cet état seulement lorsque l’API l’atteste. Un refus réaffiche la route précédente avec l’erreur près de la commande. Le test doit démontrer qu’examiner B envoie zéro mutation et qu’« Écouter B » en envoie exactement une.

## Fenêtre compacte et validation

En colonne étroite, à 355 px, afficher **Mixxx · 8 canaux** comme sélecteur de source, empiler les destinations et proposer une liste ordonnée de Synths pour chaque bus. Garder le détail du nœud sous sa ligne. Les noms complets et le lien vers les réglages restent accessibles au clavier, y compris si deux nœuds utilisent la même SynthDef. Adapter ce mode à la place nécessaire aux libellés et au facteur d’échelle.

Un test Qt Quick avec deux sources à huit canaux doit vérifier la bonne cible, les sept Synths du relevé de Mixxx, le limiteur du Master et sa véritable absence sur Cue. Mesurer les bords des commandes après passage à 355 px, activer un nœud par tabulation puis Entrée, détacher et rattacher le panneau. Vérifier zéro mutation moteur pour ces gestes. Avec un transport simulé, renvoyer un relevé ancien après redémarrage et une topologie partiellement inconnue. Vérifier que la vue conserve l’état le plus récent et explicite les données manquantes.
