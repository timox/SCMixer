# SCMixer · Tableau de vérification visuelle

[Retour au rapport et aux priorités](README.md) · Sélectionner une capture pour la voir à sa taille réelle. Données de test indépendantes, sans enregistrement utilisateur.

**Prioritaire** indique une ambiguïté sur le son, la destination ou la portée d’une commande. **Acquis** indique une correction à préserver. Les autres mentions signalent une amélioration locale.


## Mixage et entrées

| Capture | Observation et vérification proposée |
|---|---|
| [![Mixage à 1280 × 720](captures/01-compact.png)](captures/01-compact.png) | **01 · Mixage à 1280 × 720** · Acquis<br><br>Les tranches et les sorties ouvrent Couloirs. Le nom long de la troisième source est tronqué, le nombre de voies reste visible.<br><br>**À vérifier** — Garder cette entrée commune. Donner le nom complet au focus et au survol. Deux noms de même préfixe doivent être distinguables. |
| [![Ajouter une source](captures/02-add.png)](captures/02-add.png) | **02 · Ajouter une source** · À alléger<br><br>La grille des 256 entrées occupe l’essentiel du dialogue pour une seule paire. L’ordre de traitement est indiqué en haut.<br><br>**À vérifier** — Mettre en avant la liste ordonnée et son total. Rendre la carte dépliable. Vérifier qu’une paire partagée reste signalée même grille fermée. |
| [![Traiter deux paires](captures/03-input.png)](captures/03-input.png) | **03 · Traiter deux paires** · Prioritaire<br><br>Le mode est indiqué dans l’inspecteur. La carte résume quatre canaux. Les deux actions sont grisées avant le choix du gain.<br><br>**À vérifier** — Afficher sur Entrée « 3–4 puis 1–2 · indépendantes ». Expliquer la condition près des actions. Après séparation, montrer la paire d’origine et les voies locales 1–2 sur chaque branche. Garder les deux gains sans présélection. |

## Routage sur la carte

| Capture | Observation et vérification proposée |
|---|---|
| [![Suivre le signal](captures/04-renvois.png)](captures/04-renvois.png) | **04 · Suivre le signal** · Prioritaire<br><br>« Vers » et « Depuis » donnent le sens. Sur le départ, le compte des arrivées remplace le détail du signal. Le trait pointillé et « muet » se complètent.<br><br>**À vérifier** — Afficher le point de départ, la paire et le niveau. Au focus, éclairer la liaison et ses deux extrémités. On doit pouvoir retrouver l’envoi muet sans couleur. |
| [![Modifier un envoi](captures/05-menu.png)](captures/05-menu.png) | **05 · Modifier un envoi** · Prioritaire<br><br>Le clic droit sur Master révèle « Régler les envois… » après des actions de bibliothèque et de mesure. Le clic principal cadre le destinataire.<br><br>**À vérifier** — Garder le clic de navigation actuel sur la flèche. Rendre le réglage visible à côté du départ. Le menu clavier et le clic doivent ouvrir le même envoi. |
| [![Corriger une voie hors limites](captures/06-route4.png)](captures/06-route4.png) | **06 · Corriger une voie hors limites** · À corriger<br><br>Sur une destination stéréo, 1→3 est refusé. L’aide commence par la consigne sur les doublons. Le bouton est bien bloqué.<br><br>**À vérifier** — Écrire « Master a deux entrées. Le canal 3 n’existe pas. » Pour un doublon, nommer la paire répétée. Conserver la saisie et le focus. |
| [![Inverser la stéréo](captures/07-route8.png)](captures/07-route8.png) | **07 · Inverser la stéréo** · Acquis<br><br>La saisie 1:2, 2:1 active Appliquer. Le test vérifie les deux correspondances transmises. Le formulaire laisse un espace important avant le bouton.<br><br>**À vérifier** — Garder le raccourci au clavier. Afficher la reformulation en clair et réunir validation et annulation dans le même pied de dialogue. |

## Hiérarchie et zoom

