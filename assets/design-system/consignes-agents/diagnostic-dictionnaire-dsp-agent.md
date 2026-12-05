# Consigne agent · Diagnostic, Dictionnaire DSP et fiche DSP

Références visuelles (design system, section Propositions ; fichiers autonomes dans `maquettes/`) :

| Maquette | Vue |
|---|---|
| 7 · `MaquetteDiagnostic` | Diagnostic · Moteur et journal |
| 7 bis · `MaquetteDiagnosticApi` | Diagnostic · API |
| 8 · `MaquetteDictionnaireDsp` | Dictionnaire DSP (menu principal), fiche intégrée, onglet Réglages et fonctions, colonne Code de l'étage et Notes |
| 8 bis · `MaquetteFicheDspAide` | fiche DSP, onglet Aide |
| 8 ter · `MaquetteFicheDspVariantes` | fiche DSP, onglet Variantes : modifier l'implémentation dans une variante (traitement personnalisé) |
| 8 quater · `MaquetteFicheDspGraphe` | fiche DSP, onglet Graphe (dernier) : le graphe SuperCollider du traitement |

**Préalable obligatoire** : `verification-diagnostic-dsp-agent.md` (corrections P1 à P12 et verdict GO / NO-GO par étape).
Cadre : `systeme-de-design-scmixer.md`. Fichiers concernés aujourd'hui : `tabs/ApiTab.qml` (API + dictionnaire), `tabs/LogTab.qml`, `tabs/EngineTab.qml`, la fenêtre « Fiche DSP », `MixerWindow.qml` (panneaux et onglets).

## Le besoin

- L'API s'affiche en gros blocs centrés (méthode, route et résumé tassés, résumés coupés), et le détail d'une opération est un JSON brut.
- Le journal coupe les mots au caractère (« Sou ndWire »), mélange toutes les sources sans repère, et n'a ni filtre ni recherche.
- Le panneau Moteur est replié sur un champ vide.
- Le Dictionnaire DSP, qui n'a rien à faire dans le Diagnostic, réutilise la liste de l'API et n'affiche que du JSON.
- La fiche DSP (Paramètres, Code, Notes, Aide, Graphe) est la vraie forme lisible d'un traitement, mais elle s'ouvre dans une fenêtre à part. De plus, ses onglets s'inversent (l'onglet actif est le plus sombre), le code se coupe au milieu des identifiants, l'aide affiche un titre géant pour chaque argument et coupe les exemples, et le graphe montre une liste vide sans explication.
- La fiche doit réunir le détail d'un traitement : ses réglages, son implémentation (le code), la possibilité de **modifier l'implémentation dans une variante (traitement personnalisé)**, ses notes, l'aide locale SuperCollider et, en dernier, **le graphe SC du traitement**.

## Ce que tu ne fais pas

- Tu ne touches pas au traitement du son, aux SynthDefs, ni à la logique des variantes côté moteur : tu utilises les routes qui existent.
- **Rien n'est codé dans le QML** : ni liste d'étages ou de sections, ni liste de tags, ni étages qui acceptent des variantes. Aujourd'hui `ApiTab.qml` code en dur les cinq sections du dictionnaire (`dictionaryRows`) ; cette correspondance doit venir du catalogue (`GET /api/parameters`) ou d'un modèle C++/JS hors de la vue.
- Pas de JSON brut en vue principale : il reste accessible, replié.

## 1 · Navigation

- Le menu principal devient : Mixage · Traitements · **Dictionnaire DSP** · Mesures · Session · Diagnostic · Effets VST3.
- Le Diagnostic n'a plus que deux sous-vues, en sélecteur segmenté : **Moteur et journal** (par défaut) · **API** *n*.
- Les boutons « Fiche DSP… » existants (inserts, chaîne, graphe audio) ouvrent l'étage correspondant dans l'onglet Dictionnaire DSP. « Détacher ↗ » ouvre la même fiche dans une fenêtre, pour qui veut la garder à côté du mixage.

## 2 · Diagnostic · Moteur et journal (maquette 7)

**Carte Moteur** (400 px, toujours ouverte dans cette vue), données de `GET /api/engine` et `/api/engine/runtime` :

