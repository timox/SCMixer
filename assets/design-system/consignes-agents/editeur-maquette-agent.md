# Consigne agent · Éditeur de maquette portable

Décisions de l'utilisateur du 24 décembre 2026. Cette consigne concerne la fenêtre ouverte par **Session → Préparer la maquette… → Modifier la maquette…**. Le point décimal (§ 8) vaut pour toute l'application. Code relu sur `main@b323ef4`.

**Référence visuelle :** maquettes « SCMixer · Éditeur de maquette portable », https://claude.ai/artifact/8bFKc4zbdLzt5XpLLzjSrZ (lien privé, l'utilisateur fournit les captures si besoin). Elles montrent le comportement et la disposition attendus. Leur code HTML ne se copie pas.

> **Réalisée** dans la PR « Éditeur de maquette : sélection liée ». Ce document garde les règles à respecter pour la suite.

## Ce qui a été décidé

1. La partie en cours de modification est marquée sur la surface. La sélection fonctionne dans les deux sens : choisir à gauche marque à droite, cliquer à droite sélectionne à gauche.
2. Trois ajouts sont retenus : ranger les réglages d'un panneau, agrandir une commande, repartir d'une autre maquette.
3. **Les noms bruts ne changent que dans la maquette.** `bassDb` ou `centerHz` restent tels quels dans SC-DSP, dans les SynthDefs, dans le catalogue du moteur, dans les fiches et dans le reste de SCMixer. Le seul moyen de les renommer est `interface.labels` pour un réglage et `interface.dsp[id].label` pour un traitement. Ne pas ajouter de table de traduction ni d'unité par défaut.

4. **Point décimal partout, jamais de virgule** : dans SCMixer, dans l'éditeur et dans le portable. Cette décision remplace la règle « virgule décimale » du 8 décembre et la saisie à virgule du 13 décembre (voir § 8).

5. **« Mix », pas « Mixxx »**, pour nommer nos modèles, nos consoles et nos fichiers : Mixxx est un logiciel. Son nom reste seulement là où l'on parle de lui (branchements, captures de ses canaux).

## Ce qui ne change pas

- Les briques sont préfabriquées. Il n'y a ni placement libre, ni dessin d'interface.
- Un choix vaut pour un traitement sur toutes les tranches. Seuls le nom et la place d'une tranche lui sont propres.
- Entrée, Mix, bandes et étages de sortie restent dans l'onglet **Mixeur**. L'égaliseur des sorties garde sa page.
- Le moteur valide et enregistre la maquette. Le catalogue vient de `GET /api/models/{id}`, champ `bricks`.
- Les deux révisions, le refus `MODEL_LAYOUT_CHANGED` et l'événement `models.changed` gardent leur fonctionnement.
- Aucune interrogation périodique, aucune dépendance nouvelle, aucune valeur visuelle hors du thème.
- L'exécutable portable ne contient rien de l'éditeur : ni marquage, ni sélection, ni liste des réglages figés.

## Compléments du 25 décembre 2026

L'utilisateur a demandé de vraies palettes (couleurs, tailles, placement, police des libellés), des constantes modifiables, un endroit où renseigner le jeton GitHub et une surface détachable, **sans régression**. Ces règles complètent les sections 3, 5 et 6.

