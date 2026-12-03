# Trois espaces de travail pour SCMixer

Ces maquettes Qt représentent trois espaces partiels et indépendants de SCMixer, sur une session vide. Glissez le titre sur un autre panneau, puis relâchez sur le cadre bleu pour échanger leurs places. Le chevron replie le panneau. Faites glisser les séparateurs pour répartir la surface. Détacher ouvre une fenêtre redimensionnable. Rattacher ou fermer cette fenêtre remet le panneau dans sa zone. Un panneau replié rejoint la barre du haut et libère la place pour les voisins. On peut redimensionner la fenêtre, replier les panneaux depuis leur titre et parcourir les commandes au clavier. Dans l’Atelier, le menu **Affichage** permet aussi de fermer et de retrouver le journal et la fiche DSP. Aucun moteur, fichier de session, périphérique ou signal simulé n’est nécessaire.

| Disposition | Question à trancher | Compromis à observer |
|---|---|---|
| [Console et inspecteur](Console.qml) · [Aperçu](Console.png) | Peut-on surveiller plusieurs tranches tout en réglant une source et en gardant Master et Cue visibles ? | Sur petit écran, la largeur de l’inspecteur réduit le nombre de tranches visibles. |
| [Édition de la chaîne](Chaine.qml) · [Aperçu](Chaine.png) | Peut-on suivre le chemin source → étage → paramètre → onde sans quitter la sélection ? | Priorité aux réglages d’un étage. La comparaison de plusieurs sources demande de changer de sélection. |
| [Atelier à panneaux](Atelier.qml) · [Aperçu](Atelier.png) | Peut-on ajouter le journal ou la fiche à côté de la console, puis retrouver une disposition connue ? | Plus de liberté, mais davantage de largeur requise et de dispositions à tester. La récupération après débranchement du second écran reste à essayer. |

### Ce qu’apportent les références externes

- **Ardour** conserve une liste des tranches depuis laquelle on peut faire réapparaître une tranche masquée. Dans notre proposition Console, la visibilité d’une tranche doit rester une préférence locale. Sa source, son son et ses réglages continuent d’exister. [Manuel d’Ardour, tranches audio et MIDI](https://manual.ardour.org/ardours-interface/audio-midi-mixer-strips/)
- **Ableton Live** montre les effets de la piste sélectionnée dans Device View et permet de juxtaposer cette vue à une autre. Nous testons le même maintien du contexte dans la deuxième maquette. La liste verticale est un choix SCMixer pour laisser toute la largeur au réglage d’un égaliseur multibande. [Manuel Live, Device View](https://www.ableton.com/en/manual/working-with-instruments-and-effects/)
- **OBS Studio** prévoit de rétablir les panneaux depuis une commande dédiée. L’Atelier transpose ce principe dans **Affichage → Rétablir la disposition**. Le libellé et la portée permettent de distinguer cette action d’une remise à zéro audio. [Notes officielles OBS Studio 30.1, Reset Docks](https://obsproject.com/blog/obs-studio-30-1-release-notes)

### Comparer sur Windows

Depuis la racine du dépôt, ouvrir une ou plusieurs fenêtres avec le Qt installé sur le poste.

```powershell
& C:/Qt/6.12.0/mingw_64/bin/qml.exe docs/maquettes/espaces/Console.qml
& C:/Qt/6.12.0/mingw_64/bin/qml.exe docs/maquettes/espaces/Chaine.qml
& C:/Qt/6.12.0/mingw_64/bin/qml.exe docs/maquettes/espaces/Atelier.qml
```

Le bandeau commun est défini dans `Cadre.qml`. Chaque zone utilise `Panneau.qml` et la palette existante de SCMixer. Pour comparer à vide, tenter de retrouver les sorties, l’emplacement d’une fiche DSP et celui de l’onde. Réduire ensuite la fenêtre à 760 × 520 et refaire le parcours au clavier. Dans l’Atelier, masquer le journal puis rétablir la disposition. Les captures montrent la taille initiale de 1120 × 680.

Pour l’essai suivant avec des données, utiliser la même session pour les trois variantes. Relever les erreurs de cible, les changements de vue nécessaires pour modifier un paramètre et le temps pour retrouver un panneau. Conserver la disposition la plus simple qui réussit ces parcours. La surveillance live, l’édition de la chaîne et le travail sur deux écrans peuvent conduire à des choix différents.
