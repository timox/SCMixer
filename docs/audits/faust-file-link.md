# Lecteur Link Audio — branche dépendante de la PR294

Socle : bibliothèque FAUST unique, extrait `fileSignal(N)` avant mix. `player(N)` garde son API et son unique curseur. Le flux fichier seul entre dans Signalsmith ; aucun dry n’y entre.

Sources consultées : Signalsmith Stretch `88061fd4eda56a2353c5d65c74aa3f4ccf76f9da`, README Latency/Seeking/Ending et `signalsmith-stretch.h::configure/outputSeekLength/outputSeek/process` ; Linear0.6.6 référence `7bb1c8f36794d6980080ce817c91f8da8fe56a66`. Les deux latences sont distinctes ; le split ajoute un intervalle en sortie. Leurs capacités de travail sont allouées avant rendu. Aucun exemple de wrapper utilisateur recopié.

`FileTimeStretch` réutilise le lecteur FAUST compilé et le décorateur DSP officiel. La prélecture officielle outputSeek aligne le premier échantillon de sortie sur le seek demandé. Le reliquat de trames fractionnaires ne constitue pas un curseur de fichier ; la position et le padding de fin restent calculés par FAUST. Tous les buffers sont dimensionnés selon les bornes déclarées, y compris les ratios accélérés. Un ratio invalide est terminal jusqu’à une nouvelle demande explicite.

Contrats de synchronisation lus : TimoxVasio `d2745a05730a3af45c5838c5bcd469fde376ac3a`, `link-audio/audio.h::Send`, `relay.cpp::Endpoint::process` et REFERENCES ; SDK Ableton `fd3cc12552995f16dd91109b4122fd02d8594f9f` ; `MidiLinkSession::startPending`, `MidiLinkLead::pump`, `MidiLinkTransport::Pump`. Conversion d’époques par delta relatif à Link.clock, et isPlaying futur distingué du lancement effectif. Aucun forceBeatAtTime automatique repris. SC-VST `bc1a4dfa30bc1822dfb346172d1579d138941b46`, `direct/Transport.h::write` : BPM, phase normalisée sur4temps, validité ; pas de phase recréée dans l’interface.

Recherche : aucun BeatGraph local dans SCMixer ni les include/src Timox ; dépôt timox/BeatGraph non trouvé. Mixxx `8ec883803fe6848ca14da39681cda8ebc57e8e13`, `BpmControl::calcSyncedRate/calcSyncAdjustment` : ratio tempo puis correction de phase bornée, offset manuel séparé. Le contrôleur est couplé à Engine/ControlProxy, pas une bibliothèque intégrable isolément ; aucun port divergent effectué sans décision.

Cette étape fournit le flux et l’étirement réutilisables, pas encore un client complet. À poursuivre : grille FAUST corrigible/figée, participant Link Follower par défaut, commandes Leader événementielles, horodatage/latence, publication audio via Send et hôte standalone. Aucun résultat de performance ni conformité matérielle revendiqué. Tests supplémentaires uniquement en CI, sur les versions épinglées.