- **Champs facultatifs.** `values`, `sizes`, `scale`, `labelSize`, `labelPlace`, `dsp[id].scale`, `dsp[id].labelSize`, `dsp[id].labelPlace`, `dsp[id].columns` et `dsp[id].cells` sont décrits dans `engine/openapi.yaml`. Une maquette qui ne les contient pas garde son rendu : `Mixer::Look` par défaut dessine comme avant.
- **Un seul composant de tableau** (25 décembre 2026) : `CellMap` et les opérations de table de `MaquetteDocument` servent au panneau (réglages) et à l'onglet (tranches, bandes, bus, sorties). Ne pas créer un second système de placement. Une insertion ou un déplacement fixe toutes les cases, pour que rien d'autre ne bouge.
- **La main ne perd pas sa place** : les panneaux de gauche sont reconstruits après chaque choix ; ils gardent leur défilement, le focus du clavier et ce qui est replié (`placeOfProperties`, `fillStructure`).
- **La bande est un élément** (`MaquettePick::Block`, clé `s0.b1`), comme un bus ou une sortie (`o0`). Ses réglages restent ceux du traitement.
- **Forme « − et + » retirée** (décision du 25 décembre 2026) : jugée laide, elle cachait aussi le nom et la valeur en grande taille. Une maquette qui l'utilise est lue avec « À glisser ». Ne pas la rétablir.
- **Cinq formes validées à sa place :** `blade`, `machined`, `halo`, `slider` et `column`. La valeur se lit d'abord et le remplissage part du zéro de l'échelle. Leur taille minimale est leur taille demandée : aucun texte ne doit se chevaucher.
- **Valeur d'une constante.** `values` ne porte que des réglages figés, dans l'unité du contrôle de la SynthDef. Le moteur l'écrit dans une copie du graphe à l'export (`portable-values.js`), sur toutes les tranches. Le modèle ne change jamais. L'éditeur applique la même règle (`MaquetteValues.h`) : modifier les deux ensemble. `profile_data.py` refuse un JSON dont la valeur annoncée diffère du graphe.
- **Placement.** Il reste dans la grille du panneau. `cells` impose une case, les autres commandes suivent l'ordre. La règle est unique (`Mixer::gridCells`) et sert au portable comme au plan de l'éditeur.
- **Surface détachée.** Une seule surface existe : elle change de fenêtre avec son marquage. La fenêtre n'a pas de parent, sinon elle couvrirait toujours l'éditeur.
- **Jeton GitHub.** L'API ne renvoie jamais sa valeur, et aucun message ne la cite. Les variables d'environnement l'emportent.

## Étape 0 · Vérifier avant de modifier

Reproduire chaque constat dans l'application Windows et noter le résultat dans la PR. Un constat infirmé ne se corrige pas.

| Constat | Mesure ou emplacement |
|---|---|
| La colonne de gauche fait environ sept écrans | 5 667 px de haut pour 812 visibles, 153 cases et 153 champs, modèle `desktop/tests/fixtures/portable-model.json`, fenêtre 1600 × 900 |
| 96 réglages de l'égaliseur partagent 12 noms | huit points, douze réglages chacun |
| Cliquer dans l'aperçu fait bouger la commande et ne sélectionne rien | `MixerPreview.h`, `makePreview` |
| Les essais dans l'aperçu sont perdus à chaque modification | `makePreview` recrée un `ValueStore` à chaque appel |
| La molette change une liste déroulante qui n'a pas le focus | constaté avec Qt 6.4 sous Linux, à confirmer sous Windows |
| **Annuler** abandonne tout sans prévenir, et il faut **Appliquer** puis **Enregistrer la maquette** | `editLayout`, puis bouton `associate-mixer-layout` |
| L'onglet Mixeur demande plus de hauteur que la fenêtre du portable | 1 234 × 979 px au minimum, fenêtre ouverte en 1330 × 850 (`Mix.cpp`, `Mixer::portableWindow`) |

## 1 · Une seule fenêtre

L'éditeur et l'aperçu ne font plus qu'une fenêtre. Elle comporte, de gauche à droite, la **structure**, les **propriétés** de la sélection et la **surface**.

- **Barre du haut :** nom du modèle, état (« Enregistrée » ou « Modifications non enregistrées »), vue **Surface / Réglages**, mode **Modifier / Essayer**, annuler, rétablir, **Exporter**, et **Enregistrer la maquette** comme seule action principale.
- **Exporter** regroupe l'export JSON et les commandes GitHub Actions actuelles. Il reste indisponible tant que la maquette n'est pas enregistrée, et l'infobulle dit pourquoi.
- **Fiches DSP** et l'état de l'exécutable associé restent accessibles.
- Fermer avec des modifications non enregistrées propose **Enregistrer**, **Abandonner** ou **Continuer**.
- Un refus du moteur s'affiche dans la fenêtre et dans le journal, comme aujourd'hui. En cas de conflit de révision, les modifications locales sont conservées et le message l'indique.

