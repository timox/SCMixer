# Fiches DSP · captures Qt de décembre 2026

Le [scénario du dictionnaire](tst_dictionnaire.qml) ouvre le composant de production à 1280 × 800. Le [scénario de la fiche détachée](tst_fiche.qml) couvre les réglages, le code, le traitement d’origine et le graphe à 900 × 640 pixels logiques.

| Vue | Ce que montre la capture |
|---|---|
| [Dictionnaire DSP](dictionnaire-dsp.png) | Le filtre du signal de commande est sélectionné. Sa fiche, le code SuperCollider et les notes locales sont visibles ensemble. |
| [Réglages et fonctions](fiche-parametres.png) | Le dictionnaire du lissage de l’onde publie les appels, les arguments et les choix de coefficients. |
| [Code](fiche-code.png) | Les huit lignes de la formule sont numérotées, sélectionnables et copiables. |
| [Aide · 8 bis](fiche-aide.png) | L’aide locale de HPF présente les méthodes, arguments, avertissements et exemples avec le contexte de la sortie. |
| [Traitement d’origine](fiche-traitement-origine.png) | BHiPass4 est protégé. Sa formule se lit dans le catalogue et peut servir de départ à une copie. |
| [Variante · 8 ter](fiche-variantes.png) | Une copie d’exemple permet d’évaluer la sélection, la formule éditable, la note, le choix d’une cible de la session et la comparaison avec l’origine. |
| [Graphe compilé · 8 quater](fiche-graphe-compile.png) | Le [scénario Qt](tst_graphe_compile.qml) utilise le graphe compilé de mx_output_base. Il sélectionne le passe-haut latéral et conserve ses voisins et ses ports. |

Les descripteurs viennent de la fixture API de l’application. [Exemples.js](Exemples.js) contient les données lues sur ce poste le 4 décembre 2026. L’aide est produite par le parseur du moteur à partir de HPF.schelp et SOS.schelp de SuperCollider 3.14.1. Le graphe de la fiche détachée provient de la route de la SynthDef mx_in_2. La capture intégrée 8 quater utilise la définition compilée mx_output_base. Les quatre variantes natives proviennent de la liste de l’étage hp. Le test ajoute en mémoire une copie de démonstration multipliant la formule par 0,8. Les captures n’envoient aucune commande audio.
