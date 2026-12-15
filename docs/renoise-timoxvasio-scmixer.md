# Renoise → TimoxVasio → SCMixer

Ce guide suit une boucle Renoise reçue et traitée dans SCMixer, puis envoyée à une carte SSL. Le trajet a été constaté sur le poste de captures ; les sorties séparées par piste restent une extension à configurer et à vérifier.

Prérequis : Renoise installé séparément, TimoxVasio actif, SCMixer et une sortie physique configurée. Renoise 3.5.5 était déjà en lecture au début de la campagne. Aucun changement n’a été enregistré dans le morceau.

```mermaid
flowchart LR
    R["Renoise · Out 1/2"] -->|ASIO virtuel TimoxVasio| S["SCMixer · In 1/2 · source renoise"]
    S --> E["Traitements SC + kHs Clipper tiers"]
    E --> M["Master · Out 1/2"]
    M -->|TimoxVasio| C["SSL ASIO Driver 1 · Mon L/R"]
```

## Repérer la lecture et le pilote

[![Pattern Editor de Renoise en lecture et spectrogramme actif](images/renoise/renoise-pattern-editor.png)](images/renoise/renoise-pattern-editor.png)

*La boucle existante reste en lecture. Les notes déclenchent les instruments ; le spectrogramme en haut représente le signal réel. Le navigateur de fichiers est masqué pour la capture.*

[![Mixeur Renoise avec plusieurs pistes et leurs vumètres actifs](images/renoise/renoise-mixer.png)](images/renoise/renoise-mixer.png)

*Les pistes visibles rejoignent le Master de Renoise. Telos et Fuse Compressor sont des effets tiers visibles dans ce morceau, non fournis avec TimoxVasio ou SCMixer.*

[![Préférences audio Renoise avec ASIO TimoxVasio à 48 kHz et 512 échantillons](images/renoise/renoise-preferences-audio.png)](images/renoise/renoise-preferences-audio.png)

*Ouvrez **Edit → Preferences → Audio**. Cette installation utilise ASIO, le périphérique TimoxVasio et un tampon de 512 échantillons. Les 10,7 ms affichées correspondent à la durée de ce tampon à 48 kHz, pas à une mesure de latence de bout en bout. Aucun réglage n’a été changé.*

[![Menu des sorties du Master Renoise avec les paires TimoxVasio 1 à 8](images/renoise/renoise-sorties-asio.png)](images/renoise/renoise-sorties-asio.png)

*Le Master utilise **TimoxVasio Out 1 & 2**. Le menu expose aussi les paires 3/4, 5/6 et 7/8 ; leur présence ne prouve pas qu’elles sont reliées à une source ou une prise physique. La liste a été refermée sans changer la sélection.*

Ces quatre acquisitions JPEG du 15 décembre 2026 sont conservées en pleine résolution, puis converties en PNG sans redimensionnement ni nouvelle compression avec perte, comme indiqué dans la [provenance des captures](captures.md).

## Suivre la boucle

1. Dans les préférences audio de Renoise, utilisez le pilote ASIO **TimoxVasio**. Vérifiez la paire de sorties de la piste ou du Master avant de lancer la lecture.
2. Dans TimoxVasio, reliez Renoise Out 1 vers SCMixer In 1 et Out 2 vers In 2. Évitez un second trajet direct vers la carte si vous souhaitez écouter uniquement le traitement SCMixer.
3. Dans SCMixer, créez ou sélectionnez une source qui lit les entrées 1/2. Le nom **renoise** est une étiquette de cette session.
4. Vérifiez les niveaux de la source puis du Master. Dans la session observée, le Cue ne reçoit aucun signal audible validé.
5. Dans **Traitements → Couloirs → Cartes**, suivez la source jusqu’au Mix et à ses destinations.

[![Carte réelle de la source Renoise avec répartiteur trois bandes, somme et traitements en série](images/scmixer-couloirs-multibande.png)](images/scmixer-couloirs-multibande.png)

*Le répartiteur sépare à 120 Hz et 2,50 kHz, puis les branches rejoignent Somme. Les branches sont ici vides : les traitements visibles après Somme s’appliquent au signal recombiné. kHs Clipper est un plug-in tiers, non fourni avec les projets Timox. Le signal de test présent sur la carte est arrêté.*

## Comparer avant et après

1. Ouvrez **Mesures → Mesures par cible**, puis choisissez **renoise**.
2. Regardez le tracé en pointillés avant les effets et le trait continu après les effets sur le même passage.
3. Utilisez **Figer l’image** pour prendre le temps de comparer ; revenez ensuite en direct.

[![Spectre Master M/S et onde avant/après de la source Renoise](images/scmixer-mesures-cible-ms.png)](images/scmixer-mesures-cible-ms.png)

*Le spectre concerne toujours le Master ; l’onde concerne la source sélectionnée. Le repère orange montre le passe-haut latéral du Master à 423 Hz dans cette session.*

## Recevoir plusieurs pistes séparément

Pour construire ce montage, affectez des pistes Renoise à des paires ASIO différentes, ouvrez suffisamment de canaux et connectez chaque paire à une source SCMixer distincte. Vérifiez chaque piste seule avant de rétablir l’ensemble. La capture actuelle montre une seule source stéréo : elle ne prouve pas une séparation multipiste.

Si une paire est silencieuse, vérifiez d’abord l’affectation dans Renoise puis les connexions TimoxVasio. Si le son sature, observez les crêtes à chaque étape plutôt que de relever le Master. Les valeurs 48 kHz, 512 trames et 64 échantillons décrivent des étages différents de cette session et ne représentent pas sa latence totale.

[Retour au démarrage](guide-demarrage.md) · [Lire les couloirs](guide-couloirs.md) · [SC-VST dans Renoise](https://github.com/timox/SC-VST/blob/main/docs/quickstart.md)