**Annuler / rétablir** porte sur la maquette entière (disposition et icône). Une saisie de texte continue compte pour une seule étape. L'enregistrement n'efface pas l'historique.

## 2 · Sélection liée

Une seule sélection existe à la fois. Elle désigne la maquette entière, un traitement, un réglage ou une tranche. Les deux côtés lisent cette même sélection.

| Situation | Dans la structure | Sur la surface |
|---|---|---|
| Traitement choisi | ligne encadrée, réglages dépliés | contour plein de 2 px, halo et étiquette « En modification » ; les autres panneaux sont atténués |
| Réglage choisi | ligne du réglage encadrée | contour et halo sur la commande, contour discret sur son panneau, étiquette « Réglage en modification » |
| Survol, d'un côté ou de l'autre | tirets sur la ligne | tirets sur la partie correspondante |
| Réglage figé | interrupteur éteint | nom dans la liste « Figés » du panneau, cliquable |
| Tranche repliée | sans objet | bord coloré si le traitement choisi s'y applique aussi |

- Le contour prend la couleur du traitement. L'étiquette écrite et le contour portent l'information : la couleur seule ne suffit pas.
- Choisir une partie hors de l'écran l'amène dans le champ, à gauche comme à droite. Si elle se trouve dans un autre onglet, cet onglet s'ouvre.
- La sélection, l'onglet et le défilement survivent à la reconstruction de la surface.
- Si un panneau n'a plus aucun réglage visible, l'éditeur garde son titre et sa liste « Figés ». Sinon, on ne pourrait plus le retrouver sur la surface.
- Au clavier, la structure se parcourt avec les flèches, et Entrée choisit la partie.

**Modifier** sélectionne sans changer de valeur. **Essayer** laisse les commandes bouger, sans modifier la maquette. Les valeurs essayées sont conservées quand la surface est reconstruite, et reviennent à celles du modèle à la fermeture.

**Où mettre le code.** `MixerSurface.h` est commun à l'éditeur et au portable. Le marquage et l'interception des clics restent dans SCMixer. Les widgets portent déjà `portableDsp`, `portableFamily`, `mixerStrip` et `mixerKey`. Attention : `mixerKey` désigne une valeur du graphe (`couloir:étape:contrôle`), pas une clé du catalogue (`famille.réglage`). Ajouter une propriété qui porte la clé du catalogue plutôt que de la déduire du texte affiché.

## 3 · Propriétés

- **Toute la maquette :** formes par défaut, sondes, boutons Fiche, icône, reprise d'une autre maquette.
- **Traitement :** nom affiché, onglet, couleur, forme.
- **Réglage :** visible ou figé, valeur du modèle, nom affiché, taille, place dans le panneau.
- **Tranche :** nom et place.

Les formes se choisissent sur de petites images dessinées par les vraies briques de `Bricks.h`. La forme vaut pour tout le traitement, et l'écran le dit même quand un seul réglage est choisi.

Une platine est dépliée et les autres repliées. **Déplier les platines** les montre toutes. C'est un choix d'affichage de l'éditeur, qui ne s'enregistre pas dans la maquette.

Un traitement déplaçable se glisse par son en-tête vers un onglet, ou vers **+** pour en créer un. Pendant le geste, seuls les onglets autorisés se signalent. Le même choix existe dans les propriétés, pour le clavier.

## 4 · Vue Réglages

Cette vue sert à trier beaucoup de réglages à la fois.

- Un tableau donne le nom du catalogue, la valeur du modèle, le nom dans le portable et l'état Visible ou Figé.
- Un filtre cherche dans les noms, les libellés et les clés. **Figer les N résultats** agit sur les seules lignes affichées, en une seule étape d'annulation.
- Chaque groupe se replie et se fige d'un coup.
- L'égaliseur se découpe en groupes : général, coupures et solos, bandes, puis points 1 à 8. Le découpage se fait dans l'éditeur, d'après les clés (`output.eq.eqBand3Freq` appartient au point 3). Les noms des réglages ne changent pas.
- Choisir une ligne sélectionne aussi le réglage dans la structure.

