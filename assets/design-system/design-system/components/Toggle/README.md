# Toggle

Bascule à libellé (case à cocher accessible) : 22 px de haut, fond `panel2`, cochée en `onColor` (par défaut `accent`) avec texte `onAccent`.

Reproduction statique écrite à la main depuis `desktop/qml/controls/Toggle.qml`.

## Usage
Champs booléens d'un étage (contournement d'une bande, coupure, solo). Espace ou Entrée basculent ; émet `toggled(value)`. `onColor: Theme.mute` pour une coupure.

## Limites relevées
`onAccent` (#101215) est écrit en dur dans le composant, comme dans `ModelSelector.qml`.
