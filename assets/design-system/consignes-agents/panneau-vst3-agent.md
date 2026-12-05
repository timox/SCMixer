# Espace Effets VST3 · instructions de refonte

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6.12) **sur l'espace « Effets VST3 » uniquement** : panneaux *Catalogue des effets* et *Inserts par source*. Les lots de restructuration sont faits (thème en rôles généré depuis `desktop/design/tokens.json`, style Qt Quick Controls « SCMixer », couche de ressources, actions globales).

Références visuelles fournies avec cette consigne : `maquette-5-effets-vst3.png` et `maquette-5-effets-vst3.html` (HTML autonome, tokens Ardoise intégrés). Point de départ : la capture du 4 décembre 2026 (00 h 12). La maquette montre des données d'exemple : reprends ses règles, pas ses noms d'effets ni ses nombres.

## Ce que tu ne fais pas

- **Aucune modification du traitement du son** ni de l'hôte VST3 : pas de changement de règles d'insertion, de position dans la chaîne, de confinement des processus ou d'analyse des dossiers.
- **Aucune donnée inventée.** Dossiers, effets, états, raisons d'incident, position d'insertion (« avant Mix ») viennent du moteur. Aucun nom d'éditeur, d'effet ou de dossier dans le QML. Une action que l'API ne propose pas n'apparaît pas.
- Pas de push. Branche `vue/effets-vst3`, commits en français à l'impératif.

## 1 · Ce qui rend le panneau illisible aujourd'hui

| Constat (capture du 4 décembre) | Correction |
|---|---|
| Aucune marge : textes et listes collés au bord gauche du panneau | marges de panneau `space-5`, colonnes alignées |
| Chaque effet occupe deux lignes de poids voisin ; le chemin complet en couleur d'accent attire plus l'œil que le nom | une ligne par effet : nom en `fontNormal` `textPrimary`, chemin abrégé en `fontMono` 11,5 `textSecondary` dans sa colonne, chemin complet en infobulle |
| Deux boutons « Choisir » et « Exclure » répétés sur chaque ligne (plus de 280 boutons pour 142 effets), mal alignés avec leur ligne | actions affichées seulement sur la ligne survolée ou sélectionnée : une action principale « Insérer dans *source* » et un menu « ⋯ » (Exclure…, ouvrir le dossier si le moteur le permet) |
| « Choisir » ne dit pas ce qu'il fait ; il faut ensuite aller à droite et cliquer « Insérer » | sélectionner une ligne la choisit ; l'action dit sa cible (« Insérer dans vlc ») ; le panneau de droite reprend le choix dans « Ajouter un insert » |
| Aucune séparation entre lignes, aucun regroupement : 142 entrées en vrac | filets `line` entre lignes de 40 px ; regroupement par dossier (premier niveau sous la racine analysée), repliable, avec le nombre d'effets |
| Onglets « Effets / Dossiers / Liste noire / Incidents » dessinés comme des boutons isolés | sélecteur segmenté avec le nombre d'éléments de chaque vue ; le compteur des incidents en `stateWarn` quand il n'est pas nul |
| Champ de recherche en bloc noir sans icône | champ du style « SCMixer » : icône loupe, contour `controlBorder`, pleine largeur, filtre immédiat sur nom, dossier et chemin |
| Listes déroulantes du style Basic (flèches doubles) | `ComboBox` du style « SCMixer », chevron unique, sous-titre (largeur de la source, identifiant) |
| Panneau de droite : « Inserts VST3 ☐ », « Retour vers Mix ☐ », « Avant Mix · effet de cette session moteur » : libellés techniques, icônes de fiche sans légende, aucune vue des inserts existants ni de leur état | sections nommées : position dans la chaîne, liste des inserts avec état, ajout, avertissement « temporaire » ; l'accès à la fiche DSP devient un lien nommé |
| Grand vide sous les contrôles de droite | la liste des inserts et la zone d'ajout occupent la hauteur ; l'avertissement se place en pied |

## 2 · Panneau « Catalogue des effets »

