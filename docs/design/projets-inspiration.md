# Projets d’inspiration graphique et ergonomique

Cette page rassemble les références, les études et les maquettes de SCMixer. Une idée étudiée, une maquette et une fonction présente dans le code sont trois états distincts ; leur conformité dans l’application installée reste à vérifier.

## SIDbase

- Site : https://sidbase.music/
- Dépôt : https://github.com/slaygon/sidbase
- Code revérifié le 11 décembre 2026 : [révision d647fd8](https://github.com/slaygon/sidbase/tree/d647fd8bd1677ab13739da38b49dbc6b6b715d02).
- [Capture officielle](https://github.com/slaygon/sidbase/blob/d647fd8bd1677ab13739da38b49dbc6b6b715d02/screenshots/sidbase-daw.png).

SIDbase présente la composition C64 dans une interface de type DAW : clips, piano roll, paramètres en couloirs et courbes. Son kit egui-daw fournit des représentations audio et des contrôles compacts intéressants pour SCMixer.

| Élément | Intérêt pour SCMixer | État vérifié |
|---|---|---|
| Spectre par voix | Voir le contenu de chaque couloir | Colonne facultative présente dans LaneView.qml et LaneSpectrum.qml, intégrée par la PR #35. Rendu installé à contrôler. |
| Hachures de mute | Distinguer une voix muette sans dépendre uniquement de la couleur | Dessin présent dans LaneSpectrum.qml lorsque muted est vrai. |
| Vumètres avec crête et forme d’onde min/max | Montrer niveaux et enveloppe dans peu de place | L’étude initiale les identifiait comme déjà présents dans SCMixer ; aucune nouvelle reprise annoncée. |
| Palette commune, potentiomètres et libellés compacts | Hiérarchiser les valeurs et les gestes | Références à comparer aux composants existants ; aucune nouvelle refonte validée ici. |
| Couloirs et courbes des instruments | Organiser les familles de paramètres et montrer leur effet | Piste pour l’égaliseur ; ni tags ni nouveau traitement multibande décidés ici. |

### Étude et maquette conservées

- [Étude SIDbase du 9 décembre](propositions-2026-12-09/README.md).
- [Maquette de la colonne Spectre](propositions-2026-12-09/couloirs-colonne-spectre.svg).
- [PR #27 : étude et maquette](https://github.com/timox/SCMixer/pull/27).
- [PR #35 : intégration](https://github.com/timox/SCMixer/pull/35).

![Proposition de colonne Spectre inspirée de SIDbase](propositions-2026-12-09/couloirs-colonne-spectre.svg)

### Sources techniques revérifiées

Les chemins du kit ont changé depuis l’étude : ils sont désormais sous egui-daw/crates/egui-daw/src/.

- [Scopes, spectres et hachures](https://github.com/slaygon/sidbase/blob/d647fd8bd1677ab13739da38b49dbc6b6b715d02/egui-daw/crates/egui-daw/src/scope.rs).
- [Palette](https://github.com/slaygon/sidbase/blob/d647fd8bd1677ab13739da38b49dbc6b6b715d02/egui-daw/crates/egui-daw/src/theme.rs).
- [Potentiomètres et libellés](https://github.com/slaygon/sidbase/blob/d647fd8bd1677ab13739da38b49dbc6b6b715d02/egui-daw/crates/egui-daw/src/knob.rs).
- [Vumètres](https://github.com/slaygon/sidbase/blob/d647fd8bd1677ab13739da38b49dbc6b6b715d02/egui-daw/crates/egui-daw/src/meter.rs).

Le dépôt distingue la licence GPL de SIDbase et la licence MIT du kit egui-daw. Vérifier les licences des fichiers avant une reprise de code. Les travaux SCMixer cités ici déclarent une adaptation des idées, sans copie de code.

## ZestBay

- Dépôt : https://github.com/lemonxah/zestbay
- Révision conservée dans l’étude : b7b6131.
- [Direction graphique validée le 8 décembre](direction-cible-2026-12-08/direction-graphique.md).

Référence pour les surfaces étagées, les bordures, les dimensions en jetons, IBM Plex Sans/Mono, les badges teintés et la distinction entre catégories, signaux et états. Cette direction validée avec l’accent #8fd3dc reste le cadre graphique ; SIDbase la complète pour les représentations audio.

### Maquettes conservées

- [Mixage](direction-cible-2026-12-08/maquettes/01-mixage.png).
- [Couloirs](direction-cible-2026-12-08/maquettes/02-couloirs.png).
- [Page d’un traitement](direction-cible-2026-12-08/maquettes/03-page-etape.png).
- [Comparaison des accents](direction-cible-2026-12-08/maquettes/04-comparaison-accent.png).
- [Source HTML des maquettes](direction-cible-2026-12-08/maquettes/maquettes.html).
- [Index et audit](direction-cible-2026-12-08/README.md).

## Éléments qui semblent avoir disparu

Ces maquettes sont conservées dans le tag v0.2.3. Leur présence ne prouve pas que tous leurs détails sont intégrés ou accessibles dans l’application.

Comparer chaque écart à une capture en notant la version, la vue et les options actives. Dans Traitements, Couloirs est une vue distincte de la vue d’ensemble et sa colonne Spectre est facultative. Vérifier ces sélections avant de conclure à une suppression. L’audit visuel de la version installée reste à faire.

Pour toute nouvelle référence, conserver son URL, sa révision étudiée, ses maquettes et le statut des éléments retenus. Cette page ne valide pas automatiquement une modification de l’interface.


## Catalogue complet des maquettes conservées

Les 18 planches historiques ci-dessous complètent les quatre maquettes de la direction cible et la proposition Spectre. Les noms suivent ceux des fichiers pour retrouver sans ambiguïté chaque variante.

| Planche | Image | Source HTML |
|---|---|---|
| graphbadge-v2-planche | [PNG](../../assets/design-system/maquettes/graphbadge-v2-planche.png) | [HTML](../../assets/design-system/maquettes/graphbadge-v2-planche.html) |
| maquette-1-console | [PNG](../../assets/design-system/maquettes/maquette-1-console.png) | [HTML](../../assets/design-system/maquettes/maquette-1-console.html) |
| maquette-10-couloirs | [PNG](../../assets/design-system/maquettes/maquette-10-couloirs.png) | [HTML](../../assets/design-system/maquettes/maquette-10-couloirs.html) |
| maquette-2-chaine | [PNG](../../assets/design-system/maquettes/maquette-2-chaine.png) | [HTML](../../assets/design-system/maquettes/maquette-2-chaine.html) |
| maquette-3-master | [PNG](../../assets/design-system/maquettes/maquette-3-master.png) | [HTML](../../assets/design-system/maquettes/maquette-3-master.html) |
| maquette-4-graphe-audio | [PNG](../../assets/design-system/maquettes/maquette-4-graphe-audio.png) | [HTML](../../assets/design-system/maquettes/maquette-4-graphe-audio.html) |
| maquette-4bis-graphe-niveau-groupes | [PNG](../../assets/design-system/maquettes/maquette-4bis-graphe-niveau-groupes.png) | [HTML](../../assets/design-system/maquettes/maquette-4bis-graphe-niveau-groupes.html) |
| maquette-4ter-graphe-niveau-noeuds | [PNG](../../assets/design-system/maquettes/maquette-4ter-graphe-niveau-noeuds.png) | [HTML](../../assets/design-system/maquettes/maquette-4ter-graphe-niveau-noeuds.html) |
| maquette-5-effets-vst3 | [PNG](../../assets/design-system/maquettes/maquette-5-effets-vst3.png) | [HTML](../../assets/design-system/maquettes/maquette-5-effets-vst3.html) |
| maquette-5bis-incidents-vst3 | [PNG](../../assets/design-system/maquettes/maquette-5bis-incidents-vst3.png) | [HTML](../../assets/design-system/maquettes/maquette-5bis-incidents-vst3.html) |
| maquette-6-source-paires | [PNG](../../assets/design-system/maquettes/maquette-6-source-paires.png) | [HTML](../../assets/design-system/maquettes/maquette-6-source-paires.html) |
| maquette-7-diagnostic-moteur-journal | [PNG](../../assets/design-system/maquettes/maquette-7-diagnostic-moteur-journal.png) | [HTML](../../assets/design-system/maquettes/maquette-7-diagnostic-moteur-journal.html) |
| maquette-7bis-diagnostic-api | [PNG](../../assets/design-system/maquettes/maquette-7bis-diagnostic-api.png) | [HTML](../../assets/design-system/maquettes/maquette-7bis-diagnostic-api.html) |
| maquette-8-dictionnaire-dsp | [PNG](../../assets/design-system/maquettes/maquette-8-dictionnaire-dsp.png) | [HTML](../../assets/design-system/maquettes/maquette-8-dictionnaire-dsp.html) |
| maquette-8bis-fiche-dsp-aide | [PNG](../../assets/design-system/maquettes/maquette-8bis-fiche-dsp-aide.png) | [HTML](../../assets/design-system/maquettes/maquette-8bis-fiche-dsp-aide.html) |
| maquette-8quater-fiche-dsp-graphe | [PNG](../../assets/design-system/maquettes/maquette-8quater-fiche-dsp-graphe.png) | [HTML](../../assets/design-system/maquettes/maquette-8quater-fiche-dsp-graphe.html) |
| maquette-8ter-fiche-dsp-variantes | [PNG](../../assets/design-system/maquettes/maquette-8ter-fiche-dsp-variantes.png) | [HTML](../../assets/design-system/maquettes/maquette-8ter-fiche-dsp-variantes.html) |
| maquette-9-mesures | [PNG](../../assets/design-system/maquettes/maquette-9-mesures.png) | [HTML](../../assets/design-system/maquettes/maquette-9-mesures.html) |

Autres archives : [rendus du design system](../../assets/design-system/rendus/), [composants et leurs aperçus](../../assets/design-system/design-system/components/), [maquettes des espaces](../maquettes/espaces/README.md), [ancienne maquette Qt](../maquettes/qt-desktop/Maquette.qml), [maquette du graphe VST3](../vst3/maquette-graphe.md).

[Vérification de la refonte et correctifs du 11 décembre](verification-refonte-2026-12-11.md).
