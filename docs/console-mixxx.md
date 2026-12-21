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

## Passer du modèle à la console

Appliquer le modèle dans Session, puis ouvrir **Couloirs → Console fixe**. Le modèle
reste éditable en revenant à la carte. La vue ne crée aucune source, ne remplace
aucun DSP et ne change aucun envoi à l’ouverture. Ses commandes règlent la session
courante par les mêmes opérations révisées que l’inspecteur. Le fichier du modèle
reste inchangé.

La reconnaissance se fait à chaque changement de structure, sans dépendance au nom
du modèle ou au numéro des pistes. Une tranche par source stéréo, avec gain, EQ DJ
à quatre bandes, VCF (fréquence et résonance), volume, coupure et envoi Cue.
Les autres réglages du filtre restent ceux du modèle. Chaque tranche dessert
Master et Cue stéréo, avec EQ de sortie et volume. Les modèles avec insert VST3,
même contourné, sont exclus. Un refus indique le problème et conserve la carte.
Les réglages externes et les autres onglets restent accessibles.

La vue décharge la carte et sa bibliothèque. Les sondes temporaires suivent
les entrées avant gain et les fins de sortie. Chacune affiche le spectrogramme
du signal médian, les deux niveaux RMS (dBFS) et le nombre de trames au plafond
numérique. En revenant à la carte, on retrouve les points précédents.
Le spectrogramme médian peut masquer deux signaux en opposition de phase.

## Comparer

Dans la carte, placer les sondes aux entrées et après le volume de sortie
(si aucun traitement ne le suit). Rejouer le même passage. Dans chaque vue,
choisir **Comparer** et lancer la mesure de 10 secondes. Le compteur du processus
Qt est lu au début et à la fin uniquement. Une valeur de 100 % représente un cœur.
La charge scsynth est la dernière moyenne du serveur, avec sa propre fenêtre.
Le nombre de sondes seul ne garantit pas des points identiques. Une comparaison
de charge ne prouve pas l’identité des sorties. Celle-ci demande deux captures
alignées avec la même source, les mêmes réglages et la même horloge.
