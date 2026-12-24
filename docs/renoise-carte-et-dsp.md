# De Renoise au Master, puis au dictionnaire DSP

Ce parcours suit la source **rerenoise** dans SCMixer sous Windows. Les neuf captures montrent plusieurs moments de la session. Cliquez sur une image pour l’ouvrir à sa taille d’origine. Les commandes de création et de publication des variantes ont été ajoutées après ces captures.

[Entrées](#1-vérifier-les-entrées) · [Carte](#2-suivre-le-signal) · [Variantes](#5-créer-une-variante-de-gfx-rlpf) · [Diagnostic](#9-lire-le-journal)

## 1. Vérifier les entrées

Dans **Mixage**, ouvrez **Modifier la source**. La première ligne de **Paires d’entrée** indique les canaux que le premier traitement reçoit en premier. Ici, une seule paire utilise les entrées 1–2. Les points libres de la carte indiquent les autres entrées disponibles.

[![Source rerenoise avec la paire 1–2 sélectionnée et les entrées libres à partir de 3](images/renoise-decembre/entrees.png)](images/renoise-decembre/entrees.png)

Avec deux paires, l’ordre compte. Si vous placez les entrées physiques 3–4 avant 1–2, les canaux 1–2 du couloir transportent les entrées 3–4. Les canaux 3–4 du couloir transportent alors les entrées 1–2.

## 2. Suivre le signal

Ouvrez **Couloirs** et cliquez sur **Tout voir**. Partez du cadre d’entrée à gauche. Le trait continu rejoint le Master, puis les sorties physiques 1–2. Le lien en pointillé vers Cue porte la mention *muet*. Ce trajet existe, mais cet envoi est coupé.

[![Carte à 73 % montrant le couloir de Renoise, le Master et le Cue muet](images/renoise-decembre/carte.png)](images/renoise-decembre/carte.png)

Un **couloir** regroupe les étapes d’un trajet. Un **traitement** modifie le son à un endroit de ce trajet. Dans SuperCollider, un **bus audio** transporte les échantillons entre les nœuds. Plusieurs bus peuvent servir à un même couloir, en particulier lorsqu’il se divise en branches.

## 3. Comparer les branches

Cliquez sur **Cadrer** dans le cadre de Renoise. Le répartiteur est en mode **Copie, sans coupure**. Les deux branches reçoivent le même signal. La première contient GFX RLPF et le VST3 bx_blackdist2. La seconde passe par un passe-bas. **Somme** réunit les deux avant **Mix**.

[![Vue rapprochée du répartiteur et de ses deux branches qui rejoignent Somme](images/renoise-decembre/branches.png)](images/renoise-decembre/branches.png)

Utilisez **S** pour écouter une branche seule. Ouvrez **Afficher** pour retrouver les traitements contournés. Pour identifier une paire précise, [réglez les sondes avant et après le traitement](guide-couloirs.md#suivre-une-paire-dans-un-couloir-à-quatre-canaux).

## 4. Vérifier un VST3 qui semble laisser passer le son

Dans **Effets VST3**, cherchez le nom du plug-in. **Prêt** indique que le catalogue le reconnaît. Le panneau **Inserts par source** indique la position d’insertion sur la source. Ici, le prochain insert sera placé avant Mix.

[![Catalogue VST3 et position avant Mix sur la source stéréo](images/renoise-decembre/vst3.png)](images/renoise-decembre/vst3.png)

Pour traiter une branche précise, utilisez le **+** de son lien sur la carte. Si un VST3 stéréo reçoit du silence dans un couloir à quatre canaux, sélectionnez son bloc, puis vérifiez **Canaux traités par le VST3** dans l’Inspecteur. Choisissez la paire qui présente du niveau. L’autre paire continue sans cet effet, ce qui peut expliquer pourquoi le son reste audible même si le vumètre du plug-in ne bouge pas.

## 5. Créer une variante de GFX RLPF

Cherchez **GFX RLPF** dans **Dictionnaire DSP**. La fiche relie les réglages à la formule SuperCollider `RLPF.ar(dry, hz, resQ, levelDb.dbamp)`. Le signal entre par `dry`. Le réglage `hz` fixe la coupure, une valeur plus basse de `resQ` accentue la résonance et `levelDb` règle le gain de sortie. Commencez à faible volume.

[![Fiche GFX RLPF avec les arguments de RLPF.ar et la conversion du gain en amplitude](images/renoise-decembre/gfx-rlpf.png)](images/renoise-decembre/gfx-rlpf.png)

Le bouton **Copier** de la capture s’appelle désormais **Copier le code**. Il place le texte dans le presse-papiers. Pour obtenir un effet modifiable, démarrez le moteur puis suivez ces étapes.

1. Dans **Code**, cliquez sur **Créer une variante…**. La copie reprend la formule et les variables de GFX RLPF.
2. Nommez-la *RLPF doux*. Dans **Note**, décrivez la modification. Conservez les crédits de l’effet d’origine.
3. Pour réduire le niveau de moitié, essayez `RLPF.ar(dry, hz, resQ, levelDb.dbamp) * 0.5`. Cliquez sur **Vérifier**, puis **Enregistrer**.
4. Dans **Couloirs**, ouvrez la **Bibliothèque** et cherchez *RLPF doux* ou *Filtres*. Insérez la copie sur le lien voulu. L’effet original reste disponible.

### Publier une fiche locale

Dans **Variantes**, sélectionnez la copie enregistrée puis **Publier dans le dictionnaire local**. Recherchez son nom dans **Dictionnaire DSP**. Elle figure dans **SC-DSP · Filtres** avec la mention **Personnel**. La Bibliothèque utilise les mêmes thèmes pour les effets SC-DSP.

| Action | Résultat |
|---|---|
| Régler une instance dans l’Inspecteur | Seule cette instance change. |
| Enregistrer une variante | La copie est disponible dans la Bibliothèque. |
| Publier dans le dictionnaire local | Une fiche présente la formule, les variables et la note. Les enregistrements suivants actualisent cette fiche. |
| Retirer du dictionnaire local | La fiche disparaît. La copie reste disponible dans la Bibliothèque. |

Cette publication reste sur le poste. Elle ne transmet aucun fichier à GitHub ou au catalogue partagé SC-DSP. Pour essayer une autre formule sans modifier une fiche publiée, créez une nouvelle variante à partir de la copie.

## 6. Reconnaître une fiche du moteur

Cherchez `mx_laneSelect_{width}`. Ce sélecteur A/B lit les signaux avec `In.ar`, adoucit la transition avec `VarLag.kr` et remplace le signal du bus avec `ReplaceOut.ar`. Le tableau indique quels arguments dépendent du graphe et lesquels sont réglables.

[![Fiche du sélecteur A/B avec les arguments de lecture, de transition et de remplacement](images/renoise-decembre/selecteur.png)](images/renoise-decembre/selecteur.png)

Cette fiche décrit un mécanisme de routage. Vous pouvez copier son code et prendre des notes. La création de variantes est proposée sur les effets SC-DSP, les passe-haut et passe-bas de source, le compresseur et le limiteur de sortie.

## 7. Créer un transit stéréo

Dans **Couloirs**, choisissez **Nouveau transit…**. Nommez-le *Musique*, indiquez une largeur de **2** et sélectionnez **Master**. Saisissez `1:1, 2:2` pour envoyer le canal 1 du transit vers le canal 1 du Master et le canal 2 vers le canal 2.

[![Dialogue de création du transit avec destination Master et exemple de correspondance stéréo](images/renoise-decembre/transit.png)](images/renoise-decembre/transit.png)

Cliquez sur **Créer le transit**, puis envoyez Renoise vers *Musique*. Si vous souhaitez uniquement le signal traité, désactivez aussi l’envoi direct de Renoise au Master pour éviter d’entendre les deux chemins en parallèle.

## 8. Lire la réponse du Master

Sur cette capture, le point 1 est un **coupe-bande** centré sur **3.03 kHz** avec une largeur de **1.02 octave**. Le creux du trait épais montre la réponse mesurée de la chaîne. Les traits fins représentent les contributions théoriques des bandes.

[![Égaliseur du Master avec le point coupe-bande ouvert à 3.03 kHz](images/renoise-decembre/egaliseur.png)](images/renoise-decembre/egaliseur.png)

Cette capture montre l’ancien écran **Retour à la carte**. Dans la vue unifiée, sélectionnez l’égaliseur du Master sur la carte et utilisez l’Inspecteur.

## 9. Lire le journal

Ouvrez **Diagnostic**, puis **Moteur et journal**. Recherchez le nom du plug-in. Ici, Xrack Pro passe de `opening` à `active`, puis le journal indique le rétablissement du chemin direct et le retrait de l’insert. Ces lignes permettent de dater l’ouverture et le retrait. Pour vérifier le signal reçu, utilisez les sondes du couloir.

[![Journal de démarrage, chargement des VST3 et erreurs de chemin SuperCollider](images/renoise-decembre/journal.png)](images/renoise-decembre/journal.png)

Les erreurs de chemin et le message de préchauffage de la mesure sont des événements distincts. La capture seule ne permet pas de les relier au niveau d’entrée du VST3. Si vous partagez un journal, vérifiez les chemins personnels et les identifiants qu’il contient.
