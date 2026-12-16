# Suivre le signal dans SCMixer

[Démarrage](guide-demarrage.md) · [Trajet Renoise réel](renoise-timoxvasio-scmixer.md) · [Galerie de la session](captures.md)

La nouvelle galerie montre une source réelle Renoise, ses trois bandes, leur somme et les destinations Master/Cue. Les exemples ci-dessous conservent leurs sessions de démonstration et leurs propres valeurs de coupure ; ils ne décrivent pas tous le même montage.

Une piste arrive au casque mais semble absente du mix principal ? Commencez par vérifier sa destination. Si elle rejoint bien le Master, suivez le signal dans la carte pour trouver où son niveau change.

## 1. Vérifier les destinations

Ouvrez **Traitements → Couloirs → Liste**. Lisez la colonne **Destinations** sur la ligne de la source, puis sur celle de son bus, le cas échéant.

[![Kick rejoint Cue et le Bus batterie, qui regroupe quatre sources et rejoint le Master](images/scmixer-liste.png)](images/scmixer-liste.png)

Dans cette session de démonstration, **Kick** arrive directement dans **Cue**. Pour la salle, son signal passe par **Bus batterie**, puis par **Master**. Si vous entendez la grosse caisse uniquement au casque, vérifiez aussi la sourdine **M** du bus. Un envoi direct supplémentaire vers le Master doublerait le trajet.

## 2. Repérer les bandes sur la carte

Double-cliquez sur **Master** pour ouvrir sa carte. Dans cette démonstration, le **Répartiteur** sépare le signal en trois bandes. Sélectionnez sa carte, ouvrez **Inspecteur**, puis **Coupures…** pour lire les fréquences de séparation.

[![Répartiteur du Master avec deux coupures à 250 Hz et 4 kHz](images/scmixer-coupures.png)](images/scmixer-coupures.png)

Ici, le médium couvre la plage de 250 Hz à 4 kHz. Fermez la fenêtre et suivez le repère vert **2** jusqu’à **Somme**, où les trois bandes sont réunies. Les fréquences dépendent de la session.

## 3. Mesurer une bande

Faites un clic droit sur la liaison du médium, puis choisissez **Spectre et mesures ici**. Pour vérifier l’effet d’un traitement, placez une sonde avant et une autre après celui-ci. Comparez les niveaux sur le même passage.

[![Menu de la liaison du médium avec la commande Spectre et mesures ici](images/scmixer-liaison.png)](images/scmixer-liaison.png)

### Exemple en lecture avec Renoise

[![Trois sondes affichent les spectres du grave, du médium et de l’aigu sur les entrées 1 et 2 de Renoise](images/scmixer-renoise.png)](images/scmixer-renoise.png)

Dans cette autre session, les coupures sont à 120 Hz et 2,50 kHz. Les trois sondes sous le répartiteur montrent le contenu de chaque bande. Le plug-in **kHs Clipper** sélectionné à droite est un effet VST3 tiers. Les mesures de SCMixer fonctionnent aussi sans ce plug-in.

### Repères sur la session réelle du 15 décembre

