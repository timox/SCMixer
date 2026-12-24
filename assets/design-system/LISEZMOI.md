# SCMixer · système de design (5 décembre 2026)

Référence : dépôt timox/SCMixer, `main@b8114b4`. Thème Ardoise. Cette archive remplace intégralement `assets/design-system/`.

- `design-system/` : copie exacte du design system publié (tokens.json, sections .md, composants et maquettes avec preview.html, assets : logos, captures, graphe audio).
- `consignes-agents/` : 24 fichiers : 22 consignes pour les agents, la référence d'utilisation `systeme-de-design-scmixer.md`, et `scmixer-instructions-consolidees.md`, qui réunit le tout dans l'ordre d'exécution (18 parties).
- `maquettes/` : maquettes autonomes 1 à 10, toutes (HTML avec tokens intégrés + PNG) et planche GraphBadge v2.
- `rendus/` : rendus PNG de chaque composant et maquette du design system.
- `references/` : images de référence déjà présentes dans le dépôt (inchangées).

Point d'entrée humain : `consignes-agents/systeme-de-design-scmixer.md`. Point d'entrée agent : `consignes-agents/scmixer-instructions-consolidees.md`.

**24 décembre 2026 · éditeur de maquette portable, point décimal.** Sélection liée entre la structure et la surface, ordre et taille des commandes, reprise d'une autre maquette ; point décimal dans toute l'application, qui remplace la virgule. Consigne : `consignes-agents/editeur-maquette-agent.md`.

**12 décembre 2026, après essai · une carte par couloir.** Proposition B retenue : règles dans `design-system/couloirs.md` § 10, maquettes dans `docs/design/couloirs-carte-2026-12-12/proposition-b/`, consigne `consignes-agents/carte-couloirs-b-agent.md`.

**12 décembre 2026 · vue Couloirs en carte de nœuds.** Maquettes `CarteCouloirsEnsemble` et `CarteCouloirsDetail` (rendus dans `rendus/`), règles dans `design-system/couloirs.md` § 9 (remplace les § 3, 4 et 6), planche commentée dans `docs/design/couloirs-carte-2026-12-12/`. Consigne : `consignes-agents/carte-couloirs-agent.md`, qui amende `couloirs-agent.md` pour la présentation et pose la mise à jour pilotée par les événements. Pour toute l'application : `consignes-agents/pilotage-evenements-agent.md`.

**8 décembre 2026 · direction graphique cible validée.** Audit, direction inspirée de ZestBay, maquettes et jetons cibles : `docs/design/direction-cible-2026-12-08/`. Consigne pour l'agent de code : `consignes-agents/direction-cible-agent.md` (amende `refonte-graphique-agent.md`). Accent retenu : `#8fd3dc`. Polices : IBM Plex Sans et Mono (OFL). Le dossier `design-system/` est synchronisé avec le design system publié (8 décembre) : thème `cible` dans `tokens.json`, section `direction-cible.md`, maquettes `CibleControles`, `CibleMixage`, `CibleCouloirs`, `CibleEtape` (rendus PNG dans `rendus/`), polices dans `design-system/fonts/`. Le thème `ardoise` reste celui du code actuel.

## Nouveautés de cette livraison

| Sujet | Maquettes | Consignes |
|---|---|---|
| Vérification de l'adhérence et corrections préalables (P1 à P12, GO / NO-GO) | — | `verification-diagnostic-dsp-agent.md` |
| Effets VST3 : onglet Incidents regroupé par cause, panneau des inserts | 5 bis | `incidents-vst3-agent.md` |
| Diagnostic : Moteur et journal, API | 7, 7 bis | `diagnostic-dictionnaire-dsp-agent.md` |
| Dictionnaire DSP dans le menu principal, fiche DSP intégrée (Réglages et fonctions · Code · Variantes · Notes · Aide · Graphe) ; graphe SC dessiné selon la convention hsc3-dot / scalacollider-dot | 8, 8 bis, 8 ter, 8 quater | `diagnostic-dictionnaire-dsp-agent.md` |
| Espace Mesures : vérification de l'adhérence (M1 à M7) puis refonte (cible propre, onde, réponse à échelle ajustée, spectre et sorties) | 9 | `verification-mesures-agent.md`, `mesures-agent.md` |
| Réponse en fréquence mesurée par SuperCollider (fin du recalcul dans l'interface) | — | `reponse-sc-agent.md` |
| Carte des entrées canal par canal (maquette 6 révisée) | 6 | `carte-entrees-agent.md` |
| Vue Couloirs pour le mastering multipiste ; définitions figées dans la section Couloirs du design system (`design-system/couloirs.md`) | 10 | `couloirs-agent.md` |
| Vue Couloirs en **carte de nœuds** (groupes, sous-groupes de bandes, nœuds typés, liens neutres, 30 sources), mise à jour pilotée par les événements du moteur ; règles dans `design-system/couloirs.md` § 9 | CarteCouloirsEnsemble, CarteCouloirsDetail | `carte-couloirs-agent.md` |
| Vue Couloirs, **une carte par couloir** (proposition B retenue après essai) : sélecteur et renvois, zoom optique seul, étapes fixes contournées cachées par défaut, menus au clic droit, Liste en tableau ; règles dans `design-system/couloirs.md` § 10 | CarteCouloirSignal, CarteCouloirBus, CarteMenusContextuels, CarteCouloirNeuf, CouloirsListe | `carte-couloirs-b-agent.md` |
| SCMixer **piloté par les événements** dans toute l'application : inventaire des écarts (état complet à chaque changement, relectures après commande, données sans événement, interrogations périodiques), catalogue des événements, lots | — | `pilotage-evenements-agent.md` |
| Sources par paires : décisions confirmées (identifiant `src-10.in3`, « Entrées 13–14 », nom de l'application reliée dans TimoxVasio) | 6 | `sources-paires-agent.md` |
| Référence d'utilisation : CodeView, MonoLine, fiche DSP, groupe d'incidents, texte technique, bouton indisponible, graphe d'une SynthDef | — | `systeme-de-design-scmixer.md` |

## Décisions du 4 décembre

- Sources par paires : identifiant interne `src-10.in3`, nom par défaut « Entrées 13–14 », nom de l'application reliée dans TimoxVasio.
- Fiche DSP : « Variantes » (traitements personnalisés), « traitement d'origine » pour le modèle natif ; le mot « version » n'est pas employé.
- Notes des fiches : locales au poste.
- Incidents VST3 : aucune indication interprétative, seul le message réel de la sonde est montré.
- Réanalyse ciblée d'un fichier VST3 : inconnue ; les routes du catalogue sont à inscrire au contrat (préalable P10).
- Mesures (5 décembre) : échelle « Ajustée » par défaut ; réponse en fréquence mesurée par SuperCollider dès maintenant ; onde disponible pour les sources seulement.
- Couloirs (5 décembre) : filtres LR4 par défaut ; redécoupage d'une bande (deux niveaux au maximum) ; un couloir vers plusieurs destinations ; couloirs de bus ; 6 bandes au maximum ; VST3 sur toute largeur de canaux ; inserts VST3 enregistrés dans la session ; Master et Cue en couloirs de sortie.
