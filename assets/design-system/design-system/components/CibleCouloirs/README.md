# CibleCouloirs

Maquette cible de la vue Couloirs (direction du 8 décembre 2026), thème `cible`. Elle reprend l'organisation de `MaquetteCouloirs` avec le nouveau langage visuel.

Canevas `bgCanvas` à grille pointillée (`gridDot`, pas de 24 px), cartes d'étape à trois zones : en-tête (pastille de catégorie, nom, badge SC ou VST3), corps mono (deux réglages clés), pied **Active / Contourner / Fiche**. Étape contournée : carte atténuée et fil `bypass` en tirets. Fils en `sigAudio` : ils montrent l'ordre de traitement, pas une route.

## Règles
- Aucun nom de SynthDef sur les cartes : il passe dans l'infobulle et la fiche DSP (audit G-05).
- Le bouton « Fiche » ouvre la fiche DSP de l'étape (AGENTS.md).

Constats traités : audit V-08 à V-12. Mise en œuvre : `direction-cible-agent.md`, lot 5.
