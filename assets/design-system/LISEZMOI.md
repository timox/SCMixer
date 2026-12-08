# SCMixer · système de design (4 décembre 2026)

Référence : dépôt timox/SCMixer, main. Thème Ardoise.

- `design-system/` : copie exacte du design system publié (tokens.json, sections .md, composants et maquettes avec preview.html, assets : logos, captures, graphe audio).
- `consignes-agents/` : consignes .md pour les agents (restructuration, refonte graphique, graphe audio, panneau VST3, sources par paires…) et la référence d'utilisation `systeme-de-design-scmixer.md`.
- `maquettes/` : maquettes 4 bis à 6 autonomes (HTML avec tokens intégrés + PNG) et planche GraphBadge v2.
- `rendus/` : rendus PNG de chaque composant et maquette du design system.

Point d'entrée humain : `consignes-agents/systeme-de-design-scmixer.md`.

**8 décembre 2026 · direction graphique cible validée.** Audit, direction inspirée de ZestBay, maquettes et jetons cibles : `docs/design/direction-cible-2026-12-08/`. Consigne pour l'agent de code : `consignes-agents/direction-cible-agent.md` (amende `refonte-graphique-agent.md`). Accent retenu : `#8fd3dc`. Polices : IBM Plex Sans et Mono (OFL). Le dossier `design-system/` est synchronisé avec le design system publié (8 décembre) : thème `cible` dans `tokens.json`, section `direction-cible.md`, maquettes `CibleControles`, `CibleMixage`, `CibleCouloirs`, `CibleEtape` (rendus PNG dans `rendus/`), polices dans `design-system/fonts/`. Le thème `ardoise` reste celui du code actuel.
Dernières décisions : sources par paires stéréo, identifiant interne « src-10.in3 », nom par défaut « Entrées 13–14 », nom de l'application reliée dans TimoxVasio pour une nouvelle source, noms en double signalés.
