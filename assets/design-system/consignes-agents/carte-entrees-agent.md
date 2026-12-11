# Carte des entrées canal par canal · instructions

Consigne autonome pour un agent de code qui travaille dans `timox/SCMixer` (Qt 6, moteur Node + SuperCollider). Elle complète `sources-paires-agent.md` (dialogue « Modifier la source » par paires d'entrées nommées) et **ne remplace que son § 3.4, « Carte des entrées »**. Référence visuelle : maquette 6 révisée le 4 décembre 2026 (`MaquetteSource` dans le système de design SCMixer).

## Le problème constaté

Capture du 4 décembre 2026, source traktor (`src-11`), 256 entrées TimoxVasio :

- La carte affiche 128 cases « 1–2, 3–4… » sur 16 lignes, avec défilement. 118 cases libres identiques (contour pointillé + mot « libre ») noient les cases occupées : on ne voit pas où sont les canaux libres, alors que c'est l'usage principal de la carte.
- La carte suppose des paires alignées sur un canal impair. Une paire qui commence sur un canal pair (traktor : 20–21 et 22–23, ce que `pairAlignment: "any"` permet) chevauche deux cases. La case 21–22 affiche alors « d1, d2 » et on ne voit plus où commence chaque paire.

## Ce que tu ne fais pas

- Rien en dehors de la carte des entrées et de la ligne des libres décrites ici. Le reste du dialogue suit `sources-paires-agent.md`.
- Pas de changement du moteur ni du contrat : la carte se calcule depuis la liste des sources déjà connue de l'interface, `inputChannelCount` et `pairAlignment`.
- Aucune couleur, taille ou police littérale : uniquement les rôles du singleton `Theme` (règle R1, vérifiée en CI).
- Pas de push. Branche `feat/carte-entrees`, commits en français à l'impératif.

## Étape 0 · vérifier avant d'agir

1. Relever l'état actuel de la carte dans `desktop/qml/panels/SourceDialog.qml` (ou le composant qu'il utilise) et la façon dont elle reçoit les occupations.
2. Vérifier dans le singleton `Theme` le nom réel des rôles cités ici (`accent`, `controlBorder`, `textSecondary`, `fontMono`, `meterBg`, `line`, `panel2`, `cautionBg`, `stateWarn`, `stateOk`, zone de sélection). Utiliser les noms existants ; s'il en manque un, l'ajouter dans `tokens.json` puis le générer, sans valeur littérale dans le QML.
3. Noter tout écart avec cette consigne dans le bilan.

## La carte révisée

### 1 · Ligne « Libres », au-dessus de la carte

- Libellé « Libres » en `text` demi-gras, puis **un bouton par plage libre contiguë**, dans l'ordre des canaux : « 11–14 · 4 canaux », « 19 · mono », « 24–256 · 233 canaux ». Numéros en `fontMono`, nombre de canaux en `textSecondary` ; contour `stateOk`, fond transparent.
- Un clic ajoute **la première paire valide** de la plage (selon `pairAlignment`) à la source éditée, comme « + Ajouter une paire ». Une plage d'un seul canal propose « + Mono » si les entrées mono sont permises, sinon reste désactivée avec une infobulle.
- La ligne finit par « · *n* paires stéréo possibles » en `textSecondary`.
- Les plages sont **calculées en canaux** : un canal est libre s'il n'est lu par aucune source.

### 2 · Carte canal par canal

- **8 lignes de 32 entrées** pour 256 entrées. En général : `ceil(inputChannelCount / 32)` lignes. Pas de défilement jusqu'à 256 entrées.
- En tête de chaque ligne, le numéro de sa première entrée (1, 33, 65…) en `fontMono` 10 `textSecondary`, aligné à droite. Au-dessus de la première ligne, une règle avec un repère tous les 4 canaux (1, 5, 9…).
- Fond de la carte `meterBg`, rayon `radius-sm`, marge intérieure 8 px.
- **Un canal libre est un vide** : un point de 3 px en `line` au centre de sa colonne, sans contour ni texte. Un léger filet marque chaque canal impair, pour lire les paires.
- **Une occupation est une barre** posée exactement sur ses canaux, quel que soit l'alignement (20–21 commence au canal 20), hauteur de la ligne moins 2 px, rayon 3 px :

  | État | Rendu |
  |---|---|
  | cette source | fond zone de sélection, contour `accent`, nom de la paire en `accent` |
  | autre source | fond `panel2`, contour `line`, nom de la source en `text` ; plusieurs paires contiguës de la même source forment une seule barre, avec un séparateur fin à chaque début de paire |
  | partagée (choisie ici, lue aussi ailleurs) | fond `cautionBg`, contour `stateWarn`, « nom · partagée » en `stateWarn` |

- Le nom tient dans la barre ou se tronque avec « … ». L'infobulle donne toujours les canaux et le nom complet (« 9–10 · renoise910 »). Une barre qui déborde d'une ligne se poursuit au début de la suivante.
- **Survol d'un vide** : un cadre `stateOk` dessine la paire qui serait ajoutée (deux canaux, selon `pairAlignment`), avec l'infobulle « 11–12 libre · clic : ajouter « Entrées 11–12 » à *source* ». Un clic l'ajoute. Si le canal survolé n'a pas de voisin libre, l'infobulle le dit et le clic propose « + Mono » si c'est permis.
- **Clic sur une barre d'une autre source** : l'ajoute quand même, en état partagé, avec l'avertissement non bloquant prévu par `sources-paires-agent.md`.
- **Clavier** : la carte est une grille accessible (`Accessible.role` tableau) ; flèches pour parcourir les canaux, Entrée pour ajouter la paire sous le focus. Le focus est visible (`accent`).

### 3 · Légende

Sous la carte, sur une ligne : cette source · autre source · partagée (possible, à éviter) · libre (vide, avec le point). À droite : « Survol d'un vide : la paire qui serait ajoutée · clic : l'ajouter ».

## Tests

- Le calcul des plages libres et des barres est une fonction pure, testée sans interface : aucune source ; sources alignées et non alignées (20–21, 22–23) ; plusieurs paires contiguës d'une même source ; paire partagée ; dernière entrée seule (canal 256) ; barre à cheval sur deux lignes (31–34) ; `inputChannelCount` qui n'est pas multiple de 32.
- Test QML : le clic sur une plage libre et sur un vide ajoute la bonne paire ; une paire non alignée s'affiche sur ses canaux exacts.

## À livrer

- Le bilan de l'étape 0.
- Le code et les tests, verts.
- Une capture du dialogue avec la source traktor de la capture d'origine, à comparer à la maquette 6 révisée.
