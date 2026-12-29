# Lecteur Link Audio — composant commun et intégration Studio

## Corrections de revue du 30 décembre 2026

Le test de paquet conserve le gel déclaré par le modèle : une grille gelée
vérifie Apply désactivé ; une grille éditable exerce les changements et le reçu
indique explicitement si ce parcours a été exécuté. Aucun dégel implicite.

Après une application graphique effective, FaustFiles::consume réutilise
Surface::valuesEdited et FaustControls::edited pour notifier les contrôleurs
MIDI/OSC des seuls paramètres modifiés, en plus du rafraîchissement local.
Le test du paquet observe ce callback et vérifie aussi son absence pour une
application inchangée. Référence locale : MixerSurface::notifyEdited et
FaustControls::edited, main@9ef67c30d7efee0b2c8e5cdfc3f2681f72a6d34e.
La qualification du paquet doit encore être acquise sur cette correction.

## Corrections de revue du 29 décembre 2026

Les quatre cas suivants partagent l'état réel du lecteur. `observeGridControls`
évalue le bloc de contrôle Faust uniquement lorsqu'une proposition peut modifier
la grille retenue ; les observations de Faust restent l'autorité, sans grille
recalculée en C++. Cette voie unique invalide le lancement pour les modifications
graphiques comme pour les contrôles de console. Une proposition ignorée par le
gel ne suspend pas la lecture. Le banc modifie le premier beat depuis les valeurs
de console pendant un départ armé et vérifie le refus de cette ancienne échéance.

La quantification cesse après le premier échantillon engagé : une proposition de
nouveau repère Link ne recrée pas un compte à rebours pendant la lecture. La
fin naturelle indépendante permet aussi d'activer la synchronisation même si
l'ancienne commande de lecture vaut encore 1. Le banc couvre ces deux transitions.

La qualification du paquet vérifie la lecture observée et la finitude des
sorties, sans imposer une amplitude finale non nulle à un modèle volontairement
muet. Son montage de test active les commandes de mute exposées. Le test écrit
`link-player-test.json` après ses assertions, et `build.py` exige ce reçu pour
ne plus assimiler une option ignorée à une exécution du sous-test Link.

Rectification de qualification : les paquets 52626262443 et 52628479229 ont
compilé `testLinkFile` sans passer son option d'exécution. Ils ne prouvent donc
pas le chargement PCM par `FaustFiles`, les observations bidirectionnelles ni
le refus du calage enregistré incompatible. `build.py` passe désormais
`--test-link-file` une fois, sur le premier profil CPU d'un modèle Link. Les
fils correspondants restent ouverts jusqu'à une réussite réelle de cette
commande. Les tests Qt et Faust/SDK exécutés séparément restent valides.

La revue suivante traite deux refus terminaux. Le loader de `FaustFiles` n'est
démarré qu'après validation de toutes les entrées enregistrées. Une exception
de démarrage libère ainsi les ressources engagées ; `main` journalise et affiche
la cause avec le chemin du fichier de calage, puis termine avec le code 42.
Aucun calage par défaut ni effacement du fichier enregistré n'est substitué.
Le test du paquet construit un modèle à BPM fixé et vérifie le refus d'un
calage enregistré incompatible sans destruction d'un QThread actif.

`LinkFilePlayer::process` refuse un lancement dont le premier échantillon
représentable après l'échéance SDK est antérieur au bloc de rendu. Le
lecteur reste en pause, signale le refus et exige une nouvelle commande explicite,
sans avancer le fichier pour masquer le retard ni décaler automatiquement le
départ au beat suivant. Le banc compilé couvre ce refus, l'absence de rejeu et
la nouvelle demande explicite ; les références SDK restent celles ci-dessous.

L'arrondi vers le premier échantillon représentable autorise un départ armé
entre le dernier échantillon d'un bloc et le premier du suivant. Ce n'est pas
une nouvelle tentative ni un recalage au beat suivant : le décalage d'arrondi
reste inférieur à une trame. L'engagement du lancement est distinct de l'activité
audio pour ne pas confondre une fin naturelle de fichier avec un départ manqué.
Le banc exerce une échéance à +1330 µs sur un bloc de 64 trames à 48 kHz,
le bloc contigu à +1333 µs, puis une lecture jusqu'à sa fin naturelle.

