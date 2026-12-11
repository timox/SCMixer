# ChainStage

Bloc d'un étage dans le bandeau de chaîne de Traitements : voyant plein/creux, nom, statut (modèle chargé · Actif/Inactif), cadre de sélection et pastille d'écart entre modèle demandé et modèle chargé.

Reproduction statique écrite à la main depuis `desktop/qml/controls/ChainStrip.qml`.

## Usage
- Le bandeau reçoit `chain` de `GET …/processing-graph` et émet `picked(stage)`.
- Sélection : fond `panel2`, cadre `accent` 2 px, nom en gras. Focus clavier : cadre `text`. Flèches gauche/droite changent d'étage.
- `requestedModel ≠ loadedModel` : statut en `warn` et pastille 8 px en haut à droite, infobulle explicative.
- Hauteur `chainBlockHeight` (54 px), largeur min. 104 px, flèche de 22 px entre blocs.

## Limites relevées
- Le bandeau défile horizontalement ; à 1280 px le 9ᵉ étage est coupé (« Compress… ») sans indication de suite.
- Aucun contournement (bypass) depuis le bloc : il faut ouvrir l'étage.


La carte Qt affiche les modèles demandé et chargé dès qu’ils divergent. La commande de contournement s’appuie sur le champ publié pour l’étage et attend la valeur confirmée. La vignette utilise les points de la route de réponse. Les flèches du clavier suivent l’ordre de la chaîne, y compris lorsque la grille occupe plusieurs rangées.
