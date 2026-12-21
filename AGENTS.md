# Fiches DSP SCMixer

Pour chaque évolution de l’interface, suivre les [consignes consolidées du design system SCMixer](assets/design-system/consignes-agents/scmixer-instructions-consolidees.md). Consulter la maquette de la vue concernée, vérifier les préalables applicables et consigner leur verdict avant la refonte. Lors d’une nouvelle livraison, mettre à jour la référence du dépôt et réexaminer les vérifications concernées.

Pour une évolution de l’interface Qt, consulter les [règles proposées et les tests associés](docs/audits/interface-onglets/regles-pour-les-agents.md) ainsi que la [synthèse de l’audit des cinq familles](docs/audits/interface-onglets/README.md). Pour l’apparence, la direction graphique cible validée le 8 décembre 2026 fait foi : suivre [la consigne de mise en œuvre](assets/design-system/consignes-agents/direction-cible-agent.md), qui complète `refonte-graphique-agent.md`.

SCMixer suit une logique pilotée par les événements (décision du 12 décembre 2026) : l'interface applique les événements du moteur, ne relit pas l'état après une commande et ne l'interroge pas périodiquement. Suivre [la consigne](assets/design-system/consignes-agents/pilotage-evenements-agent.md).

Une étape a deux états indépendants, à ne jamais confondre (décision du 12 décembre 2026, `design-system/couloirs.md` § 9.2 bis) : **actif / contourné**, état audio porté par le moteur, et **affiché / masqué**, choix de présentation porté par la vue. Seule une étape contournée peut être masquée ; elle réapparaît si elle redevient active. Deux propriétés distinctes dans le code ; « Inactif », « Désactivé » et « Activer » ne s'emploient pas.

Chaque ajout ou modification de SynthDef doit tenir à jour le dictionnaire publié par `GET /api/parameters`. Documenter les fonctions appelées et leurs arguments, la provenance des valeurs, le mode de modification, l’effet sur le signal ou le graphe ainsi que les limites. Distinguer les contraintes de SuperCollider des choix de SCMixer. Soumettre à l’utilisateur les nouveaux choix qui fixent une valeur ou brident un réglage audio.

Pour chaque réglage affiché, la fiche doit être accessible depuis le panneau qui le présente. Déclarer son lien avec l’argument DSP dans le catalogue pour permettre le surlignage au survol dans les deux sens. Déclarer les appels et leurs arguments réels dans le contrat commun, avec la classe de documentation associée. La fiche commune utilise ces données pour les signatures, les définitions, les liens d’aide locale et le code coloré. L’interface récupère la fiche par l’API du moteur. Les notes personnelles sont des données locales à l’interface.

Extraire un composant Qt commun dès le deuxième usage du même comportement. Garder la première implémentation dans son contexte tant qu’elle reste unique.

## Entrées et sorties des traitements

Pour chaque DSP, VST3 ou sonde, vérifier au point d’insertion les canaux fournis par le routage, ceux que le traitement accepte en entrée et en sortie, et le devenir des canaux restants. Distinguer les entrées physiques, les canaux locaux et la largeur du bus. Le silence ne permet jamais de déduire le nombre de canaux. Montrer les canaux traités et signaler les incompatibilités. Tester au moins une paire isolée et un bus plus large lorsque ces cas sont pris en charge.

Tous les modèles de mixeur DJ suivent la même organisation. Chaque paire d’entrée a sa propre tranche stéréo avec gain, égaliseur, filtre, fader et départ Cue indépendants. Utiliser le routage existant pour sommer les contributions vers le Master et régler le niveau général. Conserver l’ordre des entrées choisi par le musicien.

## Transparence des erreurs

Pour toute création ou modification dans SCMixer, prévoir dès la conception comment rendre **chaque échec observable** dans l’interface, le journal accessible depuis Diagnostic ou la réponse de l’API, selon le contexte. Ne jamais ignorer une erreur ni présenter une absence de résultat comme une réussite.

- Quand une action de l’utilisateur échoue ou reste en attente anormalement longtemps, le signaler à l’endroit de l’action, même si le détail figure dans le journal. Distinguer une réponse tardive, l’absence de données, un résultat valide mais vide et une erreur confirmée. Indiquer ce que l’utilisateur peut vérifier ou faire ensuite.
- Pour les opérations asynchrones, tracer les étapes utiles au diagnostic, y compris les interruptions et la reprise. Préciser l’opération, le composant ou le point concerné, l’heure, la cause connue et le code d’erreur disponible. Si la cause reste inconnue, décrire le fait observé sans inventer d’explication.
- Utiliser les événements et les changements d’état. Éviter les répétitions à chaque mesure, les boucles de surveillance et toute écriture de journal dans le traitement audio temps réel. Un avertissement ne justifie ni arrêt automatique ni verrouillage supplémentaire.
- Tester le chemin d’échec et vérifier le message effectivement visible ou la trace produite. Pour une opération en attente de données, couvrir aussi l’absence de résultat et la reprise lorsqu’elle est possible.

