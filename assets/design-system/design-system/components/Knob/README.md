# Knob

Potentiomètre rotatif de SCMixer : un arc de 270° (fond `line`, part active `accent`), une valeur éditable au clavier et une légende sur deux lignes.

Reproduction statique écrite à la main depuis `desktop/qml/controls/Knob.qml` (QML, pas de bundle web).

## Usage
- Un réglage continu publié par `GET /api/parameters` : le descripteur fournit bornes, unité et conversion d'affichage (`display.kind` `linexp` ou `bipolar`).
- Cellule `cellWidth` (108 px) et disque `dialSize` (52 px) ; en mode dense `cellWidthDense` / `dialSizeDense`.
- La valeur est un `TextInput` : Entrée valide, Échap annule, une saisie hors bornes passe en `mute`. Les unités Hz acceptent « kHz ».
- Survol d'un argument DSP dans la fiche : anneau `dspHighlight` de 2 px autour du disque.
- Désactivé : arc actif en `dim`.

## Ce que fournit le parent
`descriptor`, `stageValue` (étage confirmé), `label`, `unit`, `from`/`to`/`stepSize`. Le knob émet `moved(value)` ; il n'envoie rien lui-même.

## Limites relevées
- Légende en `small` 12 px qui peut descendre à 8 px pour tenir (audit graphique du 2 déc.).
- L'arc n'indique pas le point neutre d'un réglage bipolaire (0 dB au centre) : l'arc part toujours de 7 h 30.
