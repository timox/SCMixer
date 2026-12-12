# Carte des couloirs : retour d'essai pour Claude Design

12 décembre 2026. Essai de la carte livrée sur la branche `couloirs-carte/lots-1-a-3`. Elle met en œuvre `design-system/couloirs.md` § 9 et les maquettes `Couloirs-carte-1-vue-ensemble` et `Couloirs-carte-2-master-detail`.

## Avis de l'utilisateur après essai

> L'interface est mieux, mais ingérable avec un seul clic.

> On se perd dans les différents niveaux de zoom.

> Le fait de ne pas pouvoir ne pas tout afficher est parfois gênant.

### Direction demandée après avoir vu les captures

L'utilisateur a précisé ensuite ce qu'il attend :

- **Un zoom prévisible.** Aujourd'hui on tombe sur certains niveaux de zoom « par hasard » et on ne peut pas les suivre. Le zoom doit servir uniquement à s'ajuster : agrandir ou réduire ce qui est déjà disposé, sans réorganiser la carte ni changer de mode d'affichage.
- **Aucune taille imposée par l'écran.** La carte actuelle donne l'impression de vouloir tout faire tenir dans la fenêtre. Elle doit être une surface sans limite de taille, qu'on parcourt et qu'on zoome.
- **Le placement libre des blocs d'un couloir.** On doit pouvoir déplacer chaque bloc sur la carte, et la carte garde ce placement.
- **Choisir quels couloirs afficher**, sans réduire la taille d'un couloir pour le faire tenir.
- **Une carte par couloir, sans limite de taille** : le couloir d'une source (la source et son traitement), chaque bus, chaque sortie. Une carte séparée réunit à la demande les enchaînements choisis, par exemple une source, le bus qu'elle alimente et la sortie.
- **Un menu contextuel** (clic droit) sur les éléments de la carte.
- **Ne pas afficher une étape contournée**, directement, sans passer par la gélule une à une.
- **Idéalement, partir d'un couloir vide.** Un nouveau couloir ne montre que l'entrée et la sortie, et l'utilisateur y ajoute les traitements dont il a besoin. Aujourd'hui, chaque source arrive avec neuf étapes fixes (Entrée, Lissage, Compresseur d'entrée, Égaliseur, Passe-haut, Passe-bas, Transposition, Compresseur multibande, Mix), presque toutes contournées. Ce sont elles qui remplissent les mini-chaînes et les couloirs ouverts (captures 01 et 08).
  - Note pour la mise en œuvre : ces étapes fixes viennent du moteur. Les cacher tant qu'elles sont contournées relève de l'affichage. Les retirer vraiment du couloir touche au graphe SuperCollider et demande une décision séparée.
  - L'utilisateur ne sait pas encore s'il est possible de partir de zéro, selon le programme et la complexité. Ce que montre le moteur : chaque étape d'une source est un nœud SuperCollider séparé. Le passe-haut et le passe-bas savent déjà être absents, avec un indicateur « inséré ». Entrée (gain, canaux) et Mix (volume, envois, envoi Cue) doivent rester. Un couloir « vide » serait donc **Entrée → Mix**.
  - Démarche retenue, en deux temps :
    1. **Affichage seul, à concevoir maintenant.** Sur la carte, les étapes fixes contournées sont cachées par défaut. Le menu contextuel permet de les afficher ou de les ajouter. Visuellement, on part d'un couloir presque vide, sans rien changer au son. La maquette doit montrer cet état par défaut et le chemin pour faire apparaître ou ajouter une étape.
    2. **Vrai couloir vide dans le moteur, plus tard, si le besoin se confirme.** On étend l'indicateur « inséré » aux autres étapes fixes. Il faut alors vérifier les presets, les sessions existantes, le redémarrage du moteur et l'échec d'une insertion. C'est une décision audio réservée à l'utilisateur, hors du périmètre du designer.
- **La liste des couloirs ne sert qu'en tant que liste.** Elle n'a pas à devenir une vue graphique ; le graphe appartient aux cartes.

Pour le modèle : dans le moteur, le couloir d'une source contient déjà sa chaîne de traitement (Entrée → … → Mix) et ses envois. Master, Cue et chaque bus sont des couloirs à part. L'utilisateur confirme que ce découpage lui convient : la source et son traitement restent un seul couloir, donc une seule carte.

### Menu contextuel

Il faut le préciser clairement : **la carte n'a pas de menu contextuel**. Le clic droit ne fait rien sur un groupe, une bande, un lien, une sortie ou le fond. Deux exceptions, que rien ne signale à l'écran :

- sur une étape contournée (gélule ambre), le clic droit ouvre un petit menu « Réactiver » / « Masquer » (capture 05) ;
- sur une carte de traitement, le clic droit ouvre la fiche DSP, sans menu.

Aujourd'hui, toutes les actions passent donc par le clic gauche sur de petites cibles ou par la barre du haut.

## Conditions de l'essai

- **Couloirs** : 30 sources réelles, plus Master et Cue, lus dans le moteur de la branche. SuperCollider n'était pas démarré, car l'application installée occupait déjà le pilote audio.
- **Données ajoutées pour la démonstration** : les noms d'instruments, un bus « Bus batterie » qui reçoit les 4 premières sources, et un répartiteur 3 bandes sur Master. Le moteur refuse de créer un bus quand SuperCollider est arrêté.
- **Fenêtre** : 1800 × 900 avec le thème réel. Les vumètres sont vides parce qu'il n'y a pas d'audio.

## Les captures

| Fichier | Ce qu'on voit | Ce qui pose problème |
|---|---|---|
| `01-vue-ensemble-30-sources.png` | Les 33 couloirs repliés, en trois colonnes plus une colonne de sorties à droite, avec « Ajuster » (90 %). Chaque groupe montre son nom, ses entrées, son vumètre, M / S et sa mini-chaîne. | La mini-chaîne aligne 9 à 10 pastilles identiques sur chaque source : les étapes contournées (PH, PB, Tr, MB) y prennent autant de place que les étapes actives. Rien ne distingue une source d'une autre d'un coup d'œil. Le sous-titre de Master est coupé (« 27 env… »). |
| `02-source-selectionnee-envois.png` | Kick sélectionné (cadre bleu). | L'envoi de Kick vers « Bus batterie » n'est pas tracé : le survol de la souris (ici sur Acoustique) l'emporte sur la sélection. Le lien affiché descend le long de la colonne et passe devant les ports des autres groupes. |
| `03-master-ouvert-bandes.png` | Master ouvert. Les autres couloirs passent en colonne à gauche, avec « + 24 couloirs repliés ». On voit le répartiteur avec ses 3 poignées numérotées, les 3 bandes en pointillé, la somme et la sortie. | Les liens du répartiteur traversent la ligne des onglets de bande. Le retour de la bande « Aigu » fait un grand détour en pointillé. Le traitement de la bande Grave s'appelle « Traitement » au lieu de « Compresseur ». |
| `04-master-ouvert-zoom-100.png` | Même vue à 100 %, Master survolé : les envois des sources visibles convergent vers son port. | Les liens arrivent en peigne sur un seul port. On ne sait pas d'où vient chacun dès qu'on fait défiler. |
| `05-menu-gelule-contournee.png` | Clic droit sur la gélule « Passe-haut infra » : menu « Réactiver » / « Masquer ». | C'est le seul menu de la carte, et rien n'indique qu'il existe. |
| `06-etapes-masquees-compteur.png` | Les 5 étapes contournées de Master sont masquées. L'en-tête affiche « 5 masquées » et la barre propose « Afficher les étapes masquées ». | Masquer se fait gélule par gélule : il n'y a pas de « masquer toutes les étapes contournées » par couloir ni pour toute la carte. |
| `07-masquees-revelees.png` | Le compteur, cliqué, remontre les étapes masquées, en atténué. | — |
| `08-trois-couloirs-ouverts.png` | Kick, Bus batterie et Master ouverts en même temps (71 %). | À 71 %, le texte des cartes devient très petit. La chaîne de Kick occupe toute la largeur alors que 7 de ses 11 étapes sont contournées. |
| `09-zoom-60-en-tetes.png` | Zoom à 60 % : les cartes n'affichent plus que leur en-tête. | **Dézoomer ne montre pas plus de couloirs** : les colonnes s'élargissent pour remplir l'écran et tout rétrécit. On perd en lisibilité sans rien gagner en vue d'ensemble. |
| `10-zoom-40-replie.png` | Zoom à 40 % : tout se replie. | Même constat, en pire : le texte est illisible et la moitié basse de l'écran est vide. Trois comportements selon le zoom (complet, en-têtes, replié), sans repère à l'écran pour savoir lequel est actif. |
| `11-filtre-traitements.png` | Filtre « Avec traitements » : seuls Kick, Bus batterie et Master restent. | Kick s'étire sur toute la largeur et le reste de l'écran est vide. |
| `12-recherche-guitare.png` | Recherche « guitare » : Guitare G et Guitare D. | — |
| `13-presentation-liste.png` | La présentation « Liste », pour comparer : rangées de cartes complètes, réordonnables par glisser. | C'est la seule présentation où l'on peut glisser-déposer. |

## Inventaire des interactions de la carte

| Geste | Où | Effet |
|---|---|---|
| Clic | chevron d'un groupe | ouvre ou replie le couloir |
| Clic | en-tête ou corps d'un groupe | sélectionne le couloir (cadre bleu, envois tracés) |
| Clic | pastille de mini-chaîne | ouvre le couloir et sélectionne l'étape |
| Clic | carte de traitement | sélectionne l'étape et ouvre l'inspecteur |
| Double-clic | carte de traitement | ouvre les réglages de l'étape |
| Clic droit | carte de traitement | ouvre la fiche DSP |
| Clic droit | gélule contournée | menu « Réactiver » / « Masquer » |
| Clic | « n masquées » | remontre ou recache les étapes masquées du couloir |
| Clic | « + n couloirs repliés » | replie **tout** (comportement inattendu) |
| Clic | fond | efface la sélection |
| Ctrl + molette | carte | zoom autour du pointeur |
| Glisser | fond | déplace la vue |
| Survol | groupe | trace ses envois, à la place de ceux de la sélection |

Le clic droit sur un groupe, une bande, un lien, une sortie ou le fond ne fait rien.

## Questions pour le designer

1. **Menu contextuel** : sur quels objets doit-il exister (groupe, bande, étape, lien, fond de carte), et avec quelles actions ? Par exemple : ouvrir ou replier, isoler ce couloir, masquer les étapes contournées du couloir, muet / solo, renommer, ajouter une étape ici, supprimer le bus, aller à la source ou à la destination d'un envoi.
2. **Zoom** : faut-il garder trois paliers (complet, en-têtes, replié) déclenchés par le zoom ? Ou plutôt un zoom purement optique, avec une disposition fixe qui montre davantage de couloirs quand on dézoome, et des paliers de détail choisis explicitement (boutons « Détail / En-têtes / Replié ») ? Il faudra aussi un repère visible du palier en cours.
3. **Choisir ce qu'on affiche** : il manque un moyen de cacher des couloirs entiers (Cue, sources inutilisées) ou des familles d'éléments (étapes contournées, envois muets, Talkback…). Faut-il un panneau « Affichage » avec des cases, des vues enregistrées, ou « Isoler » sur un groupe ?
4. **Mini-chaîne** : faut-il n'y montrer que les étapes actives, avec un compteur « + n contournées » ?
5. **Envois** : quelle priorité entre sélection et survol ? Comment désigner l'origine des liens qui arrivent en peigne sur un même port ?
6. **Sous-titre des sorties** : « 27 envois » sur Master compte en réalité les couloirs qui **arrivent** sur Master. Faut-il plutôt écrire « 27 entrées » ou « reçoit 27 couloirs » ?

## Défauts côté code relevés pendant l'essai

- **Corrigé** : « Ajuster » pouvait se caler à 30 % quand on l'appelait avant que la carte ait sa taille, ou mesurait une disposition déjà déformée par le zoom en cours. Il mesure désormais à 100 %, puis réduit si besoin.
- **À corriger** : une étape ajoutée par l'utilisateur dans une bande ou un bus s'affiche sous le nom générique « Traitement » au lieu de son type (Compresseur, Limiteur).
- **À corriger** : cliquer « + n couloirs repliés » replie tout au lieu d'afficher ces couloirs.
