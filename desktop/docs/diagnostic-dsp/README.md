# Fiches DSP · captures Qt du 4 décembre 2026

Les captures utilisent le composant de production dans une fenêtre Ardoise de 900 × 640 pixels logiques sous Windows (échelle du poste 125 %, PNG de 1125 × 800). Le test [tst_fiche.qml](tst_fiche.qml) reproduit les six vues avec la cible Qt Quick Test du projet.

| Vue | Ce que montre la capture |
|---|---|
| [Réglages et fonctions](fiche-parametres.png) | Le dictionnaire du lissage de l’onde publie les appels, les arguments et les choix de coefficients. |
| [Code](fiche-code.png) | Les huit lignes de la formule sont numérotées, sélectionnables et copiables. |
| [Aide · 8 bis](fiche-aide.png) | L’aide locale de SOS fournit les méthodes, les arguments et les exemples. |
| [Traitement d’origine](fiche-traitement-origine.png) | BHiPass4 est protégé. Sa formule se lit dans le catalogue et peut servir de départ à une copie. |
| [Variante · 8 ter](fiche-variantes.png) | Une copie d’exemple permet d’évaluer la sélection, la formule éditable, la note, le choix d’une cible de la session et la comparaison avec l’origine. |
| [Graphe actuel · 8 quater](fiche-graphe-actuel.png) | Navigation dans 70 UGens de la SynthDef compilée mx_in_2. La nouvelle maquette reste **NO-GO** tant que P11 ne publie pas les noms des ports, les associations aux réglages SCMixer et les plages par étage. |

Les descripteurs viennent de la fixture API de l’application. [Exemples.js](Exemples.js) contient les données lues sur ce poste le 4 décembre 2026. L’aide est produite par le parseur du moteur à partir de SOS.schelp de SuperCollider 3.14.1. Le graphe provient de la route de la SynthDef mx_in_2 et les quatre variantes natives de la liste de l’étage hp. Le test ajoute en mémoire une copie de démonstration multipliant la formule par 0,8. Les captures n’envoient aucune commande audio.
