# CibleControles

Planche des contrôles de la direction cible (8 décembre 2026) : à reproduire une fois dans les composants partagés, tous les écrans en héritent.

## Contenu
- **Boutons** : `primary` (fond `accent`, texte `onAccent`, une seule fois par écran), neutre ou ghost (fond `panel`, contour `controlBorder`, ≥ 3:1), compact (`compactHeight`), discret (`subtleHeight`, fond `bgSubtle`, état Active en `okFaint`/`ok`, Contournée en `bypassFaint`/`bypass`), destructif (texte `mute`, fond `muteFaint`).
- **Contrôle segmenté** : cadre `bgInset`, segment actif `accentFaint` + texte `accent`, hauteur `segmentedHeight`.
- **Interrupteur** : `switchWidth` × `subtleHeight`, actif `accent`, état écrit à côté (« Active », « Désactivée »).
- **Case à cocher** : `checkBoxSize`. **Curseur** : piste `sliderTrackHeight`, poignée `sliderHandleSize`. **Focus** : anneau `focusRingWidth`. **Champ texte** : fond `bgInset`, contour `controlBorder`, largeur `fieldWidth`.
- **Dialogue** : gabarit M-8, largeurs `dialogWidth` / `dialogWidthWide` / `dialogWidthLarge`.
- **Badges teintés** : fond `cat*Faint`, texte `cat*`, style `cibleBadge` / `cibleTag` ; pastille de catégorie 22 px.
- **Mini-chaîne** : un segment par étape, vert actif, ambre contournée, violet VST3.
- **Ligne de réglage** : libellé `cibleBody` 500, champ `bgInset` en `cibleValue`, bouton rétablir, curseur `accent`, bornes en `cibleTag`.

## Limites
Aperçu statique dessiné à la main. Les cotes fines (1 px, 2–3 px de marge interne) sont indicatives ; tout le reste vient des jetons du thème `cible`.
Mise en œuvre : `assets/design-system/consignes-agents/direction-cible-agent.md`, lot 3.