## 5 · Deux champs ajoutés au format

Les deux champs sont facultatifs. Une maquette déjà enregistrée reste valable et garde son apparence.

```json
{
  "interface": {
    "large": ["variant.9f0d….centerHz"],
    "dsp": {
      "variant.9f0d…": {
        "order": ["variant.9f0d….filterQ", "variant.9f0d….centerHz"]
      }
    }
  }
}
```

(Clés abrégées ici ; utiliser les clés exactes de `bricks`.)

**`interface.dsp[id].order`** donne l'ordre des réglages dans le panneau.
- Il contient des clés de ce traitement, sans répétition. Une clé inconnue ou d'un autre traitement est refusée.
- Les réglages absents de la liste suivent, dans l'ordre du catalogue.
- Un réglage figé garde sa place dans la liste et la retrouve quand on l'affiche à nouveau.
- L'ordre des étapes audio ne change jamais.

**`interface.large`** liste les commandes de grande taille.
- Une grande commande occupe deux cases sur deux dans la grille de quatre colonnes. Les suivantes prennent la première place libre après elle.
- Seuls les potentiomètres sont concernés (`brick: "knob"`). Les autres clés sont refusées.

Ne sont ni rangeables ni agrandissables : l'interrupteur Actif / Contourné, le fader, Muet et Cue du pied de tranche, le niveau des bandes et les réglages de l'égaliseur des sorties.

À modifier ensemble :

| Fichier | Travail |
|---|---|
| `engine/src/session/portable-layout.js` | schéma, `validatePortableLayout`, et `migrateLayout` pour convertir ou retirer les clés anciennes |
| `engine/openapi.yaml` | `PortableInterface` |
| `experiments/qt-faust/portable/profile_data.py` | même validation, mêmes refus |
| `experiments/qt-faust/portable/MixerSurface.h` | ordre et placement dans `stepPanel` |
| `experiments/qt-faust/portable/Bricks.h` | dimensions de la grande taille, pour les six formes |

## 6 · Repartir d'une autre maquette

- La liste vient de `GET /api/models`. Le modèle choisi est lu une fois par `GET /api/models/{id}`. Aucune route ni aucun champ nouveau.
- Sont repris les noms, formes, couleurs, onglets, réglages figés, ordre et tailles des traitements présents dans les deux modèles, reconnus par leur identifiant.
- Les valeurs audio, le circuit, l'ordre et les noms des tranches, l'icône et l'exécutable associé ne sont jamais repris.
- Pour un traitement commun, la maquette reprise remplace la présentation en place. Les autres traitements gardent la leur.
- Les onglets sont rapprochés par leur nom. Si la limite de six est dépassée, le traitement va dans **Mixeur** et l'écran l'indique.
- L'opération compte pour une seule étape d'annulation. Un message donne le nombre de traitements repris et ignorés.
- **Maquette vierge** remet la présentation par défaut, noms et ordre des tranches compris, et remplace **Réinitialiser la maquette**.

Ce point évite aussi de recommencer : quand la révision d'un modèle change, `layoutFor` renvoie une maquette vide.

## 7 · Place demandée

La barre du bas indique la hauteur minimale de l'onglet affiché et la compare à celle dont il dispose dans la fenêtre d'ouverture du portable. Prendre la hauteur réelle de la zone d'onglets, sans l'en-tête ni la configuration audio. La valeur vient de `minimumSizeHint`, recalculée quand la maquette change. C'est une information : elle ne bloque ni l'enregistrement ni l'export.

## 8 · Point décimal dans toute l'application

Tout nombre affiché utilise le point : `0.71`, `−3.2 dB`, `1.50 kHz`. Le résultat ne dépend plus de la langue de Windows. Le signe moins typographique, l'espace avant l'unité et « −∞ » sont conservés.

