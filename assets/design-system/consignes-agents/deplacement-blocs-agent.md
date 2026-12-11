# Graphe audio : déplacer un bloc, c'est modifier le traitement SuperCollider

Consigne pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12), sur la vue **Traitements › Graphe audio**. Elle remplace tout ce qui a été écrit avant sur un déplacement « purement visuel » ou « position locale jamais envoyée au moteur » : **déplacer un bloc change l'ordre d'exécution ou le rattachement d'un nœud dans scsynth, donc le son.**

Prérequis : le lot 7 (topologie générique, identités stables, révision) et la consigne `rendu-graphe-audio-agent.md` (couches, rails emboîtés) sont faits.

## Ce qui relève de cette consigne, et ce qui n'en relève pas

| Côté interface (cette consigne) | Côté moteur et SuperCollider (hors de cette consigne) |
|---|---|
| le geste, ses indicateurs, l'aperçu, la confirmation, l'état « demandé », l'annulation, le clavier | **quels** déplacements sont permis, **comment** sclang les applique (`moveBefore`, `moveAfter`, `moveToHead`, `moveToTail`, changement de groupe), transitions sans clic, enregistrement de l'ordre dans la session |
| l'affichage de ce que le moteur répond : cibles permises, conséquences, refus | les règles qui produisent ces réponses (bus lu avant d'être écrit, cycles, contraintes des inserts) |
| des tests contre des fixtures et un faux serveur | l'implémentation des routes |

Le côté moteur est à **spécifier par l'utilisateur** : n'invente aucune règle de légalité, aucune conséquence audio, aucun ordre « correct ». Tant que les routes n'existent pas, développe et teste contre une fixture et un faux serveur, et laisse le geste désactivé dans l'application (drapeau).

## Principes

1. **Pas de position manuelle.** La carte est toujours la projection de la topologie confirmée. Un bloc n'a pas de position « déplacée » qui survit à côté de la topologie : après un déplacement confirmé, le moteur renvoie une nouvelle topologie et la carte se recalcule. Les positions locales, « Réorganiser » et le décalage automatique anti-chevauchement de l'archive disparaissent.
2. **Une mutation explicite, jamais un effet de bord.** Glisser propose ; seul « Appliquer » (ou Entrée) envoie. Sélectionner, survoler, faire défiler, changer de niveau de détail n'envoient toujours rien.
3. **État confirmé.** Après l'envoi, le bloc reste à sa place avec l'état « Déplacement demandé » jusqu'à la réponse ; il ne saute pas à la nouvelle place avant confirmation.
4. **Le moteur décide.** Les cibles permises et les conséquences viennent du moteur. Le QML ne contient aucune règle SuperCollider, aucun nom de nœud, de groupe ou de SynthDef, aucune liste de mouvements autorisés.
5. **Rien de figé.** Types de mouvement, codes de conséquence et libellés sont des données ; un type ou un code inconnu s'affiche avec son libellé brut, sans erreur.

## Contrat attendu (à faire valider par l'utilisateur)

Trois opérations, sur la révision affichée :

| Opération | Entrée | Réponse |
|---|---|---|
| **Cibles** d'un bloc | `revision`, identité stable du nœud ou du groupe | liste de cibles : `{ kind: "before" \| "after" \| "into" \| …, anchor: <identité>, label }` ; vide = bloc non déplaçable, avec une raison |
| **Aperçu** d'un mouvement | `revision`, bloc, cible | topologie résultante (ou différence d'ordre), liste de conséquences `{ code, severity: "info" \| "warning" \| "blocking", text }`, mouvement inverse |
| **Application** | `revision`, bloc, cible | nouvelle topologie et nouvelle `revision`, mouvement inverse ; refus avec raison ; **conflit** si la révision a changé |

Un exemple de conséquence que le moteur pourrait rendre (texte fourni par lui, pas par Qt) : « Le nœud lira le bus 274–281 avant qu'il soit écrit : un bloc de retard. » Le QML affiche `text` et colore selon `severity`, sans interpréter `code`.

## Interaction

### À la souris

1. **Saisie.** Poignée de déplacement (six points, `textSecondary`) qui apparaît au survol de l'en-tête d'une carte de groupe (niveau *Groupes*) ou d'une puce (niveau *Nœuds*). Au niveau *Détail*, même poignée. Curseur « main fermée » pendant le glisser.
2. **Cibles.** Dès le début du glisser, l'interface demande les cibles. Seules les cibles permises reçoivent un indicateur : une **barre d'insertion** de 3 px `accent` entre deux puces d'un rail ou entre deux cartes, ou un **cadre** `accent` en pointillé pour « dans ce groupe ». Ailleurs, rien. Le bloc d'origine reste en place, en contour pointillé `textSecondary` ; un fantôme du bloc (même rendu, opaque, ombré par un contour `accent`) suit le pointeur.
3. **Aperçu.** Au survol d'une cible plus de 250 ms, l'interface demande l'aperçu et affiche, dans un panneau flottant ancré à la cible (`surfaceRaised`, contour `controlBorder`, `radiusLg`) :
   - la phrase du mouvement (« Placer **Égaliseur** après **Passe-bas** dans **mixxx** ») ;
   - les conséquences, une par ligne, `info` en `textSecondary`, `warning` en `stateWarn` avec voyant, `blocking` en `stateDangerText` ;
   - sur la carte, l'ordre résultant dessiné en `signalPre` pointillé par-dessus l'ordre actuel.
