# Panel

Conteneur de tout panneau d'espace : fond `panel`, bordure `line`, rayon `radius-lg`, en-tête avec repli, titre `panelTitle` et commande de détachement vers une fenêtre satellite.

Reproduction statique écrite à la main depuis `desktop/qml/espace/Panneau.qml`.

## Usage
- La famille (`family*`) s'affiche au-dessus du titre seulement pour un panneau flottant ou d'un espace personnel.
- Glisser le titre réordonne ; la bordure passe en `accent` sur la cible de dépôt. Le bord bas redimensionne (poignée `line` → `accent`).
- Le contenu reste la même instance quand le panneau est détaché : sélection et état audio survivent.

## Ce que fournit le parent
`titre`, `famille`, `espace`, le contenu ; identité stable par `objectName`.