La seconde revue ajoute l'observation inverse : `Surface::valuesEdited` transmet
les changements de BPM, premier beat et gel à l'éditeur déjà ouvert. Sans
brouillon, celui-ci suit les valeurs acceptées ; avec un brouillon, l'application
est invalidée explicitement jusqu'à une nouvelle ouverture, sans écrasement du
réglage récent ni remise à niveau automatique. `FileResources::begin` refuse
aussi une commande dont les valeurs de départ ont changé avant le bloc audio.
Le test Qt couvre le dégel et le conflit de brouillon ; le banc compilé couvre
le refus sans écriture ; le paquet Link exerce les deux sens d'observation.

Le run 52623773466 a révélé une capture de variable invalide dans le constructeur
de `FaustFiles`. Le paramètre de surface est renommé pour que les callbacks
référencent sans ambiguïté le membre détenu par l'objet. La qualification de
ce correctif exige un nouveau paquet ; le précédent run n'est pas présenté
comme réussi.

Le lecteur et la fiche restent en Qt Widgets, conformément au choix utilisateur.
`BeatGridEditor::setReference` présente le contrat `filePlayerSheet` existant
(`engine/src/contract/file-player.js`) et son code Faust, incorporés par `build.py`
dans les sources générées `Model.h`. Aucun QML ni nouvelle dépendance.
Les paramètres fixés par le modèle restent non modifiables ; un champ fixé est
conservé exactement quand l'autre change. Les grilles enregistrées incompatibles
avec ces constantes sont refusées explicitement.

`FileResources::begin` distingue désormais une modification de grille effective
d'une demande inchangée. Seule la première invalide le lancement synchronisé et
déclenche l'enregistrement. `FaustFiles::consume` réutilise les `Binding::refresh`
de la surface pour observer les paramètres acceptés dans les contrôles existants.
`LinkPlayer::fail` affiche la même erreur dans le lecteur et l'éditeur, y compris
après un échec de décodage. La réouverture préserve cette erreur.

Preuves locales : test Qt de la fiche issue du contrat réel, des champs figés et
de la visibilité des erreurs ; banc Faust/Signalsmith/SDK compilé vérifiant que
la grille inchangée conserve la lecture synchronisée. La cohérence des anciens
contrôles est exercée dans le test du paquet Link ; sa nouvelle qualification
Windows reste à lire sur le SHA corrigé.

