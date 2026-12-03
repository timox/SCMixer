# WorkspaceTabs

Barre des cinq espaces par activité (Mixage, Traitements, Mesures, Session, Diagnostic) suivie du bandeau d'état moteur et de ses commandes globales.

Reproduction statique écrite à la main depuis `desktop/qml/espace/OngletsEspaces.qml` et `desktop/qml/panels/EngineBar.qml`.

## Usage
- Onglet actif : fond `accent`, texte `bg`, rayon `radius-md` ; survol `panel`. « + » crée un espace personnel, « Panneaux ▾ » ouvre l'inventaire par famille (couleurs `family*`).
- Le bandeau prend `dangerBg` si l'API est déconnectée ou le moteur en échec, `cautionBg` en attente du pilote, sinon `bg`.

## Limites relevées
- L'état est une phrase continue : trois statuts sans voyant, à lire en entier.
- Panic est un bouton ordinaire entre Redémarrer et Tout réinitialiser.
