# Serveur SuperCollider pour WASAPI exclusif

Le paquet Windows embarque le scsynth officiel pour ASIO, TimoxVasio et WASAPI partagé. Il contient également un scsynth construit depuis la révision officielle 3.14.1 `426edf6d8742e1cc3bd85b51ca0c4e595d37a903`. SCMixer sélectionne ce second exécutable uniquement pour WASAPI exclusif.

Le correctif active `paWinWasapiExclusive` pour la capture et la lecture. Il exige les deux périphériques nommés et refuse de changer de périphérique ou de réduire le nombre de canaux. L’installateur stocke l’exécutable et ses DLL dans `wasapi-exclusive` sous le dossier SuperCollider.

Le workflow Windows récupère cette révision et ses sous-modules, puis exécute `python installer/scsynth-wasapi/build.py sc-source wasapi-scsynth` avec Visual Studio 2022 et vcpkg. Il passe ce dossier à `build-installer.ps1 -ExclusiveScsynthDir`. La vérification de compilation démarre le serveur avec des périphériques inexistants et exige un refus explicite. Le dossier embarqué contient le lien source, le correctif, le script de compilation et les licences.
