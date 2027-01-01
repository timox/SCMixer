# Bibliothèque et modèle objet – navigation hiérarchique

Base de travail : PR #389, f658d7cb8e12c72e905f632b977f97184c3ef286.
Constat confirmé : CircuitObjects.rows projetait quelques champs en une liste
indentée ; les effets et les primitives étaient des listes plates.
La maquette de l'atelier conserve trois surfaces : arbre de l'objet métier,
graphe du signal, inspecteur. La bibliothèque est ouverte explicitement depuis
l'insertion, sans surcharger le graphe. Les règles de thème partagé et les
contrôles ActionButton / DisclosureButton sont conservés (thème généré,
design system du 8 décembre). Pas de nouvelle palette, de réorganisation des
autres onglets, ni de changement des traitements ou de leur routage.

## Trois projections, un seul modèle
- **Circuit** : toutes les propriétés réellement présentes dans le document
  Circuit, développables jusqu'aux ports, valeurs, capacités, connexions,
  liaisons, présentations et paramètres de fabrication. Les définitions et
  instances sont distinctes ; les connexions restent des références.
- **Bibliothèque** : catégories déjà publiées par le dictionnaire, composés
  Faust compris, et étapes directement annoncées par `vst3Effect` (dont EQ
  et sidechain). Pas de catalogue parallèle. Le choix d'une définition Faust
  appelle explicitement l'opération existante readComponentDefinition ; la
  fiche des autres implémentations provient du dictionnaire. Elles ne sont
  pas fabriquées artificiellement en ComponentDefinition.
- **Composition** : primitives groupées par leur propriété API kind, avec
  leurs entrées, sorties et implémentation dépliables. Une primitive n'est
  insérable que dans cette composition, pas comme effet autonome du circuit.

ObjectTree est un TreeView Qt commun, alimenté par un modèle d'indexes
parent/enfant. Le modèle d'affichage n'écrit jamais dans le document. Les
valeurs changées sans modification de structure conservent les branches
ouvertes ; une modification structurelle reconstruit l'arbre et ouvre sa racine.
Les données d'un circuit restent appliquées exclusivement par l'événement du
moteur. Aucun traitement implicite, aucun nouveau contrat de compilation.

## Correction de la revue #389
La lecture des paramètres du traitement natif doit utiliser les identifiants
des contrôles déclarés, les mêmes que dans ComponentDefinition. L'édition
utilise la règle existante controlName et la mutation editCustomStep :
les champs de sortie sont préfixés dans le contrat de contrôles, pas dans
les réglages du couloir. Le test API existant insère l'EQ paramétrique,
modifie la fréquence d'un point et vérifie le refus d'une fréquence négative.
Aucune duplication de validation de la plage.
