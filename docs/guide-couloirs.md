# Suivre le signal dans SCMixer

[Démarrage](guide-demarrage.md) · [Trajet Renoise réel](renoise-timoxvasio-scmixer.md) · [Galerie de la session](captures.md)

[Parcours illustré de Renoise au Master et publication d’une variante DSP](renoise-carte-et-dsp.md)

**Repère de version.** Ce guide accompagne [SCMixer 0.2.44 pour Windows](https://github.com/timox/SCMixer/releases/tag/v0.2.44-windows-linux). Les captures Qt du routage, de l’inspecteur et du rendu ci-dessous utilisent des données de démonstration.

La galerie montre une source réelle Renoise, ses trois bandes, leur somme et les destinations Master/Cue. Les exemples ci-dessous conservent leurs sessions de démonstration et leurs propres valeurs de coupure ; ils ne décrivent pas tous le même montage.

Une piste arrive au casque mais semble absente du mix principal ? Commencez par vérifier sa destination. Si elle rejoint bien le Master, suivez le signal dans la carte pour trouver où son niveau change.

## Lire quatre paires sur la carte des couloirs

Dans **Couloirs**, choisissez **Tout voir**, puis **Compactes** pour repérer les départs. Revenez à **Complètes** pour lire les valeurs des cartes. Les volets **Bibliothèque** et **Inspecteur** se replient sur les bords. Sur un lien, **+** insère une étape. Le clic droit propose les actions de l’élément visé.

Prenez un couloir d’entrée à huit canaux. Le **Séparateur de voies** répartit 9–10, 11–12, 13–14 et 15–16 sur quatre branches stéréo. Suivez chaque paire de sa sonde à son DJ EQ 4 puis à son DJ VCF. **Somme** réunit les branches avant le Mix commun. Vérifiez ensuite les envois vers Master et Cue. Si le casque reste silencieux, contrôlez le départ Cue puis la sourdine du couloir Cue. Ce sont deux commandes distinctes.

**Afficher les contournés** révèle les étapes masquées sans changer le son. Seule une étape contournée peut être masquée. Elle réapparaît quand elle redevient active. Pour entendre un filtre, passez sa carte de **Contourné** à **Actif**.

Pour disposer de quatre départs Cue et de quatre Mix indépendants, créez quatre couloirs de source. Cette distinction détermine aussi le nombre de tranches de la [maquette expérimentale](preparer-une-maquette-portable.md).

## Une seule carte pour toute la session

Imaginez la session comme une grande carte. **Centrez-la sur Renoise** pour régler une étape. **Dézoomez** pour suivre ses envois jusqu’à Master et voir où Mixxx rejoint le trajet. Seul le cadrage change. Le routage et les traitements restent identiques.

Un **couloir** (*lane*) est un chemin du signal dans SCMixer. Son cadre contient les étapes de traitement. Un **envoi** relie un couloir à une destination. La **carte** est l’espace commun où se trouvent les couloirs.

Ouvrez **Couloirs** pour voir la carte. Les anciennes captures de sessions réelles montrent parfois les libellés de versions antérieures.

### Passer d’un couloir à l’autre

Le bandeau et le fond translucide identifient chaque couloir. **Entrée** est turquoise, **Transit** ambre et **Sortie** verte. Un contour cyan indique le couloir sélectionné.

Le bloc **Routage** regroupe les envois. Cliquez sur **Régler** pour modifier leurs destinations, leurs canaux ou leurs niveaux. Glissez le titre ou une ligne pour déplacer le bloc entier. Dans une ancienne disposition, le bloc reprend la position du premier envoi.

![Exemple Qt avec envoi actif vers le Master et envoi muet vers Cue](images/scmixer-renvois.png)

Cliquez sur la flèche **Vers** à côté de **Master** pour cadrer la destination. Dans le Master, la flèche **Depuis** ramène à la source. Cliquez sur le nom ou le niveau à chaque extrémité pour régler cet envoi. Le survol et le focus éclairent les deux extrémités. La flèche suit le signal de gauche à droite. La couleur indique le type du couloir à rejoindre. Le trait discontinu et la mention **muet** signalent un envoi coupé qui reste accessible. Les sorties physiques gardent leur fond neutre.

![Exemple Qt avec les entrées 3 et 4 envoyées vers les voies 1 et 2 du transit Voix puis vers le Master](images/scmixer-routage-transit.png)

Dans cet exemple, **Avant Mix · 3:1, 4:2** envoie les voies 3 et 4 de Renoise vers les voies 1 et 2 du transit Voix. Le transit transmet ensuite ces deux voies au Master. Un envoi direct de la source vers Master ou Cue utilise le **Mix stéréo** avec la correspondance fixe `1:1, 2:2`. Ces numéros décrivent les canaux entre couloirs. Les numéros des sorties matérielles figurent à droite, dans **Sorties physiques**.

### Régler et comparer un effet

Cliquez sur **Régler** dans la carte de l’égaliseur. Le titre de l’inspecteur rappelle le couloir et le traitement. Sélectionnez un point de la courbe pour ouvrir les réglages de la bande. Détachez l’inspecteur avec la flèche en haut à droite pour garder la carte visible.

![Courbe mesurée de l’égaliseur au-dessus des réglages dans l’inspecteur](images/scmixer-inspecteur-eq.png)

- **Contourné** indique que le traitement est présent. **Réactiver** le remet sur le trajet du son. Pour un effet **Non inséré**, choisissez **Insérer**.
- **Masquer les contournés** change uniquement l’affichage. **Afficher les contournés** permet de les retrouver.
- Les courbes des passe-haut et passe-bas sont **théoriques**. Dans **Mesures**, les panneaux **Suit la cible** changent avec la sélection. Le spectre **Master fixe** reste sur le Master.

### Créer, couper et supprimer un couloir

- **Nouveau couloir de transit…** crée un couloir vide, sans source. Donnez-lui un nom, une largeur et une destination. Pour un transit stéréo vers Master, saisissez `2` et vérifiez `1:1, 2:2`. Ajoutez les traitements voulus. Dans le bloc **Routage** d’une source, envoyez ensuite le signal à ce transit.
- **Muet** coupe tout le couloir. Le bandeau change de couleur, le cadre et les liaisons sortantes passent en pointillés. Les réglages restent accessibles. Pour couper uniquement le départ vers Cue, utilisez **Muet** sur cet envoi dans **Routage**.
- **Supprimer…** demande confirmation. Pour une entrée, la suppression retire aussi la source de **Mixage**, ses traitements et ses envois. Pour un transit, retirez d’abord tous les envois qui arrivent sur lui, même muets. Master et Cue restent en place.

Le compresseur natif ajouté depuis la bibliothèque affiche sa courbe de transfert au-dessus des réglages. L’axe horizontal indique le niveau d’entrée, le vertical le niveau de sortie. Le trait de seuil suit le réglage en dB.

## Synchroniser un appareil sur un morceau à tempo fixe

Dans **Couloirs**, cliquez sur le **+** du lien à écouter puis **Détection de tempo ici**. Le bloc se trouve aussi dans **Bibliothèque → Mesures et synchronisation**. Cliquez sur sa carte pour retrouver l’inspecteur. La sonde lit le signal à cet endroit sans modifier le mix.

1. Choisissez **Audio · autonome** pour mesurer le tempo avec ou sans sortie MIDI, **Audio · piloter Link** pour proposer le tempo à la session Link, ou **Suivre Link** pour reprendre la pulsation des autres participants. En suivi, le tempo extérieur fait référence et la correction audio est indisponible.
2. En mode audio, choisissez un canal ou une paire. SCMixer analyse la moyenne de la paire. Si les deux canaux s’annulent, prenez un seul canal. Choisissez aussi la conduite à tenir après deux temps sans attaque. **Garder le dernier tempo** maintient la MIDI Clock. **Suspendre les impulsions et le clic** coupe aussi le clic Cue jusqu’au retour des attaques. Le temps continue de s’écouler dans les deux cas.
3. Pour piloter un appareil, cliquez sur **Lister les sorties**, sélectionnez l’appareil et réglez-le sur horloge MIDI externe. **Sans sortie MIDI** permet d’utiliser Link ou la grille seuls. SCMixer envoie 24 impulsions par noire. Lancez et arrêtez la lecture sur l’appareil. SCMixer n’envoie ni notes ni commandes de transport.
4. Choisissez **Tempo fixe automatique** pour caler l’horloge sur la première estimation stable ou **Attendre la confirmation A et B** pour vérifier avant toute émission. Cliquez sur le bouton de démarrage. **Activer le pilotage Link** autorise la modification de la session partagée. En attente de confirmation, cette modification n’intervient qu’à la validation.

### Vérifier la détection sans MIDI

Choisissez **Audio · autonome**, un canal portant une percussion régulière et **Sans sortie MIDI**. Sélectionnez le comportement en cas de perte du rythme, puis **Démarrer la détection**. La carte affiche le tempo en BPM. Le clic sur Cue reste facultatif.

Dans **Diagnostic → Moteur et journal**, recherchez `Tempo ·`. Les mêmes repères figurent dans `logs/sclang.log`. Le premier bilan après deux secondes aide à localiser le problème. Le calcul du tempo peut prendre plus longtemps.

- **Aucune mesure reçue** indique que le moteur ne reçoit pas les données de la sonde. Vérifiez le journal SuperCollider.
- **Silence** indique que les mesures arrivent avec une crête nulle. Vérifiez le canal et le point choisi sur la carte.
- **Signal présent** avec zéro attaque peut correspondre à une introduction ou à un son continu. Essayez un passage percussif.
- **Attaques reçues** indique que la sonde recherche une pulsation régulière. En mode automatique, elle attend au moins neuf attaques et une estimation cohérente. En mode manuel, placez les repères A et B avant de confirmer la grille.

### Écouter des bips à la demande

Dans l’inspecteur de **Détection de tempo**, ouvrez **Source du tempo**, choisissez **Métronome seul sur Cue**, saisissez le BPM et cliquez sur **Démarrer les bips sur Cue**. Le bloc émet un bip simple par temps sans analyser le son, ouvrir de port MIDI ou rejoindre Link. Cliquez sur **Arrêter le métronome** pour terminer.

Pendant une détection ou un suivi Link, **Bips sur Cue** et **Couper les bips sur Cue** agissent uniquement sur le clic. Si la grille attend une confirmation, les bips commencent après validation.

### Vérifier le calage sur Cue

Avant le démarrage, sélectionnez **Métronome sur Cue**. Commencez à faible niveau et vérifiez le routage physique de Cue. Le clic rejoint la somme Cue avant ses traitements. Il suit la grille et la règle de perte du signal. Le niveau et l’accent du premier temps s’additionnent en dB. Avec quatre temps par mesure et un accent de 6 dB, le premier clic à partir du repère A est deux fois plus fort en amplitude.

Si l’appareil joue 15 ms trop tard, saisissez `-15` dans **Sortie MIDI** puis relancez. Un nombre positif retarde la sortie. **Publication Link** décale séparément l’origine proposée à Link. Le suivi laisse la session maîtresse de son tempo et de sa phase. Pour changer la compensation, arrêtez et déconnectez l’horloge.

**Phase** indique l’écart de la dernière attaque proche de la grille. Une valeur positive indique un retard. **Dérive** estime l’évolution de cet écart sur la dernière minute, après au moins huit temps observés sur dix secondes. Les attaques éloignées de plus d’un cinquième de temps sont ignorées. Une perte de signal ou un nouveau calage relance la mesure. **Retard logiciel** mesure le retard maximal à l’envoi MIDI pendant le dernier dixième de seconde. La latence du câble, du pilote et de l’appareil reste à mesurer à l’écoute ou en boucle physique.

### Corriger le tempo avec deux attaques

Pour une grosse caisse noyée dans le mix, essayez **Isoler le grave pour la détection** et ajustez la fréquence du passe-bas. Seule la copie analysée est filtrée. La confiance indique la proportion d’attaques proches d’un temps de la période candidate. Elle ne tranche pas entre deux tempos multiples. La gigue logicielle indique la variation maximale du retard entre deux impulsions MIDI consécutives.

La silhouette représente les crêtes sur 20 ms. **Zoom** agrandit la zone autour du dernier repère ou du curseur. En haut de la grille, les traits représentent les temps. En bas, ils représentent les attaques sur les huit dernières secondes. Cliquez sur une attaque pour poser **A** et figer l’affichage. L’audio continue. Cliquez sur une attaque ultérieure pour poser **B**. Au clavier, utilisez les flèches gauche et droite puis Entrée. Échap revient au direct.

Vérifiez le nombre **d’intervalles** avec **−** et **+**. Par exemple, du premier temps d’une mesure à quatre temps au premier temps de la suivante, comptez **4**. Deux secondes entre ces repères donnent **120 BPM**. Espacez les repères pour réduire l’effet d’une petite erreur de placement. **Confirmer la grille fixe** recale les temps futurs à partir de A. La détection continue à afficher les attaques mais ne corrige plus le tempo. Une nouvelle confirmation permet de le modifier.

**Tap tempo** prend la moyenne des derniers intervalles frappés. Posez A et B pour confirmer. Utilisez **Effacer** pour revenir au calcul entre A et B. Les boutons **÷2**, **×1** et **×2** corrigent une ambiguïté de pulsation. **Figer BPM** garde le tempo proposé pendant que vous replacez A au premier temps de la mesure. Affinez ce départ par pas de 1 ms. Pour corriger seulement le tempo d’une grille déjà lancée, choisissez **Garder l’origine**. Seule la confirmation applique ces changements.

Le détecteur fonctionne à 44,1, 48, 88,2 et 96 kHz. Les rythmes syncopés peuvent produire une estimation double ou moitié. La grille ne détermine pas automatiquement le premier temps de la mesure. La précision dépend du tampon audio et du périphérique MIDI. Un autre participant Link peut changer le tempo partagé.

Une seule horloge peut être active dans le moteur. Changer d’onglet la laisse fonctionner. **Arrêter et déconnecter** libère l’horloge avant de déplacer le bloc ou de lancer un rendu hors ligne. **PANIC** l’arrête aussi. Après un redémarrage, activez de nouveau la synchronisation explicitement.

### Contrôler une sortie MIDI par câble

1. Reliez la sortie MIDI choisie à une entrée libre. Désactivez toute retransmission MIDI Thru de cette entrée. Lancez une grille fixe et stable dans SCMixer.
2. Depuis le dépôt et dans un terminal distinct, lancez `sclang -u 57809 engine/tools/beat-loopback.scd` pour lister les entrées. Le numéro identifie le retour physique.
3. Pour l’entrée 0 à 120 BPM, lancez `sclang -u 57809 engine/tools/beat-loopback.scd 0 120`. Gardez le tempo et la lecture stables pendant 30 secondes. Le script écoute seulement les impulsions F8.
4. À 120 BPM, comptez environ 1 440 impulsions en 30 secondes, espacées de 20.83 ms. Le script donne l’écart absolu moyen, le 95e percentile et le maximum. Cette mesure inclut les deux pilotes et la réception. Elle permet de repérer des irrégularités ou des impulsions manquantes. Pour régler un décalage constant, comparez le son de l’appareil au clic Cue.

## Traiter deux paires d’entrée

Dans **Couloirs**, sélectionnez **Entrée** puis ouvrez **Inspecteur**. Pour une source qui reçoit 1–2 et 3–4, les quatre canaux restent indépendants tant que vous ne choisissez aucun routage. Choisissez le gain de la somme avant de valider le trajet.

- **Sommer dès l’entrée** réunit 1 et 3 à gauche, 2 et 4 à droite. Les traitements suivants reçoivent le mélange sur 1–2.
- **Séparer puis sommer** crée une branche par paire dans l’ordre déclaré, avec une somme obligatoire. Placez par exemple Xrack sur la branche **Entrées 3–4**. Il reçoit cette paire sur ses canaux locaux 1–2. La branche 1–2 reste indépendante jusqu’à **Somme**. Après ce bloc, insérez les effets communs.

La séparation de voies isole les paires d’entrée. Sur une branche stéréo, le **Compresseur multibande** fait sa propre répartition grave, médium et aigu. **Régler** ouvre les fréquences de répartition et les commandes des trois bandes de cette instance.
- **Rétablir les canaux indépendants** revient au trajet multicanal. Retirez d’abord les effets des branches pour éviter de les perdre.

**Moyenne** divise le résultat par le nombre de paires. **Somme** conserve le niveau de chaque paire et peut saturer. Le bus garde sa largeur initiale. À la sortie du séparateur dans chaque branche et juste après la somme, seuls les deux premiers canaux portent le signal. Pour contrôler le trajet, placez une mesure dans chaque branche, puis une après la somme.

Avant le séparateur, la sonde mesure tous les canaux par défaut. Dans une branche, **Entrées 11–12** désigne la paire d’origine. Les barres **11 G** et **12 D** indiquent ses niveaux RMS hors composante continue. Au survol, les canaux locaux sont 1 et 2. Après la sommation, **Sortie de somme** désigne le mélange stéréo interne, sans préjuger des sorties physiques.

Dans les branches et après la somme, la sonde sélectionne par défaut les canaux locaux 1–2. Vous pouvez choisir une autre plage ou **Tous les canaux**, notamment pour vérifier si un effet produit du son sur les autres voies. Si six des huit canaux sont silencieux, mesurer les huit réduit le RMS global de 6.02 dB et le spectre moyen de 12.04 dB par rapport à la paire seule. La crête reste identique. Les LUFS et la crête vraie estimée nécessitent une sélection mono ou stéréo.

Ce choix concerne les sources composées exclusivement de paires stéréo. La séparation accepte deux à huit paires (16 canaux au maximum). Les branches suivent l’ordre des paires dans **Modifier la source**.

## Poser un vumètre ou une surface X/Y

Les éléments de la maquette portable se trouvent aussi dans **Couloirs → Bibliothèque** :

| Élément de la maquette | Dans la bibliothèque |
| --- | --- |
| Vumètre | **Mesures et notes → Vumètre** |
| Spectre, spectrogramme | **Mesures et notes → Spectre et mesures**, **Spectrogramme** |
| Étiquette | **Mesures et notes → Note sur le circuit** |
| Surface X/Y | **Commandes → Surface X/Y** |

Cliquez sur le **+** du lien voulu, puis choisissez l’élément. Il ne change pas le son.

Le **vumètre** montre le niveau RMS de chaque canal et la crête de l’ensemble. Un clic ouvre toutes les mesures du point. Il est enregistré avec le modèle, comme les spectres.

La **surface X/Y** règle deux paramètres d’un geste. Elle prend d’abord les deux premiers réglages du couloir. Clic droit, puis **Choisir les réglages…** pour en changer. Seuls les traitements ajoutés au couloir sont proposés. La surface et ses axes restent sur ce poste, comme les notes.

## Retrouver un effet dans la bibliothèque

Dépliez un thème dans **Couloirs → Bibliothèque**. La recherche parcourt aussi les groupes repliés. En revenant dans la bibliothèque, vous retrouvez le dernier effet choisi. Pour les VST3 déjà installés, lancez une fois **Effets VST3 → Analyser les dossiers** afin de récupérer les catégories déclarées. Les effets sans thème reconnu figurent dans **VST3 · Autres**.

**Classer un VST3.** Recherchez l’effet dans la bibliothèque et cliquez sur **Classer** à côté de son nom. Choisissez un thème ou tapez votre propre nom. Vous pouvez ajouter un sous-thème, par exemple **Dynamique → Compresseurs**, ou laisser ce champ vide. Cliquez sur **Enregistrer**. Le classement s’applique à cet effet sur ce poste dans tous les couloirs, même après une nouvelle analyse si son identifiant VST3 reste le même. Tapez le sous-thème dans la recherche pour afficher son chemin. Effacez le filtre pour retrouver le dernier effet choisi. Pour reprendre le thème déclaré par l’éditeur, choisissez **Classer → Automatique**.

## Vue dézoomée de la session

Dans cet exemple, chaque cadre représente un couloir. Les flèches entre les cadres représentent les envois audio.

```mermaid
flowchart LR
    R["Entrée · Renoise"] --> T["Transit · Musique"]
    X["Entrée · Mixxx"] --> T
    T --> M["Sortie · Master"]
    P["Entrée · Micro"] --> M
    P --> C["Sortie · Cue"]
    classDef entree fill:#174c50,color:#fff,stroke:#57c7c7
    classDef transit fill:#674316,color:#fff,stroke:#e6ad58
    classDef sortie fill:#28394c,color:#fff,stroke:#96b6da
    class R,X,P entree
    class T transit
    class M,C sortie
```

| Couloir | Rôle | Exemple |
|---|---|---|
| **Entrée** (*input lane*) | Reçoit une source audio. | Un égaliseur dans **Renoise** agit uniquement sur Renoise. |
| **Transit** (*transit lane*) | Reçoit un ou plusieurs envois, additionne les signaux sur les canaux communs et transmet le résultat. | Un compresseur dans **Musique** agit sur Renoise et Mixxx ensemble. Le micro le contourne. |
| **Sortie** (*output lane*) | Traite le signal final et l’envoie aux canaux du périphérique. | **Master** reçoit la musique et le micro. **Cue** reçoit ici le micro seul. |

Le transit est facultatif. Un couloir d’entrée peut alimenter directement une sortie. Un transit peut aussi alimenter un autre transit, à condition de ne pas former de boucle.

> Les pastilles **ENTRÉE**, **TRANSIT** et **SORTIE** indiquent le rôle de chaque cadre. Dans la documentation technique, `Bus` désigne la ressource SuperCollider qui transporte des signaux. Le dessin suit les envois de SCMixer, indépendamment de l’arbre des nœuds du serveur.

### Zoom sur le couloir Renoise

Voici un agrandissement du cadre **Renoise** de la même carte. Chaque bloc représente une étape. Suivez les flèches pour lire l’ordre des traitements, puis retrouvez à droite le même envoi vers **Musique**.

```mermaid
flowchart LR
    subgraph R["Couloir d’entrée · Renoise"]
        direction LR
        A["Entrée"] --> D["Répartiteur"]
        D -->|Grave| E["Égaliseur"]
        D -->|Médium| F["Compresseur"]
        D -->|Aigu| S["Somme"]
        E --> S
        F --> S
        S --> M["Mix"]
    end
    M --> T["Transit · Musique"]
    style T fill:#674316,color:#fff,stroke:#e6ad58
```

Les trois branches se rejoignent dans **Somme** avant de poursuivre vers **Mix**. Une branche reste à l’intérieur du couloir. Elle ne peut pas être choisie comme destination d’un envoi. En mode **copie**, chaque branche reçoit le signal entier au lieu d’une bande de fréquences.

### Cadrer plusieurs couloirs

1. Cliquez sur **Tout voir** pour ajuster la session à la fenêtre. Chaque couloir d’entrée, de transit ou de sortie possède son cadre. Les branches restent à l’intérieur de leur couloir.
2. Choisissez un nom dans le sélecteur, utilisez les flèches précédente et suivante ou double-cliquez sur le titre du cadre. Le bouton **Cadrer ↗** du cadre permet aussi de centrer le couloir.
3. Utilisez **Ctrl + molette** autour du pointeur ou les boutons **−** et **+**. Faites glisser le fond pour parcourir la carte. Cliquez sur le pourcentage pour revenir à 100 %.
4. Cliquez sur une étape pour la régler dans l’**Inspecteur**. La carte reste accessible. Cliquez sur un autre bloc pour modifier ses réglages ou appuyez sur **Échap** pour replier l’Inspecteur.

Ces deux captures du banc Qt montrent la même session simulée. Quatre des dix entrées rejoignent le transit **Batterie**. Les traits pointillés indiquent des envois coupés.

[![Carte complète de dix entrées, du transit Batterie, de Master et de Cue](images/scmixer-carte-session.png)](images/scmixer-carte-session.png)

[![Même carte centrée sur Master avec les arrivées et les trois bandes du répartiteur](images/scmixer-carte-master.png)](images/scmixer-carte-master.png)

**Déplacer un cadre par son titre ne crée aucun envoi.** Pour savoir ce que vous entendez, suivez les liaisons et vérifiez les niveaux et les sourdines.

## 1. Vérifier les destinations

Dans le bloc **Routage** de **Renoise**, cliquez sur **Régler**. Le clic droit sur un envoi donne aussi accès à **Régler les envois…**. Dans **Routage du couloir**, vérifiez que **Musique** est cochée. Faites la même vérification de **Musique** vers **Master**. Si Renoise alimente aussi Master directement, vous entendez deux fois son signal, dont une fois sans les traitements de Musique.

Pour créer ce trajet, cliquez sur **Nouveau transit…** et créez **Musique** avec **Master** comme première destination. Dans le sélecteur, faites ensuite un clic droit sur chaque entrée à raccorder et choisissez **Régler les envois…**. Cochez **Musique** et décochez l’envoi direct vers **Master** si vous souhaitez uniquement le trajet traité.

### Affecter les canaux d’un envoi de transit

Quand l’envoi part d’un transit ou arrive sur un transit, vérifiez les paires proposées avant de cliquer sur **Appliquer les destinations**. Le premier numéro désigne le canal de départ, le second celui d’arrivée. La numérotation commence à 1 dans chaque couloir.

| Trajet voulu | Saisie au clavier |
|---|---|
| Stéréo gauche et droite dans le même ordre | `1:1, 2:2` |
| Inverser gauche et droite | `1:2, 2:1` |
| Envoyer un canal mono à gauche et à droite | `1:1, 1:2` |

Tapez les deux-points entre les numéros. Ainsi, `1:2` envoie le canal 1 vers le canal 2. Les anciennes écritures `1->2` et `1→2` restent acceptées. Séparez les paires par des virgules. Une paire vide, répétée ou hors plage empêche la validation.

Si le départ possède plus de canaux que la destination, seuls les premiers sont proposés. Par exemple, pour quatre canaux vers deux, les canaux 3 et 4 restent sans affectation tant que vous ne les ajoutez pas. Plusieurs envois vers le même canal s’additionnent.

## 2. Repérer les bandes sur la carte

Choisissez **Master** dans le sélecteur de couloir. Dans cette démonstration, le **Répartiteur** sépare le signal en trois bandes. Sélectionnez sa carte, ouvrez **Inspecteur**, puis **Coupures…** pour lire les fréquences de séparation.

[![Répartiteur du Master avec deux coupures à 250 Hz et 4 kHz](images/scmixer-coupures.png)](images/scmixer-coupures.png)

Ici, le médium couvre la plage de 250 Hz à 4 kHz. Fermez la fenêtre et suivez le repère vert **2** jusqu’à **Somme**, où les trois bandes sont réunies. Les fréquences dépendent de la session.

## 3. Mesurer une bande

Faites un clic droit sur la liaison du médium, puis choisissez **Spectre et mesures ici**. Pour vérifier l’effet d’un traitement, placez une sonde avant et une autre après celui-ci. Comparez les niveaux sur le même passage.

[![Menu de la liaison du médium avec la commande Spectre et mesures ici](images/scmixer-liaison.png)](images/scmixer-liaison.png)

### Exemple en lecture avec Renoise

[![Trois sondes affichent les spectres du grave, du médium et de l’aigu sur les entrées 1 et 2 de Renoise](images/scmixer-renoise.png)](images/scmixer-renoise.png)

Dans cette autre session, les coupures sont à 120 Hz et 2.50 kHz. Les trois sondes sous le répartiteur montrent le contenu de chaque bande. Le plug-in **kHs Clipper** sélectionné à droite est un effet VST3 tiers. Les mesures de SCMixer fonctionnent aussi sans ce plug-in.

### Suivre une paire dans un couloir à quatre canaux

Dans l’**Inspecteur** d’un effet compatible, choisissez tous les canaux, un canal ou deux canaux voisins. Les autres poursuivent leur chemin sans passer par cet effet. Ce choix est disponible notamment pour les filtres de source, les effets SC-DSP et l’écrêteur de couloir. Les blocs de routage et les traitements fixes de sortie ne le proposent pas.

Placez une mesure avant l’effet et une autre après. Ouvrez chaque mesure et choisissez **3–4** sur les deux pour comparer la même paire. Repassez sur **1–2** pour vérifier que l’autre paire reste intacte. La sélection d’une sonde modifie uniquement ce que vous observez. Sur un couloir de plus de deux canaux, les barres numérotées permettent aussi de repérer les canaux actifs.

### Largeur du signal et effets

Le **séparateur de voies** envoie une paire stéréo dans chaque branche. La somme fournit aussi deux canaux. Un **séparateur de fréquences** conserve la largeur du signal dans chaque bande. Quatre bandes d’un signal stéréo donnent donc quatre branches stéréo. Une instance dans une branche traite uniquement cette branche.

La carte indique **Partiel · 2/8** quand un effet traite deux des huit canaux. Si une sélection déborde du nouveau routage, revenez dans l’inspecteur du traitement et corrigez-la avant de réduire la largeur. L’API expose la largeur utile dans `routedWidth` et la largeur du bus principal du VST3 actif dans `pluginWidth`. Le bus principal doit avoir autant de sorties que d’entrées. Cette vérification ne certifie pas les bus auxiliaires du plug-in.

### Choisir les canaux d’un VST3

Sur une source de plusieurs paires, choisissez la paire dès l’insertion d’un VST3 stéréo ou utilisez **Entrée → Séparer puis sommer**. Si le format est inconnu, l’option « Bus entier » tente une ouverture à la largeur du bus. Si le VST3 ne gère que deux canaux, recommencez avec la paire voulue. Les sessions existantes conservent leur affectation.

Cliquez sur le bloc VST3. Si l’effet ouvert traite moins de canaux que le couloir, choisissez **Canaux traités par le VST3** dans l’Inspecteur. La carte indique les canaux du couloir. Les autres passent sans cet effet. Le choix reste enregistré dans la session.

Par exemple, une source à quatre canaux reçoit les entrées 3–4 puis 1–2. Pour appliquer un VST3 stéréo à la seconde paire, choisissez **3–4 · entrées 1–2**. Pour traiter les deux paires indépendamment, ajoutez une seconde instance et choisissez une paire différente sur chacune.

### Repères sur la session réelle du 15 décembre

La [galerie des couloirs](captures.md#explorer-le-répartiteur-et-mesurer-le-médium) montre séparément la bibliothèque, l’inspecteur, les coupures et le menu de la liaison. Sur cette session, Renoise alimente une seule source stéréo ; le répartiteur sépare à **120 Hz et 2.50 kHz**.

[![Sonde spectrale active sur la branche médium de la source Renoise](images/scmixer-couloirs-sonde-medium.png)](images/scmixer-couloirs-sonde-medium.png)

La sonde est placée sur le médium : comparez sa bande utile aux coupures du répartiteur. Pour suivre un traitement, choisissez les points qui l’encadrent ; une sonde sur une autre branche ne permet pas de conclure sur son effet. Chaque sonde consomme aussi des ressources d’analyse : limitez leur nombre si la charge augmente.

## 4. Lire la réponse du Master

Sur la carte de **Master**, cliquez sur **Égaliseur**. La courbe apparaît en haut de l’**Inspecteur**. Si vous détachez et élargissez le panneau avec **↗**, les réglages passent à droite de la courbe.

Cliquez sur **G**, **M** ou **A** pour ouvrir les réglages de la bande grave, médium ou aiguë. Le clic seul préserve le son. Faites glisser la poignée pour modifier la fréquence et le gain. Au clavier, utilisez Tab puis Espace sur une poignée. Le filtre de recherche permet de retrouver un réglage dans les groupes repliés.

Les passe-haut et passe-bas affichent aussi leur courbe en premier. Si la fréquence d’échantillonnage est inconnue, démarrez le moteur pour voir la réponse. Le badge **mesurée** indique qu’une mesure est disponible.

[Inspecteur ancré](images/eq-ancre.png) · [Inspecteur détaché](images/eq-detache.png) — Ces deux captures Qt illustrent la disposition avec les données de test.

[![Bande médium à 1 kHz et courbes mesurées du centre et des côtés](images/scmixer-egaliseur-master.png)](images/scmixer-egaliseur-master.png)

Le repère **M** indique ici un gain d’environ 1 dB à 1 kHz. La courbe verte en pointillés montre la contribution de cette bande. Les deux courbes épaisses incluent aussi les autres traitements du Master, dont le passe-haut latéral qui atténue les graves sur les côtés.

## 5. Lire un fichier audio

Une **source fichier** lit un fichier WAV, AIFF ou FLAC directement dans SuperCollider, sans passer par Renoise ou Mixxx. Le MP3 n’est pas pris en charge.

1. Dans la console, cliquez sur **+ Ajouter une source**, puis sur **Fichier audio** au lieu de **Entrées TimoxVasio**.
2. Cliquez sur **Choisir un fichier…**, choisissez **Stéréo** ou **Mono**, cochez ou non **Boucle**, puis **Enregistrer**.
3. La source apparaît avec sa tranche et son couloir, comme les autres. Elle naît en pause : **Lecture**, **Pause** et **Au début** sont sur sa tranche.

Son étape **Entrée** lit le fichier, puis viennent les traitements habituels, le Mix et les envois. Le fichier est lu en continu depuis le disque. Un fichier en 44.1 kHz joué par un moteur en 48 kHz est rééchantillonné. Un fichier mono alimente les deux côtés. La lecture est en pause à l’ouverture de la session et au redémarrage du moteur. Choisir un autre fichier remet la lecture en pause ; ajouter ou régler un traitement ne l’interrompt pas.

Pour utiliser un couloir existant, ouvrez **Couloirs → Bibliothèque** et insérez **Lecteur de fichier · WAV, AIFF, FLAC** avant vos effets. Dans l’inspecteur, choisissez le fichier et réglez son niveau. En direct, **Remplacer** coupe le signal entrant pendant la lecture. Décochez cette option pour mélanger les deux signaux.

## 6. Compression parallèle

On cherche à épaissir une batterie sans écraser ses attaques.

Le couloir de la batterie se sépare en deux branches avec le **Répartiteur parallèle · copie**, qui envoie le signal entier dans chacune. La première reste intacte et garde les attaques. La seconde porte un compresseur réglé fort, qui remonte le corps et la résonance des fûts. Les deux se rejoignent dans la **Somme**, et le niveau de la branche compressée dose l’épaisseur.

SCMixer ne compense pas le retard entre les branches. Un effet qui ajoute de la latence sur la branche compressée peut creuser le son.

Le même montage sert à salir une basse ou une voix, avec une saturation à la place du compresseur.

## 7. Enregistrer le son d’un couloir

L’**Enregistreur de fichier** écrit dans un fichier WAV le son du couloir à l’endroit où il est placé, sans le modifier. Placé après un traitement, il enregistre le son traité. Placé avant, il enregistre le son d’origine.

1. Ouvrez la carte du couloir et déposez **Enregistreur de fichier · WAV** sur un point **+**.
2. Dans l’inspecteur, choisissez la **Précision** : 16 bits, 24 bits ou flottant 32 bits.
3. Cliquez sur **Enregistrer**, puis sur **Arrêter l’enregistrement**. L’inspecteur indique le chemin du fichier.

Chaque démarrage crée un nouveau fichier dans le dossier des enregistrements du Master. Son nom commence par la date et l’heure, suivies de « couloir- » et du nom du couloir. Ajouter, retirer ou déplacer un autre traitement du couloir n’interrompt pas l’enregistrement. Le fichier est fermé si vous retirez ou contournez l’enregistreur, si la source est reconstruite (entrées, largeur) ou si le moteur s’arrête. Un fichier WAV est limité à 4 Go, soit environ 3 h 50 en stéréo 24 bits à 48 kHz : l’enregistrement s’arrête de lui-même avant cette limite, ou si le disque est presque plein.

### Rendre un fichier hors ligne

**Fichier → couloir source → Mix → Master → WAV stéréo**

Dans **Session**, choisissez selon le résultat voulu.

| Résultat | Commande |
|---|---|
| Retrouver les réglages plus tard | **Sauvegarder la session** |
| Capturer le mix complet pendant la lecture | **Enregistrer le Master en direct** |
| Calculer un WAV à partir d’une seule source fichier | **Rendu hors ligne…** ouvre le même dialogue que dans **Couloirs** |

Depuis la version Windows 0.2.22, cherchez le bouton en haut à droite de **Couloirs**, à côté de la commande de création de transit. Dans une fenêtre étroite, son nom devient **Rendu…**.

![Bouton Rendu hors ligne dans la barre des couloirs](images/scmixer-bouton-rendu.png)

1. Si le fichier n’est pas encore une source, ouvrez **Mixage → Ajouter une source → Fichier audio** et choisissez votre WAV, AIFF ou FLAC. La lecture peut rester arrêtée. Un lecteur inséré dans un couloir ne fait pas de celui-ci une source fichier.
2. Démarrez le moteur. Dans **Couloirs → Rendu hors ligne…**, sélectionnez la source et vérifiez le chemin affiché. Seules les sources fichier sont proposées.
3. Cliquez sur **Choisir le WAV de sortie…**. Indiquez le dossier et un nouveau nom sur un disque local. Un fichier existant est toujours préservé.
4. Choisissez l’interpolation puis la précision du WAV (16 bits, 24 bits ou 32 bits flottants). La fréquence de sortie est celle du moteur. À fréquence identique, la lecture est directe.
5. Cliquez sur **Lancer le rendu**. L’écoute se coupe et la carte est masquée. La barre indique la progression de l’étape en cours. L’estimation repose sur la quantité de données écrites et peut varier. Le décodage et la conversion précèdent les traitements si la fréquence change.
6. **Annuler le rendu** interrompt le calcul et supprime les fichiers temporaires. L’écoute revient à la fin ou à l’annulation, sauf si **PANIC** est activé. **Arrêter la prise Master** et **Arrêter la prise du couloir** interrompent uniquement la prise indiquée. À la fin du calcul, **Couloirs** indique le chemin du WAV ou le motif de l’échec.

![Source Piano et fichier de sortie piano-master.wav](images/scmixer-rendu-hors-ligne.png)

Les traitements actifs, les branches, le volume, la coupure et le panoramique du Mix s’appliquent. Un envoi direct à 0 dB alimente le Master avec ses traitements et son niveau de sortie. Les autres sources, les lecteurs insérés, les couloirs de transit et Cue sont exclus. Vérifiez les coupures de la source et du Master en cas de silence.

Le calcul commence au premier échantillon et se termine à la fin du fichier. Les queues de réverbération ou de délai qui dépassent cette durée sont coupées. Pour inclure un mélange de plusieurs sources en direct, utilisez l’enregistrement en temps réel.

#### Choisir l’interpolation

| Mode | Effet lors d’un changement de fréquence |
| --- | --- |
| Au plus proche | Reprend l’échantillon le plus proche. Peut donner un grain numérique. |
| Linéaire | Relie les deux échantillons voisins. Atténue les aigus. |
| Cubique | Utilise quatre échantillons voisins. |
| Lanczos | Utilise un sinc à trois lobes avec une fenêtre de Lanczos. |
| Sinc · 16 lobes | Utilise une fenêtre de Blackman et limite le repliement spectral en réduisant la fréquence. |
| Sinc · 64 lobes | Affine la transition du filtre au prix d’un calcul plus long. |

Les trois premiers modes n’appliquent aucun filtre anti-repliement. Pour passer de 96 à 48 kHz, essayez un mode Sinc. L’interpolation s’applique au fichier avant les traitements. Elle ne modifie pas la fréquence de calcul des effets.

Le changement de fréquence utilise deux WAV temporaires en flottant 32 bits. Chaque fichier doit rester sous 4 milliards d’octets. Les effets VST3 actifs sont rouverts sans éditeur dans un moteur indépendant avec leur programme et les paramètres automatisables. Certains exigent une licence pour une seconde instance. Une commande externe indisponible ou un plug-in qui refuse de se rouvrir peut empêcher le rendu.

Pour comparer le signal d’une source dans le temps, passez à [Onde avant / après](visualisation-onde.md).

## Créer un mixeur à partir des entrées existantes

Dans **Session**, ouvrez le sélecteur **Mix · 4 platines sur 1–8** et choisissez une source composée de plusieurs paires stéréo. Vérifiez la liste des entrées et cliquez sur **Séparer en 4 tranches DJ** pour quatre paires. La session active continue de jouer. Le modèle est un instantané de la session à cet instant.

Dans cette copie, quatre paires 9–10, 11–12, 13–14 et 15–16 donnent quatre colonnes dans **Mixage**. La chaîne et les envois de la source choisie sont remplacés. Les traitements et VST3 de cette source ne sont pas recopiés. Chaque paire garde son nom s’il est renseigné. Les autres sources et les sorties physiques restent celles de l’instantané. Si une autre tranche utilise cette source en sidechain, réaffectez cette écoute avant la création.

**Appliquer** remplace la session après confirmation. Baissez le niveau d’écoute avant le rappel. Chaque tranche commence avec gain et fader à 0 dB, DJ EQ 4 neutre, DJ VCF contourné et Cue coupé. Ouvrez **Couloirs** pour régler les effets. Le fader de chaque tranche règle sa contribution à la somme et son départ Cue est post-fader. Le Master règle le niveau global. Une sonde ou un VST3 stéréo sur une tranche reçoit uniquement sa paire. Pour garder la chaîne d’origine, enregistrez aussi la session initiale comme modèle avant le rappel.

## Repérer les dépassements

Clic droit sur un lien → **Spectre et mesures ici**. CLIP compte les fenêtres reçues dont au moins un canal mesuré atteint 0 dBFS. Une série regroupe des fenêtres consécutives en dépassement. TP compte séparément les crêtes vraies estimées au-dessus de 0 dBTP en mono et stéréo. Les traits ambrés en haut du spectrogramme repèrent ces fenêtres. Cliquez sur la carte pour lire les maxima et remettre les compteurs à zéro. La remise à zéro conserve le tracé. Retirer la sonde, interrompre son abonnement ou changer les canaux réinitialise la mesure.

Ces compteurs ne dénombrent ni les échantillons ni les saturations internes d’un plug-in. Un dépassement sur un bus flottant peut rester récupérable. Une saturation en amont peut rester sous le seuil. Pour la localiser, comparez deux sondes avant et après le traitement. Le voyant de sortie indique séparément l’action de l’écrêteur.

## Enregistrer les mesures

Cliquez sur le bloc **Mesures** puis sur **Enregistrer les mesures…**. Le menu contextuel propose la même commande. Pour comparer plusieurs points sur la même période, cochez **Toutes les sondes visibles**. La sélection est fixée au démarrage. Laissez la durée vide pour arrêter manuellement ou indiquez des secondes entières de 1 à 2 147 483 (limite du minuteur Qt en millisecondes). Choisissez un nouveau fichier local. Aucun fichier existant ne sera remplacé.

Gardez la carte ouverte. La perte d’un abonnement enregistré, un changement de canaux ou une déconnexion arrête la prise. La barre d’état permet d’arrêter à tout moment. Une sonde sans nœud actif peut ne produire aucune trame. La fin du journal indique le motif et le nombre total de trames. Son absence indique un fichier potentiellement incomplet.

Le fichier JSONL contient une ligne JSON par événement. L’en-tête donne les noms, identifiants, canaux, fréquences et origine UTC. Les lignes suivantes donnent le temps écoulé en millisecondes à réception sur le poste, le type et les données de mesure ou de changement du graphe. Ce temps inclut la transmission. Il ne permet pas de mesurer un retard à l’échantillon près. Les noms de couloirs peuvent être personnels. Le journal ne contient aucun échantillon audio.

## Comparer deux sondes

Sur une carte de mesure, choisissez **Comparer les sondes…**. Cette carte devient A. Choisissez B dans la liste des autres points visibles, puis **Figer les deux fenêtres** pour lire les écarts B − A. La réception peut être décalée. Les dernières fenêtres reçues ne sont pas un alignement des échantillons. Comparez un passage stable et vérifiez les canaux avant de conclure.

Le recouvrement compare les 31 bandes du signal moyen. Chaque niveau en dB est converti en énergie relative puis divisé par la somme des énergies de la sonde. Le score additionne les minima des deux distributions. Deux spectres de même forme donnent 100 % même si un fader est plus bas. Le silence au plancher de −120 dB rend la comparaison indéterminée. La bande principale est la plus grande contribution commune. Un son en opposition de phase peut être absent de la moyenne stéréo. Vérifiez aussi la corrélation et les niveaux individuels.

Le centre spectral pondère les fréquences par leur énergie. La dominante correspond au maximum. La variation est la distance entre deux répartitions successives de la même sonde (100 moins leur recouvrement). Ces indices décrivent la répartition des bandes, sans prouver un masquage ni une dégradation.

## Bilan de qualité du signal

1. Sur les liens avant et après le traitement à vérifier, posez **Spectre et mesures ici**. Utilisez les mêmes canaux aux deux points.
2. Dans **Mesures**, choisissez **Enregistrer les mesures…**, puis **Toutes les sondes visibles**. Jouez le passage et arrêtez la prise.
3. Ouvrez **Bilan de qualité…** et cliquez sur **Analyser**. Le dernier fichier créé sur cette carte est proposé. Pour isoler une autre période, modifiez les bornes et relancez l’analyse.

Le bilan date la première observation de chaque série de CLIP, de crête vraie estimée supérieure à 0 dBTP, de corrélation négative ou de signal invalide. Une alerte présente au début de la sélection peut avoir commencé avant. Le signal invalide reste mémorisé par le moteur. Les 100 premières fenêtres de début d’alerte sont détaillées pour garder un rapport lisible. Le total et les statistiques portent sur toute la sélection. Réduisez la période pour lire la suite.

Exemple à 12 400 ms, après le filtre, la crête atteint +1 dBFS. La dernière réception en amont indiquait −4 dBFS après l’EQ. Vérifiez le tronçon entre ces sondes et placez une sonde intermédiaire si plusieurs traitements les séparent. Si la crête dépassait déjà le seuil avant l’EQ, remontez vers l’entrée.

Le bilan rapproche deux points successifs instrumentés du même couloir, sur les mêmes canaux et dans le même routage. Pour chaque fenêtre aval, il retient la dernière réception amont postérieure à la réception aval précédente. Il indique les deux horaires lors des alertes et résume les écarts RMS en dB hors plancher de −120 dBFS. Les fenêtres sont asynchrones. Un écart de niveau peut être volontaire. Une corrélation négative invite à écouter en mono. Aucun de ces indices ne prouve à lui seul une distorsion.

Les noms, numéros d’étapes et affectations sont ceux du début de la prise. Les entrées physiques, canaux locaux, branches, sommes et destinations physiques sont distingués selon les informations disponibles. Les comparaisons cessent pour le trajet concerné après un changement de couloir ou une incohérence de largeur détectée. Refaites une prise pour examiner le nouveau routage. Les anciens journaux sans ordre des étapes donnent la chronologie seule.

## Relire une période

Clic droit sur une carte de mesure → **Bilan de qualité…**. Ouvrez le JSONL puis saisissez le début inclus et la fin exclue en secondes depuis le départ. Par exemple 15,5 et 20 pour isoler 4,5 secondes. Laissez les deux champs vides pour tout lire. Le rapport est sélectionnable. La lecture se fait en arrière-plan, sans relancer le son.

Les minima, maxima et instants de maximum portent sur les fenêtres reçues pendant l’intervalle. La sonie intégrée et sa plage conservent l’historique de la sonde, y compris avant le début de la sélection. La composante continue est en amplitude linéaire. Les fenêtres avec corrélation négative méritent une écoute en mono. Le drapeau de signal invalide reste mémorisé par le moteur, plusieurs trames signalées peuvent correspondre au même incident.

Le journal conserve aussi les changements de couloir, l’action des écrêteurs de sortie, les événements de réduction de gain et les mesures de fonctionnement disponibles pendant la prise. Ces données concernent le moteur entier. Le rapport liste les 20 premiers changements de couloir ou alertes de sortie de la sélection, le fichier les conserve tous. cpuPeak est un pourcentage, blockSize un nombre de trames, sampleRateActual et sampleRateRequested sont en Hz. scsynthReplyAgeMs est l’âge de la réponse du serveur. Un intervalle irrégulier entre messages peut venir du transport ou de l’interface et ne prouve pas une perte audio.

## Mesurer une déformation sur fichier

Dans le menu de la sonde, **Analyser un WAV…** lit une seconde du fichier choisi, en arrière-plan. Le départ est en millisecondes, arrondi à la trame inférieure. Le premier canal porte le numéro 1. Le WAV doit être un RIFF classique, PCM 16 ou 24 bits ou flottant 32 bits, de 1 à 384 kHz. Un journal de mesures ne contient aucun son. Pour tester une chaîne, utilisez explicitement un enregistreur sur le lien voulu puis arrêtez la prise.

- Sur de la musique, laissez les deux fréquences vides. Les extrêmes signés, le nombre d’échantillons atteignant ±1, le RMS, le décalage continu, la plus longue suite de zéros et le plus grand saut sont mesurés sur le canal choisi. En PCM signé, la plus grande valeur positive reste inférieure à +1. Ces nombres ne prouvent ni un écrêtage antérieur ni une coupure. Pour estimer le bruit de fond, choisissez une seconde sans programme. Une composante à 50 ou 60 Hz peut aussi être une note.
- Pour un test, injectez une sinusoïde stable de 1 000 Hz à niveau modéré, puis saisissez 1000 dans le premier champ. La THD rapporte la racine de la somme des puissances des harmoniques 2 à 10 strictement sous Nyquist à l’amplitude fondamentale. THD+N inclut le résidu sur toute la bande hors continu et fondamentale. Les raies repliées des mêmes harmoniques sont indiquées séparément en excluant les coïncidences avec les harmoniques mesurées. Un tiret indique qu’aucune raie n’est exploitable.
- Pour deux sons, par exemple 997 et 1201 Hz, le rapport IMD additionne en puissance les produits somme et différence, puis 2A ± B et 2B ± A en valeur absolue, rapportés à la puissance cumulée des deux tons. Les fréquences communes sont comptées une fois, les fondamentales et les fréquences à partir de Nyquist sont exclues. Évitez les rapports harmoniques.

Ces tests utilisent une projection sur une seconde entière à des fréquences entières. Même horloge, tons exacts et signal stable sont indispensables. Une dérive de fréquence, une attaque ou de la musique faussent le résultat. Ce ne sont pas des mesures normalisées de laboratoire. Aucune correction audio n’est appliquée.

## Comparer deux prises audio

Dans **Analyser un WAV…**, choisissez B en plus de A. Les deux fichiers doivent avoir la même fréquence d’échantillonnage et un début commun. Vous pouvez aussi ouvrir deux canaux du même fichier. Chaque analyse couvre une seconde au même instant dans les deux prises.

Avec un retard maximal à zéro, la comparaison respecte la position originale. Pour rechercher un retard, indiquez une plage de 1 à 500 ms de chaque côté. Le maximum absolu de la corrélation croisée brute après retrait des moyennes estime le décalage en échantillons entiers. Un résultat positif indique B en retard. Une boucle répétitive, une absence de signal commun ou un maximum en bord de plage rendent ce résultat incertain. Une inversion de polarité peut donner une similarité proche de −1.

Les niveaux, la similarité (produit scalaire normalisé) et la différence utilisent uniquement le segment commun après décalage, continu compris. **Ajuster A au RMS de B** compense un écart de niveau sans inverser la polarité. **Exporter la différence…** relance le calcul et écrit B moins A dans un nouveau WAV mono flottant 32 bits. Aucun écrasement, aucune lecture automatique. Vérifiez la crête avant écoute. Un décalage fractionnaire peut laisser un résidu important même sans distorsion.

Le maximum spectral et les parts d’énergie sous 20 Hz et au-dessus de 20 kHz sont calculés sur A par FFT avec fenêtre de Hann, moyenne retirée. La bande haute est indisponible à 40 kHz d’échantillonnage ou moins. Une note tenue peut dominer le spectre sans être une résonance parasite.
