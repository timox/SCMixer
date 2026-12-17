# Suivre le signal dans SCMixer

[Démarrage](guide-demarrage.md) · [Trajet Renoise réel](renoise-timoxvasio-scmixer.md) · [Galerie de la session](captures.md)

[Parcours illustré de Renoise au Master et publication d’une variante DSP](renoise-carte-et-dsp.md)

La nouvelle galerie montre une source réelle Renoise, ses trois bandes, leur somme et les destinations Master/Cue. Les exemples ci-dessous conservent leurs sessions de démonstration et leurs propres valeurs de coupure ; ils ne décrivent pas tous le même montage.

Une piste arrive au casque mais semble absente du mix principal ? Commencez par vérifier sa destination. Si elle rejoint bien le Master, suivez le signal dans la carte pour trouver où son niveau change.

## Une seule carte pour toute la session

Imaginez la session comme une grande carte. **Centrez-la sur Renoise** pour régler une étape. **Dézoomez** pour suivre ses envois jusqu’à Master et voir où Mixxx rejoint le trajet. Seul le cadrage change. Le routage et les traitements restent identiques.

Un **couloir** (*lane*) est un chemin du signal dans SCMixer. Son cadre contient les étapes de traitement. Un **envoi** relie un couloir à une destination. La **carte** est l’espace commun où se trouvent les couloirs.

Ouvrez **Couloirs** pour voir la carte. Les anciennes captures de sessions réelles montrent parfois les libellés de versions antérieures.

### Vue dézoomée de la session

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

Sur la carte, faites un clic droit sur l’envoi de **Renoise** puis choisissez **Régler les envois…**. Dans **Destinations**, vérifiez que **Musique** est cochée. Faites la même vérification de **Musique** vers **Master**. Si Renoise alimente aussi Master directement, vous entendez deux fois son signal, dont une fois sans les traitements de Musique.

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

Dans cette autre session, les coupures sont à 120 Hz et 2,50 kHz. Les trois sondes sous le répartiteur montrent le contenu de chaque bande. Le plug-in **kHs Clipper** sélectionné à droite est un effet VST3 tiers. Les mesures de SCMixer fonctionnent aussi sans ce plug-in.

### Suivre une paire dans un couloir à quatre canaux

Dans l’**Inspecteur** d’un effet compatible, choisissez tous les canaux, un canal ou deux canaux voisins. Les autres poursuivent leur chemin sans passer par cet effet. Ce choix est disponible notamment pour les filtres de source, les effets SC-DSP et l’écrêteur de couloir. Les blocs de routage et les traitements fixes de sortie ne le proposent pas.

Placez une mesure avant l’effet et une autre après. Ouvrez chaque mesure et choisissez **3–4** sur les deux pour comparer la même paire. Repassez sur **1–2** pour vérifier que l’autre paire reste intacte. La sélection d’une sonde modifie uniquement ce que vous observez. Sur un couloir de plus de deux canaux, les barres numérotées permettent aussi de repérer les canaux actifs.

### Choisir les canaux d’un VST3

Cliquez sur le bloc VST3. Si l’effet ouvert traite moins de canaux que le couloir, choisissez **Canaux traités par le VST3** dans l’Inspecteur. La carte indique les canaux du couloir. Les autres passent sans cet effet. Le choix reste enregistré dans la session.

Par exemple, une source à quatre canaux reçoit les entrées 3–4 puis 1–2. Pour appliquer un VST3 stéréo à la seconde paire, choisissez **3–4 · entrées 1–2**. Pour traiter les deux paires indépendamment, ajoutez une seconde instance et choisissez une paire différente sur chacune.

### Repères sur la session réelle du 15 décembre