1. état en clair sur fond `cautionBg` ou neutre selon l'état (« En attente de TimoxVasio », « En marche », « Arrêté »), sous-titre « SuperCollider prêt · scsynth PID 17948 » ;
2. « Dernière erreur » en `stateDangerText` suivi du message, avec un lien « voir dans le journal » qui fait défiler jusqu'à la ligne ;
3. Démarrer / Arrêter / Redémarrer (boutons `ActionButton`, indisponibles en bordure pointillée selon l'état). Ce sont les commandes qui sont aujourd'hui dans la barre du haut : à confirmer s'ils quittent cette barre (PANIC y reste) ;
4. bloc « Audio » en liste clé / valeur : pilote, fréquence, taille de bloc, latence entrée / sortie, entrées attendues. Le moteur publie ces valeurs (aujourd'hui elles ne sont lisibles que dans le journal) ;
5. bloc « Mesures du moteur » (existant) avec état vide « Disponibles quand le moteur tourne » ;
6. liens « Arbre des nœuds » et « Graphe audio ».

**Journal** (reste de la largeur), données de `GET /api/engine/log` (`seq`, `time`, `stream`, `message`) :

1. en-tête « sclang et scsynth · *n* lignes » ;
2. barre : filtres segmentés Tout · scsynth · sclang · Service · Erreurs *n* (compteur `stateDanger` s'il n'est pas nul), recherche, `Toggle` « Suivre la fin » (remplace « Fin du journal »), « Copier » (lignes filtrées) ;
3. une ligne = trois colonnes : heure `HH:MM:SS.mmm` (96 px, `textSecondary`), pastille de source (64 px), message en `fontMono` 12 ;
4. **coupure aux mots seulement** (`Text.Wrap`, plus de `WrapAnywhere`) ; les espaces de tête sont conservés (indentation de scsynth) ;
5. couleurs réservées : `service` en `accent`, `stderr` / `error` en `stateDangerText` sur fond rouge très léger ; le reste en `text` ;
6. survol d'une ligne : date complète en infobulle.

## 3 · Diagnostic · API (maquette 7 bis)

1. Colonne gauche (560 px) : titre « API SCMixer », « OpenAPI 3.1 · *n* opérations », « Actualiser », filtre.
2. Opérations **regroupées par tag** du document OpenAPI (Analyseur, Bancs, Moteur, Sources…), groupes repliables avec compteur.
3. Une ligne de 32 px par opération : pastille de méthode en `fontMono` (GET `accent`, POST `stateOk`, PUT et PATCH `stateWarn`, DELETE `stateDanger` ; bordure seule, pas d'aplat), route en `fontMono`, résumé en `textSecondary` coupé par une ellipse (le résumé complet est dans la fiche).
4. Fiche de l'opération : méthode et route en titre, « Copier la route », résumé, tags, puis blocs **Paramètres**, **Corps de la requête**, **Réponses** (code, description, type de contenu, lien vers le schéma) et **Schéma** (champs, types, descriptions). « JSON brut de l'opération » replié en bas.

## 4 · Dictionnaire DSP (maquette 8)

1. Colonne gauche (300 px) : « Étages DSP · *n* étages », filtre (étage, réglage ou fonction SC), étages groupés par **section publiée par le catalogue** (Source, Multibande, Master et Cue, Bancs de mesure, Moteur). Ligne : libellé français à gauche, clé en `fontMono` `textSecondary` à droite.
2. Fiche intégrée au centre :
   - fil d'Ariane « section · SynthDef `nom` », titre = libellé + clé, « Détacher ↗ » ;
   - onglets soulignés : `accent` sous l'onglet actif, jamais d'inversion de fond. Onglets, dans cet ordre : **Réglages et fonctions** · **Code** · **Variantes** *n* (seulement si l'étage en accepte) · **Notes** *n* · **Aide** · **Graphe** (toujours le dernier) ;
   - *Réglages et fonctions* : signatures des fonctions SC en `fontMono` `accent`, puis un tableau par fonction. Colonnes : argument, rôle, origine (« Signal du graphe » en `textSecondary`, « Réglable » en `stateOk`), réglage lié avec sa clé et son défaut. Les fonctions secondaires (Lag.kr…) sont repliées sur une ligne de résumé. Pour un étage sans fonctions documentées : tableau des réglages du catalogue (libellé, clé, plage, défaut, affichage, échelle), bandes supplémentaires, conditions `appliesTo`.
3. Colonne droite (330 px) :
   - « Code de l'étage » (`CodeView`) : les lignes de l'étage dans la SynthDef, avec numéros de ligne, mises en valeur (`selectionZone3` et filet `accent`) ; le reste en `textSecondary` ; pas de retour à la ligne, défilement horizontal ; lien « Voir la SynthDef » ; bouton « Créer une variante… » (ouvre l'onglet Variantes avec une nouvelle variante créée depuis l'implémentation appliquée), présent seulement si l'étage accepte des variantes. Le moteur publie la plage de lignes de chaque étage ;
   - « Notes » : champ d'édition, avec un état « enregistré » / « non enregistré » et l'endroit où la note est gardée (« Notes locales à ce poste, par étage »).

## 5 · Fiche DSP, onglets

| Onglet | Aujourd'hui | Correction |
|---|---|---|
| Code | SynthDef entière, coupée au milieu des identifiants, sans numéros | `CodeView` : numéros de ligne, pas de coupure (défilement horizontal), lignes de l'étage mises en valeur, saut vers la première ligne de l'étage à l'ouverture ; « Créer une variante… » si l'étage accepte des versions |
| Notes | zone de texte sans contexte | même champ que la colonne de droite, avec l'état d'enregistrement ; compteur *n* sur l'onglet quand une note existe |
| Aide (maquette 8 bis) | HTML schelp brut : titre géant à chaque argument, avertissement noyé, exemples coupés | sélecteur de fonction compact (HPF · Lag) ; source « Aide locale SuperCollider · HPF.schelp · en anglais » et lien « Ouvrir dans l'aide SC ↗ » ; titre + description courte ; arguments en liste alignée (argument `fontMono` demi-gras, texte, **réglage SCMixer lié** à droite) ; `WARNING` en encadré `cautionBg` ; exemples en bloc de code défilant avec « Copier », jamais exécutés depuis SCMixer. La conversion du schelp en blocs (titre, arguments, avertissements, exemples) se fait côté moteur, le QML n'analyse pas le HTML |
| Graphe | « UGens compilés (0) » et liste déroulante vide | voir § 6 bis (maquette 8 quater) |

## 6 · Modifier l'implémentation dans une variante : onglet Variantes (maquette 8 ter)

Dans l'interface on parle de **variantes** (traitements personnalisés), comme le contrat (`processing-variants`) ; le modèle natif s'affiche comme le **traitement d'origine**, protégé ; chaque copie est une variante. Le mot « version » n'est pas employé.

Cet onglet s'appuie uniquement sur `/api/processing-variants` (GET liste, POST copie, PATCH nom / note / formule, DELETE, POST `/validate`, POST `/apply`). L'onglet n'existe que pour les étages que le moteur déclare compatibles (aujourd'hui hp, lp, compressor et limiter, en source ou en sortie). Cette liste vient du moteur, pas du QML.

1. Colonne des variantes (200 px) : traitement d'origine avec cadenas (« traitement d'origine · protégé »), puis les variantes, chacune avec sa cible (« appliquée à vlc », « non appliquée ») ; boutons « Nouvelle variante de celle-ci » (POST avec `variantId`) et « Nouvelle variante depuis *source* » (POST avec `scope`, `stage`, `target`).
2. Éditeur de la variante choisie : Nom (1 à 60 caractères), Note (jusqu'à 4 000), Formule en `fontMono` avec numéros de ligne (jusqu'à 4 096 caractères).
3. « Vérifier » appelle `/validate` sans enregistrer. Si la formule est valide : voyant `stateOk`, « Formule vérifiée par le moteur », suivi du modèle d'origine et des arguments. Sinon : message du moteur en `stateDangerText` sous la formule. « Enregistrer » (PATCH) vérifie aussi avant d'écrire.
4. Quand une cible applique encore l'état précédent de la variante, l'éditeur l'indique sur fond `cautionBg` (« vlc applique encore l'état précédent de cette variante ») avec « Réappliquer à vlc ».
5. « Cible : *source* ▾ » suivi de « Appliquer » (POST `/apply`, cibles `src-n`, `master`, `cue` compatibles). « Supprimer… » en `stateDangerText`, avec une confirmation qui rappelle que les presets et les cibles gardent leur instantané.
6. Traitement d'origine sélectionné : formule en lecture seule, pas de Nom, de Note ni d'Enregistrer, un seul bouton « Créer une variante pour modifier ».
7. Colonne de droite de cet onglet : « Comparer à l'origine » (formule d'origine en lecture seule, `CodeView`), puis « Ce qu'il faut savoir », quatre phrases tirées du contrat : créer une variante ne change aucune source ; « Appliquer » installe la SynthDef et en garde un instantané dans la session ; une modification ne touche pas les cibles déjà appliquées ; la suppression laisse intacts les presets et les cibles.

