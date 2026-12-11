# Qualification des travaux restants — 11 décembre 2026

## Spectre

L’introspection auparavant absente a été reproduite en échec, puis branchée sur le constructeur utilisé par le moteur. Les 80 tests parameters.test.js passent, dont 1/2/3 canaux, 31 valeurs, 62 BPF et 15 Hz. Les constantes RMS de mesure (8 Hz et borne zéro avant racine) sont vérifiées explicitement, sans modification de l’audio.

Banc dédié, i7-1250U, SuperCollider 3.14.1, MME Microsoft Sound Mapper, 48 kHz, bloc SC 64 ; douze signaux internes présents dans tous les cas, aucun signal écrit sur une sortie matérielle. Deux secondes de préchauffage et vingt relevés à 200 ms par cas.

| Spectres | CPU moyen scsynth | Minimum–maximum | Pic |
|---:|---:|---:|---:|
| 0 | 0,5409 % | 0,4435–0,6104 % | 0,6237 % |
| 1 | 3,4686 % | 2,5677–4,4481 % | 4,5526 % |
| 6 | 16,8850 % | 12,6820–21,1236 % | 22,2568 % |
| 12 | 43,0603 % | 25,7009–62,9084 % | 64,8498 % |

Un second passage vérifié, avec journal de la fréquence réellement obtenue, donne 0,6160 %, 3,6671 %, 16,5005 % et 32,3595 % de CPU moyen ; le pic à douze spectres est de 46,7282 %. La variation entre passages est conservée comme limite du banc court, pas masquée par un seul chiffre. Les deux relevés sont joints en JSON.

Ce coût justifie de conserver l’opt-in et la règle déjà prévue « spectres visibles seulement ». L’interface analysait aussi les couloirs hors écran ; le nouveau test échouait avant correction et passe après, avec changement de l’ensemble lors du défilement. Aucun quota audio arbitraire n’est ajouté. Reproduction : `./engine/tools/measure-lane-spectrum.ps1 -Report tmp/spectrum-cpu.json`.

La capture est comparée aux critères de la proposition #27/#35 : spectre par couloir, 31 bandes, couleurs propres aux branches, plage fréquentielle accentuée, hachure d’une bande muette, arrêt quand masqué. L’imbrication et les panneaux suivent la carte approuvée depuis #45/#46, plutôt que de rétablir les anciennes lignes. Une connexion de sortie coupée à l’entrée de la colonne Spectre a été reproduite puis corrigée dans le calque.

![Spectres dans la carte](../images/scmixer-couloirs-spectre.png)

## VST3

Archive officielle VSTPlugin 0.6.2 retéléchargée et SHA-256 vérifié : 778767c62f6d1340826fdb9e79d1f623e15104dfa0ba1d6b9c3a5d9ad376a3ef. Le même chemin qualifié est utilisé pour les essais et le packaging ; les fichiers copiés sont comparés par empreinte.

- Six tests réels de sonde/supervision réussis, aucun ignoré, avec kHs Gain : deux instances, gel ciblé, éjection, crash isolé, reprise audio.
- Banc de rappel de Gain exécuté sans éditeur natif : état, paramètres et gain audio restaurés.
- SCMixer Eight : huit canaux distincts préservés ; gain attendu 0,5 actif, gain 1 en bypass et après retrait, puis réactivation vérifiée.
- Tous les serveurs et auxiliaires appartiennent au banc ; la session audio de l’utilisateur n’est pas modifiée.

## Installeur

Le workflow embarque désormais VSTPlugin, vérifie ses fichiers et lance une qualification de réparation isolée. Le test utilise le vrai contrôleur de réparation et l’outil de maintenance, mais pas de pilote ASIO : le prérequis matériel est sauté uniquement dans le contrôleur externe de test. L’installation active de l’utilisateur n’est pas utilisée. Qualification réussie sur le [runner Windows du workflow #48795394528](https://github.com/timox/SCMixer/actions/runs/48795394528), le 11 décembre 2026 à 13:58 UTC. Le rapport réel confirme `firstInstall`, `sameVersionRepair`, `fileRestored`, `sessionPreserved` et `vstExtensionInstalled`. Le Setup de contrôle porte la version 0.0.0. Le test a aussi révélé et fait corriger l’attente du retrait différé de l’exécutable de maintenance Windows.


Références de l’automatisation d’installateur : [contrôleur Qt IFW](https://doc.qt.io/qtinstallerframework/noninteractive.html), [commandes CLI](https://doc.qt.io/qtinstallerframework/ifw-use-cases-cli.html). Le pilote externe du test avance l’introduction, renseigne le dossier puis appelle le vrai TargetDirectoryPageCallback ; celui-ci exécute la sonde de version, offerUpdate et repairInstallation.