4. **Lâcher.** Sur une cible sans conséquence `blocking`, une **barre de confirmation** apparaît en bas de la carte : la phrase du mouvement, le nombre d'avertissements, **Appliquer** (bouton principal) et **Annuler**. Entrée applique, Échap annule. Lâcher ailleurs, ou sur une cible `blocking`, annule sans rien envoyer.
5. **Envoi.** « Appliquer » envoie l'opération d'application avec la révision. Le bloc d'origine porte « Déplacement demandé… » (voyant `stateWarn`), les autres gestes de déplacement sont suspendus.
6. **Résultat.**
   - Succès : la carte se recalcule depuis la nouvelle topologie ; un message éphémère « Égaliseur déplacé · **Annuler** » reste 10 s. « Annuler » applique le mouvement inverse fourni par le moteur, avec le même cycle (état demandé, puis confirmation).
   - Refus : message en `stateDangerText` avec la raison du moteur ; rien ne bouge.
   - Conflit de révision : « La topologie a changé pendant le déplacement » ; la carte se recharge ; rien n'est appliqué.
   - Moteur arrêté ou déconnecté pendant le geste : le geste s'annule, la poignée est désactivée avec une infobulle.

### Au clavier

Bloc sélectionné : `Ctrl+Maj+Flèche` (ou menu contextuel « Déplacer… ») parcourt les cibles permises, dans l'ordre que renvoie le moteur ; chaque cible montre son indicateur et l'aperçu ; Entrée ouvre la barre de confirmation, Échap annule. Le lecteur d'écran annonce la phrase du mouvement et le nombre d'avertissements.

### En colonne étroite (355 px)

Dans la liste ordonnée par bus, chaque ligne porte un menu « Déplacer… » qui liste les cibles permises en clair ; l'aperçu et la confirmation s'affichent sous la ligne.

## Rendu

- Barre d'insertion, cadre de cible et fantôme vivent dans une couche au-dessus des cartes (z 6), sans transparence sur le contenu.
- Aucun texte sous 11 px dans le panneau d'aperçu et la barre de confirmation.
- Dimensions, délais (250 ms, 10 s) et couleurs viennent des tokens (`graphDropBar`, `graphPreviewDelay`, `toastDuration`…).

## Ce que le reste du dépôt doit oublier

- `restructuration-graphe-audio-agent.md` étape 6 et tests associés, `verification-restructuration-agent.md` contrôles 7.11, 7.12 et « Point nouveau », `refonte-graphique-agent.md` étape G point 7, `systeme-de-design-scmixer.md` principe 6 et § 7 : la position locale, « Réorganiser » et le décalage anti-chevauchement sont **supprimés** au profit de cette consigne. Le principe « naviguer ne modifie rien » reste vrai ; déplacer un bloc n'est pas naviguer.

## Tests

Contre une fixture et un faux serveur qui implémente les trois opérations :

- Aucune requête d'application sans clic sur « Appliquer » ou Entrée ; aucune requête du tout pour sélection, survol, défilement, niveau de détail.
- Cibles : seules celles renvoyées reçoivent un indicateur ; liste vide → poignée désactivée avec la raison.
- Aperçu : conséquences affichées avec leur couleur selon `severity` ; code et `kind` inconnus affichés sans erreur.
- Application : le bloc ne change pas de place avant la réponse ; après succès, la carte est recalculée depuis la topologie renvoyée.
- Refus, conflit de révision, déconnexion pendant le geste : rien n'est appliqué, message attendu.
- Annuler dans les 10 s : le mouvement inverse est envoyé tel que fourni par le moteur.
- Clavier : parcours des cibles, confirmation, annulation, annonces accessibles.
- Généricité : aucune règle SuperCollider, aucun nom de nœud, de groupe ou de SynthDef dans le QML et le JavaScript du graphe.

## Décisions à prendre par l'utilisateur avant d'activer le geste

- La liste des mouvements permis et leurs règles (ordre dans un groupe, changement de groupe, déplacement d'un groupe entier, inserts).
- Les conséquences que le moteur calcule et leur gravité.
- Le comportement audio pendant la bascule (coupure, fondu, aucun traitement).
- L'enregistrement du nouvel ordre dans la session et le comportement au rechargement.
- Une confirmation est-elle exigée même sans avertissement, ou seulement à partir d'un `warning` ?