## Style et vérifications avant commit

Le style n’est pas un choix d’agent : il est fixé par les outils et vérifié par la CI (`.github/workflows/ci.yml`). Avant chaque commit :

- Moteur (`engine/`) : `npm run format` puis `npm run lint`. Prettier (`.prettierrc.json`) fixe la mise en forme du JavaScript, ESLint (`eslint.config.js`) signale les erreurs probables. Ne pas désactiver une règle pour faire passer le lint, sauf exception commentée sur la ligne concernée.
- Interface C++ (`desktop/src`, `desktop/tests`) : `clang-format -i` avec le `.clang-format` de la racine (version 18). `ApiRoutes.h` est généré par `desktop/tools/gen-routes.mjs` et n’est pas reformaté.
- Ne pas mélanger un reformatage avec une modification de comportement dans le même commit. Un commit de reformatage pur s’ajoute à `.git-blame-ignore-revs`.
- La CI exécute le style, `npm test` avec SuperCollider 3.14.1 et `ctest` avec Qt 6.12 MinGW, sur les PR seulement. Une branche n’est fusionnée que si la CI est verte. Détail des workflows CI et Release : [docs/workflows.md](docs/workflows.md).
- Avant de pousser, lancer ce qui tourne sans Windows : `npm test` dans `engine/` (les échecs dus à l’absence de sclang sont attendus hors Windows) et `node --test desktop/tests/*.mjs` (gardes statiques de l’interface, dont QV4-CLONEBLOCK). La CI ne doit révéler que ce qui exige Windows, SuperCollider ou Qt.

## Ajouter une variante de traitement

- Conserver un identifiant API stable par modèle dans `engine/src/contract/synthdef-catalog.js`. Son champ `def` porte le nom de la SynthDef, avec `mx_<type>_{width}` pour une source ou `mx_output_<type>` pour une sortie. Le type commence par une lettre ASCII et peut contenir des lettres, des chiffres et des caractères `_`. `{width}` est remplacé par le nombre de canaux à la création du nœud. Utiliser exactement le nom du catalogue, avec `{width}` s’il y a lieu, dans les commentaires `// dsp:begin <def>` et `// dsp:end <def>` autour du code réel. Déclarer les fonctions de construction communes dans `snippet.shared` de la famille et les délimiter avec leur propre identifiant.
- Déclarer dans `gui` les champs applicables à la variante, et dans `args`, `mapping` et `actions` leur relation aux arguments et aux commandes DSP. Un contrôle SuperCollider porte le nom du champ du schéma, ou la forme `<groupe><Champ>` si sa SynthDef reçoit plusieurs groupes de paramètres. Renseigner `response` pour une variante représentée sur la courbe, avec la méthode de calcul et les approximations réellement utilisées.
- Inscrire la variante dans le sélecteur du graphe SuperCollider et ajouter ses appels et leurs signatures au catalogue commun. Lancer `npm test` dans `engine/`. L’introspection sclang vérifie le nom choisi par chaque sélecteur ainsi que les contrôles et les valeurs par défaut des SynthDefs compilées en mono, stéréo et trois canaux, sans démarrer de serveur audio. Régénérer les données des tests Qt avec `node engine/tools/export-fixtures.mjs` depuis la racine.

Pour les quatre étages qui acceptent des copies utilisateur, délimiter l’expression de traitement par `// formula:begin` et `// formula:end` dans la région de la SynthDef native. Le moteur valide cette expression et ses arguments avec le même compilateur que les éditions utilisateur. Le câblage, les arguments structurels et le contournement restent gérés par l’enveloppe SuperCollider de l’étage.
- Utiliser la routine commune `~mxInstallStage` pour changer la SynthDef d’un étage inséré. Vérifier la position et l’identité du nœud dans scsynth. Dans le graphe API, `requestedModel` désigne la configuration et `loadedModel` le modèle identifié dans scsynth, avec `null` si sa présence reste inconnue. Prévoir un test de refus qui vérifie le maintien ou le rétablissement du traitement précédent.
- Pour un modèle éditable, délimiter l’expression de signal native avec `// formula:begin` et `// formula:end` dans son extrait. Le validateur commun `engine/src/sc/variant-formula.js` réutilise le constructeur natif, qui conserve le routage et contrôle la largeur. L’éditeur publie l’expression issue de cet extrait. Étendre la grammaire commune avec les signatures effectivement admises et compiler les formules hors serveur dans `engine/tests/variant-formula.test.js`.
- Garder les identifiants des modèles enregistrés dans les sessions et les presets. Vérifier le chargement d’un preset, le redémarrage du moteur et le rétablissement des réglages en cas d’échec avant de valider une variante.
