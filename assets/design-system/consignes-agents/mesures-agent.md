# Consigne agent · Espace Mesures

Référence visuelle : **maquette 9** (`maquettes/maquette-9-mesures.png` / `.html`, composant `MaquetteMesures`).
**Préalables obligatoires** : `verification-mesures-agent.md` (M1 à M7, verdict GO / NO-GO) et `reponse-sc-agent.md` (réponse mesurée par SuperCollider).
Cadre : `systeme-de-design-scmixer.md`.

## Le besoin

Sur la capture du 4 décembre (moteur en marche), l'espace est presque inutilisable :

- l'onde avant / après n'est qu'un bandeau vide avec « Afficher l'onde en direct » ;
- la réponse en fréquence occupe tout l'écran pour une ligne plate collée en haut (échelle +6 / −60 dB), sans dire que la chaîne est neutre ;
- le spectre Master est replié dans une colonne vide ;
- les panneaux suivent la sélection de l'atelier Traitements au lieu d'avoir leur propre cible.

## Ce que tu ne fais pas

- Aucune modification de la mesure (SynthDefs d'analyse, flux d'onde, calcul du spectre, mètres).
- Aucune valeur inventée : un point non mesuré n'est pas dessiné ; une échelle ne cache pas une valeur hors cadre sans le dire.
- Pas de push ni de merge sans accord.

## 1 · Disposition (1280 × 800)

- **Ligne de contexte** sous la barre commune : « Cible » + sélecteur (sources, Master, Cue, avec identifiant et largeur en `textSecondary`) ; `Toggle` « Suivre la sélection de Traitements » (désactivé par défaut) ; à droite, résumé de la chaîne publié par le moteur (« Chaîne : **Passe-haut** 80 Hz · **Égaliseur** 3 bandes · 7 étages neutres »).
- Colonne gauche (reste de la largeur) : **Onde avant / après** (hauteur fixe 250 px) puis **Réponse en fréquence** (reste de la hauteur).
- Colonne droite (420 px) : **Spectre Master** puis **Sorties** (crête et RMS de Master et Cue, `fontMono`).
- Tous les panneaux restent détachables (`Panel`) ; leur hauteur ne dépend d'aucun autre espace.

## 2 · Onde avant / après

1. Le panneau garde sa hauteur même à l'arrêt. **État arrêté** : dans la zone de tracé, texte centré « L'onde de *cible* n'est pas collectée » et bouton principal « Afficher l'onde » ; si le moteur est arrêté, « Disponible quand le moteur tourne ».
2. **État actif** : barre « Direct ● » (contour `accent`), « Figer l'image » / « Reprendre le direct », cadence en sélecteur segmenté (1 /s · 4 /s · flux), légende par **style de trait** (avant : pointillé 1,2 px `textSecondary` ; après : plein 1,8 px `accent`), « Arrêter l'onde » à droite. Sous-titre : « *cible* · direct, 4 images/s » ou « figée à HH:MM:SS ».
3. Ligne du zéro en `line`. Tracé sur `surfaceDeep`, sans texte dans le dessin.
4. Master et Cue : le contrat ne prévoit l'onde que pour les sources (`PUT /api/sources/{id}/viz`, aucune route pour les sorties). Cible Master ou Cue : le panneau l'écrit (« L'onde n'est disponible que pour les sources ») au lieu d'un bouton inactif.
5. Erreur d'activation : bandeau `dangerBg` dans le panneau, avec le message du moteur.

## 3 · Réponse en fréquence

1. Courbe de la chaîne de la cible **mesurée par SuperCollider** (`GET …/response`, `reponse-sc-agent.md`) ; aucun calcul dans le client. Sortie : courbes M (`accent`) et S (`bandHigh`). Étages non linéaires exclus de la mesure cités sous le graphe (`excluded`).
2. **Échelle ajustée** par défaut (`ResponseScale.js`) : la courbe occupe la hauteur utile ; le haut et le bas sont toujours libellés ; le 0 dB en trait `controlBorder` 1,5 px. Sélecteur segmenté à droite : Ajustée · ±12 dB · ±24 dB · +6 / −60. L'échelle choisie est écrite dans le sous-titre (« échelle +12 / −30 dB, ajustée à la courbe »).
3. **Repères chiffrés** aux points remarquables publiés par le moteur (`marks`) : fréquence de coupure à −3 dB des filtres, sommets des bosses (« −3 dB · 80 Hz », « +4 dB · 3 kHz »), en `fontMono` 11, point de 4 px.
4. **Chaîne neutre** : le graphe se réduit (hauteur minimale 140 px) et affiche « Chaîne neutre : aucun étage ne modifie la réponse de *cible* » ; plus de légende « 0 dB · Chaîne » sur deux lignes confondues.
5. **Aperçu** pendant un réglage dans Traitements (`POST …/response/preview`) : courbe en pointillé `stateWarn`, légende « aperçu pendant un réglage ».
6. Valeur hors cadre en échelle fixe : flèche au bord du graphe avec la valeur (« ▲ +14 dB »).
7. Survol : fréquence et gain sous le pointeur (`fontMono`), ligne verticale `line`.

## 4 · Spectre Master et sorties

1. Panneau **déplié par défaut**. Analyse arrêtée : zone de tracé vide avec « Analyse arrêtée » et bouton principal « Démarrer l'analyse ».
2. Analyse en cours : « Analyse ● » (contour `accent`) qui l'arrête ; sélecteur M / S · G / D ; à droite « tiers d'octave · 15 Hz » (valeurs publiées par le moteur) ; légende : barres M (`accent` 50 %), ligne S (`bandHigh` 2 px), **crête maintenue** (trait `textPrimary` 1,5 px au-dessus de chaque barre).
3. Graduation 0 à −96 dB par pas de 24 ; fréquences 31, 125, 500, 2k, 8k, 16k.
4. Bloc **Sorties** : Master et Cue, crête et RMS en `fontMono` (données des mètres existants) ; « — » quand non mesuré.

## 5 · Tests

- Qt Quick Test : cible propre (Mesures sur vlc pendant que Traitements est sur Master) ; « Suivre la sélection » ; états arrêté / actif / figé de l'onde ; réponse : échelle ajustée, chaîne neutre réduite, repères, valeur hors cadre, aperçu ; spectre déplié par défaut, états arrêté / en cours.
- `ResponseScale` : cas de `verification-mesures-agent.md` V5.
- Captures comparées à la maquette 9, moteur en marche et arrêté.

## Décisions

- **Confirmé le 5 décembre** : échelle de la réponse « Ajustée » par défaut ; réponse en fréquence mesurée par SuperCollider dès maintenant (`reponse-sc-agent.md`).
- Constat : l'onde n'existe que pour les sources (pas de route pour Master et Cue).

À confirmer :

- Onde de Master et Cue : à ajouter côté moteur, ou rester aux sources.
