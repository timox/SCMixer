# Graphe audio dans Traitements

![Capture Qt du tracé d'un insert validé par un jeu de données de test, puis de la répartition entre Master et Cue](graphe-qt-connecteurs.png)

Cette capture du composant Qt en rendu logiciel utilise une réponse API simulée. Elle illustre l’affichage d’un VST3 annoncé par le moteur. Le chargement de Fuse Compressor dans la session de l’utilisateur relève du banc audio.

La vue lit `GET /api/signal-graph`. Chaque courbe relie les ports des nœuds `from` et `to` d’une entrée de `connections`. Les nœuds peuvent être voisins à l’écran sans liaison. Les ports nommés « Vers » et « Depuis » représentent les liens entre deux lignes de bus, y compris les sommes Master et Cue. En colonne étroite les nœuds se superposent verticalement et les connecteurs passent sous les cartes. Une topologie dense partage jusqu’à quatre couloirs de tracé pour préserver leur largeur. Des courbes peuvent donc se superposer.

Les contrôles Qt vérifient un embranchement, un ordre modifié, les deux extrémités d’un lien après redimensionnement à 355 px, une somme alimentée par plus de quarante liens, la sélection au clavier et le retrait des informations après échec ou déconnexion. Les traits sont des [ShapePath](https://doc.qt.io/qt-6/qml-qtquick-shapes-shapepath.html) utilisant des [PathCubic](https://doc.qt.io/qt-6/qml-qtquick-pathcubic.html).
