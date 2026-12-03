# ActionButton

Bouton d'action secondaire : texte `small` 12 px, fond transparent, bordure `line`, 24 px de haut ; survol et focus en `accent`, enfoncé en `panel2`, désactivé à 50 %.

Reproduction statique écrite à la main depuis `desktop/qml/controls/ActionButton.qml`.

## Usage
Commandes moteur (Démarrer, Arrêter, Redémarrer), ouverture des traitements d'une tranche, copie Master → Cue. Pour une action destructive, `ConfirmButton` (double clic de confirmation).

## Limites relevées
- Bordure `line` à 1,79:1 sur `panel` : le contour du bouton n'atteint pas 3:1, seul le libellé le signale.
- Panic, Arrêter et Démarrer ont le même poids visuel ; l'action d'urgence ne se distingue pas.
