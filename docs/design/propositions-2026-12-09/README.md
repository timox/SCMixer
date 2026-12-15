# Maquette de la colonne Spectre dans les couloirs

Cette étude du 9 décembre 2026 illustre le choix initial de placer un spectre en fin de couloir. L’application permet aussi de mesurer le signal sur une connexion, notamment à l’entrée d’une bande. Voir le [guide des couloirs](../../guide-couloirs.md) pour le parcours actuel.

**Inspiration.** [slaygon/sidbase](https://github.com/slaygon/sidbase), éditeur musical C64 en Rust/egui (GPL-2.0+, kit de widgets `egui-daw` sous MIT). Sa vue principale place, au bout de chaque piste, le spectre de cette voix (`editor/sidcore/src/spectrum.rs`, `egui-daw/src/scope.rs`). Une voix coupée y est couverte d'une hachure (`mute_hatch`). Aucun code n'est repris.

Maquette : [`couloirs-colonne-spectre.svg`](couloirs-colonne-spectre.svg). Elle reprend les jetons de `tokens-cible.json` et les cotes de `couloirs.md` (en-tête de 176 px, colonne Sortie de 96 px, couleurs de bande du § 5).
