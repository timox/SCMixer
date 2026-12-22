# Utiliser les traitements de SCMixer

Cette page rassemble les manipulations : carte, effets SC-DSP, filtres, variables de SynthDef, mesures et modèle Mixxx. Pour savoir à quoi sert SCMixer, voir le [README](../README.md).

## Carte des traitements

Ouvrez **Couloirs**. La bibliothèque et l’inspecteur utilisent les panneaux communs : redimensionnement par séparateur, repli par onglet latéral et détachement. Les boutons − / + / 100 % et Ctrl + molette règlent le zoom de la carte. Glisser le corps d’une carte change sa position visuelle dans son couloir. Glisser son icône vers un point **+** change l’ordre audio ; Alt et les flèches gauche/droite restent disponibles. Depuis la bibliothèque, déposer un traitement sur un point **+** autorisé ; un dépôt ailleurs ne modifie pas la chaîne.

Sur la carte d’un couloir, faites un clic droit sur une liaison pour choisir une action.

- **Ajouter depuis la bibliothèque… → Écrêteur · franc / doux** insère une étape contournée. Réglez son seuil dans l’inspecteur puis cliquez sur **Réactiver**. En mode **Doux**, **Début de saturation** indique la part du plafond en amplitude jusqu’à laquelle la courbe reste linéaire. Les nouvelles insertions proposent 80 % (environ 1,94 dB sous le plafond). Les anciennes sessions conservent 0 % (tanh dès les faibles niveaux). À 100 %, l’écrêtage est franc. Le retard du ×2 n’est pas compensé sur les chemins parallèles.
- **Spectre et mesures ici** place une sonde. Cliquez dessus pour lire les mesures détaillées. Pour localiser une coupure, placez une sonde de chaque côté du traitement suspect.

