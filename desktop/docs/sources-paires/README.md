# Dialogue des entrées d’une source

[Vue à 1280 × 800](dialogue-1280.png) · [Vue à 355 × 800](dialogue-355.png)

Les deux captures montrent le dialogue Qt avec les mêmes données de test. Renoise utilise trois paires dans une seule chaîne. Le moteur simulé signale que « Batterie » est aussi utilisé par Mixxx. Les entrées 13–14 sont partagées avec Firefox et le bouton « Utiliser 15–16 » propose la paire libre la plus proche.

Le sélecteur permet de choisir une paire commençant sur un canal pair lorsque le périphérique le permet. La carte regroupe les canaux physiques deux par deux pour faciliter leur repérage. Le bouton « + Mono » ajoute un canal seul. Le déplacement à la souris ou avec Alt + ↑/↓ modifie l’ordre de traitement dans le brouillon. « Enregistrer » attend la réponse du moteur.

Le [test Qt Quick](../../tests/qml/tst_sourcepairs.qml) exerce les gestes, les cartes de 8, 16 et 32 entrées et les réponses différées de prévisualisation.