| Capture | Observation et vérification proposée |
|---|---|
| [![Comparer les trois panneaux](captures/08-couloirs-panneaux-zoom.png)](captures/08-couloirs-panneaux-zoom.png) | **08 · Comparer les trois panneaux** · À alléger<br><br>Bibliothèque, carte et inspecteur se redimensionnent. L’inspecteur vide occupe toute la hauteur. Le cadre du transit et le traitement ont une hiérarchie faible.<br><br>**À vérifier** — Conserver les panneaux. Afficher « Choisissez une carte pour régler le traitement » et proposer de replier. Distinguer le titre du transit du titre de l’effet. |
| [![Dézoomer à 30 %](captures/09-petit.png)](captures/09-petit.png) | **09 · Dézoomer à 30 %** · Prioritaire<br><br>Les boutons latéraux restent grands, le contenu de la carte devient minuscule. La cible du « + » mesure 9,6 px. Son nom accessible est le même sur chaque lien.<br><br>**À vérifier** — Préserver le nom du couloir à l’écran, grossir les cibles ou cadrer avant insertion. Annoncer « Insérer entre Entrée et Égaliseur ». Tester deux liens voisins au clavier et à la souris. |
| [![Comparer l’état de l’égaliseur](captures/10-compare.png)](captures/10-compare.png) | **10 · Comparer l’état de l’égaliseur** · Prioritaire<br><br>Même traitement inséré et contourné. En haut de l’inspecteur « Contournée », près de l’interrupteur « Inactif ». Le contour pointillé de la carte reste utile.<br><br>**À vérifier** — Unifier l’état confirmé et le nom accessible. Un traitement masqué reste contourné. Un traitement absent reçoit une action d’insertion distincte. |

## Inspecteur et courbes

| Capture | Observation et vérification proposée |
|---|---|
| [![Détacher l’égaliseur](captures/11-eq-detache.png)](captures/11-eq-detache.png) | **11 · Détacher l’égaliseur** · Acquis<br><br>La courbe arrive avant la liste quand l’espace est réduit. Une fois détachée, elle passe à gauche et la bande sélectionnée reste ouverte. « Tout réinitialiser » peut évoquer le mixage entier.<br><br>**À vérifier** — Conserver cette adaptation. Renommer le bouton local « Réinitialiser l’égaliseur ». Vérifier que le focus revient à la carte choisie après fermeture. |
| [![Passe-haut](captures/12-hp.png)](captures/12-hp.png) | **12 · Passe-haut** · Acquis<br><br>La courbe et le type de filtre sont immédiats. La précision « contribution théorique » est tout en bas. La courbe est plate dans ce test avec filtre inactif.<br><br>**À vérifier** — Préciser « Théorique » près du titre comme le badge « mesurée » de l’égaliseur. Ne déduire aucun défaut sonore de la courbe simulée. |
| [![Passe-bas](captures/13-lp.png)](captures/13-lp.png) | **13 · Passe-bas** · Acquis<br><br>Le passe-bas reprend la même organisation. Les modèles diffèrent. Une courbe horizontale peut être prise pour une absence de données.<br><br>**À vérifier** — Conserver le même ordre de lecture. Distinguer traitement contourné, calcul indisponible et courbe calculée. Contrôler le cas moteur arrêté. |

## Bibliothèque et effets

| Capture | Observation et vérification proposée |
|---|---|
| [![Inventaire VST3](captures/14-vst.png)](captures/14-vst.png) | **14 · Inventaire VST3** · À relier<br><br>Le catalogue classe par dossier. Les raccourcis sont indiqués en bas. Ce classement diffère de la bibliothèque thématique.<br><br>**À vérifier** — Garder les dossiers pour l’analyse. Ajouter une indication « Classement par thème dans Couloirs › Bibliothèque ». Éviter deux éditeurs concurrents. |
| [![Retrouver un VST3](captures/15-library.png)](captures/15-library.png) | **15 · Retrouver un VST3** · À alléger<br><br>La recherche « voix » retrouve l’effet après une nouvelle analyse simulée. Les titres de thème et sous-thème sont grisés pendant la recherche. Les sous-groupes restent identifiables par le retrait.<br><br>**À vérifier** — Conserver le chemin de catégorie lisible pendant le filtrage. Vérifier que supprimer la recherche ramène au dernier effet sans défilement manuel. |
| [![Classer un VST3](captures/16-classer.png)](captures/16-classer.png) | **16 · Classer un VST3** · Acquis<br><br>Les champs acceptent un nom libre et le second est facultatif. « Automatique » reprend la catégorie déclarée. Le bouton Classer se répète sur chaque ligne.<br><br>**À vérifier** — Garder l’action accessible au clavier. Laisser le nom de l’effet dominant. Expliquer « Reprendre le thème de l’éditeur » au survol ou au focus. |