Une **source fichier** lit un WAV, un AIFF ou un FLAC comme n’importe quelle source, sans application externe : **+ Ajouter une source** → **Fichier audio**. [Lire un fichier audio](guide-couloirs.md#5-lire-un-fichier-audio)

Le **Répartiteur parallèle · copie** envoie le signal entier à chaque branche. Il sert à mélanger une version très traitée d’un son avec sa version propre, avec un niveau par branche. [Mode d’emploi](guide-couloirs.md#6-compression-parallèle)

L’**Enregistreur de fichier** enregistre en WAV le son d’un couloir à l’endroit choisi, sans le modifier. Dans **Couloirs**, [Rendu hors ligne](guide-couloirs.md#rendre-un-fichier-hors-ligne) applique les traitements de la source choisie puis du Master à un fichier. Choisissez l’interpolation et la précision du WAV stéréo. Aucune lecture préalable ni bloc à placer. [Enregistrer le son d’un couloir](guide-couloirs.md#7-enregistrer-le-son-dun-couloir)

Un répartiteur ouvre un sous-couloir par bande. Chaque bande possède ses traitements SC ou VST3 ; les branches rejoignent obligatoirement une somme avant la suite du couloir parent. Déplacer les cadres sur la carte conserve les envois et l’ordre des traitements. Les traitements de sortie sont des nœuds indépendants : les insertions ne sont plus limitées à l’après-écrêteur.

[Suivre le signal dans un couloir](guide-couloirs.md) · [Comprendre l’ordre de traitement](modele-traitement-audio.md)

## Traitements des sources

Dans **Couloirs**, les étapes **Passe-haut** et **Passe-bas** d’une source proposent les modèles simples SuperCollider `HPF` et `LPF`. Leur réglage est la fréquence de coupure. Dans **Égaliseur**, un double-clic sur la courbe pose un point (huit au plus, une bande par point). Chaque point prend l’une des formes cloche, coupe-bande, passe-bande, passe-haut, passe-bas (12 ou 24 dB/oct), plateau grave ou plateau aigu. La forme **Passe-bande (BPF)** conserve la région autour de la fréquence centrale et atténue les deux extrémités du spectre. Sa largeur se règle en octaves. Les points traitent le signal en série.

Dans **Ajouter un insert**, sélectionnez un effet dans la bibliothèque VST3 et choisissez les canaux de la source à traiter. Les autres canaux restent inchangés. [Détails sur l’extension VSTPlugin](vst3/qualification-hote.md).

## Effets SC-DSP

1. Ouvrez **Dictionnaire DSP** et cherchez `SC-DSP` pour parcourir les 26 fiches, même sans signal.
2. Dans **Couloirs → Bibliothèque**, cherchez `SC-DSP` et insérez par exemple **SC-DSP - Sleet DC** sur un couloir.
3. Sélectionnez la carte. Réglez `coef` dans l’inspecteur. La fiche DSP présente la formule, les arguments, leurs bornes, leur effet et la provenance. Chaque insertion conserve sa formule et ses réglages dans la session.

Pour l’API, utilisez le `variantId` et le `stage` de la bibliothèque de couloir. L’enveloppe de variante `source.lp` fournit les entrées, la sortie et le contournement. L’expression remplace entièrement le filtre natif. Les fiches sont indexées par `variant.def` sous `source.lp.scDsp` dans `GET /api/parameters`. L’import de scripts libres reste exclu. Pour actualiser le catalogue depuis les sources, exécutez `python3 sync.py --mixer ../SCMixer` dans SC-DSP puis régénérez les fixtures Qt.

**Niveau d’écoute** — Commencez à faible volume. Les filtres GFX conservent leurs gains initiaux de +3 ou +6 dB, avec une borne basse de −120 dB au lieu de −∞. Le RQ initial des filtres résonants est de 0,1. Surveillez les crêtes et gardez la fréquence de coupure sous la moitié de la fréquence d’échantillonnage.

## Variables de SynthDef

Pour régler une formule sans la réécrire à chaque essai, ouvrez **Fiche DSP → Variantes** sur un modèle modifiable. Par exemple, pour doser la sortie d’un filtre à la main, procédez ainsi.

1. Cliquez sur **Créer une variante pour modifier**, puis sur **Ajouter une variable**.
2. Nommez-la `niveau`. Pour cet exemple, choisissez 0 comme minimum et 1 comme maximum et valeur par défaut.
3. Entourez la formule existante de parenthèses et ajoutez ` * niveau` à la fin. À 1, le résultat de la formule est inchangé. À 0, la formule produit du silence.
4. Cliquez sur **Vérifier**, puis **Enregistrer**. Choisissez la cible et appliquez la variante.
5. Réglez **niveau** dans les réglages de l’étape. Chaque instance conserve sa valeur dans la session et les presets. Modifier cette valeur laisse la définition de la bibliothèque intacte.

## Lire la console et les mesures

La console réunit les sources, les niveaux Master/Cue et leurs contrôles :

[![Console SCMixer avec une source Renoise et le Master actifs](images/scmixer-console.png)](images/scmixer-console.png)

*Boucle réelle Renoise, reçue sur les entrées 1/2. Le Cue reste silencieux. Le manifeste de l’installation photographiée déclare 0.2.13 ; la galerie historique prend la 0.2.14 comme référence. [Provenance et limites des captures](captures.md).*

Sur la carte du couloir de sortie **Master**, faites un clic droit sur **Égaliseur**, puis choisissez **Réglages…**. Les traits épais montrent la réponse mesurée de toute la chaîne pour le centre et les côtés. Les traits fins isolent la contribution théorique de chaque bande de l’égaliseur.

[![Réponse en fréquence du Master et réglage de la bande médium à 1 kHz](images/scmixer-egaliseur-master.png)](images/scmixer-egaliseur-master.png)

<details>
<summary>Voir aussi les traitements d’une source</summary>

![Couloir Renoise en trois bandes dans une version antérieure](images/scmixer-renoise.png)

</details>

Dans **Mesures → Vue Master**, vérifiez les traitements actifs, le spectre du mix et les niveaux des sorties Master et Cue. Le trait plein de l’analyseur suit le spectre instantané. Le pointillé indique les crêtes maintenues.

[![Vue Master avec la chaîne de traitements, l’analyseur, les courbes de transfert et les niveaux de sortie](images/scmixer-vue-master.png)](images/scmixer-vue-master.png)

*Capture d’une boucle réelle Renoise. Le compresseur et le limiteur Master sont contournés, même si leurs courbes de transfert restent visibles. L’enregistrement est arrêté. Les valeurs sont celles de la session photographiée.*

Pour examiner une source, ouvrez **Mesures → Mesures par cible**. [Comparer l’onde avant et après les effets et lire le spectre du Master](visualisation-onde.md).

Le journal montre l’inventaire audio détecté par SuperCollider pendant le démarrage :

![Journal SCMixer](images/scmixer-log.png)

## Mixxx en mixage externe

1. Dans Mixxx, choisir le mixage externe et affecter les platines 1 à 4 aux paires 1–2, 3–4, 5–6 et 7–8. Acheminer séparément ces huit canaux vers les entrées correspondantes de SCMixer. Éviter un second trajet direct au Master.
2. Choisir les sorties Master et Cue dans SCMixer. Dans **Session**, cliquer sur **Créer le modèle de départ Mixxx**. Le modèle garde ces sorties. Cette création laisse le mix en cours intact.
3. Baisser le niveau d’écoute avant de confirmer **Appliquer**. Les quatre faders démarrent à 0 dB et la somme peut saturer. Tester une platine à la fois, puis les quatre ensemble.
4. Ajuster les cartes dans **Couloirs**. Pour conserver le résultat, donner un nom et choisir **Enregistrer comme modèle**. Le modèle conserve les sondes de la carte, le mode spectre ou spectrogramme, les canaux et les indicateurs affichés. Les mesures repartent à zéro au rappel. Les anciens modèles sans ces informations laissent les sondes locales en place. L’application remplace la session et rétablit aussi les destinations physiques, y compris les déconnexions. Si la paire manque, vérifier le routage TimoxVasio. **Sauvegarder la session** conserve le fonctionnement des presets classiques, qui laissent les destinations physiques actuelles en place au rappel.

Chaque platine reçoit DJ EQ 4 neutre puis DJ VCF contourné. Le Cue est à zéro et suit le volume de la voie une fois ouvert. Le crossfader est sans affectation. DJ Crossfader et DJ Monitor sont des gains par branche disponibles en bibliothèque. Le modèle ne lie pas leurs commandes et ne fournit ni préécoute indépendante du fader ni deux filtres partagés. Il ne configure pas Mixxx ou son contrôleur. Les traitements sont des approximations numériques [documentées et testées séparément](https://github.com/timox/SC-DSP/blob/f391f7b543b6db098a3f8578ec3b7834394a93e7/DJ.md). Aucune équivalence sonore avec une Xone:92 matérielle n’a été mesurée.

[Guide des quatre platines, du rappel et de l’API](mixxx-timoxvasio-scmixer.md#mixage-externe-sur-quatre-platines) · [Étude comparative DJM-600](essai-djm600.md)
