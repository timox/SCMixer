# Plug-ins VST3 dans l’interface Qt

## Utiliser l’onglet Effets VST3

Le catalogue et les inserts par source disposent de leurs propres panneaux dans **Effets VST3**. Le graphe permet de retrouver une instance précise dans cet onglet. Pour régler deux exemplaires du même effet indépendamment, sélectionner la source puis l’instance.

Le catalogue recherche les modules `.vst3` dans les dossiers Windows commun et utilisateur, dans le dossier VST3 de l’application et dans les chemins locaux ajoutés. Une actualisation explicite lance la recherche. Le dernier inventaire est conservé. Un module placé sur liste noire est exclu des analyses suivantes et de toute nouvelle insertion.

Le moteur lit la déclaration des classes du module et utilise une sonde isolée quand le manifeste manque. Seuls les effets identifiés sont proposés. Les instruments sont exclus. Un module à plusieurs classes audio est signalé, car l’ouverture actuelle par chemin ne garantit pas la sélection de la classe voulue. [Emplacements VST3 sous Windows](https://steinbergmedia.github.io/vst3_dev_portal/pages/Technical+Documentation/Locations+Format/Plugin+Locations.html)

Les contrôles génériques reprennent les paramètres de l’instance, leur valeur normalisée de 0 à 1 et, si disponibles, la valeur formatée et l’unité du fabricant. **Actualiser** relit les réglages après une modification dans l’éditeur natif. Les actions d’ouverture et de fermeture de la fenêtre du fabricant sont disponibles lorsque l’effet fournit un éditeur.

## Vérifier le trajet du signal

Dans **Traitements**, sélectionnez le couloir et repérez l’insert. Placez une mesure avant puis après l’effet pour comparer le signal. Dans une bande, choisissez les points avant la somme pour isoler l’effet du traitement sur cette bande.

[Guide des couloirs](../guide-couloirs.md) · [Vérifications de l’hôte](qualification-hote.md)
