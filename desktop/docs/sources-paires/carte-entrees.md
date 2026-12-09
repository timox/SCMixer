# Carte des entrées · maquette 6 révisée

## Vérification préalable

Sur la base `f19387d`, `SourceDialog.qml` fournit les entrées en cours d’édition, les occupations des autres sources, le nombre de canaux et la règle d’alignement du périphérique. Il écarte de la liste des autres sources la version enregistrée de celle que l’on édite. Le brouillon peut donc libérer un canal ou en réserver un immédiatement. Le dialogue autorise le mono et le partage avec une autre source.

L’ancienne carte comptait huit cellules par ligne. Chaque cellule représentait une paire commençant sur un numéro impair. Sur une interface à 256 entrées, elle affichait seize lignes et plaçait une partie de d1 (20–21) et une partie de d2 (22–23) dans la même cellule 21–22.

Les rôles de couleur, de sélection et de typographie demandés existent dans le thème Qt. Six dimensions de la référence HTML ont été ajoutées aux tokens du projet : ligne de 22 px, écart vertical de 5 px, colonne de numéro de 34 px suivie d’un écart de 6 px, point libre de 3 px et bouton de plage de 24 px. Le singleton Qt est généré à partir de ces tokens. Le changement de présentation utilise les données déjà disponibles dans le dialogue. [Référence de la carte](../../../assets/design-system/consignes-agents/carte-entrees-agent.md) · [Maquette 6](../../../assets/design-system/maquettes/maquette-6-source-paires.html)
## Vérification du résultat

Avec les affectations Traktor de la maquette, la [capture Qt](traktor-256.png) montre huit lignes de 32 canaux, les paires 20–21 et 22–23 et les plages libres 11–14, 19 et 24–256. Il reste 118 paires stéréo disjointes possibles. L’infobulle du canal 11 décrit la paire 11–12 sous la rangée survolée. Les tests exercent le clic sur une plage, le canal mono isolé, le partage avec Mixxx et l’ajout au clavier. À 355 px, la carte conserve ses 32 colonnes et tient dans la largeur du dialogue.

La capture utilise les données de la maquette avec le moteur simulé. Les contrôles Qt qui précèdent la carte la placent environ 23 px plus bas dans la fenêtre que dans la référence HTML. Le présent lot porte sur la carte et la ligne des plages libres. La navigation au clavier et les rôles accessibles sont couverts par le code et les tests Qt. Le parcours au lecteur d’écran reste à éprouver sur le poste.