## 6 bis · Le graphe SC du traitement : onglet Graphe (maquette 8 quater)

Dernier onglet de la fiche. Données : la route du graphe compilé (préalable P11), jamais une reconstruction à partir du code.

**Convention de dessin.** On reprend celle des outils de référence de l'écosystème SuperCollider, hsc3-dot (Rohan Drape) et scalacollider-dot (H. H. Rutz), qui exportent le graphe d'UGens d'une SynthDef vers Graphviz. Quelqu'un qui connaît SC doit reconnaître le dessin.

| Élément | Représentation |
|---|---|
| UGen | **case à compartiments** : en haut, un port par entrée, libellé du nom d'argument (`in`, `freq`, `mul`, `add`) ; au milieu, l'index d'exécution suivi du nom (`16_HPF`, comme `dumpUGens`) et le taux à droite ; en bas, un point par sortie (deux pour `In.ar(…, 2)`). Les opérateurs (`BinaryOpUGen`, `UnaryOpUGen`) s'affichent par leur symbole (`×`, `−`, `+`) |
| Contrôle | **trapèze** « nom : défaut » (`hz : 100`), au-dessus des UGens qu'il alimente. Le nom du réglage SCMixer lié est en infobulle et dans l'information de sélection |
| Constante | **pas de nœud** : sa valeur est écrite dans le port qui la reçoit, en `codeNumber` (`0.5`, `0.1`) |
| Liaison | flèche d'un point de sortie vers un port d'entrée. Le taux de la source se lit à la fois à la couleur et au trait : `ar` en trait plein `controlBorder`, `kr` en tirets `nodeSynth`, `ir` en pointillés `textSecondary`, `dr` en tirets longs `stateWarn` |
| Sens | de haut en bas, dans l'ordre d'exécution (`synthIndex`) ; les contrôles en tête |

