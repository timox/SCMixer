# Audit d'ergonomie du client Qt

Audit du 30 décembre 2026 sur la version `7a4f0d9`. L'application Qt 6.12 a été lancée et manipulée à 1440 × 900, avec des relevés à 1280 × 720 et 1920 × 1080. Session de démonstration : dix sources, un transit, Master et Cue, moteur audio simulé.

Les constats déjà traités dans [homogeneite](../homogeneite/README.md) (hiérarchie sur la carte, trajet du routage) et dans [interface-onglets](../interface-onglets/README.md) ne sont pas repris.

## Conclusions

- Le graphe est une bonne base et reste en place. Le rangement automatique et le glissement des couloirs vers le haut étaient fautifs : ils sont corrigés avec cet audit.
- Le manque d'air vient surtout de ce qui entoure le graphe : quatre bandes de commandes au-dessus de la carte et un inspecteur qui prend jusqu'à 47 % de la fenêtre.
- Une loupe ciblée est pertinente pour lire la vue d'ensemble. Elle complète le zoom sans le remplacer, car elle ne permet pas de régler.
- La molette au-dessus d'un fader change le volume dans une console qui défile. C'est le premier point à corriger ensuite.

## Rangement automatique (corrigé)

| Avant | Après |
|---|---|
| ![Avant](captures/rangement-avant.png) | ![Après](captures/rangement-apres.png) |

**Placement des colonnes.** `sessionLayout` empilait chaque colonne vers le bas, à partir de la position voulue par son premier couloir. La colonne dérivait à chaque passe : le transit finissait au-dessus de ses sources, Master et Cue en haut, avec un grand vide dessous. Les couloirs qui se gênent sont maintenant centrés ensemble sur la moyenne de leurs positions voulues.

**Tracé des liens.** Un renvoi est dessiné en retrait du bord de son couloir. `sessionLinks` prenait ce couloir pour un obstacle et envoyait tous les liens dans un même faisceau contournant le transit. Le cadre qui porte un bout du lien ne le bloque plus.

| Session | Hauteur de la carte | Écart entre le centre des sources et celui des sorties | Écart vertical moyen des liens |
|---|---|---|---|
| 4 sources | 1515 → 1228 px | 416 → 0 px | 506 → 367 px |
| 10 sources et un transit | 3041 → 2722 px | 659 → 216 px | 933 → 567 px |
| 30 sources et un transit | 9615 → 8262 px | 2247 → 473 px | 2856 → 1714 px |

**Reste à décider.** « Ranger » efface les positions manuelles mais garde les tailles manuelles des cadres. Un cadre agrandi laisse donc un vide après le rangement. Ce comportement est écrit explicitement dans `arrangeAll` et n'a pas été modifié. « Ranger » n'a pas non plus d'annulation, alors qu'il efface tous les placements.

## Glissement d'un couloir vers le haut (corrigé)

- **Butée en haut et à gauche.** `moveFrame` refusait toute position au-dessus de l'origine de la carte. Un couloir tiré plus haut s'arrêtait à y = 0. La carte s'étend maintenant dans ces deux directions, et « Tout voir » inclut le couloir déplacé.
- **Voisin renvoyé dessous.** Un couloir posé en mordant de 18 px sur l'intervalle du voisin du dessus envoyait ce voisin en dessous et décalait toute la colonne. Chaque voisin reste maintenant de son côté : ceux du dessus montent, ceux du dessous descendent.
- **Prise trop fine.** À 24 %, le bandeau à saisir mesure 8 px. La prise descend maintenant jusqu'à 32 px à l'écran, dans l'espace libre entre le bandeau et les blocs. Un geste sur un bloc déplace toujours ce bloc.

La place d'origine du couloir déplacé reste vide jusqu'au prochain « Ranger ».

## Changements récents du graphe

Changements des 29 et 30 décembre : `1e44b8d` (couloirs déconnectés, cadres redimensionnables, « Ranger » global), `3838275` et `e8e670a` (éditeur de chaîne commun), `4db1772` (offres et contournement EQ), `baa7240` (pad X/Y et recherche).

**Ce qui améliore l'usage**

