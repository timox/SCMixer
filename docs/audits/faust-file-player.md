# Lecteur FAUST — PR brouillon, qualification en cours

Base : `4dfb3dfc2bdf59cdfd6767330a54d4d053b3da4c`.

Décision utilisateur du 28 décembre : **FAUST officiel en RAM, sans streaming parallèle**. Le composant `engine/faust/file-player.lib` sert aux sources et inserts générés ; Fileplayer reste exclu du catalogue VST3. Grille détectée/corrigeable/figée, Signalsmith et Link réutiliseront ce socle ensuite.

## Réutilisation

- SCMixer `4dfb3df`, `engine/sc/lane-splitters.scd::mxLaneFileDef/Cue/Release` et `scengine/player.scd::openFile/fileTold` : source/insert, mono dupliqué, repli modulo la largeur avec atténuation, lecture/pause/boucle/position ; échec distinct de l’ancien fichier. Le streaming change en RAM par décision explicite.
- Faust 2.95.5 `ba7873735a7168ae2a7492f3a75312c6cbccd917`, `Soundfile.h::createSoundfileFromParts<double>` : allocation officielle unique remplie hors RT, parties inutilisées silencieuses. La ressource vide correspond à NoFile ; aucune erreur SoundUI/checkFiles convertie en succès silencieux.
- Bibliothèques Faust `d02cd2479fa657bf25e0fe714efb01a26e33d811` : `soundfiles.lib::super.length/srate`, `interpolators.lib::raise/interpolator_cubic`, `basics.lib::line` : index, interpolation cubique et rampe10ms officiels. `raise_modulo` en single emploie fmod(float), qui perd les entiers après2^24trames (~349,5s à48k). Un seul lecteur double, I/O FAUSTFLOAT=float et Soundfile double vérifiés ensemble.
- libsndfile déjà dépendance de SC : `sf_open/sf_wchar_open`, `sf_readf_float`, `sf_error/sf_close` ; en-tête livré dans l’archive Faust épinglée. Une ouverture, erreur explicite et fermeture signalée. C++ dispose/copie les canaux, sans somme audio : un DSP FAUST stateless +/gain du plan canonique prépare tous les groupes hors RT.
- SCMixer `portable-sc.mjs`, `portable_defs.py::prepare_dsps/compile_prepared/write_header`, Graph/Audio et FilePlayer : une compilation par définition trusted, sources/hash/flags/descripteur contrôlés, exécuteur et commandes Qt réutilisés ; sélection implicite SC retirée du standalone fichier.

RAM :8octets/canal/trame ; stéréo48k,5min230,4Mo,10min460,8Mo,1h2,7648Go, hors métadonnées et petits blocs de décodage. FLAC ne réduit pas le PCM décodé. Aucun plafond RAM arbitraire ; dimensions incompatibles avec les indices int du Soundfile officiel refusées explicitement.

Le handoff conserve les ressources jusqu’à la fin du bloc. L’événement existant du pilote permet de retirer l’ancienne hors RT. Une opération par lecteur, aucune attente/allocation/libération/recherche de chaînes dans le callback. Les observations portent l’identité du fichier.

## Preuves et reste à faire

Passages locaux avant brouillon : noyau/pipeline réel PCM, pause/seek, boucle/fin,17+47/64,44100→48000, >2^24trames ; codecs WAV/AIFF/FLAC, mono et4→2 ; refus absent/corrompu. `test_profile.py`20/20 et test API export source fichier passés. Syntaxe C++17/Qt6.12 du raccordement passée après correction findChildren sans Q_OBJECT. Ces passages ne qualifient pas les changements ultérieurs ni le futur head de PR. Les nouveaux passages sont délégués au CI, selon instruction utilisateur.

Archive Faust Windows testée SHA256 `2f834c09f59e0af4f541b23a9dc9b6525d0cfd9499989ee3b1754c5876134f7f`. DLL locale de test `installer/build/packages/fr.scmixer.supercollider/data/supercollider/sndfile.dll`,559104octets, SHA256 `9683110ce412faa07276e7a444e34343c262edf0068a00a794d3174352a398fa` ; le cache seul ne prouve pas sa provenance.

Avant livraison : CI du head exact/base actuelle et revues ; qualification du handoff/transitions/ouverture/échec/remplacement/multi-lecteurs ; résultat du nouveau job CI Linux (même compilateur épinglé, WSL local sans g++/Node et sans installation système) ; qualifier l’empaquetage codecs. Il réutilise maintenant la fabrication vcpkg de l’installateur avec un dossier isolé : libsndfile et seules ses dépendances, notices copyright fournies par les paquets, versions/status et commit vcpkg enregistrés. DLL remplaçables et runtime C statique ; aucun découpage supposé des DLL SC et aucun moteur SC livré. Aucune mesure de performance ni qualification matérielle ASIO/PipeWire revendiquée.

Skills lus : Ponytail FULL, using-git-worktrees, audio-dsp-review, audio-numerics-review, skill-installer, faust-dsp (libraries/compilation), cpp-pro (memory-performance/concurrency/build-tooling), systematic-debugging. Audits architecture-standalone-linux et quick-fail-2026-12-27 appliqués ; consignes interface consultées pour réutiliser FilePlayer sans refonte. Aucun exemple de skill tiers redistribué.

Empaquetage codecs : réutilisation de `installer/scsynth-wasapi/build.py` (vcpkg install + DLL et fichiers share/*/copyright). Le standalone emploie la même bibliothèque dans un install-root isolé, avec triplet DLL/runtime C statique ; commit vcpkg, status des paquets et empreintes des DLL conservés. La distribution officielle1.2.2 étudiée importait seulement KERNEL32 mais ne fournissait pas toutes les notices codecs : elle n’est pas redistribuée ni substituée silencieusement.

Intégration du préalable #297 : `9297c5f8863a5f62a109d131c867d5c104e2aae5`, base main `c72b01013922d7064a0406aa9052e34bf2fa0900`. La fréquence de construction est obligatoire et reste distincte de la banque de ressources fichier : `Executor(values, sampleRate, resources)`. Console et banc lecteur fournissent explicitement 48000 Hz. La CI verte du head antérieur `60b99876` (run 52199958207) couvre ce head antérieur seulement ; le nouveau merge exige sa propre CI. Le test actuel du handoff vérifie un chargement/remplacement dans le vrai Executor et le droit de retirer la ressource après le bloc ; il ne qualifie pas à lui seul toutes les courses Qt, erreurs d’ouverture, transitions pilote ni plusieurs lecteurs simultanés. Ces limites restent ouvertes avant toute revendication correspondante.
