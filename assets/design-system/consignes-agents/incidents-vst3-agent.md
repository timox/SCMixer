# Consigne agent · Effets VST3, onglet Incidents et panneau des inserts

Référence visuelle : **maquette 5 bis** (`maquettes/maquette-5bis-incidents-vst3.png` / `.html`, composant `MaquetteVst3Incidents` du design system). Complète `panneau-vst3-agent.md` (maquette 5), qui reste valable pour l'onglet *Effets*.
**Préalable** : `verification-diagnostic-dsp-agent.md` (P1, P7, P10, contrôle V8).
Cadre : `systeme-de-design-scmixer.md` (tokens, composants, règles d'écriture).

## Le besoin

Avec 263 fichiers analysés, l'onglet *Incidents* affiche 61 blocs presque identiques : chemin complet, commande `host.exe probe …` et chemin du fichier temporaire, le tout en rouge, avec un bouton « Exclure… » par bloc. On ne voit ni combien de causes différentes il y a, ni ce qu'il faut faire. Le panneau *Inserts par source* affiche « Démarrer le moteur » alors que le moteur tourne et attend TimoxVasio, tronque la chaîne (« … Compresseur multiban… »), et le bouton « Insérer avant Mix » est désactivé sans dire pourquoi.

## Ce que tu ne fais pas

- Tu ne modifies pas la sonde VST3, `host.exe`, ni la façon dont un plugin est chargé : la cause des échecs n'est pas l'objet de cette consigne.
- **Le QML ne lit jamais le texte d'un message** pour en déduire une cause, un code ou un nom. Tout ce qui sert au regroupement est publié par le moteur.
- Aucun nom d'éditeur, de dossier ou d'effet dans le QML. Une action que l'API ne propose pas n'apparaît pas.

## 1 · Ce que le moteur publie pour un incident

Chaque incident du catalogue porte, en plus de ce qui existe :

| Champ | Contenu | Exemple |
|---|---|---|
| `id` | identifiant stable de l'incident | `inc-3f2a` |
| `file` | chemin complet du fichier | `C:\Program Files\Common Files\VST3\Arturia\Augmented STRINGS.vst3` |
| `name` | nom affiché, tiré du fichier sans extension | `Augmented STRINGS` |
| `folder` | dossier relatif à la racine analysée, vide à la racine | `Arturia` |
| `stage` | `analysis` ou `load` | `analysis` |
| `cause.key` | clé stable de la cause | `dll-init-failed`, `probe-no-output`, `timeout` |
| `cause.label` | libellé français de la cause | « La bibliothèque de l'effet n'a pas pu s'initialiser » |
| `cause.code` | code système s'il existe | `Windows 1114` |
| `cause.detail` | ce que la sonde a dit, en une phrase, sans interprétation | « Une routine d'initialisation d'une bibliothèque de liens dynamiques (DLL) a échoué. » |
| `raw` | message brut complet (commande, sortie) | tel qu'aujourd'hui |
| `at` | date ISO | |

Le moteur calcule `cause.key` à partir de la sortie de la sonde (c'est le seul endroit qui la lit). Cause inconnue : `cause.key = "other"`, `cause.label = "Autre échec"`, rien n'est perdu puisque `raw` reste disponible.
Actions de l'API. Le contrat publié (`main`, `feat/vst3-modulaire`) ne contient **aucune** route de catalogue VST3 : seulement `GET /api/plugins` (disponibilité de l'hôte). Le catalogue, la liste noire et les incidents vivent dans du code non poussé. Avant l'interface :

1. relève les routes que ce code expose réellement et ajoute-les à `openapi.yaml` ;
2. vérifie si une réanalyse existe (le bouton « Analyser les dossiers » en lance une complète ; reste à savoir si elle peut viser des fichiers précis) ;
3. sinon, ajoute ou propose : exclure une liste de fichiers en une requête, et réanalyser une liste de fichiers (proposition : `POST /api/plugins/catalog/rescan` avec `{ files: [...] }`, réponse = incidents mis à jour).

Les boutons « Réessayer » et « Réanalyser les *n* » n'apparaissent que si la route existe dans le contrat.

## 2 · Onglet Incidents (panneau Catalogue)

1. Sélecteur segmenté inchangé ; le compteur *Incidents* en `stateWarn` quand il n'est pas nul. Le compteur *Effets* ne compte que les effets utilisables.
2. **Résumé** sur fond `cautionBg`, voyant `stateWarn` : « *n* fichiers n'ont pas pu être analysés. Ils ne sont pas proposés à l'insertion ; le mixage n'est pas touché. » À droite, « Réanalyser les *n* » si l'API le permet.
3. Recherche (fichier ou dossier) et `Toggle` « Regrouper par cause » (activé par défaut ; désactivé, liste par dossier).
4. **Groupe par cause**, replié ou ouvert, trié par nombre décroissant :
   - ligne d'en-tête sur `bg` : voyant `stateWarn`, `cause.label` en `textTitle` 13 demi-gras, compteur en pastille `panel2`, `cause.code` en `fontMono` 11 `textSecondary` ;
   - en dessous, `cause.detail` précédé de « Message de la sonde : » en `textSecondary` 12. **Aucune hypothèse sur la cause** (type de plugin, licence, dépendance…) : on n'affiche que ce que la sonde a réellement rapporté ;
   - à droite, « Exclure les *n*… » (une seule requête) ;
   - **sous-groupe par dossier** (`Arturia · 58`), repliable ;
   - lignes de 34 px : badge VST (GraphBadge `vst`, 14 px), `name`, `folder` en `textSecondary`, étape (« Analyse », « Chargement »). Actions visibles seulement sur la ligne survolée ou sélectionnée : « Détail » et menu « ⋯ » (Exclure…, Copier le détail, Ouvrir le dossier si l'API le permet) ;
   - au-delà de 6 lignes par sous-groupe : « Afficher les *n* autres ».
5. **Détail** de la ligne sélectionnée, déplié sous elle dans une zone de sélection (`selectionZone3`, filet gauche `accent`) : Étape, Cause, Fichier (`fontMono`), Message brut (`fontMono` 11 `textSecondary`, coupure autorisée partout), Date ; boutons « Copier le détail », « Réessayer » (si l'API), « Exclure… ».
6. **Couleurs** : plus aucun texte en rouge. Le message brut est en `textSecondary`. L'avertissement est porté par les voyants et le compteur (`stateWarn`). `stateDangerText` reste réservé à un échec d'une action que l'utilisateur vient de lancer.
7. Exclure : confirmation qui donne la conséquence (« 58 fichiers passeront dans la liste noire et ne seront plus analysés. Vous pourrez les réintégrer depuis l'onglet Liste noire. »).
8. Clavier : flèches, Entrée = Détail, Suppr = Exclure (avec confirmation), `Ctrl+C` = copier le détail.

## 3 · Panneau Inserts par source

| Constat | Correction |
|---|---|
| « Démarrer le moteur pour insérer un effet » alors que le moteur attend TimoxVasio | message tiré de l'état publié du moteur : « Le moteur attend TimoxVasio. L'insertion sera possible dès qu'il sera prêt. » (fond `cautionBg`, voyant `stateWarn`) ; « Démarrer le moteur… » seulement quand il est arrêté |
| Chaîne tronquée (« … Compresseur multiban… », « … ») | étages voisins en entier (« Compresseur multibande → Inserts VST3 · 0 → Mix »), flèches de largeur fixe ; si la place manque, le libellé passe sur deux lignes, jamais d'ellipse en tête |
| Deux boutons « Fiche DSP… » | deux liens texte `accent` sous la chaîne |
| « Insérer avant Mix » désactivé et illisible | bouton indisponible en bordure pointillée `controlBorder`, texte `textSecondary`, raison écrite à côté (« Indisponible : moteur en attente de TimoxVasio » ; « Choisissez d'abord un effet ») |
| Zone d'ajout vide peu explicite | état vide : « Aucun effet choisi. Choisissez-en un dans l'onglet Effets, glissez-le ici ou parcourez un fichier… » |

Hors de ce panneau mais visible sur la capture : le message « Operation timed out » affiché en rouge parmi les boutons de la barre du haut. Il va dans le journal (et dans la carte Moteur du Diagnostic, voir `diagnostic-dictionnaire-dsp-agent.md`), traduit quand le moteur fournit un libellé ; la barre du haut ne garde que l'état.

## 4 · Tests

- Moteur : `cause.key` pour une sortie 1114, une sonde muette, un dépassement de délai, une sortie inconnue (`other`) ; `name` et `folder` corrects à la racine et dans un sous-dossier ; exclusion d'une liste en une requête.
- QML (Qt Quick Test) : regroupement par cause puis par dossier sans lire `raw` ; compteurs ; « Exclure les *n*… » envoie une seule requête avec *n* fichiers ; détail déplié ; aucun texte en `stateDangerText` dans la liste ; bouton « Réessayer » absent si l'API ne le propose pas.
- Panneau inserts : message selon les états `stopped`, `waitingTimox`, `running` ; chaîne sans ellipse en tête à 420 px ; raison affichée à côté du bouton indisponible.
- Capture comparée à la maquette 5 bis.

## Décisions

- **Confirmé le 4 décembre** : pas d'indication interprétative sur la cause d'un incident ; seul le message réel de la sonde est montré.

À confirmer :

- Clés de cause initiales : `dll-init-failed`, `probe-no-output`, `timeout`, `other`.
- Réanalyse ciblée : à établir au point 2 ci-dessus (inconnu au 4 décembre).
