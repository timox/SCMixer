# Galerie : une boucle réelle de Renoise dans SCMixer

[Parcours illustré de Renoise au Master et publication d’une variante DSP](renoise-carte-et-dsp.md)

Ces PNG proviennent du poste Windows le 15 décembre 2026. La boucle Renoise alimente réellement les vumètres, le spectre et l’onde. Aucun niveau audio n’a été fabriqué. Cliquez sur chaque illustration pour ouvrir le PNG à sa résolution d’origine.

L’outil de capture a fourni des acquisitions JPEG en 1920 × 1032 pixels. Les copies publiées sont encodées en PNG sans nouvelle compression avec perte, sans redimensionnement ni retouche des données affichées. Elles ne constituent donc pas des acquisitions PNG natives. Les originaux JPEG sont conservés localement.

La référence historique de cette galerie est **SCMixer 0.2.14**. Le manifeste de l’installation photographiée déclare **0.2.13** pour l’interface et le moteur. TimoxVasio est en 1.3.12, son pilote en 1.2.8, et Renoise en 3.5.5. Les valeurs de gain, fréquence et tampon sont des exemples de session.

## Console et couloirs

[![Console avec la source renoise active et les sorties Master et Cue](images/scmixer-console.png)](images/scmixer-console.png)

*Renoise est reçu sur les entrées 1/2. Le Master est alimenté ; le Cue est silencieux.*

[![Couloir réel avec sélecteur A/B, écrêteur, trois bandes et somme](images/scmixer-couloirs-multibande.png)](images/scmixer-couloirs-multibande.png)

*Les branches grave, médium et aigu rejoignent Somme avant les traitements suivants. kHs Clipper est un VST3 tiers installé séparément. Le générateur de test est arrêté.*