- « Non raccordé · Choisir une destination… » remplace une fausse sortie physique. L'état est clair et l'action est sur place.
- « Ranger » revient à un placement calculé et ne fige plus des positions. Un seul couloir peut encore être rangé depuis son menu.
- La recherche de la bibliothèque ignore les accents, les espaces et les tirets.
- Les chaînes enregistrées s'éditent avec la même carte que la session : rien de nouveau à apprendre.

**Ce qui pose problème**

![Éditeur de chaîne](captures/editeur-chaine.png)

| Priorité | Constat | Proposition |
|---|---|---|
| Critique | L'éditeur de chaîne remplace la carte de la session dans le même onglet, sous le même titre « Couloirs ». Seule une ligne de petit texte, « Éditeur de chaîne VST3 · Essai », indique qu'on n'édite plus la session. | Un bandeau coloré avec le nom du circuit et « Revenir à la session ». Titre du panneau adapté. |
| Critique | Une chaîne vide mène à une impasse. Le « + » annonce « insérer une étape ici » et ouvre la bibliothèque, qui répond que les ports ne reçoivent pas de traitements. | Créer la chaîne avec un transit déjà relié entre l'entrée et la sortie. À défaut, le « + » propose « Créer un transit ici ». |
| Avertissement | « Ranger » agit maintenant sur toute la carte. Il efface aussi les blocs déplacés et les côtés d'attache de tous les couloirs, sans annulation. | Une annulation pour les placements, ou une confirmation quand des positions manuelles existent. |
| Avertissement | La taille d'un cadre agrandi ne peut être remise à sa valeur naturelle par aucune commande. | Double-clic sur la poignée, et retour aux tailles naturelles avec « Ranger ». |
| Avertissement | La poignée « ◢ » recouvre le coin du bloc Routage ou de la sortie. Elle n'a ni nom accessible ni équivalent au clavier. | La placer dans la marge du cadre. |
| Avertissement | Un nouveau transit a « Aucune destination » par défaut. Rien ne dit qu'aucun son n'en sortira. | L'écrire sous le choix : « Ce transit ne sera pas entendu tant qu'il n'est pas raccordé. » |
| Avertissement | Dans « Nouveau couloir de transit », « Largeur du transit en cana… » et « Aucune destina… » sont coupés. « Créer le transit » est loin d'« Annuler ». | Champs sur toute la largeur avec un libellé au-dessus, les deux boutons dans le pied. |
| Amélioration | Le même outil s'appelle « Pad X/Y » dans la bibliothèque et « Surface X/Y » sur la carte. | Garder un seul nom. |
| Amélioration | Un transit sans arrivée est rangé dans la colonne des sources, puis change de colonne dès qu'il est relié. | Le garder dans la colonne des transits. |

L'éditeur Standalone n'a pas pu être ouvert : le moteur simulé n'annonce aucune sortie audio. Le contournement EQ et le pad X/Y ont été relus dans le code, sans essai à l'écran.

## Critique

### 1. La molette change le volume en faisant défiler la console

Cinq crans de molette au-dessus du fader de Kick ont fait passer le volume de 0 à −3,3 dB dans le moteur. La console défile horizontalement : le même geste sert à parcourir et à régler. Le risque est une modification audio involontaire en cours de mixage.

**Proposition :** la molette fait défiler. Elle règle seulement si le fader a le focus ou avec une touche tenue. Point de départ : `RangeControl.qml`, `onWheel`.

### 2. La vue d'ensemble est illisible sans zoomer

La carte s'ouvrait à 22 % (24 % après correction du rangement), 16 % à 1280 × 720 et 28 % à 1920 × 1080. Un texte de 11 px y mesure environ 2,5 px. « Compactes » ne gagne que trois points. Il faut zoomer pour identifier un couloir, puis dézoomer pour en trouver un autre.

**Proposition :** la loupe décrite plus bas et un nom de couloir de taille constante à l'écran, quel que soit le zoom. Ce second point touche à la décision « zoom purement optique » et demande un accord.

### 3. Des commandes sortent de l'écran quand l'inspecteur est ouvert

![Inspecteur](captures/inspecteur.png)

