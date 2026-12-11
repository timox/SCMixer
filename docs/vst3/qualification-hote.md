# Qualification de l’hôte VST3 sous Windows

## Résultat pour la conception

Le 2 décembre 2026, un scsynth SuperCollider 3.14.1 dédié a chargé deux instances de **kHs Gain** avec VSTPlugin 0.6.2 en mode `sandbox`. Chaque instance a utilisé son propre processus auxiliaire. L’éjection du premier a rendu la main au serveur audio et laissé le second actif. **Pendant la suspension, le serveur n’a produit aucune des 20 mesures attendues sur une seconde.** La commande de contournement dans ce même serveur attendait également. Le passage par un bus de retour privé protège le signal sec des écritures du plug-in. Il ne garantit pas sa continuité pendant un blocage du traitement.

Une coupure audio pendant un crash ou l’éjection d’une instance bloquée est acceptable. Le banc mesure la durée de l’interruption pour le diagnostic. Les critères de qualification sont le signalement de l’incident, l’éjection ciblée et la vérification de la reprise du direct.

Le parcours intégré sous TimoxVasio a chargé deux kHs Gain par l’API sur une copie de session. La terminaison inattendue du premier auxiliaire a produit une fiche en panne avec le motif et `directConfirmed: true`. La seconde instance est restée active avec le même processus, le PID de scsynth a été conservé, puis l’éjection explicite de la seconde instance a abouti. L’empreinte du fichier de session était identique avant et après. Les tests Qt couvrent le bandeau commun aux onglets, l'identification de la source et le traitement distinct d’une éjection volontaire.

## Reproduire sur la machine de développement

Pour qualifier le confinement dans SCMixer, comparer avant et après l’incident les identités des processus du moteur et de l’instance témoin, son réglage et son signal de sortie, ainsi que les sources et les routages de la session. Pendant la panne, vérifier depuis Qt que l’incident est visible et que la commande d’éjection reste accessible. Refaire le parcours pour un crash spontané et pour un processus bloqué. Le résultat du banc isolé ci-dessus couvre le gel suivi d’une éjection.

Le banc utilise PowerShell 7 sur Windows, deux ports UDP éphémères, une sortie MME, zéro entrée matérielle et des bus audio privés. Le test vise un seul fichier VST3 désigné. Les signaux de mesure restent sur ces bus. Aucune commande ne part vers l’API du mixer. Les scripts sont [le superviseur Windows](../../engine/tests/vst3-lab.ps1) et [le graphe de test](../../engine/tests/sc/vst3-lab.scd).

