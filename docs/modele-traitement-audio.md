# Trajet du signal dans SCMixer

Le couloir contient les étapes dans l’ordre du signal. Le déplacement visuel d’une carte laisse cet ordre intact. Pour connaître les étapes présentes, leurs réglages et leurs destinations dans la session ouverte, consultez **Traitements** ou `GET /api/lanes`.

## Étapes natives

L’[ordre de référence du moteur](../engine/src/contract/chains.js) sert à créer les couloirs. La session précise les étapes insérées, leur ordre et leur état.

- **Source** — entrée, lissage, compresseur d’entrée, égaliseur, passe-haut, passe-bas, transposition, compresseur multibande et mix.
- **Master et Cue** — passe-haut infragrave, passe-haut latéral, égaliseur, mix, écrêteur, compresseur et limiteur.

L’égaliseur et les deux filtres d’une source se commandent séparément. Contourner l’égaliseur laisse les filtres dans leur état courant. Masquer une carte change uniquement son affichage.

## Bandes et points de mesure

Le répartiteur envoie chaque bande dans son propre couloir. Les traitements de la bande précèdent la somme qui rejoint le couloir parent. Une mesure placée dans la bande lit son signal local. Après la somme, elle lit le signal recombiné.

[Suivre une session Renoise en images](guide-couloirs.md) · [Insérer un effet VST3](vst3/README.md) · [Consulter le contrat du moteur](../engine/openapi.yaml)