1. Barre : sélecteur « Étage · SynthDef entière » ; légende (ar, kr, contrôle, étage), générée à partir de ce qui est affiché ; à droite « ordre de dumpUGens · *n* UGens sur *m* ».
2. Les UGens de l'étage sont sur `panel2`, avec un contour selon leur taux, dans une zone translucide `selectionZone2` titrée par le libellé de l'étage. Les UGens hors de l'étage sont estompés (`panel`, contour `line`, texte `textSecondary`). En vue « SynthDef entière », chaque étage a sa zone.
3. Mise en page calculée (couches dans l'ordre d'exécution, réduction des croisements), jamais de positions codées. Rendu : `Shape` avec `CurveRenderer`, traits de largeur constante, aucun `scale` sur le dessin ; zoom et déplacement comme dans le graphe audio (`rendu-graphe-audio-agent.md`). Texte en `fontMono`, jamais sous 9,5 px ; au zoom arrière, les libellés de port disparaissent avant les noms.
4. Sélection d'un UGen : contour `accent` 2 px et ligne d'information sous le graphe (« 17_MulAdd (ar) · entrées : 16_HPF, mul, add ; sortie vers 18_− »), avec « Voir la ligne *n* du code » (onglet Code, ligne mise en valeur) et « Aide *UGen* » (onglet Aide).
5. Moteur arrêté : pas de liste vide. État vide « Le graphe des UGens compilés s'affiche quand le moteur tourne », avec un lien « Démarrer le moteur » si l'action est possible.
6. Le niveau *Détail* du graphe audio ouvre cet onglet pour le nœud choisi (même source de données).

## 7 · Tests

- Le journal coupe aux mots, garde les espaces de tête, filtre par source, compte les erreurs. Le lien « Dernière erreur » fait défiler jusqu'à la bonne ligne. « Suivre la fin » se coupe quand on remonte dans le journal.
- API : groupes construits à partir des tags du document, sans liste en dur ; ligne d'opération à hauteur fixe ; JSON brut replié par défaut.
- Dictionnaire : sections et étages issus du catalogue, sans liste en dur ; « Fiche DSP… » depuis un insert ouvre le bon étage ; « Détacher » ouvre la même fiche ; ordre des onglets respecté, Graphe en dernier ; l'onglet Variantes et le bouton « Créer une variante… » sont absents pour un étage non compatible.
- Graphe : rendu à partir de la route du graphe compilé (données de test), zone de l'étage, sélection reliée au code et à l'aide, état vide moteur arrêté.
- Variantes, contre le serveur de test : copie depuis une variante et depuis une cible ; vérification valide et invalide ; enregistrement ; avertissement de version précédente ; application ; suppression d'une copie ; natif en lecture seule.
- Captures comparées aux maquettes 7, 7 bis, 8, 8 bis, 8 ter et 8 quater.

## Décisions à confirmer

- Démarrer / Arrêter / Redémarrer : uniquement dans le Diagnostic, ou aussi dans la barre du haut.
- Place de l'onglet Dictionnaire DSP (après Traitements, proposé).
- Publication par le moteur de la plage de lignes de chaque étage dans la SynthDef, de l'aide schelp découpée en blocs (P12) et du graphe compilé (P11).
- **Confirmé le 4 décembre** : notes des fiches **locales au poste** (par étage) ; la `note` d'une variante reste le champ Note de son éditeur.
- Terme affiché : « Variantes » (traitements personnalisés), « traitement d'origine » pour le modèle natif — confirmé le 4 décembre.
