# Du modèle sonore à l’exécutable Windows

## Préparer le modèle dans SCMixer

Construisez le circuit dans **Couloirs** et écoutez-le dans SCMixer. Une tranche
portable part d’une paire stéréo et suit les effets de la branche dans l’ordre
du graphe. Une source à quatre paires séparées produit quatre tranches, comme
quatre sources stéréo indépendantes. Le gabarit accepte une tranche ou plus,
avec deux sorties stéréo, Master et Cue. Le diagnostic de l’inspecteur se met
à jour sur les modifications confirmées du graphe.

Dans **Session**, choisissez **Enregistrer comme modèle** pour conserver le
circuit et les sorties. **Créer le modèle de départ Mixxx** fournit quatre
tranches neutres à appliquer puis à modifier.

## Vérifier et associer la maquette

1. Sur le modèle sauvegardé, ouvrez **Préparer la maquette…**. La maquette
   montre une colonne par trajet stéréo et les sorties. Si un traitement ne
   peut pas être compilé, vérifiez l’étape et la paire indiquées dans le
   diagnostic. Le circuit reste utilisable dans SCMixer.
2. Ouvrez **Modifier la maquette…**. Déplacez les en-têtes par glisser-déposer
   ou avec les flèches. Double-cliquez sur un en-tête pour renommer la tranche.
   Cliquez sur un libellé de fader dans l’aperçu pour accéder à son champ.
   Les changements d’ordre, de libellé et d’orientation sont visibles pendant
   l’édition. Cliquez sur **Appliquer** pour garder les changements.
3. Vérifiez **Constantes du modèle** et cliquez sur **Associer la maquette**.
   Cette validation humaine porte sur la révision sauvegardée. Une nouvelle
   révision demande une nouvelle association.
4. Cliquez sur **Exporter pour GitHub Actions…** pour enregistrer un seul JSON.
   Il contient le profil de traitement et la présentation. Envoyez ensuite
   ce fichier au workflow Windows pour produire un ZIP avec l’exécutable
   versionné et ses dépendances.

## Disposer les commandes dans le studio

Dans **Modifier la maquette…**, cochez **Studio graphique** pour disposer les
commandes sur le canevas. Glissez l’en-tête d’une commande vers une case. Deux
commandes échangent leur place lorsque la destination est occupée. Le menu
de l’en-tête contient aussi les déplacements au clavier et les formes
disponibles pour le réglage. Le gain peut devenir un potentiomètre ou un
fader. Le seuil ou l’attaque d’un compresseur peuvent aussi être présentés
sous forme numérique.

Les onglets **Mixeur** et **Compression** ont chacun leur disposition. Les
sondes et les commandes de réinitialisation du mixeur sont également
déplaçables. Les réglages du modèle restent associés aux mêmes paramètres.
La disposition est enregistrée avec la maquette après **Appliquer**, puis
confirmée avec **Associer la maquette**.

Pour lancer un build manuel, **GitHub Actions → Copier le JSON pour le
workflow** place la maquette associée dans le presse-papiers. **Ouvrir la
compilation Windows** ouvre la page du workflow. Le champ `model` reçoit le
JSON et **Run workflow** déclenche la compilation.

## Si l’enregistrement de la maquette échoue

Le message indique l’opération, le fichier de préférences et la cause retournée
par le système. Le détail est aussi disponible dans **Diagnostic → Journal**.
L’association ouvrant droit à l’export reste valable dans la fenêtre ouverte.
Si les préférences n’ont pas pu être enregistrées, il faut associer de nouveau
la version affichée lors de la prochaine ouverture.

## Capacités du moteur actuel

Le badge **Portable** indique un traitement pris en charge à son emplacement.
Le moteur couvre le gain avec coupe-DC, le DJ EQ 4, le DJ VCF avec modulation,
le compresseur multibande par tranche et le mixage stéréo vers Master et Cue. Il applique les effets dans leur ordre d’origine, y compris les
répétitions. La première occurrence réglable de chaque effet fournit les
commandes de jeu. Les paramètres des occurrences suivantes figurent dans les
constantes. Pour une source séparée, les réglages partagés d’entrée et de
mixage donnent leurs valeurs initiales aux tranches, où ils deviennent
réglables indépendamment.

Le réglage du multibande s’ouvre dans l’onglet **Compresseurs** de la même fenêtre.
Chaque occurrence expose les commandes de ses trois bandes. Les fréquences de
répartition et les réglages avancés restent ceux du modèle et figurent dans
ses constantes. Les trois bandes contournées restituent le signal direct.
À 48 kHz, le détecteur stéréo suit le niveau crête maximal. Le gain varie par
échantillon dans le portable. SuperCollider calcule une rampe de gain par bloc,
ce qui peut produire des écarts sur les transitoires.

Les VST, les DSP sans équivalent C++ et les routages de transit sont signalés
avec leur emplacement. Ils empêchent l’export. Le préparateur
vérifie aussi que la surface de commandes tient dans une seule fenêtre. Le
portable a une sonde stéréo par entrée et par sortie.

**Notice** décrit les traitements. **Info** affiche le nom du modèle, la
version de SCMixer utilisée pour l’export et le lien vers timox.github.io.
Le JSON inclut l’icône personnalisée lorsqu’elle est fournie (.ico, 40 Kio
maximum).

Voir la [commande de compilation et le format du profil Mixer](console-mixxx.md#compiler-une-console-windows-depuis-scmixer).
