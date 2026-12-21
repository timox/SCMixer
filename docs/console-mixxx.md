# Console Mixxx et spectrogrammes

Revue préalable sur main 18e0f60 et maquette validée avec le modèle Mixxx à quatre platines.
Conserver les couleurs du thème, les contrôles clavier et les mesures de la carte.
Les six points sont en lecture seule sur le signal. Aucun changement de synthèse
ni de cadence de mesure. Le travail de dessin reste dans Qt, hors du moteur audio.

## Dessin

Pour une sonde pleine, le canevas recalculait jusqu’à 96 × 31 cases à chaque trame.
Le composant Qt conserve 96 colonnes de 31 bandes dans une image, décale les pixels
et calcule seulement les 31 nouvelles couleurs. Qt redimensionne toujours l’image
pour la présenter. Le trait supérieur indique une saturation ou un dépassement.
La disparition des mesures efface l’historique affiché.
