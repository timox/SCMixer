# GraphBadge

Pastille qui identifie le type d'un élément du graphe audio. **Version 2 : la forme porte le type** (entrée et sortie son en cercle, traitement en carré arrondi, sélecteur en losange, plugin VST3 en hexagone, bus en gélule, groupe en cadre pointillé) ; trois couleurs par type (glyphe, fond, contour) et un glyphe vectoriel dans une boîte de 24 unités. L'aperçu montre la planche en couleur et en niveaux de gris.

Version 2 proposée ; la version 1 est `desktop/qml/panels/GraphBadge.qml` (archive `SCMixer-GUI-navigation-VST3-2026-12-03.zip`, lot 2, commit local 641f619).

## Usage
- Devant chaque entrée de l'arbre SuperCollider, chaque carte de la carte de routage et l'en-tête de l'inspecteur.
- Pastille de bus posée sur une liaison : elle sélectionne le bus.

## Limites relevées
- Les 21 couleurs sont écrites en dur dans le composant, hors `Theme.js` : elles sont reprises ici sous les tokens `node*`, `node*Bg`, `node*Line`.
- Sept teintes pastel proches en luminance : le type se lit au glyphe plus qu'à la couleur. Garder le glyphe, ne jamais coder un type par la couleur seule.
- Le type vient de l'indice `kind` publié par le moteur ; un type absent ou inconnu prend la pastille générique (glyphe et couleurs de `synth`). Aucune liste de types ne doit être figée côté Qt : ajouter un type = ajouter une entrée de tokens et un glyphe, sans toucher au rendu.