La [galerie des couloirs](captures.md#explorer-le-répartiteur-et-mesurer-le-médium) montre séparément la bibliothèque, l’inspecteur, les coupures et le menu de la liaison. Sur cette session, Renoise alimente une seule source stéréo ; le répartiteur sépare à **120 Hz et 2,50 kHz**.

[![Sonde spectrale active sur la branche médium de la source Renoise](images/scmixer-couloirs-sonde-medium.png)](images/scmixer-couloirs-sonde-medium.png)

La sonde est placée sur le médium : comparez sa bande utile aux coupures du répartiteur. Pour suivre un traitement, choisissez les points qui l’encadrent ; une sonde sur une autre branche ne permet pas de conclure sur son effet. Chaque sonde consomme aussi des ressources d’analyse : limitez leur nombre si la charge augmente.

## 4. Lire la réponse du Master

Revenez à **Traitements → Vue d’ensemble**, choisissez **Master**, puis **Égaliseur**.

[![Bande médium à 1 kHz et courbes mesurées du centre et des côtés](images/scmixer-egaliseur-master.png)](images/scmixer-egaliseur-master.png)

Le repère **M** indique ici un gain d’environ 1 dB à 1 kHz. La courbe verte en pointillés montre la contribution de cette bande. Les deux courbes épaisses incluent aussi les autres traitements du Master, dont le passe-haut latéral qui atténue les graves sur les côtés.

## 5. Lire un fichier audio

Le **Lecteur de fichier** lit un fichier WAV, AIFF ou FLAC directement dans SuperCollider, sans passer par Renoise ou Mixxx. Le MP3 n’est pas pris en charge.

1. Pour en faire une source à part entière, créez un bus envoyé vers le **Master** avec **Nouveau bus…**. Pour un fichier stéréo, indiquez une largeur de 2 : les canaux se remplissent seuls en `1→1, 2→2`. Vous pouvez aussi ajouter le fichier au son d’une source existante.
2. Ouvrez la carte du couloir et déposez **Lecteur de fichier · WAV, AIFF, FLAC** sur un point **+**.
3. Dans l’inspecteur, cliquez sur **Choisir un fichier…**, puis sur **Lecture**. **Pause** garde la position, **Revenir au début** relit le fichier depuis le début.
4. Réglez **Niveau**, **Boucle** et **Remplacer le son**. Décoché, ce dernier ajoute le fichier au signal du couloir.

Le fichier est lu en continu depuis le disque. Un fichier en 44,1 kHz joué par un moteur en 48 kHz est rééchantillonné. Un fichier mono alimente tous les canaux du couloir. La lecture est arrêtée à l’ouverture de la session et au redémarrage du moteur. Ajouter, retirer ou déplacer un traitement de ce couloir relance la lecture au début.

## 6. Mélanger une version traitée et une version propre

Pour mélanger une version très traitée d’un son avec sa version propre (compression parallèle, dite « New York », ou saturation, distorsion, égalisation…), utilisez le **Répartiteur parallèle · copie**. Contrairement au répartiteur de bandes, il ne filtre rien : chaque branche reçoit le signal entier.

1. Ouvrez la carte du couloir, source, bus ou Master. Depuis la bibliothèque, déposez **Répartiteur parallèle · copie** sur un point **+**. Il crée **Branche 1**, **Branche 2** et leur **Somme**.
2. Laissez **Branche 1** sans traitement. Elle porte le son propre.
3. Dans **Branche 2**, déposez les traitements agressifs : compresseur, écrêteur, égaliseur ou effet VST3.
4. Sélectionnez le répartiteur. Dans l’inspecteur, réglez le niveau de chaque branche, de −60 à +12 dB. Commencez avec la branche traitée basse, puis remontez-la jusqu’au mélange voulu. Le niveau s’applique au relâchement du curseur, sans coupure du son.

Les boutons **M** et **S** de chaque branche servent à écouter une branche seule pour comparer. Les retards ne sont pas compensés entre les branches : un effet qui ajoute de la latence (VST3 à anticipation ou à phase linéaire, écrêteur ×2) décale la branche traitée et peut creuser le son.

## 7. Enregistrer le son d’un couloir

L’**Enregistreur de fichier** écrit dans un fichier WAV le son du couloir à l’endroit où il est placé, sans le modifier. Placé après un traitement, il enregistre le son traité. Placé avant, il enregistre le son d’origine.

1. Ouvrez la carte du couloir et déposez **Enregistreur de fichier · WAV** sur un point **+**.
2. Dans l’inspecteur, choisissez la **Précision** : 16 bits, 24 bits ou flottant 32 bits.
3. Cliquez sur **Enregistrer**, puis sur **Arrêter l’enregistrement**. L’inspecteur indique le chemin du fichier.

Chaque démarrage crée un nouveau fichier dans le dossier des enregistrements du Master. Son nom commence par la date et l’heure, suivies de « couloir- » et du nom du couloir. Ajouter, retirer ou déplacer un autre traitement du couloir n’interrompt pas l’enregistrement. Le fichier est fermé si vous retirez ou contournez l’enregistreur, si la source est reconstruite (entrées, largeur) ou si le moteur s’arrête. Un fichier WAV est limité à 4 Go, soit environ 3 h 50 en stéréo 24 bits à 48 kHz : l’enregistrement s’arrête de lui-même avant cette limite, ou si le disque est presque plein.

Pour comparer le signal d’une source dans le temps, passez à [Onde avant / après](visualisation-onde.md).
