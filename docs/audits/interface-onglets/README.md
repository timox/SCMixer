# Audit de la GUI de SCMixer · 2 décembre 2026

> **Référence de conception de décembre 2026.** Les constats et résultats de tests concernent la révision examinée. Pour utiliser la version publiée, consultez le [guide de démarrage](../../guide-demarrage.md).

## Après mise en œuvre

Les [deux propositions graphiques](../../maquettes/directions/index.html) utilisent les mêmes écrans Qt à 1280 × 800. Le comparateur permet de passer du rendu audité à Ardoise ou à Graphite et sable, sur Mixage et Traitements. Ardoise privilégie le titre du panneau. Graphite et sable conserve le repère de famille au-dessus du titre.

Les corrections communes sont intégrées dans l’application. Elles portent sur les commandes de prise et Panic, la navigation clavier, le contraste de saisie, le journal en colonne étroite, la disposition de Mesures, les brouillons de variantes dans la fiche et la sauvegarde des espaces entre fenêtres. Qt envoie les champs de réglage modifiés et se resynchronise sur l’état initial du WebSocket à chaque reconnexion.

Les sept cibles CTest passent après reconstruction. Côté moteur, 327 des 331 tests passent. Les quatre échecs de gestion du service Windows ont aussi été reproduits sur `ace7c37`. Les captures et mesures de l’audit ci-dessous documentent l’état de départ.

**Conserver les cinq onglets par activité, les panneaux détachables et les espaces personnels.** Les essais montrent où agir en premier. Un réglage peut en annuler un autre, l’arrêt d’une prise sort du panneau et certains champs rendent le texte saisi difficile à lire. Une refonte des onglets laisserait ces trois problèmes entiers.

Version examinée sous Windows avec Qt 6.12 et le style Basic, sur la copie de travail basée sur `ace7c37`, changements locaux d’onglets inclus. Trois revues croisent les parcours, le rendu des contrôles et les échanges entre Qt et Node. Les douze captures présentent des données de test. [Ergonomie](ergonomie.md) · [Graphisme](graphisme.md) · [Architecture et API](architecture.md) · [Captures](captures/)

## Ordre de correction proposé

| Ordre | Constat et conséquence | Solution proposée et preuve attendue |
|---|---|---|
| 1 | Un mouvement du fader suivi d’une coupure peut ramener le volume à sa valeur précédente. Les deux requêtes réussissent. | Transmettre le seul champ modifié et le fusionner côté moteur. Vérifier les deux valeurs finales avec des requêtes qui se chevauchent. |
| 1 | En Session, le bouton d’arrêt dépasse la colonne de 355 px. En Mixage, une prise en cours ne donne pas accès à son arrêt. Panic échappe à la touche Tab. | Garder les réglages d’enregistrement dans Session. Pendant une prise, afficher son état et son arrêt dans la barre commune. Rendre Panic accessible au clavier. Vérifier chaque commande au pointeur et au clavier avec une réponse API différée. |
| 2 | La flèche droite sélectionne le prochain onglet Qt tandis que le contenu reste sur l’ancien. Deux fenêtres peuvent aussi écraser les espaces enregistrés l’une par l’autre. | Unifier l’activation clavier/souris. Sauvegarder les espaces individuellement et valider chaque disposition à sa lecture. Tester deux fenêtres puis rouvrir dans une troisième. |
| 2 | Dans Presets et API, le texte saisi sur fond blanc a un contraste de 1,61:1. Le titre du Journal chevauche sa commande de suivi en colonne étroite. | Corriger les rôles texte/fond du champ partagé et adapter l’en-tête à sa largeur disponible. Tester le contraste réel et l’absence de chevauchement. Conserver Segoe UI et les titres actuels, mesurés à 6,93:1. |
| 3 | Un nom d’espace déjà utilisé bloque la création sans explication. Changer de variante remplace le brouillon de formule selon le code de l’éditeur. L’ordre des réponses à la reconnexion reste un risque identifié par lecture. | Expliquer le refus près du nom, préserver le brouillon ou demander son abandon. Forcer les réponses réseau dans le désordre avant de choisir la correction de reconnexion. |

## Couverture

| Espace | Panneaux ou éléments examinés | Cas de contrôle |
|---|---|---|
| Mixage | Console, sorties Master/Cue, routage | Bande source compacte, réglages successifs, limites de largeur et erreur de pilote |
| Traitements | Chaîne et éditeurs, égaliseur, multibande, fiche DSP et variantes | Sélection, lisibilité des états, hauteur des réglages avancés, formule et brouillon |
| Mesures | Onde avant/après, réponse en fréquence, spectre | Signal silencieux, vue masquée ou détachée, portée de l’activation |
| Session | Presets et enregistrement | Saisie, transport actif, arrêt en colonne étroite, panneau replié |
| Diagnostic | Moteur, Journal et API | Densité initiale, suivi du journal, erreur de chargement, champs de requête |
| Commun | Onglets, Panic, espaces personnalisés, en-têtes et fenêtres flottantes | Navigation au clavier, noms en double, sauvegarde concurrente, état confirmé et préférences locales |

La colonne de droite rassemble les parcours étudiés. Les rapports spécialisés précisent ceux reproduits avec Qt, ceux établis par lecture et les vérifications proposées. Pour les évolutions, corriger d’abord chaque défaut accompagné de son test. Extraire ensuite un composant commun lorsqu’au moins deux usages ont le même comportement à préserver, en commençant par les champs de saisie. Les règles proposées couvrent aussi l’arrivée d’un panneau ou d’un traitement. [Règles pour les agents](regles-pour-les-agents.md)

## Tests automatisés et reproduction

Les **sept cibles CTest existantes passent**. Deux sondes indépendantes rendent visibles six défauts sur cette même version. La sonde de parcours reproduit quatre échecs et vérifie aussi que changer d’onglet pendant une prise n’envoie aucune commande audio. La sonde de lisibilité échoue sur les deux champs testés. Intégrer chaque assertion dans la suite de livraison avec son correctif. Le plan précise les fixtures, gestes, résultats attendus et emplacements pour douze scénarios. [Plan de non-régression](plan-tests.md) · [Sonde de parcours](tst_parcours.qml) · [Sonde de contraste](tst_lisibilite.qml)

Depuis la racine du dépôt, sur le poste du build audité, ces commandes rejouent les suites indépendamment.

```powershell
$env:PATH = "C:\Qt\6.12.0\mingw_64\bin;C:\Qt\Tools\mingw1310_64\bin;$env:PATH"
$env:QT_QPA_PLATFORM = "offscreen"
$env:QT_QUICK_CONTROLS_STYLE = "Basic"
ctest --test-dir build_sc_catalogue --output-on-failure
.\build_sc_catalogue\tst_qml.exe -input docs/audits/interface-onglets/tst_parcours.qml -o -,txt
.\build_sc_catalogue\tst_qml.exe -input docs/audits/interface-onglets/tst_lisibilite.qml -o -,txt
```

Le [scénario de capture](tst_captures.qml) régénère neuf vues de référence avec le même lanceur et `$env:QT_QPA_FONTDIR = "C:\Windows\Fonts"`. Les trois captures complémentaires illustrent la prise active, Session repliée et le nom réservé.

La recette sur poste reste ouverte pour Narrateur, le passage entre écrans à échelles différentes et l’enregistrement avec le vrai pilote ASIO. Les fixtures permettent de rejouer les commandes et les erreurs sans toucher à une session audio.