L’archive Windows x64 officielle v0.6.2 téléchargée pour l’essai a l’empreinte SHA-256 `778767c62f6d1340826fdb9e79d1f623e15104dfa0ba1d6b9c3a5d9ad376a3ef`. Les fichiers utiles sont dans `sc/VSTPlugin`, dont `plugins/VSTPlugin.scx` et `plugins/host.exe`. Le test charge les classes et l’UGen depuis ce dossier privé. [Release de l’auteur](https://git.iem.at/pd/vstplugin/-/releases/v0.6.2) · [Archive officielle](https://git.iem.at/api/v4/projects/485/uploads/c262d8a3f23a03d761c5d7575772480d/vstplugin_v0.6.2_win64.zip)

```powershell
$lab = New-Item -ItemType Directory -Force tmp/vst3-lab
$zip = Join-Path $lab 'vstplugin_v0.6.2_win64.zip'
Invoke-WebRequest 'https://git.iem.at/api/v4/projects/485/uploads/c262d8a3f23a03d761c5d7575772480d/vstplugin_v0.6.2_win64.zip' -OutFile $zip
if ((Get-FileHash $zip).Hash -ne '778767c62f6d1340826fdb9e79d1f623e15104dfa0ba1d6b9c3a5d9ad376a3ef') { throw 'Archive inattendue' }
tar -xf $zip -C $lab sc/VSTPlugin

$ext = 'tmp/vst3-lab/sc/VSTPlugin'
$effect = 'C:/Program Files/Common Files/VST3/kiloHearts/kHs Gain.vst3'
./engine/tests/vst3-lab.ps1 -Extension $ext -Effect $effect
```

Pour lancer la version de travail avec cette extension, définir `SCMIXER_VST_EXTENSION` au chemin absolu de `sc/VSTPlugin` **dans l’environnement du service Node** avant son démarrage. Le moteur charge depuis cette même distribution les classes de sclang et les binaires de scsynth. Une installation privée peut aussi fournir `engine/vendor/VSTPlugin`. Le script de construction de l’installateur accepte le dossier avec `-VstExtension` et copie la distribution avec sa licence. Sans extension, le mixeur démarre avec les traitements natifs.

Ajouter `-ManualEject` pour contrôler l’éjection au clavier. L’invite apparaît après l’observation du blocage et indique le PID de la première instance. Appuyer sur Entrée dans les cinq minutes. Le second processus reste actif. La commande par défaut automatise aussi cette étape. Le script indique le journal brut de chaque essai, dans un répertoire temporaire unique.

## Mesures et contre-exemples

| Mesure | Observation |
|---|---|
| Configuration | Windows x64, serveur de test MME, 44,1 kHz, blocs scsynth de 64 échantillons, éditeur natif fermé. Deux sinusoïdes distinctes alimentent un bus sec stéréo. Les deux instances écrivent chacune sur leur propre bus. |
| Classe et état initial | kHs Gain `5116ABA77200CC4400E35A8D00748379`, deux entrées et deux sorties principales. Les deux contrôleurs annoncent zéro échantillon de latence. La latence de bout en bout reste à mesurer. |
| Traitement | Avec `-Parameter Gain -Value 0.65`, sur un relevé représentatif, amplitudes sèches gauche/droite 0,081/0,096 et traitées 0,228/0,269. La seconde instance reste au niveau d’entrée. |
| État opaque | Les callbacks de lecture et d’écriture réussissent (609 octets). Après avoir mémorisé Gain à 0,65 puis remis le réglage à 0,50, le rappel donne 0,50 et le gain mesuré retombe à l’unité. L’essai strict termine en échec après avoir testé la reprise. Le rappel effectif des paramètres et le comportement de l’éditeur natif doivent être qualifiés avant de promettre la fidélité des sessions. |
| Gel et reprise | Le superviseur suspend le premier auxiliaire et sclang demande le passage au sec. Sur une seconde, zéro nouvelle trame du moniteur scsynth. Après terminaison de l’auxiliaire, le contrôleur reçoit `pluginCrashed`, les deux canaux du direct redeviennent identiques à leur référence et la sortie saine reprend. Aucune écoute ni mesure de xrun ASIO pendant ce banc. |
| Autre effet | La sonde de Fuse Compressor n’a pas abouti pendant le délai de l’essai. L’arbre propre au banc a été arrêté. La compatibilité de ce produit reste ouverte. |

## Conditions pour une éjection ciblée

Le 5 décembre, le banc `-RecallOnly -Parameter Gain` a rejoué les fonctions de sauvegarde et de rappel utilisées par SCMixer sur deux instances de kHs Gain. Le programme natif de 609 octets est enregistré avec les paramètres normalisés. Le rappel remet à jour les paramètres dont la valeur diffère du relevé. Gain est passé de 0,50 à 0,65, puis a été ramené à 0,50 avant le rappel. La valeur relue après rappel était 0,649999976. Le rapport d’amplitude est passé de 2,818381966 avant sauvegarde à 2,818382045 après rappel. L’hôte a accepté les deux canaux publiés par ce module et refusé une demande de huit canaux avec `VST3_LAYOUT`.

Les deux ouvertures du banc sont sérialisées. Après confirmation de chaque contrôleur, le superviseur énumère uniquement les descendants du sclang qu’il a lancé. Il exige exactement un nouvel auxiliaire dont le chemin absolu correspond au `host.exe` privé. Il garde un handle Windows ouvert, vérifie le chemin de l’image et l’heure de création, et utilise ce même objet pour suspendre et terminer le processus. Un résultat ambigu fait échouer le test avant l’injection. Les seuils de temps ici bornent l’expérience.

L’API documentée fournit un événement de crash et un mode sandbox. Elle n’expose pas dans les méthodes consultées un identifiant système contractuel permettant de retrouver le processus à partir d’une instance. En production, établir l’association entre l’identifiant d’instance, sa génération et un handle propriétaire dès le lancement, idéalement par une confirmation explicite du lanceur. Tester les ouvertures concurrentes, les sondes simultanées, le recyclage de PID et la destruction d’une source pendant le chargement. Le processus qui reçoit la commande d’éjection doit pouvoir agir même quand le graphe DSP attend. [Contrôleur VSTPlugin upstream](https://github.com/Spacechild1/vstplugin/blob/master/sc/HelpSource/Classes/VSTPluginController.schelp)

## Qualification sur huit canaux

Le 5 décembre 2026, le banc a chargé le module de test `SCMixer Eight` (SDK VST3 3.8.0) en mode sandbox dans un bus de huit canaux. La matrice du moteur a relié chaque canal d’une source privée à ce bus, puis à un second bus où scsynth a mesuré les huit sorties. Les huit valeurs distinctes permettent de détecter une permutation, une duplication ou une perte de canal. Le module applique un gain fixe de 0,5.

| Position du trajet | Valeurs mesurées sur les canaux 1 à 8 |
|---|---|
| Direct, bypass et après retrait | 0,0625 · 0,125 · 0,1875 · 0,25 · 0,3125 · 0,375 · 0,4375 · 0,5 |
| Insert actif, puis réactivé | 0,03125 · 0,0625 · 0,09375 · 0,125 · 0,15625 · 0,1875 · 0,21875 · 0,25 |

Pour reproduire le test depuis la racine du dépôt avec un SDK Steinberg local, définir `VST3_SDK` dans l’environnement et reprendre les variables `$ext` et `$effect` du banc stéréo ci-dessus. La compilation produit le module dans le dossier du banc.

```powershell
$build = 'tmp/vst3-lab/eight-build'
cmake -S engine/tests/vst3-eight -B $build "-DVST3_SDK=$env:VST3_SDK"
cmake --build $build --config Release --target SCMixerEight
./engine/tests/vst3-lab.ps1 -Extension $ext -Effect $effect -RecallOnly -Parameter Gain `
    -EightChannelEffect "$build/VST3/Release/SCMixerEight.vst3"
```
