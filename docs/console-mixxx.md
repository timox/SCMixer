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

## Rejouer l’essai sur un autre modèle

1. Travailler dans une copie, sans VST. Relever les ports réellement ouverts après
   le démarrage. Contrôler que chaque entrée G/D reçoit un signal distinct.
2. Conserver fréquence, taille de bloc, version de scsynth, source numérique,
   réglages et destinations. Pour vérifier une écoute normalement muette, faire
   un second essai explicite avec un envoi Cue ouvert dans les deux copies.
3. Vérifier la liste de points et l’absence de point non placé dans
   `GET /api/lanes/spectrum`. Vérifier les deux RMS de chaque point dans
   les événements `laneSpectrum`. Un signal absent ne valide pas le chemin.
4. Comparer les temps CPU des processus séparément. Alterner les passages
   carte/console, puis console/carte. Laisser l’affichage se remplir avant de
   commencer et répéter au moins une fois la même configuration comme témoin.
5. Capturer les sorties numériques en float32 avec la même origine temporelle.
   Vérifier la longueur, les canaux, les absences de blocs et les valeurs non
   finies. Soustraire sans normalisation ni recalage automatique. Relever le
   maximum absolu et les empreintes des données audio, hors métadonnées WAV.
   Des empreintes différentes interdisent de conclure à l’identité bit à bit.
   Répéter à l’identique pour distinguer la variabilité du banc de l’effet de la vue.

## Décisions de conception

- Conserver une seule chaîne de signal et un seul contrat de paramètres. La vue
  projette le graphe existant et ne génère ni nouveau SynthDef ni preset alternatif.
- Décharger les éléments graphiques coûteux et faire en C++ les calculs répétitifs
  mesurés. Conserver l’agencement, les commandes et l’accessibilité en QML.
- Pour chaque nouvelle famille de consoles, tester les capacités et les
  incompatibilités avant de construire les contrôles. Éviter les conditions
  fondées sur le nom de fichier ou un identifiant local.
- Ne pas supprimer un filtre neutre ou contourné sans étudier son état interne,
  la latence et la reprise. Un changement de DSP demande un essai séparé avec
  variation des réglages, transitoires et contrôle de la phase.

## Résultats locaux sur quatre platines

Essai Linux, Qt 6.8.2 hors écran en rendu logiciel, 1 800 × 900. Rejeu de six
flux synthétiques de 31 bandes dans la vue réelle. Après 96 colonnes de chauffe,
60 lots espacés de 66 ms. Médianes de trois passages alternés, en % d’un cœur
pour le processus de test Qt uniquement.

| Vue | CPU |
|---|---:|
| Carte initiale | 55,77 % |
| Carte avec historique C++ | 17,07 % |
| Console fixe | 7,31 % |

Mesures avant les ajustements clavier et fiches DSP. Elles ne prédisent ni la
charge de Windows ni celle de toute l’application.

Essai audio séparé sous PipeWire/JACK à 48 kHz, périodes de 1 024, huit entrées
distinctes, envoi Cue de la première platine ouvert pour le test. Comparaison
des placements de sondes carte et console sur les quatre sorties, six captures
de 196 608 échantillons par canal après autant de chauffe, par stimulus.

- Trois sinusoïdes par entrée, six captures identiques bit à bit.
- Deux sinusoïdes, écart maximal 3,55 × 10⁻¹⁵, également entre répétitions
  de la même configuration. Cue identique. Pas de garantie générale bit à bit.
- 6 674 UGens dans les deux cas. Médianes scsynth respectives de 27,20 et
  26,20 %, puis de 27,89 et 27,83 % sur l’autre stimulus. Aucun gain moteur établi.
