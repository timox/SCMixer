# Placement de la maquette

Préalables vérifiés sur 9c9c671 avant modification. La capture CR1604 et la consigne de l’éditeur montrent une sélection liée, un tableau par onglet et un niveau de bande hors du tableau des réglages. Le rendu Qt Widgets est commun au portable et à la maquette. La carte des couloirs relève de QML. Les règles de l’audit des onglets et la direction graphique s’appliquent aux menus, au focus et aux couleurs par défaut. Les fiches, la liaison des réglages et l’ordre du son doivent rester intacts. Les sondes du modèle figurent dans le preset, sans correspondance dans la proposition initiale.

## Organiser une console

- Dans **Modifier**, faites glisser un onglet personnalisé vers un autre ou utilisez **Déplacer à gauche** et **Déplacer à droite** au clic droit. Les colonnes, leurs traitements et les éléments posés sur la grille suivent. Le Mixeur et les pages techniques conservent leur place.
- Un clic droit sur l’onglet ou la surface ouvre **Carte et dimensions de l’onglet**. La carte est en haut de **Toute la maquette**. Choisissez les colonnes et les emplacements, puis **Dimensions de l’onglet** pour répartir uniformément une largeur et une hauteur minimales en pixels. Les espacements et la taille minimale des commandes peuvent agrandir la surface. Les poignées de ligne et de colonne permettent ensuite d’affiner la répartition.
- Dans une bande, faites un clic droit sur **Niveau de la branche**, puis **Monter** ou **Descendre**. Les panneaux, les sondes et la section de mixage se déplacent comme des ensembles dans leur colonne. L’ordre visuel n’affecte ni le câblage ni le point où une sonde lit le signal.
- Dans **Éditer le thème**, partez de Studio ardoise, Cuivre ou Nuit bleue. Donnez un nom au thème et choisissez les couleurs, la police, la taille et les formes de contrôle. Les choix sont enregistrés avec la maquette. Les exceptions propres à un traitement ou un réglage restent prioritaires.

## Choisir une mesure

Dans la carte des couloirs de SCMixer, un clic droit sur une liaison libre propose directement **Vumètre ici** ou **Spectrographe ici**. Pour un point déjà mesuré, changez l’affichage depuis la carte de la sonde.

La proposition d’un nouveau modèle reprend les points enregistrés. Pour une ancienne maquette, **Reprendre les sondes du modèle** remplace les choix de sondes sans réorganiser les onglets. Cette opération est annulable. Le choix de chaque point est prioritaire sur la forme par défaut. Les sondes du portable lisent une paire stéréo, ou une voie mono dupliquée. Sur un bus large, le portable lit les deux premières voies du bus local. Une demande explicite portant sur une autre paire est signalée. Le portable accepte 32 points intermédiaires distincts.

Pour un placement libre dans la grille, choisissez **+ Spectrographe**. Sélectionnez le couloir et le moment de mesure sur une page. Dans un panneau, le spectrographe suit le traitement. Le temps défile vers la gauche et les fréquences aiguës apparaissent en haut. Sans trame audio, le widget indique qu’il attend le signal. **+ Vumètre** pose une commande distincte. Les deux peuvent partager le même point de mesure.

## Ajouter un traitement dans SCMixer

Dans **Couloirs**, ouvrez la bibliothèque au point voulu. Recherchez le nom du traitement. En affichage normal, les commandes se trouvent directement sur la carte. Faites glisser l’en-tête pour la déplacer. En affichage compact, ouvrez la fiche pour régler les valeurs.

- **Volume seul** propose un unique curseur de gain linéaire de 0 à 1. Le départ à 1 laisse le signal intact. La carte affiche le gain en dB.
- **Vumètre stéréo** mesure les deux canaux du couloir. Sur un couloir plus large, choisissez deux canaux consécutifs. Pour libérer un point déjà mesuré, intervenez sur la sonde existante.
- **Filtre numérique** démarre en passe-bande Chebyshev I d’ordre 8 à 3,01 kHz, Q de 1, ondulation de 0,010 dB et inertie nulle. Choisissez un biquad, un Butterworth 4 ou 8, ou un Chebyshev 4 ou 8. Chaque modèle accepte passe-bas, passe-bande, coupe-bande et passe-haut. L’ondulation agit sur les Chebyshev et Q sur le biquad et les formes en bande. Le tracé représente la réponse théorique stabilisée à la fréquence du moteur. À l’arrêt, l’aperçu prend 48 kHz. La coupure est limitée à 49,9 % de la fréquence d’échantillonnage.
- **Maximiseur** applique le même gain à tous les canaux traités. Le boost précède la détection. Les crêtes courtes et les sons soutenus commandent deux enveloppes. Le seuil est ramené au plafond, ce qui peut fortement amplifier les sons faibles quand on abaisse le seuil. Commencez à faible niveau d’écoute. La courbe représente la relation statique entre entrée et sortie. Pour lire le niveau réel, ajoutez un vumètre après le traitement.

| Maximiseur | Départ | Plage reprise de SCMixer |
| --- | ---: | --- |
| Boost | +3 dB | −24 à +24 dB · gain |
| Seuil | −0,020 dB | −80 à 0 dB · compresseur |
| Retour de crête | 1 ms | 1 à 50 ms · durée du limiteur |
| Retour lent | 80 ms | 10 à 1 000 ms · compresseur |
| Plafond | 0 dB | −24 à 0 dB · limiteur |

Le maximiseur limite les échantillons sans anticipation. Des crêtes entre échantillons restent possibles. Le filtre et le maximiseur sont des traitements propres à SCMixer. Ils utilisent les réglages de la bibliothèque dans la maquette. Les courbes des cartes de couloir restent dans SCMixer.