**À la saisie**, le point est la forme normale. Une virgule tapée est encore comprise, puis le champ réaffiche la valeur avec un point : le pavé numérique français produit souvent une virgule, et refuser la saisie ferait perdre du temps. Les listes de coupures restent séparées par « ; » ou par une espace.

Relevé sur `main@b323ef4`, à compléter à l'étape 0 :

| Emplacement | Changement |
|---|---|
| `desktop/qml/theme/ValueFormat.js` | `decimal()` ne remplace plus le point ; commentaires à corriger |
| `desktop/qml/graphs/TransferGraph.qml` | `label()` ne remplace plus le point |
| `StripLevels`, `Fader`, `FixedStrip`, `ProbeCompare`, `StageSpectrumProbe`, `LaneMapSpectrum`, `MasterOverview`, `MeasuredOutputs` (`.qml`), `LanePresentation.js` | nombres formatés avec `Qt.locale()` : passer par le formatage commun |
| `desktop/qml/panels/StatusBar.qml` | charge CPU et fréquence, formatées en `fr_FR` |
| `Bricks.h`, `MixerSurface.h`, `Eq.h` | déjà au point ; vérifier qu'aucune conversion n'est ajoutée |

Les dates gardent le format français (`VstCatalogTab`, `PresetsTab`, `MixerWindow`).

Les titres des tranches écrivent les canaux « 1,2 » alors que Master écrit « 1–2 » (`makePreview`). Une suite de canaux voisins s'écrit partout « 1–2 ».

Ajouter une garde statique dans `desktop/tests/`, sur le modèle de `no-theme-literals.test.mjs` : elle refuse un nombre formaté avec `Qt.locale(` et un `.replace(".", ",")`, dates exceptées.

Adapter `value-format.test.mjs` et `tst_theme.qml`, qui attendent une virgule à l'affichage. Les tests qui saisissent une virgule restent valables. `tst_mixerpreview.cpp` attend « Platine 1 · 1,2 ».

Mettre aussi la règle à jour là où un agent la lirait : `systeme-de-design-scmixer.md`, `direction-cible-agent.md`, `carte-couloirs-agent.md` (C7), `scmixer-instructions-consolidees.md` et `direction-graphique.md`. L'audit du 8 décembre est un constat daté : ne pas le réécrire.

## Tests attendus

- **Sélection :** depuis la structure puis depuis la surface, la même partie est marquée des deux côtés. Couvrir un traitement répété dans une tranche, un réglage figé, une bande et une sortie.
- **Reconstruction :** la sélection, l'onglet, le défilement et les valeurs essayées sont conservés.
- **Modes :** en Modifier, un clic ne change aucune valeur. En Essayer, la maquette reste identique.
- **Historique :** annuler et rétablir pour un nom, un gel en nombre, un déplacement et une reprise de maquette.
- **Format :** une ancienne maquette donne le même rendu. Le moteur et `profile_data.py` acceptent et refusent les mêmes cas pour `order` et `large`.
- **Portable :** `coversControls()` reste vrai avec un ordre partiel et des grandes commandes. L'exécutable ne contient aucun marquage.
- **Noms :** le catalogue `bricks` et les fiches sont identiques avant et après un renommage dans la maquette.
- **Conflit :** une modification venue d'une autre fenêtre conserve le travail local et affiche le message.
- Adapter les tests existants de `tst_mixerpreview.cpp` qui visent des contrôles retirés (`brick-*`, `mixer-column-order`, `live-strip-focus`). Ne pas les supprimer sans équivalent.

La CI Windows fait foi. La PR contient des captures avant / après des quatre écrans.

## Documentation

- `docs/preparer-une-maquette-portable.md` : réécrire « Régler, enregistrer et exporter la maquette ».
- `docs/workflows.md` : retirer la mention du mode **Agencer**, qui n'existe plus.
- `docs/console-mixxx.md` : ajouter `order` et `large` à la description de `layout`.
- `assets/design-system/LISEZMOI.md` : signaler cette consigne.
