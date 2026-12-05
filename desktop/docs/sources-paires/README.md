# Dialogue des entrées d’une source

La [capture Qt du dialogue Traktor à 1280 × 760](traktor-256.png) reprend les affectations de la [maquette 6 révisée](../../../assets/design-system/maquettes/maquette-6-source-paires.png). Les huit lignes de la carte couvrent les 256 canaux. Les plages libres commencent à 11, 19 et 24. Les entrées d1 et d2 de Traktor commencent aux canaux 20 et 22. Le [scénario de capture](tst_carte.qml) ouvre le dialogue sur la console avec un moteur simulé et survole les entrées 11–12.

Les captures antérieures à la révision de la carte montrent Renoise avec trois paires dans une seule chaîne. Le moteur simulé signale que « Batterie » est aussi utilisé par Mixxx. Les entrées 13–14 sont partagées avec Firefox et le bouton « Utiliser 15–16 » propose la paire libre la plus proche. [Vue à 1280 × 800](dialogue-1280.png) · [Vue à 355 × 800](dialogue-355.png)

Le sélecteur permet de choisir une paire commençant sur un canal pair lorsque le périphérique le permet. La carte indique ses deux canaux physiques. Le bouton « + Mono » ajoute un canal seul. Le déplacement à la souris ou avec Alt + ↑/↓ modifie l’ordre de traitement dans le brouillon. « Enregistrer » attend la réponse du moteur.

Le [test Qt Quick](../../tests/qml/tst_sourcepairs.qml) exerce les gestes, les cartes de 8, 16, 32 et 256 entrées et les réponses différées de prévisualisation.

