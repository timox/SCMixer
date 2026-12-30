# Piloter le réglage d’un autre traitement

À l’accueil, choisissez **Nouveau circuit → VST3** ou **Rouvrir une session de circuit**. Pour reprendre une ancienne chaîne stéréo, sélectionnez-la comme base de travail.

1. Insérez deux traitements. Par exemple, utilisez deux instances de LowEnd Boost Extended pour distinguer la fréquence de l’une du gain de l’autre.
2. Sélectionnez le traitement à piloter. Dans son inspecteur, ouvrez **Lier les réglages** et choisissez **Boost** comme cible.
3. Choisissez le couloir et le traitement source dans la liste, puis **Frequency**. Le numéro affiché distingue deux instances du même effet.
4. Saisissez une variation de `-10` dB et cliquez sur **Créer la liaison**. Réglez la valeur de base de Boost à 8 dB.
5. Dans le VST3 généré, déplacez ou automatisez Frequency. À 20 Hz, le gain reste à 8 dB. À 260 Hz, il passe à 3 dB. À 500 Hz, le minimum de Boost s’applique, soit 0 dB. L’hôte garde la base à 8 dB.

Pour modifier ou retirer une liaison, sélectionnez le réglage marqué **lié** sur la cible. Retirez la liaison avant de supprimer la source. Une liaison conservée dans un circuit exige une nouvelle fabrication pour mettre à jour un plugin déjà distribué.

## Ce que commande la liaison

Une source peut piloter plusieurs cibles. Chaque réglage numérique cible accepte une liaison. La source est la valeur exposée à l’hôte, avant les autres modulations. Deux réglages liés dans les deux sens lisent donc chacun la base de l’autre, sans boucle de rétroaction. Les mesures de niveau, les paramètres logiques et les commandes de transport sont exclus.

La position est linéaire entre les bornes déclarées de la source, y compris si le bouton graphique utilise une échelle logarithmique. Cette position multiplie la variation signée, exprimée en unités du réglage cible. Le résultat s’ajoute à la valeur de base de la cible, puis reste dans ses bornes déclarées. Cette opération concerne le paramètre, sans écrêtage du signal audio. Le DSP applique ensuite ses propres modulations et son lissage.

## Vérification technique

Le modèle conserve les identifiants des étapes et des contrôles. L’API valide les liaisons dans `CircuitContent` et les publie sur le traitement cible. Les descripteurs viennent de `describe` dans `portable-graph.js`. Le générateur résout les identifiants vers les emplacements du graphe après inventaire de toutes les opérations. L’exécuteur lit la valeur de base dans `GraphValues.h` à chaque mise à jour des contrôles. La liaison ne crée ni paramètre VST supplémentaire ni second moteur.

- [Faust 2.95.5, Interpolator](https://github.com/grame-cncm/faust/blob/2.95.5/architecture/faust/gui/ValueConverter.h) fournit la transformation linéaire utilisée dans les tables générées. Les interfaces [MIDI](https://faustdoc.grame.fr/manual/midi/) et [OSC](https://faustdoc.grame.fr/manual/osc/) transportent des commandes externes. Le lien interne n’ouvre aucun port.
- [Steinberg IParamValueQueue](https://github.com/steinbergmedia/vst3_pluginterfaces/blob/4f547e8e102b47de4a8b8aaf343c73b700786372/vst/ivstparameterchanges.h) fournit les points d’automation à SCMixer-Builder. Le processeur existant les applique avant chaque segment de calcul. La fabrication doit utiliser la révision de SCMixer comprenant ces liaisons.
- Les tests couvrent la commande Qt, le refus de références invalides, la sauvegarde et le calcul C++ des valeurs sur un vrai plan exporté. Ils ne qualifient ni un binaire VST3 Windows, ni sa charge audio temps réel. Le Validator et un essai d’automation dans un hôte restent à exécuter sur le binaire fabriqué.

## Piloter plusieurs réglages avec une variable globale

Dans le circuit VST3, cherchez **Variable globale** dans la bibliothèque et insérez-la dans un couloir actif. Son paramètre **macro** varie de 0 à 100 %. Ce bloc laisse le son inchangé. Ajoutez une instance par commande indépendante.

Dans **Lier les réglages** de chaque traitement cible, sélectionnez le couloir de la variable, son instance et **macro**. Par exemple, utilisez une variation de +6 dB sur un seuil et de −6 dB sur un autre. À 50 %, les deux seuils se déplacent de +3 et −3 dB, dans leurs limites respectives. Les deux cibles peuvent appartenir à des couloirs différents.

Associez le paramètre à une commande dans l’atelier graphique. Après la fabrication, automatisez ce paramètre dans votre hôte. Les fichiers d’écoute ne sont pas nécessaires à cette automation.