La [galerie des couloirs](captures.md#explorer-le-répartiteur-et-mesurer-le-médium) montre séparément la bibliothèque, l’inspecteur, les coupures et le menu de la liaison. Sur cette session, Renoise alimente une seule source stéréo ; le répartiteur sépare à **120 Hz et 2,50 kHz**.

[![Sonde spectrale active sur la branche médium de la source Renoise](images/scmixer-couloirs-sonde-medium.png)](images/scmixer-couloirs-sonde-medium.png)

La sonde est placée sur le médium : comparez sa bande utile aux coupures du répartiteur. Pour suivre un traitement, choisissez les points qui l’encadrent ; une sonde sur une autre branche ne permet pas de conclure sur son effet. Chaque sonde consomme aussi des ressources d’analyse : limitez leur nombre si la charge augmente.

## 4. Lire la réponse du Master

Sur la carte de **Master**, cliquez sur **Égaliseur** pour ouvrir ses réglages dans l’**Inspecteur**.

[![Bande médium à 1 kHz et courbes mesurées du centre et des côtés](images/scmixer-egaliseur-master.png)](images/scmixer-egaliseur-master.png)

Le repère **M** indique ici un gain d’environ 1 dB à 1 kHz. La courbe verte en pointillés montre la contribution de cette bande. Les deux courbes épaisses incluent aussi les autres traitements du Master, dont le passe-haut latéral qui atténue les graves sur les côtés.

## 5. Lire un fichier audio

Une **source fichier** lit un fichier WAV, AIFF ou FLAC directement dans SuperCollider, sans passer par Renoise ou Mixxx. Le MP3 n’est pas pris en charge.

1. Dans la console, cliquez sur **+ Ajouter une source**, puis sur **Fichier audio** au lieu de **Entrées TimoxVasio**.
2. Cliquez sur **Choisir un fichier…**, choisissez **Stéréo** ou **Mono**, cochez ou non **Boucle**, puis **Enregistrer**.
3. La source apparaît avec sa tranche et son couloir, comme les autres. Elle naît en pause : **Lecture**, **Pause** et **Au début** sont sur sa tranche.

Son étape **Entrée** lit le fichier, puis viennent les traitements habituels, le Mix et les envois. Le fichier est lu en continu depuis le disque. Un fichier en 44,1 kHz joué par un moteur en 48 kHz est rééchantillonné. Un fichier mono alimente les deux côtés. La lecture est en pause à l’ouverture de la session et au redémarrage du moteur. Choisir un autre fichier remet la lecture en pause ; ajouter ou régler un traitement ne l’interrompt pas.

Pour utiliser un couloir existant, ouvrez **Couloirs → Bibliothèque** et insérez **Lecteur de fichier · WAV, AIFF, FLAC** avant vos effets. Dans l’inspecteur, choisissez le fichier et réglez son niveau. En direct, **Remplacer** coupe le signal entrant pendant la lecture. Décochez cette option pour mélanger les deux signaux.

## 6. Mélanger une version traitée et une version propre

Pour mélanger une version très traitée d’un son avec sa version propre (compression parallèle, dite « New York », ou saturation, distorsion, égalisation…), utilisez le **Répartiteur parallèle · copie**. Contrairement au répartiteur de bandes, il ne filtre rien : chaque branche reçoit le signal entier.

1. Ouvrez la carte du couloir d’entrée, de transit ou de sortie. Depuis la bibliothèque, déposez **Répartiteur parallèle · copie** sur un point **+**. Il crée **Branche 1**, **Branche 2** et leur **Somme**.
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

### Rendre un fichier hors ligne

Si la lecture décroche quand les traitements sollicitent trop le processeur, le rendu hors ligne permet de calculer le WAV au rythme de la machine. Une coupure déjà présente dans le fichier d’origine restera audible.

1. Laissez le moteur démarré. Utilisez une **source fichier** ou sélectionnez un fichier dans un bloc **Lecteur de fichier** de votre couloir. Le lecteur doit être actif et peut rester en pause.
2. Placez **Enregistreur de fichier · WAV** après le dernier effet que vous voulez entendre. Sur une branche, le bloc exporte le son de cette branche. Après **Somme**, il exporte le signal recombiné.
3. Dans l’inspecteur, choisissez la précision, puis **Rendu hors ligne**. La position du lecteur et le réglage **Boucle** sont ignorés. Le fichier est relu une seule fois depuis le début dans une instance indépendante de SuperCollider.
4. Attendez l’affichage du dernier fichier ou cliquez sur **Annuler le rendu**. Le WAV terminé se trouve dans le dossier des enregistrements, avec la mention `couloir-rendu-` dans son nom.

**Avec un lecteur dans le couloir**, le rendu commence à ce bloc. Son niveau et les traitements jusqu’à l’enregistreur sont pris en compte. Même si **Remplacer** est décoché, le fichier exporté exclut le son en direct et tout ce qui précède le lecteur, y compris une éventuelle source fichier. Pour enregistrer le mélange en direct, cliquez sur **Enregistrer**.

Si **Rendu hors ligne** n’apparaît pas, arrêtez la prise en cours, vérifiez que le lecteur est placé avant l’enregistreur sur le même trajet et qu’il contient un fichier. Si plusieurs lecteurs alimentent le bloc, contournez ceux à exclure.

Le rendu utilise les réglages au démarrage du calcul, la fréquence du moteur et la largeur du couloir. Il s’arrête à la fin du fichier, sans prolonger les effets. Les traitements placés après le bloc, notamment le Master, restent hors du rendu.

Les **effets VST3** actifs avant l’enregistreur sont rouverts sans éditeur dans le moteur hors ligne. SCMixer y restaure leur programme et les paramètres automatisables. Les inserts contournés laissent passer le signal d’origine. Pour comparer, exportez une première fois avec l’effet actif, puis une seconde fois avec **Contourner**. Si un plug-in refuse la sauvegarde ou la réouverture, consultez l’erreur dans l’inspecteur. Certains effets exigent une licence permettant une seconde instance.

Un seul rendu peut être lancé à la fois. Sur un couloir de transit ou sur le Master, le rendu nécessite un lecteur dans ce couloir ou dans une de ses branches en amont. Le rendu peut échouer si un VST3 ne se rouvre pas ou si un traitement dépend d’une commande externe. L’inspecteur signale alors l’erreur. Retirer ou contourner le bloc ou arrêter le moteur annule le calcul.

Pour comparer le signal d’une source dans le temps, passez à [Onde avant / après](visualisation-onde.md).