**En-tête** : titre `fontPanelTitle`, puis « *n* effets · analysé le *date* à *heure* » en `fontSmall` `textSecondary` (valeurs publiées), bouton secondaire « Analyser les dossiers » à droite (pendant l'analyse : « Analyse en cours… », désactivé, avec progression si le moteur la publie).

**Barre d'outils**, deux lignes :
1. sélecteur segmenté `Effets n · Dossiers n · Liste noire n · Incidents n` ; à droite, `Toggle` « Regrouper par dossier » ;
2. champ de recherche pleine largeur.

**Liste « Effets »** — tableau à quatre colonnes, en-têtes en `fontCaption` capitales espacées :

| Colonne | Contenu |
|---|---|
| Effet | pastille `GraphBadge` *vst* 16 px, nom (élidé, infobulle) |
| Emplacement | chemin relatif à la racine analysée, abrégé au début (« …\Plugin Alliance\bx_boom.vst3 »), `fontMono` 11,5 `textSecondary` ; chemin complet en infobulle |
| État | voyant 8 px et libellé publié (« Prêt », « Incident à l'analyse »…) ; état inconnu : libellé brut, voyant neutre |
| Actions | visibles au survol et sur la ligne sélectionnée : « Insérer dans *source* » (bouton principal, `accent` plein, texte `onAccent`) et « ⋯ » |

- **En-têtes de groupe** (si regroupement actif) : fond `surfaceBase`, `▾` / `▸`, nom du dossier en `fontSmall` semi-gras `textTitle`, « · *n* » en `textSecondary` ; les effets à la racine sous « Racine du dossier VST3 ». Le regroupement se déduit des chemins publiés, jamais d'une liste d'éditeurs.
- **Sélection** : ligne teintée `selectionZone3` avec un liseré de 3 px `accent` à gauche ; elle alimente « Ajouter un insert » à droite.
- **« Insérer dans *source* »** désactivé, avec la raison en infobulle, si : moteur arrêté, hôte VST3 indisponible, source non stéréo, insertion en cours, état de l'effet différent de « prêt ».
- **Exclure** (menu « ⋯ ») : confirmation qui dit la conséquence (« bx_boom passera dans la liste noire et ne sera plus proposé ») ; l'effet quitte la liste et apparaît dans *Liste noire*.
- **Pied** : rappel de la sélection et des raccourcis.
- Liste virtualisée (`ListView`) : 142 effets ou 2 000, même fluidité.

**Autres vues** (même tableau, colonnes adaptées, uniquement les données et actions que publie le moteur) :
- *Dossiers* : racines analysées, nombre d'effets trouvés, date d'analyse ;
- *Liste noire* : effets exclus, date, action « Réintégrer » si l'API la propose ;
- *Incidents* : effet, étape (analyse, chargement), raison en `stateDangerText`, date ; action « Exclure » ; « Réessayer » seulement si l'API la propose.

**États vides** : aucun dossier analysé → « Aucun effet analysé » + « Analyser les dossiers » ; recherche sans résultat → « Aucun effet ne correspond à « *texte* » ».

## 3 · Panneau « Inserts par source »

1. **Source** : `ComboBox` « vlc · stéréo · src-1 ». Une source non stéréo reste listée mais désactivée, avec « L'insertion VST3 requiert une source stéréo ».
2. **Position dans la chaîne** (encadré `surfaceBase`, `radiusXl`) : « … *étage précédent* → **Inserts VST3 · n** → *étage suivant* », libellés et position lus dans le contrat (aujourd'hui `beforeStage: mix`) ; dessous, « Placés avant Mix, dans l'ordre ci-dessous » et le lien **Fiche DSP du retour vers Mix** (remplace l'icône sans légende).
3. **Inserts existants**, une carte par instance, dans l'ordre :
   - pastille *vst* 18 px, numéro d'ordre, nom en `fontNormal` semi-gras, « instance *8 premiers caractères* » en `fontMono` 11 ;
   - **état** à droite, voyant + libellé, d'après la table ci-dessous ;
   - raison et confirmation du chemin direct sur une ligne dessous, en `stateDangerText` pour une panne ;
   - actions « Éjecter » et « Retirer… » (`ConfirmButton`), désactivées selon l'état et pendant une demande ;
   - carte en panne : fond `dangerBg`, contour `stateDanger`.

   | État publié | Libellé | Voyant |
   |---|---|---|
   | `opening` | Ouverture… | `stateWarn` |
   | `active` | Actif | `stateOk` |
   | `unresponsive` | Chaîne sans réponse | `stateWarn` |
   | `failed` | En panne | `stateDanger` |
   | `missing` | Introuvable | `stateDanger` |
   | `ejected` | Éjecté | `textSecondary` |
   | autre | libellé brut | neutre |

   La table est une **donnée** (fichier ou objet unique), pas une suite de conditions.
4. **Ajouter un insert** (cadre pointillé `controlBorder`) : l'effet sélectionné dans le catalogue (pastille, nom, chemin abrégé) et le bouton principal « Insérer avant Mix » (libellé construit depuis la position publiée). Sans sélection : « Choisissez un effet dans le catalogue, ou glissez-le ici ». Glisser une ligne du catalogue sur cette zone équivaut à la sélectionner. « Parcourir… » (sélecteur de fichier) reste disponible en lien secondaire pour un effet hors catalogue, si le moteur l'accepte.
5. **Messages** : moteur arrêté (« Démarrer le moteur pour insérer un effet »), hôte indisponible, erreur d'une demande (raison du moteur) : sous l'en-tête, en `stateWarn` ou `stateDangerText`.
6. **Avertissement** en pied, fond `cautionBg` : « **Inserts temporaires.** Ni la session ni les presets ne les mémorisent : ils ne valent que pour cette session du moteur. »

**État confirmé** : après « Insérer », la carte apparaît en « Ouverture… » seulement quand le moteur l'a créée ; « Éjecter » et « Retirer » attendent la réponse avant de changer l'affichage.

## 4 · Règles générales

- Toutes les valeurs (couleurs, tailles, espacements, hauteurs de ligne 40 px, d'en-tête de groupe 30 px, largeur du panneau de droite 420 px) passent par les tokens ; ajoute ce qui manque à `tokens.json` (`listRowHeight`, `listGroupHeight`, `sidePanelWidth`).
- Contrastes : texte ≥ 4,5:1, contours ≥ 3:1 ; aucun texte d'information en couleur d'accent.
- Clavier : flèches dans la liste, Entrée = « Insérer dans *source* », Suppr = Exclure (avec confirmation), `Ctrl+F` = recherche, Tab entre les deux panneaux.
- Colonne étroite (355 px) : la colonne *Emplacement* disparaît (infobulle seulement), les actions passent dans « ⋯ » ; le panneau de droite s'empile sous le catalogue.
- Panneaux détachables comme les autres ; la sélection du catalogue suit dans la fenêtre détachée.

## 5 · Tests

- Planche de captures à 1280 × 800, 1423 × 881 (taille de la capture d'origine) et 355 px, comparée à la maquette.
- Aucune action répétée sur des lignes non survolées ni sélectionnées.
- Regroupement : déduit des chemins d'une fixture contenant des dossiers jamais vus ; effets à la racine regroupés à part.
- Recherche : filtre sur nom, dossier et chemin ; état vide.
- « Insérer dans *source* » : désactivé avec raison pour source mono, moteur arrêté, hôte indisponible, effet non prêt.
- États des inserts : les six états publiés et un état inconnu ; carte en panne mise en évidence.
- Exclure : confirmation, passage dans *Liste noire*.
- Aucune donnée ni action inventée : chaque bouton correspond à une opération de l'API.
- `tst_notheme` et `tst_contrast` au vert.

## Sortie

Captures avant / après à la taille de la capture du 4 décembre, tests au vert, note dans `desktop/docs/restructuration.md` (section Effets VST3).

## Évolution décidée le 5 décembre 2026

Avec la vue Couloirs (`couloirs-agent.md`, lot 4), les inserts VST3 seront **enregistrés dans la session** et utilisables **sur toute largeur de canaux**. Jusqu'à ce lot, les règles ci-dessus (temporaires, stéréo) restent en vigueur ; quand il est livré, le bandeau « Inserts temporaires » disparaît et les états de rechargement (`missing`) s'appliquent.
