# SCMixer · Que voit-on en premier ?

**Audit d’ergonomie, de design et d’accessibilité · [version testée b5580cf](https://github.com/timox/SCMixer/tree/b5580cf) · après les PR 123, 124 et 125**

**Conserver la carte.** À distance, on devrait d’abord repérer les couloirs et le chemin du son. En se rapprochant, on devrait distinguer les traitements des départs. Les paramètres détaillés ont déjà leur place dans l’inspecteur. Aujourd’hui, c’est souvent la répétition des contours et des boutons qui attire le regard.

[Tableau visuel · 24 captures et leurs corrections](tableau.md) · [Méthode et limites](#vérifications)

## Ce qui a déjà été corrigé

- **Mixage et Couloirs** sont deux entrées stables. Les tranches proposent « Couloirs ». La carte conserve ses outils locaux d’insertion. Le bouton global « Ajouter un traitement » a disparu.
- **Les renvois** ont un sens lisible, « Vers » et « Depuis ». La coupure a aussi un libellé et un trait discontinu. Les fonds translucides distinguent déjà l’entrée du transit.
- **Les courbes** de l’égaliseur et des filtres sont accessibles dans l’inspecteur. Le détachement conserve la bande sélectionnée. L’édition ne justifie aucune vue parallèle.
- **Les choix engageants** sont explicites pour le gain de somme, l’interpolation et le format du WAV. La recherche retrouve un sous-thème VST3 replié. Les touches de sécurité restent utilisables dans les familles testées.

## Priorité 1 · Rétablir la hiérarchie sur la carte

![Carte avec deux renvois vers Master et Cue](captures/04-renvois.png)

Le nom du couloir, celui de l’effet et celui du renvoi utilisent tous **11 px, demi-gras et la couleur textStrong**. Les trois cadres partagent un rayon de 10 px. Le cyan signale tour à tour le couloir courant, le lien survolé, les « + » et le focus. Un renvoi prend alors l’apparence d’un petit traitement. Même une palette parfaitement contrastée ne donne pas d’ordre de lecture à ces éléments.

| Ordre de lecture proposé | Traitement graphique avec le thème actuel | Comportement attendu |
|---|---|---|
| 1 · Où suis-je ? | Nom du couloir en **14 px** — fontTitle — sur un bandeau continu. Conserver le fond translucide et la mention ENTRÉE, TRANSIT ou SORTIE. Filet de catégorie au bord du bandeau. | Clic sur le titre pour sélectionner, « Cadrer » pour centrer. Un repère de sélection sur le bandeau suffit. |
| 2 · Où va le son ? | Un groupe **Routage** au bord droit. Lignes plates avec flèche et destination en **12 px**. À l’arrivée, « Depuis… » au bord gauche. Le lien rejoint la ligne correspondante. | La ligne règle l’envoi existant. La flèche cadre l’autre couloir. Même envoi accessible aux deux extrémités. |
| 3 · Qu’est-ce qui transforme le son ? | Garder les cartes opaques et le pictogramme DSP ou VST3. Titre **12 px demi-gras**, valeur principale alignée. Réserver le contour marqué de la carte au traitement sélectionné. | « Régler » garde la carte visible. Le titre de l’inspecteur rappelle le couloir et le traitement. |
| 4 · Quel est son état ? | Texte explicite et symbole. Trait discontinu pour un envoi muet. Pastille compacte pour un traitement contourné. Garder lisible son nom. | Distinguer visuellement la sélection, le focus clavier, le contournement audio et le masquage. |
| 5 · Que puis-je faire ? | « + » visible mais discret au repos. Accent au survol ou au focus. Actions secondaires sans cadre permanent. Valeurs techniques en mono. | Conserver la cible cliquable et les raccourcis. Ne jamais cacher une action indispensable derrière le seul survol. |

Ces tailles sont une proposition à tester à 100 %. Elles appartiennent à l’échelle existante. Le signal de catégorie reste indépendant du signal de sélection. Le rouge reste réservé aux alertes et à PANIC. Le focus clavier conserve son anneau de 2 px, même si une autre carte est sélectionnée.

**Vérification en niveaux de gris.** Les trois fonds opaques des badges ont des luminances presque identiques. Les rapports entre fonds valent environ 1,00:1 pour Entrée et Sortie et 1,02:1 pour Transit et Sortie. Ce sont des comparaisons entre surfaces, sans seuil de conformité. Les textes de catégorie sur ces mêmes fonds donnent environ 5,7:1, 6,1:1 et 5,5:1 respectivement pour Entrée, Transit et Sortie. Les fonds des couloirs sont différents de ces badges. Entrée et Transit utilisent un voile à 20/255, soit 7,8 %, et la Sortie est transparente. Garder les couleurs, différencier les silhouettes et les positions.

**Test de décision proposé.** Montrer une carte avec deux sources, un transit, Master et Cue, puis masquer les couleurs. Demander de repérer le couloir courant, de suivre une paire jusqu’au Master et d’identifier la liaison muette. Refaire le test à 1280 × 720 avec les deux panneaux ouverts. Relever les erreurs de destination et les clics inutiles avant toute généralisation.

## Priorité 1 · Montrer le trajet réel

Exemple de contenu proposé pour une source à quatre voies. Les valeurs illustrent la lecture attendue. Elles ne décrivent pas une session enregistrée.

| Routage · départ | Destination | Canaux du départ vers la destination | Niveau et état |
|---|---|---|---|
| Mix stéréo | Vers Master ↗ | 1:1, 2:2 · fixe | 0 dB · ouvert |
| Mix stéréo | Vers Cue ↗ | 1:1, 2:2 · fixe | Muet |
| Avant Mix | Vers Transit voix ↗ | 3:1, 4:2 · modifiable | −3 dB · ouvert |

Pour une source reliée directement au Master ou à Cue, les numéros désignent les canaux du **Mix stéréo**. Les sorties physiques viennent ensuite. Pour un transit, montrer la véritable correspondance des canaux des couloirs. Le champ court « 3:1, 4:2 » reste utile au clavier. Indiquer « 3 vers 1 et 4 vers 2 » à la lecture. Signaler les sommes sur une même voie et conserver le refus des boucles. Ne créer ni traitement DSP déplaçable ni nouvelle page.

**Première correction minimale.** Remplacer « reçoit N couloirs » sur le départ par le signal envoyé, son niveau et son état. Garder le nombre de couloirs entrants sur l’en-tête du destinataire. Rendre « Régler les envois » visible et réutiliser le dialogue existant. Tester cette modification avant de regrouper les lignes dans un bloc.

## Priorité 1 · Un sens par mot

| Aujourd’hui | Convention proposée |
|---|---|
| « Contournée » et « Inactif » dans le même inspecteur | Pour un traitement inséré, **Actif / Contourné** et actions **Contourner / Réactiver**. Pour un traitement absent, **Non inséré / Insérer**. Conserver les interrupteurs ordinaires pour les options. |
| « Cacher », « Afficher » à côté des états audio | **Masquer les contournés / Afficher les contournés**. Une action d’affichage ne doit émettre aucune commande audio. |
| « Tout réinitialiser » dans la barre générale et dans un étage | **Réinitialiser le mixage** et **Réinitialiser l’égaliseur**, avec le vrai nom du traitement. Conserver la confirmation et la commande par source. |
| « Annuler » dans la carte et les dialogues | **Annuler la dernière modification** dans la carte, avec objet dans l’infobulle. **Annuler** ferme une saisie. **Annuler le rendu** interrompt le calcul. |
| « Ouvrir le routage », « Destinations », « Régler les envois » | **Sorties physiques** pour le matériel. **Routage du couloir** pour les envois. **Transit** pour un couloir intermédiaire. Réserver **bus SuperCollider** à la description technique. |
| « Enregistrer la session », « Enregistrer », « Rendu hors ligne » | **Sauvegarder la session**, **Enregistrer le Master en direct**, **Rendu hors ligne…**. Le lecteur placé dans la carte reste un outil de lecture. |

## Ordre de correction et critères de sortie

1. **Intitulés et niveaux visuels.** Aligner carte, tranches, inspecteur ancré et détaché, noms accessibles et confirmations. Un même état doit donner la même réponse partout. Vérifier l’égaliseur inséré, absent et contourné sur source et Master.
2. **Routage.** Suivre puis modifier une paire depuis chaque extrémité. Un clic de navigation ne modifie aucun son. La destination et le gain restent lisibles avant d’ouvrir un menu.
3. **Zoom et fenêtres.** À 30 %, le « + » de 18 px devient un dessin de 5,4 px et sa cible de 32 px mesure **9,6 px**. Viser 24 px logiques au minimum à l’écran, sans recouvrement. Si plusieurs cibles sont trop proches, cadrer la zone avant de proposer l’insertion. Garder le clavier et tester le focus sans souris.
4. **Reste de l’application.** Distinguer inventaire et bibliothèque, cible de mesure et Master, lecture en direct et export. Voir les critères détaillés du [tableau](tableau.md).

## Vérifications

Les captures ont été produites pour cet audit avec les vrais composants Qt Quick, Qt 6.8.2 sous Linux hors écran, en français et avec des données simulées. Les scénarios sont indépendants. Les noms de source, les compteurs, les courbes de test et les fichiers ne représentent pas une session réelle. Les captures de panneau isolé ne montrent pas toute la fenêtre.

Les essais ont couvert le clic droit sur le renvoi, les correspondances valides et invalides, les choix obligatoires, le zoom, le détachement, la persistance du classement après changement de chemin simulé, la recherche, les confirmations, PANIC au clavier, le verrou modal et les raccourcis dans les sept familles. Les tests de contraste des champs de saisie examinés passent. Le constat sur les états a été revérifié avec un égaliseur explicitement inséré et contourné. Un test sépare bien cette situation de l’insertion d’un étage absent.

**Limites.** Aucune conclusion sur le son produit, le temps de rendu, le comportement d’un VST tiers ou les performances sur scène. Restent à tester sous Windows le DPI à 125 % et 150 %, les lecteurs d’écran, les fenêtres sur plusieurs moniteurs et la manipulation sur une grande session réelle. Aucun test utilisateur chronométré ni certification d’accessibilité. Les corrections sont des propositions.

**Sources à relire** · [thème](../../../desktop/qml/theme/Theme.qml) · [fonds](../../../desktop/qml/panels/LaneBackdrop.qml) · [couloir et insertion](../../../desktop/qml/panels/LaneMapLane.qml) · [traitement](../../../desktop/qml/panels/LaneTreatmentCard.qml) · [renvoi](../../../desktop/qml/panels/LaneMapPortal.qml) · [menus](../../../desktop/qml/panels/LaneMapMenus.qml) · [états](../../../desktop/qml/controls/Contract.js) · [rendu](../../../desktop/qml/panels/LaneView.qml) · [envois](../../../engine/src/sc/commands.js) · [matrice](../../../engine/sc/lane-matrix.scd).