« − », la valeur du zoom, « + », « Ranger » et « Tout voir » sont coupés au bord de la carte. Ils disparaissent au moment où la carte est la plus étroite.

**Proposition :** garder ces cinq commandes toujours visibles, dans un petit groupe flottant au coin de la carte. Les autres passent dans un menu quand la place manque.

### 4. Des éléments ne sont pas accessibles au clavier

La bannière d'erreur disparaît après 5 s et son bouton « Fermer » n'est pas atteignable au clavier. Plusieurs zones cliquables n'ont ni focus ni nom accessible dans le code, dont `ModelSelector`. Constat par lecture du code, sans lecteur d'écran.

**Proposition :** garder une erreur affichée jusqu'à sa fermeture, et rendre « Fermer » et ces zones atteignables avec Tab.

## Avertissements

### Inspecteur

- Vide, il occupe 360 px pour afficher « Choisissez une carte… ».
- Sur « Entrée », il occupe 672 px pour trois réglages visibles. Le nom du couloir et celui de l'étape y sont répétés plusieurs fois.
- Avec la bibliothèque ouverte, il reste environ 440 px à la carte sur 1440.

**Proposition :** une largeur selon le contenu. Fermé quand rien n'est choisi, environ 360 px pour des réglages simples, 760 px pour les éditeurs à courbe. Un seul en-tête : couloir, étape, Précédente et Suivante.

### Commandes autour de la carte

- Environ 190 px sont pris au-dessus de la carte par quatre bandes : application, titre du panneau, barre d'outils, en-tête de carte.
- Bibliothèque et Inspecteur ont chacun deux accès : un bouton et un volet latéral.
- Le couloir courant est nommé dans la barre d'outils, puis dans l'en-tête.

**Proposition :** retirer le titre « Couloirs », déjà donné par l'onglet, et fusionner les deux dernières bandes. Garder les volets latéraux et retirer leurs boutons. La carte gagnerait environ 90 px de hauteur.

### Circulation sur le graphe

- Depuis « Tout voir », le retour à 100 % vise le centre de la carte, souvent vide, et non le couloir choisi.
- Tous les envois ont le même poids. Suivre une paire reste difficile, même avec le nouveau tracé.
- « Supprimer… » est la seule action encadrée dans l'en-tête de chaque couloir, donc la plus visible.
- La bulle d'aide recouvre le dernier couloir à l'ouverture.

**Proposition :** le retour à 100 % cadre le couloir choisi. Les liens du couloir choisi ou survolé ressortent et les autres s'atténuent sans disparaître. « Supprimer… » passe dans le menu contextuel.

### Mixage

![Mixage](captures/mixage.png)

- Six sources sur dix sont visibles à 1440 px, cinq à 1280 et neuf à 1920.
- « Coupure » déborde de son bouton et « Couloirs » est réduit à « Co… », aux trois tailles.
- Des noms sont tronqués : « Caisse … », « Overhe… ».
- Neuf abréviations d'étape (E, L, C, Ég, PH, PB, T, MB, M) sont à mémoriser.
- Les faders Master et Cue ne sont pas alignés, à cause du bouton « Copier Master → Cue ».

**Proposition :** deux boutons courts avec un nom accessible complet, « M » pour la coupure et « S » pour le solo, absent des tranches aujourd'hui, l'ouverture du couloir par un clic sur le nom, et une largeur de tranche étroite au choix. Aligner Master et Cue.

### Messages

« Console fixe » est proposé même quand la session ne le permet pas. La réponse « La console demande des entrées stéréo, Master et Cue stéréo. » reste affichée et décale la page.

**Proposition :** désactiver le bouton et donner la raison à côté.

## Améliorations possibles

- Réglage fin des faders et des boutons rotatifs avec Maj. La course de 160 px donne peu de précision.
- Session, Dictionnaire DSP, Diagnostic et Mesures ont de grandes zones vides et des commandes tassées en haut. Limiter la largeur du contenu et utiliser l'espace libéré.
- Sept onglets de même rang. Diagnostic et Effets VST3 pourraient passer dans un menu secondaire.

## Loupe ciblée

![Loupe](captures/loupe.png)