[Suivre les envois sur la carte des couloirs](guide-couloirs.md#cadrer-plusieurs-couloirs). Une destination déclarée ne garantit pas un signal audible. Vérifiez aussi les niveaux.

[![Compresseur d’entrée de la source Renoise et courbe de transfert](images/scmixer-compresseur-source.png)](images/scmixer-compresseur-source.png)

*La courbe permet de relier le seuil et les pentes au niveau de sortie. Le vumètre à droite suit le signal réel.*

### Explorer le répartiteur et mesurer le médium

[![Bibliothèque des traitements ouverte sur le couloir Renoise](images/scmixer-couloirs-bibliotheque.png)](images/scmixer-couloirs-bibliotheque.png)

*La bibliothèque propose des traitements SuperCollider et les VST3 installés séparément. Ouvrir cette liste n’insère pas de traitement.*

[![Inspecteur du répartiteur à trois bandes dans le couloir Renoise](images/scmixer-couloirs-inspecteur.png)](images/scmixer-couloirs-inspecteur.png)

*L’inspecteur décrit l’objet sélectionné. Les trois branches rejoignent la somme ; aucun traitement supplémentaire n’a été ajouté pendant les captures.*

[![Dialogue des coupures du répartiteur Renoise à 120 Hz et 2.50 kHz](images/scmixer-couloirs-coupures-renoise.png)](images/scmixer-couloirs-coupures-renoise.png)

*Ces fréquences délimitent les bandes de cette session. Le dialogue a été consulté sans changer les valeurs.*

[![Menu contextuel de la liaison médium proposant Spectre et mesures ici](images/scmixer-couloirs-menu-liaison.png)](images/scmixer-couloirs-menu-liaison.png)

*La mesure se place sur une liaison précise : son emplacement détermine le signal observé.*

[![Sonde du médium alimentée par la boucle réelle de Renoise](images/scmixer-couloirs-sonde-medium.png)](images/scmixer-couloirs-sonde-medium.png)

*La sonde observe la branche médium entre les coupures du répartiteur. Elle ne représente pas le spectre du Master et ne constitue pas un traitement du son.*

[![Détail des niveaux et indicateurs de la sonde médium](images/scmixer-sonde-mesures-detail.png)](images/scmixer-sonde-mesures-detail.png)

*Le détail complète le spectre par les indicateurs disponibles au point de mesure. Ce sont des valeurs instantanées de la boucle, pas des objectifs de niveau ou une mesure de latence.*

## Les deux vues de mesures

[![Mesures par cible avec spectre Master M/S et onde avant/après de Renoise](images/scmixer-mesures-cible-ms.png)](images/scmixer-mesures-cible-ms.png)

*L’onde suit Renoise, tandis que le spectre reste celui du Master. Le repère orange montre le passe-haut latéral à 423 Hz ; les traits blancs sont les crêtes maintenues.*

[![Vue Master avec analyseur actif, chaîne de sortie et courbes de transfert](images/scmixer-vue-master.png)](images/scmixer-vue-master.png)

*Le compresseur et le limiteur Master sont contournés dans cette session, même si leurs courbes restent affichées. L’enregistrement est arrêté.*

## Comprendre les traitements

[![Égaliseur Master avec réponse mesurée du centre et des côtés et contributions des bandes](images/scmixer-egaliseur-master.png)](images/scmixer-egaliseur-master.png)

*La bande médium est à 1 kHz et +1 dB. Les traits épais décrivent la chaîne mesurée ; les traits fins les contributions théoriques des bandes. Aucun gain n’a été changé pour cette capture.*

[![Compresseur multibande de la source Renoise et courbes des trois bandes](images/scmixer-compresseur-multibande.png)](images/scmixer-compresseur-multibande.png)

*Ce traitement sépare à 250 Hz et 4 kHz. Il est distinct du répartiteur libre à 120 Hz et 2.50 kHz visible dans la carte du couloir. Les contributions affichées ici sont théoriques ; les vumètres sont alimentés par le signal réel.*

<details>
<summary>Voir les filtres et les courbes de dynamique du Master</summary>

[![Passe-haut infra du Master et sa contribution théorique](images/scmixer-passe-haut-infra.png)](images/scmixer-passe-haut-infra.png)

*Le filtre est actif, réglé à 21.9 Hz dans cette session. La courbe représente sa contribution théorique.*

[![Passe-haut latéral du Master réglé à 423 Hz](images/scmixer-passe-haut-lateral.png)](images/scmixer-passe-haut-lateral.png)

*Ce filtre agit sur le signal latéral S. Sa coupure n’est pas un passe-haut appliqué de la même façon aux canaux gauche et droit.*

[![Écrêteur Master actif avec seuils bas et haut et courbe de transfert](images/scmixer-ecreteur-master.png)](images/scmixer-ecreteur-master.png)

*Les axes de cette vue sont en amplitude, pas en dB. Les seuils asymétriques visibles sont ceux de la session ; ils ne sont pas une consigne de réglage.*

[![Limiteur Master contourné avec plafond et anticipation visibles](images/scmixer-limiteur-master-contourne.png)](images/scmixer-limiteur-master-contourne.png)

*Le limiteur reste contourné. La présence d’un plafond configuré à −1 dB ne prouve donc pas que le signal est limité à ce niveau. L’activation n’a pas été modifiée pour la capture.*

</details>

Le [guide de l’onde](visualisation-onde.md) ajoute les captures du spectre **G/D** et de la comparaison **figée** avant/après, toutes deux acquises sur cette boucle réelle.

[![Dictionnaire DSP, arguments du passe-haut et extrait de SynthDef](images/scmixer-dictionnaire-dsp.png)](images/scmixer-dictionnaire-dsp.png)

*La fiche relie les réglages à leurs fonctions et arguments SuperCollider. Elle distingue le signal fourni par le graphe des valeurs réglables.*

[![Onglet Variantes affichant une formule d’origine protégée](images/scmixer-dsp-variantes.png)](images/scmixer-dsp-variantes.png)

*Le modèle d’origine reste protégé. La capture montre l’éditeur sans création, application ou sauvegarde de variante pendant cette campagne.*

## Hébergement VST3

[![Bibliothèque des effets VST3 et insert actif sur Renoise](images/scmixer-vst3-bibliotheque.png)](images/scmixer-vst3-bibliotheque.png)

*Le catalogue dépend des plug-ins installés sur le poste. Leur présence dans cette capture ne signifie pas qu’ils sont fournis avec SCMixer.*

[![Paramètres de l’insert tiers kHs Clipper dans SCMixer](images/scmixer-vst3-parametres.png)](images/scmixer-vst3-parametres.png)

*L’hôte présente les paramètres publiés par le plug-in. Aucun paramètre n’a été modifié pour la capture.*

[![Éditeur natif kHs Clipper avec son affichage de signal actif](images/scmixer-vst3-editeur-tiers.png)](images/scmixer-vst3-editeur-tiers.png)

*Exemple d’interface native d’un effet tiers. Les effets Timox du projet SC-VST sont des produits distincts de ce plug-in.*

## Diagnostic

[![Moteur SuperCollider en marche, configuration audio et journal de démarrage](images/scmixer-diagnostic.png)](images/scmixer-diagnostic.png)

*Le moteur est en marche à 48 kHz, blocs SC de 64 échantillons, tampon matériel de 512 trames. Le journal conserve aussi des erreurs antérieures ; cette vue ne constitue pas un bilan sans erreur ni une mesure de latence de bout en bout.*

## Limites de cette campagne

Le [parcours Renoise](renoise-timoxvasio-scmixer.md#repérer-la-lecture-et-le-pilote) ajoute quatre captures réelles : Pattern Editor, mixeur, préférences ASIO et liste des sorties. Il montre la source de la boucle utilisée dans cette galerie.

Le montage vérifié est une source stéréo Renoise vers SCMixer, puis vers Mon L/R du pilote SSL. Ni le mixage simultané avec Mixxx, ni le casque indépendant, ni le remplacement de l’ASIO matériel par un pont WASAPI principal ne sont validés ici. La réception distante PWAR n’a pas été vérifiée. Le manifeste installé empêche de présenter ces captures comme celles d’une installation 0.2.14 vérifiée.

Les images de presets locaux et de routage contenant une adresse réseau privée ont été exclues de cette galerie. Les guides conservent les illustrations déjà présentes sur la branche lorsque leur contenu reste utile ; les légendes distinguent les démonstrations simulées des captures de cette session réelle.

[Démarrage](guide-demarrage.md) · [Renoise](renoise-timoxvasio-scmixer.md) · [Mixxx](mixxx-timoxvasio-scmixer.md)
