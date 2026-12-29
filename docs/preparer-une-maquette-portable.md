# Créer un module autonome pour Windows · expérimental

SCMixer inclut l’éditeur de maquette. Le choix des valeurs figées, les palettes, la surface détachée et les réglages GitHub demandent la version 0.2.45. Les tableaux, les bandes, les variables et les nouvelles formes de fader et d’interrupteur demandent la version 0.2.46. Les étiquettes, les vumètres et les surfaces à placer, les onglets par couloir (Master et Cue compris), les moments de mesure, le MIDI et l’OSC demandent la version suivante. La compilation du module Windows reste expérimentale. L’archive contient une application Windows x64 non signée, ses bibliothèques et ses sources. Extrayez tout le ZIP. Les réglages de jeu sont temporaires. Relancer le programme rétablit le modèle.

[Essayer la maquette illustrative](https://timox.github.io/scmixer/module/)

## Exemple avec quatre platines

1. Créez quatre **couloirs de source** pour les paires 1–2, 3–4, 5–6 et 7–8. Un seul couloir à quatre branches donnerait une seule tranche. Assignez Master à 1–2 et Cue à 3–4 en sortie.
2. Sur chaque platine, gardez DJ EQ 4 neutre et passez DJ VCF à **Actif** avant de sauvegarder. Essayez le passe-bas à 1 kHz avec un Q de 0,707. Le modèle de départ contourne ces filtres. Afficher leur carte ne change pas le son.
3. Dans la maquette, laissez la fréquence et le Q accessibles. Figez **Actif** et vérifiez que sa valeur figée est bien **Actif**, pour garder les filtres en service. Pour conserver un fader par platine, vérifiez que le volume du Mix reste coché. Un volume figé conserve sa valeur sans fader.
4. Après compilation, choisissez le pilote et les ports à 48 kHz. Commencez à faible volume avec une seule paire. Balayez la fréquence, vérifiez le Master, puis ouvrez le départ Cue et contrôlez le casque. Répétez sur chaque paire avant de les sommer. Évitez les boucles de retour.

**Avant de partager** — Sur un dépôt public, le modèle et les sources sont téléchargeables dans l’artefact. Retirez les données privées. Si vous modifiez le circuit, enregistrez le modèle et réexportez la maquette. Une retouche manuelle du JSON peut laisser des identifiants de révision qui ne correspondent plus au son.

## Vue d’ensemble

```mermaid
flowchart TD
    subgraph Studio["SCMixer · Construire et essayer"]
        Circuit["Construire le circuit dans Couloirs<br/>Entrées → tranches et DSP → somme → Master / Cue"]
        Modele["Écouter puis enregistrer comme modèle<br/>Graphe, ordre des DSP, réglages et sorties · révision audio"]
        Designer["Préparer la maquette<br/>Briques, onglets et constantes par traitement · une tranche par couloir de source"]
        Circuit --> Modele --> Designer
    end

    subgraph Api["API du moteur · Valider et exporter"]
        Maquette["Enregistrer la maquette du modèle<br/>Catalogue des traitements, briques et constantes · révision graphique"]
        Validation{"Profil portable compatible<br/>et deux révisions à jour ?"}
        Json["JSON validé<br/>Profil audio ordonné, disposition et référence du modèle"]
        Diagnostic["Diagnostic dans SCMixer<br/>Corriger le circuit ou la maquette"]
        Maquette --> Validation
        Validation -->|Oui| Json
        Validation -->|Refus| Diagnostic
    end

    subgraph Actions["GitHub Actions · Compiler"]
        Build["Lancer le workflow Windows manuellement<br/>Coller le JSON dans model · contrôle avant compilation"]
        Zip["ZIP du portable Windows<br/>EXE versionné, dépendances et build.json"]
        Build --> Zip
    end

    Designer --> Maquette
    Diagnostic -.-> Designer
    Diagnostic -.-> Circuit
    Json --> Build
    Zip --> Association["Associer build.json dans SCMixer<br/>L’objet modèle indique l’exécutable et sa version pour ces révisions"]
```

## Choisir la cible du modèle

Dans **Presets → Studio de design → Cible**, choisissez **Standalone** pour conserver le circuit SCMixer avec
les destinations physiques. Pour **VST3**, choisissez la largeur mono ou stéréo
des bus principaux de l’hôte et ajoutez les DSP dans l’ordre du traitement.
La liste est issue des fiches SC-DSP et des traitements natifs admissibles publiés dans `GET /api/parameters`. L'entrée « Compresseur d'entrée · sidechain externe » utilise le compresseur d'entrée existant, avec son détecteur externe mono. Sa présence dans le circuit déclare un bus auxiliaire mono commun aux compresseurs de ce modèle. Le raccordement et l'activation appartiennent à l'hôte VST3 ; sans signal auxiliaire, aucune commande externe n'est reçue. Le compresseur conserve les réglages et le contournement du catalogue.
Il n’y a ni lecteur de fichier, ni périphérique, ni Master/Cue artificiels.

Le modèle VST3 utilise les mêmes briques, valeurs, sondes et éditeur de maquette.
Le JSON enregistré et exporté utilise le graphe commun avec des bus logiques
`graph.host.input`, `graph.host.output` et, si nécessaire, `graph.host.sidechain`, et la cible explicite `deliveryTarget: vst3`.
Il ne peut être appliqué à la session ni envoyé au workflow standalone.

Le studio affiche les modèles de la cible sélectionnée. Chaque cible conserve sa saisie du nom pendant les allers-retours. Changer de cible annule l’ouverture en cours et laisse les fenêtres déjà ouvertes sur leur modèle d’origine. Pour VST3, la bibliothèque propose les traitements compatibles avec la largeur du bus. Choisissez **Créer le modèle VST3**, puis **Ouvrir le studio…** et enregistrez la maquette. L’export contient aussi `hostContent` pour permettre à Builder de vérifier le graphe, y compris les branches parallèles.

Pour un DSP Faust qui affiche **Configurer un LFO**, sélectionnez le paramètre, saisissez la fréquence
en Hz et la profondeur signée dans l’unité indiquée, puis choisissez **Ajouter le LFO**. Vous pouvez
configurer plusieurs paramètres distincts avant d’ajouter le DSP à la chaîne. Le traitement conserve
sa valeur de base et borne le résultat à son domaine. Une profondeur de zéro laisse la valeur de base
intacte. Dans la maquette, la profondeur se règle comme les autres valeurs de l’étage. Fabriquer un
modèle modulé nécessite une révision de Builder qui accepte le contrat introduit par SCMixer #317.

Dans la fenêtre de maquette VST3, **Nom VST3** désigne le plugin et son dossier pour les exports JSON et les compilations de cette fenêtre. Un nom local comme « Égalisation » propose « Egalisation ». Vérifiez ce nom à chaque réouverture, notamment si vous avez personnalisé la suggestion. Utilisez 1 à 60 caractères, une lettre ASCII ou un chiffre au début, puis des lettres ASCII, chiffres, espaces, tirets ou soulignements. Les noms réservés de Windows et les espaces finaux sont refusés. Conservez le même nom pour mettre à jour le même plugin.

Dans **Exporter → Réglages GitHub…**, vérifiez le dépôt et la branche. Pour un modèle confidentiel, choisissez une copie privée. **Déposer ou mettre à jour le modèle et compiler le VST3…** lance `vst3.yml` et demande confirmation avant l’envoi. Le workflow vérifie le rendu et le bundle avec le Validator Steinberg avant d’écrire `vst/<nom>/model.json` dans l’historique de la branche. Le suivi dans GitHub Actions distingue la compilation et le dépôt. **Ouvrir les compilations VST3** mène aux essais. **Télécharger les installeurs VST3 publiés…** ouvre les releases du dépôt sélectionné. Une compilation depuis le studio ne publie aucune release. Sous Windows, le plugin reprend la maquette et expose ses paramètres au DAW. Voir le [guide Builder](https://github.com/timox/SCMixer-Builder/blob/main/vst/README.md).

Le chemin standalone conserve le workflow `portable.yml` et ses options de vérification audio.

## Préparer le modèle standalone dans SCMixer

Construisez le circuit dans **Couloirs** et écoutez-le dans SCMixer. Le
portable reprend le graphe tel quel : une tranche par couloir de source, quelle
que soit sa largeur, puis les bus et les sorties. Les répartitions en bandes,
les sommes, les sélecteurs A/B, les bus avec leur affectation de canaux et la
commande externe des compresseurs d’entrée (sidechain) sont calculés comme dans
SCMixer. Seuls les VST3, le lecteur de fichier et le solo empêchent l’export.
Les sorties Master et Cue sont requises. Le diagnostic de l’inspecteur se met
à jour sur les modifications confirmées du graphe.

Dans **Session**, choisissez **Enregistrer comme modèle** pour conserver le
circuit et les sorties. **Créer le modèle de départ Mix** fournit quatre
tranches neutres à appliquer puis à modifier.

## Régler, enregistrer et exporter la maquette

Sur le modèle sauvegardé, ouvrez **Préparer la maquette…**. La fenêtre montre l’application
portable à droite, et à gauche la structure de la maquette puis les propriétés de la partie
choisie. Si une étape ne peut pas être compilée, le diagnostic indique le couloir et l’étape.
Le circuit reste utilisable dans SCMixer.

### Choisir une partie

![Le réglage Coupure est choisi : encadré dans la structure et sur la surface](images/editeur-maquette-selection.png)

- Cliquez sur une tranche, un traitement ou un réglage dans la structure : il est encadré sur la surface,
  avec l’étiquette **En modification**, et le reste s’atténue.
- Cliquez sur un panneau, une commande ou une tranche de la surface : la structure et les
  propriétés suivent. Les tirets montrent la partie survolée, des deux côtés.
- Une seule tranche est dépliée. Les tranches repliées qui portent le même traitement sont
  encadrées aussi, puisque le choix vaut pour elles. **Déplier les tranches** les montre toutes.
- **Modifier** sélectionne sans bouger les commandes. **Essayer** fait bouger les commandes
  sans changer la maquette.

### Régler

| Partie choisie | Ce que vous pouvez changer |
|---|---|
| **Toute la maquette** | Palette de couleurs, taille des commandes, police et place des libellés, formes par défaut, affichage des spectres, boutons Fiche, organisation et noms des onglets, icône, reprise d’une autre maquette |
| **Traitement** | Nom affiché, onglet, couleur, taille des commandes, police et place des libellés, disposition du panneau, forme des potentiomètres ou du fader |
| **Réglage** | Visible ou figé, valeur figée, nom affiché, forme, taille, place dans le panneau |
| **Tranche, bus ou sortie** | Nom, onglet, moments de mesure, couleur et place |
| **Bande** | Nom, couleur et place |

- Un traitement se glisse par son titre vers un onglet, ou sur **+** pour en créer un (24 au
  plus). Le Mix part avec son fader, son vumètre, Muet, Cue et Réinitialiser. Le Volume de Master, de Cue ou
  d’un bus aussi. Les branches et les autres étages de sortie restent avec leur couloir.
- Une commande se glisse sur une autre commande de son panneau pour prendre sa place. L’ordre
  des traitements du son ne change pas.
- Un réglage figé n’a plus de commande et figure dans la **Notice** avec sa valeur.
  L’éditeur garde son nom sous le panneau pour le retrouver. Le portable ne l’affiche pas.
- Les noms choisis ici n’existent que dans la maquette. Le traitement, sa fiche et le reste de
  SCMixer gardent les leurs.
- Les étages fixes de sortie contournés dans SCMixer (filtres, égaliseur, écrêteur) ne sont pas
  compilés et n’apparaissent pas.

#### Choisir la valeur d’une constante

![Le réglage bandMix est figé à 0.35 : champ de saisie, barre et retour à la valeur du modèle](images/editeur-maquette-constante.png)

1. Choisissez le réglage, puis **Figé**.
2. Saisissez la **Valeur figée**, ou glissez la barre. L’unité et les bornes sont indiquées. Un
   interrupteur propose ses deux états.
3. **Reprendre la valeur du modèle** annule ce choix. Rendre le réglage visible l’annule aussi.

La valeur s’applique à toutes les tranches qui portent le traitement, même si le modèle en avait
une par tranche. Elle est écrite dans le JSON exporté. Le modèle enregistré et le son de SCMixer
ne changent pas. Une valeur choisie dans la maquette s’affiche en couleur dans les listes. Dans la
vue **Réglages**, cliquez sur la valeur d’un réglage figé pour la modifier.

#### Organiser les onglets

Un modèle sans maquette enregistrée s’ouvre avec un onglet **Entrée** pour les réglages d’entrée,
un onglet par couloir et un onglet **Sortie**. Au-delà de 22 couloirs, tout reste sur une page.
Une maquette déjà enregistrée ne change pas. Pour la réorganiser, choisissez **Toute la maquette**,
puis **Un onglet par couloir** ou **Tous les couloirs dans un seul onglet**. Les noms, les couleurs
et les formes restent. Les tableaux des onglets sont remplacés. Les propriétés d’une tranche, d’un
bus ou d’une sortie permettent aussi de choisir son onglet. Vous pouvez aussi glisser la colonne
sur un onglet, ou sur **+**. Ses bandes, son volume et son Mix la suivent.

#### Lire un fichier audio

Une source **Fichier audio** de SCMixer devient un lecteur en tête de sa tranche dans le portable. Rien n’est à régler dans la
maquette.

1. Dans le portable, cliquez sur **Choisir un fichier…** ou déposez le fichier sur le lecteur. WAV, AIFF et FLAC sont lus.
2. Choisissez une sortie et démarrez l’audio.
3. Cliquez sur ▶. Le curseur déplace la lecture, ❙◀ revient au début et **Boucle** reprend le fichier à la fin.

Le fichier n’est pas embarqué dans le portable et son chemin n’est jamais envoyé à la compilation. Le choix reste sur l’ordinateur,
pour la même maquette. Le lecteur s’ouvre en pause.

SuperCollider lit le fichier. Il est donc embarqué dans le ZIP et joue tout le portable, comme avec le MIDI ou l’OSC. L’archive est
plus lourde et la sortie passe par ASIO, à 48 kHz. Un fichier d’une autre fréquence est rééchantillonné. Une étape **Lecteur de
fichier** insérée au milieu d’un couloir reste refusée à la préparation.

#### Ajouter le MIDI et l’OSC

Dans l’onglet **Configuration** de la surface, cochez **MIDI**, **OSC** ou les deux. Le portable joue alors avec
SuperCollider, embarqué dans son ZIP, à la place du moteur compilé. L’archive est nettement plus lourde.

SCMixer propose une carte complète : un canal MIDI par tranche, un numéro par réglage, CC 7 pour le volume, une note par
interrupteur, et une adresse OSC par réglage, comme `/scmixer/platine-1/mix/volume`. Les canaux MIDI couvrent les 16
premières tranches. Choisissez une ligne pour changer son message ou son adresse. Un réglage modifié apparaît en gras.

| Mode | Effet |
| --- | --- |
| **Position** | Le réglage suit le potentiomètre ou le fader |
| **Bascule** | Chaque appui change l’état |
| **Tant que tenu** | Actif pendant l’appui |
| **Encodeur sans fin** | Un pas par message, 1 à 63 vers le haut, 127 à 65 vers le bas. CC seulement |

**Exporter…** écrit la carte dans un fichier JSON lisible. Modifiez les champs `midi` et `osc`, puis reprenez le fichier avec
**Importer…**. `"midi": null` retire le message, `"osc": ""` retire l’adresse. Une ligne invalide est signalée et la carte
ne change pas. La maquette enregistre seulement ce qui diffère de la carte proposée.

En OSC, envoyez un nombre de 0 à 1 à l’adresse du réglage, sur le port UDP indiqué (9000 par défaut). La course est celle du
bouton. **Retour vers** désigne l’appareil qui reçoit les réglages modifiés dans la console.

Dans le portable, démarrez l’audio, puis cochez les **Entrées MIDI** et les **Sorties MIDI** de votre choix. Tous les ports MIDI
de l’ordinateur sont proposés : contrôleur, interface ou port virtuel d’un autre logiciel. Les entrées pilotent le mixeur. Les
sorties reçoivent les mêmes messages quand un réglage change, pour les voyants, les faders motorisés ou un autre logiciel.
Après un branchement, arrêtez puis relancez l’audio. **Apprendre** associe la ligne choisie à la prochaine commande bougée. Ces choix
restent sur l’ordinateur, pour la même maquette.

##### Se présenter comme un périphérique MIDI

Cette option est facultative. Cochez **Se présenter comme un périphérique MIDI** sous **MIDI** dans la maquette. Les autres
logiciels de l’ordinateur voient alors un port d’entrée et de sortie au nom du portable. Les entrées et les sorties choisies
continuent de fonctionner en même temps.

L’ordinateur qui joue doit avoir Windows 11 avec **Windows MIDI Services**, livré par Windows Update. Le portable le vérifie à
son ouverture et affiche le résultat sous l’option :

| Message | À faire |
| --- | --- |
| **visible par les autres logiciels** | Rien. Un logiciel déjà ouvert doit parfois être relancé pour voir le port |
| **Windows MIDI Services absent** | Mettez Windows 11 à jour |
| **ne crée pas de périphérique virtuel** | Mettez Windows 11 à jour. Cette fonction n’est pas encore présente partout |
| **le service MIDI de Windows est bloqué** ou **ne répond pas** | Redémarrez l’ordinateur |

Sans Windows MIDI Services, le son et les ports choisis fonctionnent. Décochez l’option dans le portable pour ne pas publier le
périphérique sur cet ordinateur.

Limites actuelles :

- Sous Windows, choisir une sortie ouvre aussi celles qui la précèdent dans la liste.
- Il joue en ASIO à 48 kHz. WASAPI reste réservé au portable sans MIDI, ni OSC, ni source fichier.
- Les entrées et sorties logiques sont fixées en mode édition des couloirs dans SCMixer, avant l’atelier design. Le portable ouvre uniquement les canaux physiques affectés, dans la capacité annoncée par le pilote. Une capacité insuffisante refuse l’ouverture, sans redimensionnement automatique. TimoxVasio peut être configuré indépendamment avant ouverture, et sa publication après ouverture reste descriptive.
- N’importe quel appareil du réseau peut envoyer des commandes au port OSC. Le pare-feu Windows demande votre accord au
  premier démarrage.

#### Onglet Configuration

Le portable ajoute un onglet **Configuration** pour le pilote, le tampon et les ports. Il s’ouvre
sur cet onglet.

#### Choisir où mesurer

![Une tranche dans son onglet, avec ses moments de mesure](images/editeur-maquette-couloir.png)

**À quels moments mesurer ?** place un spectre à la réception du signal, après un traitement, après
une somme ou à la fin du couloir. Par défaut, seule la fin est mesurée. Dès qu’un autre moment est
choisi, les spectres suivent l’ordre du son. **Mesurer aux mêmes moments partout** reprend ces choix
pour les autres couloirs qui ont les mêmes traitements. Le portable accepte 32 mesures en cours de
couloir, vumètres ajoutés compris. Un spectre et un vumètre au même moment comptent une fois. Une mesure lit le signal sans le modifier.

#### Palettes

| Palette | Choix |
|---|---|
| **Couleurs de la maquette** | Six harmonies, dont une pour le daltonisme. Chaque traitement prend la couleur suivante. **Thème** les retire toutes. |
| **Couleur d’un traitement** | Nuancier, ou **Autre…** pour une couleur libre |
| **Forme des potentiomètres** | Dix formes. **Lame**, **Réglette** et **Colonne** se remplissent depuis leur zéro. **Halo** place la valeur au centre. **Machine** imite un bouton de console. Lame et Réglette se règlent en glissant à l’horizontale. |
| **Forme du fader** | Six formes verticales et cinq horizontales (↔). **Console** imite un curseur de table de mixage. **Colonne** et **Lame** portent leur valeur. |
| **Forme des interrupteurs** | Glissière, deux positions, touche lumineuse, voyant, levier ou bouton de marche |
| **Noms des réglages** | Nom court, ou identifiant quand plusieurs réglages portent le même nom |
| **Taille des commandes** | Petites, normales, moyennes ou grandes, pour toute la maquette ou un traitement |
| **Taille d’un potentiomètre** | Réduite, normale, large (deux cases), grande (deux cases sur deux) ou géante (trois sur trois) |
| **Police des libellés** | De 10 à 24 pixels. La valeur n’est jamais plus petite que son libellé. |
| **Place du libellé** | Au-dessus ou au-dessous du potentiomètre |

![Les formes Lame, Machine, Halo, Réglette et Colonne sur les mêmes traitements](images/editeur-maquette-formes.png)

**Comme le reste** suit le choix fait pour toute la maquette. La forme choisie sur un réglage ne
concerne que lui. **Du traitement** lui rend la forme de son traitement, **Appliquer à tout le
traitement** la donne aux autres. Le traitement indique combien de réglages sont à part et permet
de les uniformiser.

![Les formes de fader et d’interrupteur](images/editeur-maquette-faders.png)

#### Ranger dans un tableau

![Tableau d’un panneau : une ligne vide choisie et le signe + entre deux lignes](images/editeur-maquette-tableau.png)

Deux tableaux donnent leur place aux éléments :

| Tableau | Ce qu’il range | Où le trouver |
|---|---|---|
| **Tableau du panneau** | Les commandes d’un traitement, sur huit colonnes au plus | Propriétés d’un traitement ou d’un réglage |
| **Tableau de l’onglet** | Les tranches, les bandes, les bus et les sorties, sur plusieurs lignes si besoin | Toute la maquette, une tranche, une bande ou une sortie |

- **Déplacer** : glissez un élément vers une case. Sur un autre élément, ils échangent leur place. La
  case quittée reste vide.
- **Insérer une ligne ou une colonne vide** : survolez la limite entre deux numéros, puis cliquez sur
  le signe **+**.
- **Régler une ligne ou une colonne** : cliquez sur son numéro. Vous pouvez changer sa hauteur ou sa
  largeur, insérer avant ou après, et la supprimer si elle est vide. Une ligne plus basse réduit ses
  potentiomètres tant que leur nom et leur valeur restent lisibles. Aucune ligne ne s’insère à
  travers un élément de plusieurs cases. Une largeur imposée ne réduit pas une commande plus large qu’elle.
- **Occuper plusieurs cases** : dans le tableau de l’onglet, un élément peut prendre jusqu’à quatre
  cases en largeur et en hauteur. Une tranche haute laisse ainsi deux bandes se superposer à côté d’elle.
- **Écrire une étiquette** : tracez plusieurs cases vides ou utilisez **+ Étiquette**. Vous pouvez changer son texte, sa largeur, sa hauteur et son alignement.
  Dans un panneau, elle accepte les variables. Elle se déplace comme un autre élément.
- **Ajouter un vumètre** : **+ Vumètre** : barres, segments, aiguilles ou affichage numérique des niveaux gauche et droit et de leurs maxima (dBFS). La forme **Crêtes** affiche la crête d’échantillon (dBFS) et l’estimation inter-échantillons (dBTP), déjà fournies par la même sonde, pour les canaux mesurés. La forme **Signal** réutilise aussi les mesures globales de la sonde : RMS (dBFS), maximum des composantes continues absolues des canaux (%) sur 400 ms à 48 kHz, corrélation stéréo et détection de signal invalide depuis la dernière lecture. Un tiret indique une valeur indisponible (notamment la corrélation hors stéréo), −∞ le silence. Le compteur dénombre les lectures dont la crête d’échantillon atteint 0 dBFS, pas le nombre d’échantillons écrêtés ; un clic le remet à zéro. Dans un panneau, le vumètre mesure après le traitement, sur chaque tranche. Dans un onglet, choisissez le couloir et le moment. Plusieurs formes au même point partagent la mesure.
- **Ajouter une surface X/Y** : **+ Surface X/Y** règle deux commandes en glissant un point, une par axe.
  Les axes acceptent tout potentiomètre ou fader du couloir. Les commandes d’origine restent affichées
  et suivent la surface. **Maj** donne un réglage fin, un double-clic rend les valeurs du modèle.
- **Ranger automatiquement** remet tout à la suite et retire les lignes vides.

![Une étiquette de trois cases sous les commandes d’un filtre](images/editeur-maquette-etiquette.png)

- **Ajouter un knob ou un fader lié** : **+ Knob lié** et **+ Fader lié** posent une commande dans le tableau. Choisissez son paramètre DSP et sa forme. Dans un panneau, elle suit le traitement de la tranche ; dans un onglet, choisissez le couloir et l'étape exacte, ou la branche (niveau Sec, Traité ou bande issue d’un séparateur). Deux représentations du même réglage partagent sa plage, sa conversion et son écriture ; la commande liée ne crée ni paramètre d'automation, ni entrée MIDI/OSC. Les valeurs évoluent ensemble. Le réglage figé est signalé, sans nouvelle valeur audio. Les nouvelles formes Centre et Repère complètent les formes existantes.
- **Ajouter un interrupteur lié** : utilise les six formes existantes des interrupteurs sur un paramètre booléen DSP. Dans un onglet, il peut aussi commander Actif/Contourné d’une étape insérée précise. Les commandes originale et liée suivent le même état, y compris le MIDI/OSC et la remise à zéro ; elles ne créent pas un deuxième réglage. Les départs et sourdines qui ne sont pas des arguments DSP restent dans leurs commandes d’origine.

![Une surface X/Y et trois formes de vumètre dans un panneau](images/editeur-maquette-elements.png)

Un coin coloré signale un élément placé. Sans tableau, les tranches se suivent sur une ligne. À
l’intérieur d’une tranche, les traitements restent empilés dans l’ordre du son.

#### Modifier une bande

![Une bande choisie : son nom, sa couleur et sa place dans l’onglet](images/editeur-maquette-bande.png)

Cliquez sur le titre ou le fond d’une bande, ou choisissez-la sous sa tranche dans la structure. Son
titre rappelle celui de la tranche, qui n’est sinon écrit que sur la dernière colonne. Les réglages
d’une bande se choisissent par traitement, pour toutes les bandes qui le portent.

#### Utiliser des variables dans les titres

Les boutons sous le champ **Nom affiché** insèrent une variable. Elle prend sa valeur à chaque endroit
où le titre est répété.

| Variable | Valeur |
|---|---|
| `{nom}` | Nom d’origine |
| `{n}` | Rang : 1, 2, 3… |
| `{total}` | Nombre d’éléments répétés |
| `{tranche}` | Nom de la tranche |
| `{bande}` | Nom de la bande, vide hors d’une bande |
| `{traitement}` | Titre du traitement, pour le nom d’un réglage |

Par exemple, `EQ {bande}` donne « EQ Bande 1 », puis « EQ Bande 2 ». Un traitement répété garde son
numéro automatique, sauf si son titre contient `{n}` ou `{bande}`. **Donner ce titre aux N bandes**
applique le même modèle de titre à toute la tranche.

#### Distinguer les homonymes

Quand deux réglages d’un traitement portent le même nom, les listes ajoutent leur identifiant, par
exemple « Seuil · lowThresholdDb ». Le tableau n’affiche alors que l’identifiant. Pour l’afficher aussi
dans le portable, choisissez **Identifiant** dans **Noms des réglages**, ou **Nommer par l’identifiant**
pour un seul réglage.

#### Détacher la surface

**Détacher la surface** ouvre l’application portable dans sa propre fenêtre, à sa taille d’ouverture.
La structure, les propriétés et la vue **Réglages** restent dans l’éditeur. La sélection, les
déplacements, **Annuler** et **Rétablir** sont communs aux deux fenêtres. Fermez celle de la surface,
ou cliquez à nouveau sur le bouton, pour la remettre en place.

![Vue Réglages filtrée sur « lissage »](images/editeur-maquette-reglages.png)

La vue **Réglages** sert à trier en nombre. Filtrez, par exemple « lissage », puis cliquez sur
**Figer les N résultats**. La case d’un groupe agit sur les réglages qu’il affiche. Les huit
points de l’égaliseur ont chacun leur groupe.

**Reprendre la maquette d’un modèle…** copie les noms, formes, couleurs, onglets, réglages
figés, ordres, places et tailles des traitements communs aux deux modèles. Le son, les valeurs figées, les tranches et
l’icône ne changent pas. C’est utile après avoir modifié un circuit : le nouveau modèle commence
avec un onglet par couloir et les formes par défaut.

En bas, la fenêtre compare la place demandée par l’onglet à celle qu’il trouve à l’ouverture du
portable. C’est une information, elle ne bloque rien.

### Enregistrer et exporter

1. Cliquez sur **Enregistrer la maquette**. SCMixer enregistre la disposition dans le moteur,
   avec la révision du modèle. **Annuler** et **Rétablir** restent disponibles après
   l’enregistrement. Fermer avec des modifications en attente propose de les enregistrer.
2. Dans **Exporter**, choisissez **Exporter le JSON…** ou **Lancer la compilation Windows**.
   SCMixer vérifie que les traitements peuvent être compilés et que le circuit et la maquette
   correspondent aux versions enregistrées. En cas de refus, le diagnostic indique le traitement
   et la tranche à vérifier.

L’événement `models.changed` met à jour les autres fenêtres. Si l’une contient des modifications
locales, elle les conserve et indique le conflit de révision. Après une coupure, la fenêtre relit
le modèle une fois à la reconnexion.

**Exporter → Lancer la compilation Windows** demande le build au moteur
(`POST /api/models/{id}/build`). Le moteur valide l’export, le minifie, le
compresse (gzip, base64, préfixe `scmixer.gz64:`) et appelle l’API GitHub : le
formulaire **Run workflow** accepte au plus 65 535 caractères, moins qu’un export
indenté, et ne sert donc pas à coller le JSON. L’option **Qualifier l’audio pendant
la compilation** active `verify_audio`. Le message d’état donne l’identifiant de
suivi, visible dans le nom de l’exécution ; **Ouvrir la compilation Windows**
affiche les exécutions.

La compilation directe reste un essai sans écriture dans Git. Pour publier la définition et la recompiler avec d’autres modèles, utilisez [la bibliothèque de modèles](../models/README.md).

### Renseigner le jeton GitHub

![Réglages GitHub : jeton, dépôt et branche](images/editeur-maquette-github.png)

1. Ouvrez **Exporter → Réglages GitHub…**. La fenêtre s’ouvre aussi quand une compilation est
   demandée sans jeton.
2. **Créer un jeton sur GitHub…** ouvre la page de GitHub. Choisissez un jeton à grain fin, limité au
   dépôt qui compile, avec le droit **Actions** en lecture et écriture.
3. Collez le jeton, vérifiez le dépôt (`timox/SCMixer-Builder` par défaut) et la branche (`main` par défaut),
   puis **Enregistrer**. Aucun redémarrage n’est nécessaire.

Le moteur garde ces réglages dans `%LOCALAPPDATA%\SCMixer\github.json`. **Le jeton y est écrit en
clair** : ne partagez pas ce fichier. L’API indique seulement si un jeton est défini, sans jamais le
renvoyer. **Retirer le jeton** l’efface.

Les variables d’environnement `SCMIXER_GITHUB_TOKEN`, `SCMIXER_GITHUB_REPO` et
`SCMIXER_GITHUB_REF` restent prises en charge et l’emportent sur le fichier. Sous Windows, elles se
définissent dans **Modifier les variables d’environnement pour votre compte** ; redémarrez ensuite
SCMixer. La fenêtre indique celles qui sont définies.

Le menu **Exporter** affiche le dépôt et la branche utilisés avant l’envoi. Si ces réglages changent
entre l’affichage et l’envoi, le moteur refuse la compilation et n’envoie rien. Quand le workflow
`portable.yml` est absent du dépôt choisi, l’erreur le signale et aucun autre dépôt n’est essayé.
**Ouvrir la compilation Windows** ouvre les exécutions de ce dépôt.

#### Changer de dépôt de compilation

Le dépôt par défaut est `timox/SCMixer-Builder` après la version 0.2.47, `timox/SCMixer` jusque-là. Un dépôt enregistré ou défini par une
variable d’environnement est conservé, même s’il s’agit de l’ancien défaut. Pour passer au nouveau, videz le champ du dépôt dans
**Réglages GitHub…**, puis **Enregistrer** : le jeton et la branche restent. Un jeton limité à l’ancien dépôt doit être remplacé.

**Le dépôt officiel est public**, et le menu l’indique. Pour un modèle confidentiel, ou sans accès en écriture à ce dépôt,
[créez une copie privée de SCMixer-Builder](https://github.com/timox/SCMixer-Builder/generate) et indiquez-la dans les réglages.

#### Compiler, télécharger ou publier

| Besoin | Où |
| --- | --- |
| Essayer son modèle | **Exporter → Lancer la compilation Windows**, puis **Ouvrir la compilation Windows**. L’archive expire. |
| Télécharger un portable publié | **Exporter → Télécharger les portables publiés…** ouvre les releases du dépôt choisi, sans jeton pour un dépôt public. Catalogue officiel : [releases de SCMixer-Builder](https://github.com/timox/SCMixer-Builder/releases). |
| Publier un portable | Release volontaire dans le dépôt qui le distribue. L’éditeur n’en crée aucune. |

Une liste vide signifie qu’aucun portable n’est encore publié dans ce dépôt.

Après compilation, choisissez **Exporter → Associer un build…** et ouvrez le `build.json` du ZIP. SCMixer vérifie
ses révisions et affiche le nom et la version de l’exécutable sur le modèle.
Les anciennes recettes doivent être réexportées pour porter ces deux révisions.

Le contrat complet s’affiche dans **Diagnostic → API → Modèles**. Il décrit
les propriétés JSON du modèle, la chaîne de traitements dans l’ordre d’origine,
la disposition et les métadonnées de l’exécutable. Dans `graph.lanes[].steps`,
chaque instance DSP conserve son identifiant, son modèle, son état de
contournement et ses réglages. Le champ `portable` en dérive : le programme de
chaque couloir dans l’ordre d’exécution (`scmixer.graph.v1`). L’export
`scmixer.mixer.v3` le transporte avec la maquette. Les diagnostics indiquent
les étapes incompatibles avec le portable.

## Capacités du moteur actuel

Chaque SynthDef du graphe est reconstruite par le moteur avec la métadonnée
`mxPortable` (lecture `SoundIn`, écriture `Out 0`, sans télémétrie), traduite
par FaustCollision puis compilée par Faust. Comparez le rendu avec SCMixer, en particulier lors des transitions. Une variante n’est transportée que par sa formule ;
le moteur la recompile avec la grammaire des éditions utilisateur. Ajouter une
SynthDef ne demande rien de plus que ce qu’exige AGENTS.md : elle devient
portable dès qu’elle passe par `~mxIn` et `~mxReplaceOut` et que FaustCollision
la traduit.

**Égaliseurs et filtres du module expérimental.** À 48 kHz, le générateur
reconnaît les biquads BEQ pris en charge et les sections SOS pilotées au débit
de contrôle. Il conserve les coefficients et l’historique de chaque canal en
double précision native. Le reste du signal reste en simple précision. Les
filtres gardent leur mémoire même quand le gain est à zéro dB. Pour l’EQ de
sortie compatible, le module recalcule les commandes une fois par bloc de
64 échantillons. Les changements de gain et d’offset de MulAdd à débit de
contrôle sont interpolés dans le bloc. Si la forme générée ne permet pas
cette spécialisation, la compilation conserve la traduction Faust standard.

Le titre indique la variante choisie au lancement. Les processeurs compatibles
AVX et FMA utilisent `mix-fma.dll`. L’option expérimentale `--avx2` charge
`mix-avx2.dll` si le processeur accepte aussi AVX2. Elle traite huit trames
à la fois sur les entrées et les inserts à gain stable. Le graphe conserve
les mêmes rampes et l’ordre des opérations. Le générateur spécialise les
graphes jusqu’à 32 couloirs et 128 opérations. Au-delà, il conserve la boucle
générique. Les branches identiques du DJ EQ partagent leurs filtres dans
chaque canal, sans coupler les platines.
 L’option `--generic` force `mix-x64.dll`.
Pour comparer, gardez le même modèle, le même signal et le même ordinateur.
Testez aussi les mouvements des potentiomètres et le retour au neutre.
Le [banc hors ligne à quatre VCF](https://timox.github.io/scmixer/module/#mesures)
sépare le calcul du graphe des sondes et de Qt. Il ne mesure pas la latence du pilote.

L’exécuteur (`experiments/qt-faust/portable/Graph.h`) calcule les couloirs dans
l’ordre du graphe, chaque émetteur avant sa cible, les sidechains compris. Il
applique lui-même la lecture des entrées, les copies et sommes de bandes, les
sélecteurs (rampe linéaire sur un bloc de 64 échantillons, contre 20 ms dans
SuperCollider), le volume et la sourdine du Mix, les envois vers les bus et les
sorties avec leur gain, et l’état actif / contourné de chaque étape insérée
(fondu sur un bloc). L’enregistreur de couloir n’a pas d’effet dans le
portable.

**Contraintes de FaustCollision.** Il ne traduit que des arguments constants
pour certains UGens :

- `PitchShift` : `pitchDispersion` et `timeDispersion` valent 0 dans le
  portable ; `windowSize` garde la valeur du modèle.
- `Limiter` : la durée d’anticipation (`durMs`) garde la valeur du modèle.
- `MoogFF` : la remise à zéro (`reset`) reste constante.

Ces valeurs sont figées à la construction de la SynthDef portable et figurent
dans la Notice.

Master et Cue utilisent l’égaliseur de SCMixer. Dans le portable, l’onglet
**Égaliseur des sorties** reprend la page EQ de SCMixer : courbe, poignées
G, M et A, double-clic pour poser un point, molette pour sa largeur ou son Q,
clic droit ou touche Menu pour sa forme, Suppr pour le retirer. Les bornes et
les libellés viennent du contrat publié par l’API
(`engine/src/contract/portable-eq.json`, `node engine/tools/export-portable-eq.mjs`).

Le portable a une sonde stéréo par couloir : après le Mix pour une source,
après les traitements pour un bus ou une sortie. La maquette peut en placer d’autres. L’onglet Configuration
propose un sélecteur par port physique du modèle, de la largeur du port.

Les briques se règlent à la souris (glisser, Maj pour un réglage fin, molette,
double-clic pour revenir à la valeur du modèle) et au clavier (flèches,
Page haut et bas, saisie d’une valeur). **Notice** décrit les traitements
présents et liste les constantes. **Info** affiche le nom du modèle, la
version de SCMixer utilisée pour l’export et le lien vers timox.github.io.
Le JSON inclut l’icône personnalisée lorsqu’elle est fournie (.ico, 40 Kio
maximum).

Voir la [commande de compilation et le format de l’export](console-mix.md#compiler-une-console-windows-depuis-scmixer).


### Sidechain et modulation (extension à concevoir)

Le sidechain actuel du portable commande les compresseurs d'entrée via un couloir source. Il reste à généraliser : un bus auxiliaire audio, un traitement de commande (par exemple une enveloppe), puis une liaison explicite à un paramètre DSP compatible (volume, coupure, dosage, etc.). Le volume d'une basse piloté par l'enveloppe d'un kick est un cas de test cible. Le paramètre de base et sa modulation ne sont pas deux écritures concurrentes : le plan DSP effectue la composition une seule fois. La compression parallèle est deux branches du même graphe et une somme/dosage explicite, pas un composant graphique spécial. Réutiliser le routage, les sommes et Faust déjà disponibles ; la maquette ne crée aucun signal et n'invente aucune courbe ni mesure. Le bus auxiliaire VST3 doit être déclaré à l'hôte ; ce contrat n'est pas implémenté par la présente extension des commandes.


### Maquettes enregistrées avant le contrat d'identité stable (#287)

Les modèles sonores restent disponibles. Les anciennes maquettes ne sont plus reprises : ouvrez le modèle, refaites sa présentation et enregistrez-la avant de fabriquer un nouvel exécutable. Les points de mesure et les panneaux désignent désormais les traitements par leur identifiant stable, indépendamment de l'ordre interne du graphe. Les anciens exports avec des références numériques aux traitements ne sont pas acceptés.