Le téléchargement du ZIP utilise l'identifiant retourné par
`actions/upload-artifact@v4`, contrat documenté par
[download-artifact v4](https://github.com/actions/download-artifact/tree/v4).
Le run 52618307484 avait construit et publié l'artefact 18186506480, puis échoué
sur sa recherche par nom ; aucune réussite de téléchargement n'est revendiquée
pour ce run. Pas de nouvelle tentative ou de délai ajouté au workflow.

## Grille graphique commune et lecture indépendante · 29 décembre 2026

Périmètre et préalables : extension du portable Qt Widgets issu de la PR #321,
intégrée à `main@9ef67c30`, sans refonte de l'interface Qt Quick desktop. Les
préalables de la refonte QML et ses maquettes ne s'appliquent pas à ce composant.
L'éditeur utilise la palette Qt ; les plages de paramètres viennent des
`graph::Control` générés à partir du contrat moteur, sans seconde définition
de leurs bornes dans l'interface. Les observations suivent les événements audio
existants, sans interrogation périodique ni horloge d'affichage.

Reprise de SCMixer `da547d063525978973edccc7af45e5ba51840444` :
`FilePlayer`, `FaustFiles::load/submit/consume`, `FileResources::begin` et
`LinkFilePlayer::process` restent les propriétaires du décodage, des commandes,
des ressources et du rendu. `BeatGridEditor` dessine une réduction visuelle du
PCM déjà décodé ; elle ne décode ni ne modifie les échantillons audio. Le geste
graphique prépare `gridBpm/gridOffset`, puis l'application explicite utilise le
handoff existant et refuse une grille gelée. Le dernier calage rejoint le
stockage existant des choix du lecteur, pas un second moteur ou une nouvelle
bibliothèque de morceaux.

Ableton/link `fd3cc12552995f16dd91109b4122fd02d8594f9f`,
`Link.hpp::SessionState` et l'intégration `LinkFilePlayer::applyRequests` :
conservation des conversions et transitions programmées officielles. La lecture
indépendante ignore le tempo et le transport musicaux ; le suivi devient une
action explicite sur un lecteur en pause. Aucun second filtre, horloge ou
asservissement continu de phase n'est ajouté. Signalsmith reste le traitement
d'étirement déjà épinglé par `link-file-dependencies.json`.

Mixxx `9e81814bbfa7926c88f89eafcbf2bf8162cae199`,
`src/track/beats.h::tryTranslate/trySetBpm` : distinction du déplacement de la
grille et de sa période. Le lecteur SCMixer possède déjà ces commandes Faust ;
elles sont réutilisées. Le `WaveformView` Qt Quick de SCMixer observe un flux en
direct et ne possède pas de fichier ni de grille éditable ; l'éditeur Qt Widgets
dessine les extrema du Soundfile existant via QPainter, sans autre moteur audio.

Le lancement commun consomme le reçu du même paquet (`linkPlayer.version=1`,
SHA-256 de l'exécutable et des DLL DSP associées). Les tests du widget, du handoff, du mode indépendant
et les qualifications du paquet doivent porter sur le head final. Une
qualification matérielle de phase et de délai DAC n'est pas revendiquée.

Quantification : même SDK, `include/ableton/link/Phase.hpp::nextPhaseMatch`,
`Link.hpp::SessionState` et
`examples/linkaudio/AudioEngine.ipp::renderMetronomeIntoBuffer`. Le temps de
commande `timeForIsPlaying()` n'est pas à lui seul un départ quantifié. La
position Faust et son repère donnent le beat du fichier ; le helper SDK trouve
la prochaine phase correspondante, puis `timeAtBeat` place le départ dans le
bloc. Le même snapshot sert au rendu et à `Send::process`. Aucun algorithme de
quantification ou horloge parallèle n'est réimplémenté. Le quantum existant
reste de quatre beats ; une signature rythmique n'en est pas déduite.

Une édition de grille ou un seek suspend une lecture synchronisée et invalide
son lancement en cours, avec un motif visible ; une nouvelle demande explicite
est nécessaire. Un fichier remplacé reste en pause jusqu'à un nouveau départ.
Le transport partagé, l'attente de phase et la lecture effective sont distincts.
Le test SDK couvre une tête de fichier à -0,25 beat et un départ calculé à
1 875 000 µs pour un transport demandé à 100 000 µs, à 120 BPM. Le banc PCM
vérifie l'absence de son avant le départ et le rendu après sa frontière.

Les tests locaux n'incluent pas la lecture matérielle, le délai DAC, la totalité
du plan d'essais Ableton, ni la nouvelle version du lecteur sous Linux. Le
timestamp ASIO reste celui du callback hôte existant ; l'intégration et la
calibration éventuelles de `HostTimeFilter` n'ont pas été réalisées ici.

## Intégration Studio · PR #321

Référence de reprise : `e7f83d87`, base `main@0b8bf50a`. La bibliothèque propose une brique liée à une source fichier Link préexistante. `MixerSurface::fileWidget` possède l’unique lecteur réutilisé dans la tranche ou la page. `FaustFiles` transmet les commandes par le handoff de ressources existant ; les observations Link ne dépendent pas de l’identité d’un fichier chargé. Le choix de couloir conserve l’élément existant. Les contrôles de grille et la fiche API proviennent de `file-player.js` et du même DSP FAUST.

Le manifeste `link-file-dependencies.json`, préparé par `link_sources.py`, fixe les sources et licences pour le générateur et les qualifications Windows/Linux. Le Builder n’en conserve pas une seconde copie. L’ABI `createAudioFramesV4` transmet le timestamp du callback et le décalage de chaque sous-bloc ; aucun temps DAC n’est déduit.

L’export témoin est produit par `node engine/tools/export-portable-link.mjs <fichier> --compact` via les routes et révisions réelles. Il combine lecteur simple et Link sans exporter de chemin musical utilisateur. Le test Qt couvre ajout depuis la bibliothèque, lecteur unique et resélection du couloir. Le `--test` de l’artefact Link exerce les commandes réversibles avant chargement, le chargement PCM synthétique par `FaustFiles`, la factory réelle et le transport partagé. Les tests de grille, gel et refus Leader restent dans le banc commun, sans duplication dans le Builder.

Qualification en cours sur la PR et sur le ZIP extrait par SCMixer-Builder #23 ; aucun succès matériel, réseau de bout en bout, xrun ou calibration DAC n’est revendiqué. Aucun test local redondant avec la CI n’a été exécuté. [Parcours utilisateur](../lecteur-link-studio.md).

## Historique du composant

Socle : bibliothèque FAUST unique, extrait `fileSignal(N)` avant mix. `player(N)` garde son API et son unique curseur. Le flux fichier seul entre dans Signalsmith ; aucun dry n’y entre.

Sources consultées : Signalsmith Stretch `88061fd4eda56a2353c5d65c74aa3f4ccf76f9da`, README Latency/Seeking/Ending et `signalsmith-stretch.h::configure/outputSeekLength/outputSeek/process` ; Linear0.6.6 référence `7bb1c8f36794d6980080ce817c91f8da8fe56a66`. Les deux latences sont distinctes ; le split ajoute un intervalle en sortie. Leurs capacités de travail sont allouées avant rendu. Aucun exemple de wrapper utilisateur recopié.

`FileTimeStretch` réutilise le lecteur FAUST compilé et le décorateur DSP officiel. La prélecture officielle outputSeek aligne le premier échantillon de sortie sur le seek demandé. Le reliquat de trames fractionnaires ne constitue pas un curseur de fichier ; la position et le padding de fin restent calculés par FAUST. Tous les buffers sont dimensionnés selon les bornes déclarées, y compris les ratios accélérés. Un ratio invalide est terminal jusqu’à une nouvelle demande explicite.

Contrats de synchronisation lus : TimoxVasio `d2745a05730a3af45c5838c5bcd469fde376ac3a`, `link-audio/audio.h::Send`, `relay.cpp::Endpoint::process` et REFERENCES ; SDK Ableton `fd3cc12552995f16dd91109b4122fd02d8594f9f` ; `MidiLinkSession::startPending`, `MidiLinkLead::pump`, `MidiLinkTransport::Pump`. Conversion d’époques par delta relatif à Link.clock, et isPlaying futur distingué du lancement effectif. Aucun forceBeatAtTime automatique repris. SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46`, `direct/Transport.h::write` : BPM, phase normalisée sur4temps, validité ; pas de phase recréée dans l’interface.

Recherche de réutilisation : Mixxx `8ec883803fe6848ca14da39681cda8ebc57e8e13`, `BpmControl::calcSyncedRate/calcSyncAdjustment` : ratio tempo puis correction de phase bornée, offset manuel séparé. Le contrôleur est couplé à Engine/ControlProxy, pas une bibliothèque intégrable isolément ; aucun port divergent effectué sans décision.

Cette étape fournit le flux et l’étirement réutilisables, pas encore un client complet. À poursuivre : grille FAUST corrigible/figée, participant Link Follower par défaut, commandes Leader événementielles, horodatage/latence, publication audio via Send et hôte standalone. Aucun résultat de performance ni conformité matérielle revendiqué. Tests supplémentaires uniquement en CI, sur les versions épinglées.

La source expose maintenant une grille manuelle FAUST : BPM, position du premier temps en secondes fichier, phase normalisée sur quatre temps et gel. Le gel capture les corrections dans FAUST et ignore les propositions suivantes jusqu’au dégel explicite. Ce bloc ne revendique aucune détection automatique. Le test du pipeline natif couvre correction, phase et gel ; le même rendu Signalsmith est surveillé contre les allocations C++ lors du premier bloc, de la pause/reprise et du seek, en CI Windows/Linux. Résultats à lire sur le head exact, pas sur un ancien run.

Raccord implémenté `LinkFilePlayer.h` : orchestration du lecteur FAUST/Signalsmith, session SDK fournie par l’hôte et `timox_link::Send` épinglé, sans réimplémenter le transport audio. Follower au départ ; changement de mode sans publication ; tempo et demande de grille uniquement sur événement Leader explicite ; Play/Stop explicites et fractionnement du bloc au temps réel d’une annonce future. Le tempo réseau règle le ratio de lecture par rapport au tempo de grille FAUST, avec nudge manuel. Le timestamp du premier échantillon de sortie est fourni par l’hôte dans l’époque Link ; ce composant ne crée aucune horloge. Les zones de commande sont résolues à la construction. Le test utilise le vrai SDK via sa cible CMake officielle, réseau désactivé : refus Leader implicite, publication de grille explicite et lancement futur. Il ne revendique pas un échange réseau de bout en bout ; le transport Send est celui qualifié par Timox.

Limites d’acceptation : le raccord est un composant réutilisable testé, pas encore un exécutable client ni une nouvelle interface. Aucun nouvel hôte Linux n’est ajouté. Le suivi actuellement implémenté concerne le tempo et les corrections manuelles ; aucun asservissement automatique continu de phase ni analyse automatique de grille ne sont annoncés. L’analyse automatique reste à intégrer depuis une solution existante : primitives de flux/onset FAUST consultées, mais pas de détecteur BPM/grille officiel trouvé ; le contrôleur Mixxx nécessite son moteur complet et n’est pas porté. L’hypothèse BeatGraph est retirée : aucune référence vérifiée. Le gel FAUST empêche toute modification de la grille tant qu’il est actif. Les deux latences du stretching sont traitées par le lecteur ; toute comparaison future de phase devra utiliser la même correspondance entre temps audible et grille, pas recopier une phase de mesure comme un beat absolu.

CI Windows : le SDK `platforms/windows/ThreadFactory.hpp::makeThread` appelle directement SetThreadDescription (Windows 10 1607). La cible déclare donc `_WIN32_WINNT=0x0A00` et `NTDDI_VERSION=0x0A000002`. Le header MinGW 13.1 fourni par Qt omet cette déclaration : la frontière Windows déclare uniquement la signature de l’API système, sans implémentation de remplacement ni secours pour un Windows ancien. La macro COM `interface` est sauvegardée, retirée le temps de l’inclusion du SDK puis restaurée. Aucun SDK modifié, compilateur changé ni -fpermissive.

Revue externe : la position audible d’une boucle applique désormais un modulo complet, car la prélecture peut couvrir plusieurs tours d’un clip court. En pause, une évaluation minimale du DSP FAUST applique les commandes BPM/placement/gel à chaque bloc, sans avancer le curseur (`playing=0`) ni traiter Signalsmith. Aucun miroir des paramètres ni autre curseur. Les cas CI utilisent un clip de 128 trames plus court que les latences et la séquence pause → BPM 90/placement → gel → nouvelles propositions ignorées ; le rendu reste surveillé pour les allocations. Qualification uniquement sur le nouveau head.

Frontière COM précisée après CI : `ScanIpIfAddrs.hpp` inclut iphlpapi/urlmon et définit la macro pendant l’inclusion initiale. Ce header plateforme officiel est donc chargé avant push/undef, puis LinkAudio est inclus et la macro restaurée. Les bibliothèques système WinSock/IP Helper/MMCSS sont liées explicitement pour MinGW (ses liens ne consomment pas les pragma comment(lib) MSVC des headers du SDK), comme dans les cibles Windows existantes. Aucun changement de SDK.

Refus du contrôle et panne du rendu sont distincts : `requestGrid`, `setNudge` et l’annulation d’une publication par changement de mode retournent leur motif explicite au handoff appelant. Aucune faute de rendu n’est posée pour ces refus, aucune commande refusée ne modifie le réglage audio valide. `error()` reste réservé aux violations de capacité/source/rendu et demeure terminal pour cette opération. Pas de nouvelle file, cache ni secours. Le cas SDK existant vérifie refus de grille en Follower et nudge invalide observables, puis poursuite de l’audio et du chemin Send ; une ressource incompatible déclenche toujours la faute terminale, sans reprise implicite après son remplacement.

Revue de phase fichier : la phase de grille est dérivée de la position de lecture rebouclée, et non du compteur absolu. Le même échantillon retrouve ainsi sa phase à chaque tour, même si la durée du clip n’est pas un multiple de quatre temps. Le test du DSP source compilé parcourt 4096 trames à 48 kHz/120 BPM puis vérifie ensemble le PCM et la phase au premier échantillon du tour suivant. L’horloge et la phase réseau restent distinctes ; aucun asservissement de phase n’est ajouté.
