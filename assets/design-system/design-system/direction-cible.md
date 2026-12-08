# Direction cible

Direction graphique validée par l'utilisateur le 8 décembre 2026. Elle remplace progressivement Ardoise : le thème `cible` des jetons porte ses valeurs, le thème `ardoise` reste celui du code tant que la mise en œuvre n'est pas faite.

## Principes

Repris de ZestBay (patchbay PipeWire en Qt/QML, licence MIT) pour leurs principes, pas pour son identité :

- **Surfaces étagées.** `bgCanvas` sous les canevas, `bg` pour les barres, `panel` pour les cartes, `panel2` en relief, `bgInset` en creux pour les champs et les mètres. La profondeur vient du pas de luminance et d'une ombre douce (`shadowCard`).
- **Bordures à deux niveaux.** `line` pour les contours, `lineHairline` pour les séparateurs internes.
- **Rayons par taille d'objet.** `radiusWindow` 12, `radiusCard` 10, `radiusControl` 8, puis `radius-xl` 6, `radius-lg` 5, `radius-md` 4.
- **Deux polices.** IBM Plex Sans pour le texte (`cible*` du groupe texte), IBM Plex Mono pour **toute** valeur, méta-ligne, compteur et badge. Licence OFL, fichiers dans `fonts/`.
- **Trois familles de couleurs, jamais mélangées.** Catégorie (`catSource`, `catStage`, `catPlugin`, `catOut`), signal (`sigAudio`, `meter*`, `band*`), état (`accent`, `ok`, `bypass`, `mute`).
- **Pastilles teintées.** Fond en couleur de catégorie à 15 % (`*Faint`), texte en couleur pleine.
- **Une seule action principale par écran**, en `accent` plein. Tout le reste est neutre ou discret.
- **Barre d'outils unique de 52 px, barre d'état de 32 px.**
- **Lignes de réglage normalisées** et listes à deux niveaux (titre + badge, méta-ligne mono, action à droite).

## Ce qui n'est pas repris

Le logo, l'accent citron et le nom de ZestBay ; l'édition des liaisons (le routage reste dans TimoxVasio) ; l'anglais ; les valeurs sans unité.

## Accent

`#8fd3dc`, retenu par l'utilisateur : même teinte sarcelle qu'Ardoise (`#99c3cb`), plus nette. 10,3:1 sur `bg`, 11,2:1 sous `onAccent`.

## Maquettes

Groupe **Direction cible** : `CibleControles`, `CibleMixage`, `CibleCouloirs`, `CibleEtape`.

## Mise en œuvre

Dépôt `timox/SCMixer` : consigne `assets/design-system/consignes-agents/direction-cible-agent.md` (6 lots, étape 0 de vérification, aucun code fourni) ; audit, maquettes PNG et jetons cibles dans `docs/design/direction-cible-2026-12-08/`.
