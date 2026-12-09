# SCMixer — captures pour Claude Design

- Version installée : **0.1.43.3** (`C:\Program Files\SCMixer\engine\release.txt`), application `C:\Program Files\SCMixer\desktop\scmixer.exe` (Qt 6 / QML, style Basic).
- Date : 7 décembre 2026, Windows 11, mise à l'échelle 125 %.
- Toutes les images font 1800 × 1075 px : la zone cliente de la fenêtre (1440 × 860 en unités logiques), sans barre de titre, barre des tâches ni autre fenêtre.
- Méthode : les captures « par panneau » (routage, API, vue Master, pages d'étage) viennent du mode intégré `scmixer.exe --capture <dossier>` (`grabWindow`). Les autres ont été faites sur l'application lancée normalement, avec une navigation UI Automation et `PrintWindow`.
- Session capturée : 5 sources (vlc, mixxx, firefoxwasapi, renoise910, traktor), sorties Master 1/2 et Cue 3/4. Aucun son ne passait : les vu-mètres restent au repos, même moteur en marche.
- Onglets du haut (familles) : Mixage, Traitements, Dictionnaire DSP, Mesures, Session, Diagnostic, Effets VST3. Boutons « + » (créer un espace) et « Panneaux ▾ ».

## Moteur arrêté

| Fichier | Contenu |
|---|---|
| 01-mixage-arrete.png | Mixage : console de 5 tranches (fader, vu-mètre, balance, envoi Cue, Coupure, Traitements) et sorties Master et Cue ; scsynth en orange dans la barre d'état |
| 02-traitements-arrete.png | Traitements, vue d'ensemble : étages actifs ou inactifs de Master, Cue et de chaque source, avec la mention « Moteur hors service · états enregistrés » |
| 03-traitements-couloir-vlc-arrete.png | Traitements › Couloirs › vlc : chaîne d'étages en ligne, sorties Master et Cue, inspecteur à droite |
| 04-traitements-graphe-audio-arrete.png | Traitements › Graphe audio : dernier relevé de l'arbre SC (moteur arrêté), graphe des nœuds et bus, inspecteur |
| 05-dictionnaire-dsp-arrete.png | Dictionnaire DSP : liste des 42 étages, fiche de l'étage (fonctions SC, arguments) et code SynthDef |
| 06-mesures-arrete.png | Mesures par chaîne : onde avant/après, réponse en fréquence et spectre Master, avec « Disponible quand le moteur tourne » |
| 07-mesures-vue-master-arrete.png | Mesures › Vue Master : chaîne Master, analyseur, courbes du limiteur et du compresseur |
| 08-session-arrete.png | Session : presets (nom, Enregistrer, Appliquer/Supprimer) et panneau Enregistrement |
| 09-diagnostic-arrete.png | Diagnostic › Moteur et journal : état « Arrêté », paramètres audio, mesures du moteur, journal filtrable |
| 10-diagnostic-api-arrete.png | Diagnostic › API : liste des routes de l'API SCMixer et détail d'une route |
| 11-effets-vst3-arrete.png | Effets VST3 : catalogue de 263 effets (onglets Effets, Dossiers, Liste noire, Incidents) et inserts par source (« Démarrer le moteur pour insérer un effet ») |
| 12-routage-arrete.png | Panneau Routage seul (vue par panneau) : affectation des entrées et des sorties |
| 13-traitements-source-egaliseur-arrete.png | Page d'étage Égaliseur de vlc : courbe indisponible moteur arrêté, bandes et boutons rotatifs |
| 14-traitements-master-limiteur-arrete.png | Page d'étage Limiteur de Master : courbe de transfert et réglages |

## Moteur en marche (scsynth 48 kHz, TimoxVasio relié)

| Fichier | Contenu |
|---|---|
| 15-mixage-en-marche.png | Mixage : console et sorties, scsynth en vert « 48 kHz » |
| 16-traitements-en-marche.png | Traitements, vue d'ensemble des étages |
| 17-traitements-couloirs-en-marche.png | Traitements › Couloirs : liste des couloirs (sources, Master, Cue) avec nombre d'étapes et destinations |
| 18-traitements-couloir-vlc-en-marche.png | Couloir vlc : chaîne d'exécution, avec un insert VST3 (bx_bluechorus2) et des étages contournés |
| 19-traitements-couloir-bibliotheque-en-marche.png | Couloir vlc avec la bibliothèque d'étages et d'effets ouverte à gauche |
| 20-traitements-graphe-audio-en-marche.png | Graphe audio en direct : arbre SC à gauche, groupes et nœuds reliés par bus, avec Circuits actifs |
| 21-traitements-graphe-groupes-en-marche.png | Graphe audio, vue Groupes : un bloc par source et les bus partagés |
| 22-traitements-graphe-noeuds-en-marche.png | Graphe audio, vue Nœuds : nœuds compacts sans détail des bus |
| 23-traitements-graphe-detail-en-marche.png | Graphe audio, vue Détail : nœuds avec ID, SynthDef et bus lus/écrits |
| 24-traitements-graphe-selection-en-marche.png | Nœud « Plugin VST3 » sélectionné : fil d'Ariane et inspecteur (sonde avant/après, bus, position dans SC) |
| 25-traitements-graphe-menu-contextuel-en-marche.png | Menu contextuel d'un nœud du graphe (une seule entrée grisée, « Déplacer… ») |
| 26-traitements-source-entree-en-marche.png | Page d'étage Entrée (vlc) : gain d'entrée |
| 27-traitements-source-lissage-en-marche.png | Page d'étage Lissage de l'onde |
| 28-traitements-source-compresseur-entree-en-marche.png | Compresseur d'entrée : courbe de transfert et réglages |
| 29-traitements-source-egaliseur-en-marche.png | Égaliseur de source : courbe de réponse avec ses poignées et des bandes paramétriques |
| 30-traitements-source-egaliseur-fiche-en-marche.png | Égaliseur de source avec la fiche DSP ouverte à droite |
| 31-traitements-source-transposition-en-marche.png | Page d'étage Transposition |
| 32-traitements-source-multibande-en-marche.png | Compresseur multibande : répartition en 3 bandes et 3 courbes de transfert |
| 33-traitements-source-mix-en-marche.png | Page d'étage Mix (volume, balance, Splay, envoi Cue) |
| 34-traitements-master-passe-haut-infra-en-marche.png | Master › Passe-haut infra : réponse en fréquence |
| 35-traitements-master-passe-haut-lateral-en-marche.png | Master › Passe-haut latéral |
| 36-traitements-master-egaliseur-en-marche.png | Master › Égaliseur (courbe et bandes) |
| 37-traitements-master-volume-en-marche.png | Master › Volume |
| 38-traitements-master-ecreteur-en-marche.png | Master › Écrêteur : courbe de transfert |
| 39-traitements-master-compresseur-en-marche.png | Master › Compresseur |
| 40-traitements-master-limiteur-en-marche.png | Master › Limiteur |
| 41-dictionnaire-dsp-en-marche.png | Dictionnaire DSP, étage Égaliseur |
| 42-mesures-en-marche.png | Mesures par chaîne : boutons « Afficher l'onde » et « Démarrer l'analyse » proposés (non cliqués) |
| 43-mesures-vue-master-en-marche.png | Mesures › Vue Master avec valeurs de sortie |
| 44-session-en-marche.png | Session : presets et enregistrement (« Enregistrement Master : arrêté ») |
| 45-diagnostic-en-marche.png | Diagnostic : moteur « En marche », mesures CPU et journal du démarrage, erreurs surlignées en rouge |
| 46-diagnostic-api-en-marche.png | Diagnostic › API |
| 47-effets-vst3-en-marche.png | Effets VST3 : catalogue et inserts de vlc (un insert bx_bluechorus2 actif) |
| 48-routage-en-marche.png | Panneau Routage seul |
| 49-dialogue-nouvelle-source-en-marche.png | Dialogue « Nouvelle source » : nom, paires d'entrée, carte des 256 entrées TimoxVasio (fermé par Annuler) |
| 50-dialogue-modifier-source-en-marche.png | Dialogue « Modifier la source » (vlc), avec « Supprimer la source… » (fermé par Annuler) |
| 51-dictionnaire-dsp-etage-mix-en-marche.png | Fiche DSP ouverte depuis la console : Dictionnaire DSP sur l'étage Mix |
| 52-menu-panneaux-en-marche.png | Menu « Panneaux ▾ » de l'onglet Mixage (Console, Routage, Sorties) |
| 53-dialogue-creer-espace-en-marche.png | Dialogue « Créer un espace » : nom et choix des panneaux (fermé par Annuler) |
| 54-dialogue-destinations-couloir-en-marche.png | Fenêtre « Destinations · vlc » : Master/Cue, dB, Muet (fermée par Cancel) |

## Non capturé

- Signal audio réel : aucune source ne jouait, donc les vu-mètres, l'onde et le spectre restent vides ou au repos.
- « Démarrer l'analyse », « Afficher l'onde », PANIC, « Tout réinitialiser », Appliquer un preset, enregistrement, « Nouveau couloir… », « Analyser les dossiers », ajout d'un insert VST3 : non déclenchés, car ils agissent sur le moteur ou sur l'état enregistré.
- Panneaux détachés en fenêtre flottante (↗) : non ouverts, pour ne pas modifier la disposition enregistrée.
- Menus contextuels de la console : le clic droit sur une tranche n'ouvre aucun menu.