## Comprendre et mesurer

| Capture | Observation et vérification proposée |
|---|---|
| [![Dictionnaire DSP](captures/17-tab2.png)](captures/17-tab2.png) | **17 · Dictionnaire DSP** · À alléger<br><br>Trois colonnes importantes entourent une fiche parfois très courte. Les noms techniques, l’aide et les notes rivalisent avec la fonction sélectionnée.<br><br>**À vérifier** — Conserver les panneaux repliables. Faire dominer le nom lisible, puis le rôle. Mettre l’identifiant en secondaire. Si aucun extrait n’est publié, réduire la place réservée au code. |
| [![Mesures](captures/18-tab3.png)](captures/18-tab3.png) | **18 · Mesures** · Prioritaire<br><br>Sous « Mesure par cible », l’onde et la réponse visent la source mono, le spectre affiche Master. Les titres le précisent mais le sélecteur commun suggère une portée globale.<br><br>**À vérifier** — Marquer « Suit la cible » ou « Master fixe » dans chaque titre. Changer de source doit rendre immédiatement visibles les panneaux qui suivent. Ne pas changer le signal mesuré en silence. |
| [![Session](captures/19-tab4.png)](captures/19-tab4.png) | **19 · Session** · Prioritaire<br><br>« Enregistrer la session » et « Enregistrer » voisinent. Le premier sauvegarde les réglages, le second lance une prise audio du Master.<br><br>**À vérifier** — Nommer l’objet et le résultat. Un utilisateur doit pouvoir sauvegarder sa configuration sans démarrer une prise et trouver le rendu depuis cette zone. |

## Rendu hors ligne

| Capture | Observation et vérification proposée |
|---|---|
| [![Trouver le rendu](captures/20-bouton.png)](captures/20-bouton.png) | **20 · Trouver le rendu** · À clarifier<br><br>« Rendu hors ligne… » est bien présent dans Couloirs. Son style est voisin des commandes de panneau et il devient « Rendu… » sous 850 px de largeur de vue.<br><br>**À vérifier** — Garder une seule commande de calcul. Ajouter depuis Session un lien vers cette commande. Expliquer dans la page le prérequis manquant quand elle est indisponible. |
| [![Préparer le rendu](captures/21-emptyrender.png)](captures/21-emptyrender.png) | **21 · Préparer le rendu** · Acquis<br><br>Sans fichier ni options, Lancer est bloqué. L’interpolation et le format demandent un choix. Le trajet est résumé dans un paragraphe.<br><br>**À vérifier** — Garder les choix explicites et le chemin imposé. Signaler le premier élément manquant au voisinage du bouton. Ne pas exiger d’insérer de lecteur. |
| [![Vérifier le fichier produit](captures/22-dialog.png)](captures/22-dialog.png) | **22 · Vérifier le fichier produit** · Prioritaire<br><br>Le dialogue précise un envoi direct à 0 dB et l’exclusion des transits, des autres sources, des lecteurs et de Cue. Le trajet peut donc différer du direct.<br><br>**À vérifier** — Détacher « Fichier › Source › Mix › Master traité › WAV » du texte secondaire. Rendre les exclusions visibles avant lancement. Indiquer où retrouver le WAV. |
| [![Pendant le calcul](captures/23-lock.png)](captures/23-lock.png) | **23 · Pendant le calcul** · À clarifier<br><br>Verrou modal, PANIC et Annuler disponibles. Avec une prise simultanée, trois commandes d’arrêt coexistent. « Arrêter » seul a une portée ambiguë.<br><br>**À vérifier** — Nommer « Arrêter la prise Master », « Arrêter la prise du couloir » et « Annuler le rendu ». Tester chaque commande sur son seul destinataire. Conserver l’explication de PANIC. |

## Diagnostic

| Capture | Observation et vérification proposée |
|---|---|
| [![Diagnostic](captures/24-tab5.png)](captures/24-tab5.png) | **24 · Diagnostic** · À relier<br><br>Le moteur, ses mesures et le journal ont des zones distinctes. Dans le scénario vide le journal indique « Aucun événement ». La commande Couloirs est éloignée du titre du moteur.<br><br>**À vérifier** — Garder le journal technique et distinguer l’état de connexion d’une absence d’événements. Sur erreur de routage, proposer un lien vers le couloir identifié quand son identifiant est disponible. |
