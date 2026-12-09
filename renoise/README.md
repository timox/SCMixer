# Intégration Renoise × SuperCollider

## Décision

Un outil Renoise (`.xrnx`) ne peut pas contenir ni héberger l'interpréteur
SuperCollider `sclang`. Les outils Renoise sont des extensions Lua ; l'API peut
lire/écrire des fichiers et lancer un programme externe, mais elle n'expose pas
de moteur audio ni de pont C/C++ pour intégrer `sclang` dans le processus de
Renoise.

Un pont externe reste la façon la plus courte de faire jouer des SynthDefs SC,
mais il n'est **pas** l'équivalent d'un VST. Si l'objectif prioritaire est un
instrument ou effet natif dans Renoise (insertion dans une piste, paramètres
automatisables, compensation de latence et rendu), la cible doit être un
**VST3**.

Deux produits distincts sont donc possibles :

1. **Pont SC externe** :

   ```text
   Renoise (patterns et MIDI) -- MIDI --> sclang -- OSC --> scsynth
   Renoise <---- audio via TimoxVasio / ASIO ---- scsynth
                    ^
                    |
          outil Renoise Lua (.xrnx) : démarrage, état, contrôles OSC
   ```

2. **VST3 natif** (recommandé pour l'objectif « comme un VST ») :

   ```text
   Renoise -- MIDI + blocs audio --> VST3 SCMixer / instrument --> sortie piste
   ```

Le VST3 exécute son DSP dans le callback audio de Renoise. Il ne démarre pas
`sclang`, ne passe pas par OSC et n'utilise pas TimoxVasio : le DAW lui fournit
directement les blocs audio, l'horloge et les événements MIDI.

La première voie réutilise l'architecture déjà éprouvée de ce dépôt : le moteur
sépare `sclang` de `scsynth`, les pilote par OSC et utilise TimoxVasio pour le
routage audio. La seconde réutilise les **algorithmes** (filtres, compresseur,
limiteur, égaliseur), mais doit les porter dans un DSP VST3. `engine/sc/graph.scd`
est une console de mixage d'entrées physiques : ce n'est ni une banque
d'instruments Renoise ni du code à copier dans un Tool Lua ou un VST.

## Ce que SCMixer apporte à un VST3

Le projet actuel donne la structure à conserver, avec des équivalents adaptés
au modèle de plug-in :

| SCMixer | VST3 Renoise | Règle à conserver |
| --- | --- | --- |
| `engine/sc/source-defs.scd` et `graph.scd` | noyau DSP et gestion des voix | topologie du signal explicite, étage par étage |
| `engine/src/contract/` | définition unique des paramètres VST3 | bornes, défauts, unités et conversions centralisés |
| `session-store.js` et `preset-store.js` | état VST3 sérialisé par l'hôte | restaurer seulement les paramètres validés |
| commandes `/n_set` et changements de SynthDef | changements de paramètres / reconstruction hors callback | séparer paramètres continus et paramètres structurels |
| tests SC et mesures de `wireBufs` | tests DSP hors ligne et charge par bloc | mesurer les limites réelles au lieu de les deviner |

`graph.scd` identifie déjà deux catégories utiles : les contrôles continus
(gain, fréquence, seuil, attaque…) et les valeurs structurelles qui demandent
de recréer un nœud (`PitchShift.windowSize`, `Limiter.dur`). Dans un VST3, les
premiers sont lissés dans le traitement audio ; les seconds préparent un nouvel
état hors du callback puis le rendent actif de façon sûre. Aucun chargement de
fichier, OSC, verrou bloquant ou allocation mémoire ne doit avoir lieu pendant
le traitement d'un bloc audio.

La première extraction ne doit pas tenter de porter la console entière. Le
meilleur candidat est un seul effet stéréo existant — compresseur, EQ trois
bandes ou limiteur — parce que sa chaîne et ses paramètres sont déjà définis et
testés ici. Après validation du format VST3, un instrument pulsar peut suivre,
en reprenant les recettes de *Musical Design in SuperCollider* comme design
sonore plutôt que comme code embarqué.

## Ce que Renoise peut faire

- Fournir le panneau de contrôle dans un Tool Lua, le distribuer comme `.xrnx`
  et mémoriser ses préférences.
- Lancer ou arrêter un pont externe installé localement (`os.execute`), puis
  lui envoyer/recevoir des commandes OSC.
- Séquencer des instruments SC par un port MIDI virtuel. C'est le chemin à
  faible latence : chaque instrument Renoise cible un instrument MIDI externe,
  et `sclang` transforme note, vélocité, pitch bend et CC en événements SC.
- Régler les paramètres non temps-réel (chargement de preset, choix de synth,
  affichage de l'état) par OSC.

Le `app_idle_observable` de Renoise n'est pas une horloge audio ; il ne doit
pas servir à déclencher les notes ou à automatiser à la résolution du tracker.

## Pourquoi ne pas embarquer l'interpréteur SC dans le VST3

`sclang` compile, alloue, charge des classes et dialogue en OSC avec le serveur
audio. Ces opérations ne sont pas acceptables dans le thread audio strict d'un
VST3. `scsynth` est lui-même un serveur audio séparé : faire transiter chaque
bloc entre Renoise et ce processus créerait une synchronisation, une latence et
un mécanisme de récupération de panne à réinventer, sans être un plug-in
fiable. Lier les bibliothèques GPL de SuperCollider dans un VST distribué pose
aussi une question de licence à valider avant toute distribution.

Le bon équivalent VST n'est donc pas un interpréteur SC intégré : c'est un
portage ciblé de chaque design sonore vers un moteur DSP temps-réel (C++ VST3
ou Faust générant un VST3). Les exemples SC servent de spécification sonore et
de prototype rapide ; le VST reçoit une liste finie de paramètres, MIDI et
audio, jamais du code `.sc` arbitraire.

## Références directes à évaluer, sans les adopter telles quelles

- [HyperCollider](https://github.com/rjungemann/hypercollider) est une branche
  WebAssembly de SuperCollider : `hclang` et `hcsynth` existent en WASM, et un
  hôte natif WAMR est en cours. Cela rend envisageable un runtime SC compact
  dans un VST3, mais le dépôt ne produit pas de VST3 et documente encore des
  défauts bloquants (notamment un décalage de fréquence dans son pipeline et
  une compilation AOT instable du langage). Il est GPL-3.0.
- [PluginCollider](https://github.com/asb2m10/plugincollider) est le précédent
  le plus proche : un `scsynth` intégré à un VST3, pilotable par OSC et capable
  de charger des SynthDefs compilées. Il prouve la faisabilité, mais signale
  lui-même une contrainte de taille de buffer puissance de deux, des problèmes
  de logs pour plusieurs instances et des tâches MIDI/horodatage inachevées.
  Il est également GPL-3.0.

Conclusion : une branche expérimentale GPL peut explorer le concept
« interpréteur SC dans VST3 », idéalement à partir de ces deux références. Le
VST3 SCMixer utilisable au quotidien reste plus sûr comme DSP natif, ou comme
intégration dérivée de PluginCollider après validation stricte dans Renoise.

## Ce que Renoise ne peut pas faire ici

- Interpréter du code `.sc` dans un Tool Lua.
- Héberger `scsynth` comme un effet/instrument audio dans le graphe Renoise.
- Garantir un rendu hors ligne ou une compensation de latence d'un processus
  audio externe comme le ferait un VST3.

Un véritable plug-in instrument/effet Renoise demande donc un binaire VST3
natif, avec son propre moteur temps-réel ; ce n'est pas une évolution de
`sclang` mais un nouveau module DSP.

## Ce que SuperCollider compile réellement

Un `SynthDef` SC est compilé par `sclang` en un fichier binaire `.scsyndef` :
une description de graphe d'UGens que **`scsynth`** sait charger et exécuter.
Ce n'est pas du code machine VST3, ni du C++ exportable dans Renoise. Un UGen
personnalisé peut bien être compilé en bibliothèque C++ (`.dll` sous Windows),
mais cette bibliothèque suit l'ABI de `scsynth` et reste inutilisable telle
quelle par un hôte VST3.

Pour un compresseur, EQ ou distorsion unique, deux voies restent donc valides :

1. charger un `.scsyndef` dans le `scsynth` embarqué d'un wrapper type
   PluginCollider ;
2. porter le graphe SC vers un DSP VST3 natif, ce qui est la voie plus légère
   et la plus fiable pour un seul effet.

## Contraintes non négociables d'un VST3

| Contrainte | Conséquence pour ce projet |
| --- | --- |
| Traitement temps-réel | Dans `process`, pas d'allocation/libération, fichier, réseau, lancement de processus, UI ni verrou bloquant. Préallouer les voix, délais et buffers à l'activation. |
| Blocs variables | Traiter de 1 à `maxSamplesPerBlock`, à la fréquence fournie par l'hôte ; ne jamais supposer 44,1/48 kHz, 512 échantillons ou des buffers d'entrée/sortie distincts. |
| Cycle de vie de l'hôte | Préparer hors traitement, réinitialiser dans `setProcessing(true)`, accepter les arrêts/reprises sans appel `process` entre les deux. |
| Threads séparés | DSP et interface ne partagent pas d'état mutable directement. Le vumètre passe par une file non bloquante ou le mécanisme VST3, jamais par un mutex pris dans l'audio. |
| Paramètres et automation | Exposer des paramètres stables, normalisés de 0 à 1, avec conversions centralisées. Appliquer les points d'automation à leur offset dans le bloc, pas seulement une valeur par bloc. |
| MIDI et polyphonie | Gérer note-on, note-off, vélocité, plusieurs notes identiques, changement de fréquence d'échantillonnage, all-notes-off et fin de queue sonore. |
| Latence | Tout tampon qui ajoute un délai (look-ahead, granularité, convolution) doit déclarer son nombre d'échantillons de latence et notifier l'hôte lors d'un changement. |
| État/presets | Sérialiser une version du DSP et les paramètres validés ; ne jamais dépendre d'un chemin de fichier ou de `session.json` pour rouvrir un morceau. |
| Entrées/sorties | Déclarer strictement instrument stéréo **ou** effet stéréo avant d'ajouter du side-chain ou du multicanal. Les bus inactifs et les buffers nuls sont des cas valides. |
| Interface | L'éditeur est optionnel pour la première version : les paramètres exposés suffisent à Renoise. Si une interface est ajoutée, elle doit uniquement demander des changements au contrôleur VST3. |
| Compatibilité | Commencer par Windows x64, la cible réelle de SCMixer ; macOS/Linux impliquent des builds, bundles et validations séparés. |

Les exigences VST3 appuient ces règles : `process` peut tourner sur le thread
audio et doit éviter les allocations ; l'hôte livre paramètres et automation
dans chaque appel de traitement, peut fournir des blocs de taille variable et
peut appeler `process` uniquement pour purger des changements de paramètres.
Les états DSP et interface sont restaurés séparément par l'hôte.

## Validation minimale avant de parler de plug-in utilisable

1. Le validateur du SDK VST3 accepte le binaire.
2. Renoise détecte le `.vst3` installé dans son emplacement VST3 normal.
3. Note MIDI, note-off, polyphonie et changement de projet ne plantent ni ne
   produisent de clic.
4. Automation écrite par Renoise modifie le DSP au bon endroit dans le bloc.
5. Sauvegarde/rechargement et rendu Renoise redonnent le même résultat.
6. La consommation CPU et l'absence de décrochage sont vérifiées à la taille de
   buffer la plus petite visée.

## Première cible minimale

`SCMixer EQ3` est un **VST3 effet** stéréo, avec plateau grave, cloche médium
et plateau aigu. Il reprend la topologie et les réglages neutres de l'EQ
SCMixer, mais traite les buffers audio directement dans le DAW. Ses dix
paramètres (bypass, gain/fréquence/pente par bande) sont automatisables et son
état est sauvegardé dans le projet Renoise.

Le pont SC externe peut être réalisé ensuite comme laboratoire de SynthDefs et
de routage TimoxVasio ; il devra alors utiliser une paire ASIO dédiée plutôt
que le bus Master de SCMixer.

## Découpage lorsque cette cible est validée

1. `renoise/eq3/` : projet VST3, DSP de l'EQ stéréo, validation SDK et test
   indépendant.
2. `renoise/bridge/` (facultatif ensuite) : script `sclang` autonome,
   SynthDefs et protocole OSC pour l'expérimentation SC.
3. `renoise/SCMixerRenoise.xrnx/` (facultatif ensuite) : Tool Lua limité au
   lancement et aux contrôles du pont.
4. Test de validation : automation, sauvegarde/rechargement et rendu de l'EQ
   dans Renoise.

Ce dépôt référencé est une collection d'exemples SuperCollider (pulsar, FM,
wavetable, réverbération, granularité et MIDI). Il est une bonne source de
recettes sonores, mais son dépôt ne publie pas de licence visible : ne pas
copier ses fichiers dans un produit distribué sans obtenir l'autorisation de
l'auteur ou clarifier la licence.

## Sources consultées

- [Renoise Lua Scripting API](https://renoise.github.io/xrnx/API/) — les Tools
  sont en Lua et l'API permet l'exécution externe.
- [Manuel Renoise : OSC](https://tutorials.renoise.com/wiki/Open_Sound_Control)
  — Renoise peut être serveur OSC ou utiliser l'API Lua pour un protocole OSC
  personnalisé ; il prend aussi en charge les notes MIDI/OSC.
- [Musical Design in SuperCollider](https://github.com/alikthename/Musical-Design-in-Supercollider)
  — répertoire d'exemples SC, incluant synthèse, granularité et synchronisation
  avec une DAW.
- [Manuel Renoise : plug-ins](https://tutorials.renoise.com/wiki/Plugin) —
  Renoise charge les instruments et effets externes, avec GUI et routage audio.
- [Préférences Renoise](https://tutorials.renoise.com/wiki/Preferences) — VST3
  est pris en charge sous Windows, macOS et Linux.
