# Qualification des objections #389

Base intégrée : PR #390, e0ac948ec24c33239a40b7d4fe4eb1601517a17a.
Les trois PR sont empilées : #390 -> #389 -> #388 -> main.

| Objection | Autorité / réutilisation | Preuve |
|---|---|---|
| Exposition publique | MaquetteInstances et MixerPreview de #390 ; PUT circuit/public-interface, y compris liste vide. Aucun éditeur supplémentaire. | Test natif existant de l'atelier par instance ; CI requise. |
| Événements | CircuitSupervisor -> routes presets -> models.changed ; le même document canonique sert à la réponse et à l'événement. CircuitObjectEditor applique les événements, jamais la réponse d'une commande. | Test API des événements de couloir et test QML de mutation locale/externe, réponse avant/après événement. L'échéance unique expose un événement absent, sans rejeu ni lecture automatique. |
| Wet/Dry | wetDryControls de portable-graph ; aucune nouvelle loi de mélange. | Exercice Swagger existant vérifie la définition du paramètre et la modification par instance. |
| Fiche DSP | DspDictionary.stepDescriptor extrait de LaneView, DspSheetButton partagé. La définition ne transporte pas les réglages d'instance. | Tests de dictionnaire, de stabilité de définition et qualification Qt. |
| Compilation VST3 | portable/compile_options.py ; commandes Faust réelles, empreintes des fichiers générés, versions détectées ; commandes CL/link des journaux MSBuild, record joint à l'artefact et empreinte en provenance. | Test de lecture des journaux et workflow VST3 Windows, Validator et tests natifs requis. |

Aucun changement de DSP, protection audio, seuil ni contrat de routage. Pas de nouvelle ressource, cache ou moteur.
Contrôle graphique : correction locale de l'inspecteur existant, thèmes et composants inchangés ; aucune refonte. Les tests natifs Windows et essais manuels restent à exécuter au SHA soumis.

## Revue complémentaire #390

- Exposition : la réponse HTTP confirme seulement la révision attendue. Le Studio applique `models.changed.circuit` et conserve la maquette locale ; l’échéance unique (5 s, après réponse) signale l’événement absent sans relecture ni rejeu. Le test Qt existant vérifie la réponse avant événement.
- Fabrication : le nombre de définitions du graphe canonique est enregistré et les sorties primaires Faust sont contrôlées ; zéro invocation est valide pour zéro définition. Les commandes natives restent obligatoires.
- Standalone : la brique explicite `file-player` désigne `(laneId, opId)`. Elle déplace le widget FilePlayer/LinkPlayer déjà créé pour cette opération ; aucune nouvelle lecture ou chemin DSP. Le contrat refuse l’absence ou le doublon d’un lecteur en présentation explicite. Le Studio permet de placer les lecteurs existants, source ou insertion, y compris dans un groupe. Les maquettes historiques par famille sont inchangées.

Les essais API et Python locaux couvrent le contrat et le cas de routage seul. Qt et le VST3 distribué nécessitent la CI native au nouveau SHA ; les essais matériels audio restent distincts.
