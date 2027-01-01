# Parcours de SCMixer

## 01 · Du premier écran au Studio

Un seul circuit est ouvert à la fois. Une session est la version enregistrée de ce circuit.

![Du premier écran au Studio](images/parcours/accueil.svg)

Pour passer de VST3 à Standalone, ferme le circuit puis choisis Nouveau circuit. L’onglet Session ne change jamais la cible.

## 02 · Créer un circuit

Le choix VST3 ou Standalone apparaît après Nouveau circuit. Donne un nom au circuit et choisis sa base de travail.

![Créer un circuit](images/parcours/creation.svg)

Pour un Standalone vide, la sélection d’une plage de canaux l’ajoute directement. Si aucune sortie n’est disponible, vérifie le périphérique et les sources du mixeur.

## 03 · Construire le traitement

Exemple de carte avec deux branches parallèles. Une chaîne simple peut relier le filtre directement au gain.

![Construire le traitement](images/parcours/carte.svg)

Les traits pleins transportent le son. Les pointillés violets pilotent des réglages. Sélectionne un transit ou une branche pour ouvrir la bibliothèque. Les liaisons entre réglages exposés concernent le VST3.

## 04 · Exposer et réutiliser un réglage

Fonctionnement proposé dans la carte du circuit. Chaque traitement peut exposer plusieurs réglages. Chaque variable possède un nom unique et une unité.

![Exposer et réutiliser un réglage](images/parcours/variables.svg)

Le calcul se configure dans l’inspecteur du traitement cible. Il s’exécute dans le circuit, en dehors du Studio graphique. Un changement de X recalcule chaque cible depuis sa propre base.

### Opérations proposées pour la cible

La carte propose de remplacer la base par X, d’ajouter ou de soustraire X, de pondérer X par un coefficient, de diviser X par une constante non nulle ou de prendre le minimum ou le maximum des deux valeurs. Les calculs directs utilisent des unités compatibles. Le résultat respecte la plage du réglage cible. Pour une base de −6 dB, soustraire X donne −9 dB lorsque X vaut +3 dB et −3 dB lorsque X vaut −3 dB.

Cette proposition étend les [liaisons existantes](vst3/liaisons.md), qui utilisent une variation proportionnelle à la position du réglage source.

## 05 · Écouter le VST3 dans SCMixer

Sous la carte, choisis une source principale. Le second lecteur permet de tester un sidechain sans ouvrir un logiciel hôte.

![Écouter le VST3 dans SCMixer](images/parcours/ecoute.svg)

Le signal auxiliaire commande le traitement. Quitter la carte arrête l’écoute et efface les sélections. SuperCollider joue le circuit pendant la conception. Passe ensuite au Studio graphique. La fabrication finale du VST3 lance le workflow intégré à SCMixer depuis l’export validé par l’API ; SCMixer-Builder reste la référence historique.

## 06 · Utiliser le circuit livré

La cible choisie à la création détermine comment le son entre et sort. Les lecteurs de test restent dans l’éditeur.

![Utiliser le circuit livré](images/parcours/livraison.svg)

Le logiciel hôte fournit le signal principal et la clé externe du VST3. Le Standalone utilise le routage configuré à la création et dans la carte.

## 07 · Fermer ou quitter

Fermer le circuit et quitter SCMixer présentent le même choix. En cours de conception, Ctrl+S enregistre sans fermer.

![Fermer ou quitter](images/parcours/fermeture.svg)

Sans enregistrement, un nouveau circuit est perdu. Pour une session existante, la version enregistrée reste disponible. Si le moteur ne connaît plus la copie de travail, son abandon explicite permet de fermer.
