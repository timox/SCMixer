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