Un prototype a été essayé dans la vraie carte. Il montre à 100 % le couloir sous le pointeur, pendant que la carte reste immobile. Cette capture précède la correction du rangement.

| Critère | Zoom actuel | Loupe |
|---|---|---|
| Lire un couloir depuis la vue d'ensemble | Deux déplacements, le repère est perdu | Immédiat, le repère reste |
| Comparer deux couloirs | Allers-retours | Déplacer le pointeur |
| Régler | Oui | Non, l'image n'est pas cliquable |
| Clavier et tactile | Boutons disponibles | À prévoir : suivre le couloir choisi |

**Position.** Collée au pointeur, elle cache les couloirs voisins et coupe leur titre. Ancrée du côté opposé, elle laisse voir la cible et ses voisins. C'est la version retenue.

**Recommandation :** l'ajouter comme option de la vue d'ensemble, active sous 70 % de zoom. On repère à distance, on lit à la loupe, puis un double-clic cadre le couloir pour régler. Elle reste un agrandissement optique et ne réintroduit pas les niveaux de détail automatiques, abandonnés au § 10 de la conception des couloirs.

**À vérifier avant intégration :** la cadence avec trente sources, le rendu sous Windows et le comportement au clavier. Elle demande un rendu par carte graphique et n'apparaît pas en rendu logiciel. Le prototype est dans [loupe.patch](loupe.patch) et n'est pas intégré à l'application.

## Ordre proposé

1. Molette sur les faders, commandes de carte coupées, éditeur de chaîne : distinction avec la session et chaîne vide.
2. Largeur de l'inspecteur selon le contenu, fusion des bandes de commandes.
3. Loupe, retour à 100 % sur le couloir choisi, mise en avant des liens.
4. Tranches de Mixage : boutons, noms, alignement de Master et Cue.
5. Erreurs persistantes et accès au clavier.

## Limites

- Aucun son : le moteur était simulé. Les niveaux et la charge n'ont pas été évalués.
- Linux avec un écran virtuel. Ni Windows, ni écran tactile, ni lecteur d'écran.
- Aucun essai avec d'autres utilisateurs. Les propositions, sauf les corrections indiquées et le prototype de loupe, n'ont pas été essayées.

## Suivi des corrections dans SCMixer

La [PR 377](https://github.com/timox/SCMixer/pull/377) apporte le placement des cadres et le déplacement vers le haut. [L’exécution CI 1038](https://github.com/timox/SCMixer/actions/runs/52692320672) qualifie ces changements au commit `f1cb258`.

Les corrections complémentaires modifient les gestes suivants.

- Dans Mixage, la molette parcourt les tranches. Ctrl + molette règle le niveau. Maj affine le déplacement ou le réglage par Ctrl + molette. Le nom ouvre le couloir et le crayon modifie la source. M coupe la source et S commande le solo du couloir.
- Un nouveau brouillon VST3 ou Standalone comporte un transit « Traitements ». Le raccordement aux sorties est automatique si le nombre total de canaux correspond à celui de l’entrée. Les circuits déjà enregistrés conservent leur routage.
- Le bandeau identifie le circuit et sa cible. « Fermer le circuit… » conserve le choix d’enregistrer la session. Le studio reste accessible depuis la session enregistrée.
- Sous 70 % de zoom, la loupe optionnelle suit le survol ou le couloir sélectionné en l’absence de pointeur. Elle exige le rendu accéléré. Le pourcentage revient à 100 % sur le couloir choisi. Le menu « … » regroupe les options et l’aide.
- « Ranger » demande confirmation avant de retirer des placements manuels. Sur la poignée, les flèches changent la taille. Entrée ou un double-clic rétablit la taille naturelle. La suppression reste dans le menu contextuel du couloir.
- Les erreurs restent affichées jusqu’à leur fermeture, sauf délai explicite. Tab et Espace permettent de fermer une erreur et de sélectionner un modèle.

La validation locale couvre le moteur, le placement et des parcours Qt en rendu logiciel. Le rendu accéléré de la loupe avec trente sources, Windows, le tactile, le lecteur d’écran et l’écoute sur matériel restent à qualifier pour ces compléments.
