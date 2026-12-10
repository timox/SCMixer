# État de référence SCMixer — 10 décembre 2026

## Référence publiée

Au début de cette remise à plat, la préversion **0.2.2** et `origin/main` pointaient sur `edd99ab5a03e7aadcca28aa3c11de2e4379bd318`. Son workflow d’installeur a réussi. Cette version publiée vise encore l’API TimoxVasio 1.1 ; elle ne constitue pas une version validée avec TimoxVasio 1.3.5 / API 2.0.

## Correction candidate API 2.0

Branche `fix/timoxvasio-api2`, issue de cette référence. Version de livraison proposée : **0.2.3**, après validation CI et essai audio. Aucun changement de format de session ni de valeur audio globale.

Les dernières PR ont été relues :

| PR | Fonction conservée | Adaptation ou contrôle |
| --- | --- | --- |
| #39 | Création des sources quand la capacité TimoxVasio n’est pas encore lue | Borne de session conservée ; aucune baisse du nombre de canaux |
| #40 | Démarrage automatique du moteur SCMixer | Horloge TimoxVasio en attente (`idle`) acceptée si son format est connu |
| #41 | Routage Master/Cue vers une paire physique choisie | Comparaison des ports par PID + `processStart` ; commandes limitées aux routes et à leur révision |
| #42 | Sources alimentées par une application choisie | Instances ambiguës laissées en attente ; anciennes connexions d’un processus terminé non réutilisées |
| #43 | scsynth ouvre seulement les entrées nécessaires | Calcul des entrées conservé ; suppression de l’ancien appel `/application-profiles`, retiré de l’API 2.0 |

Le client Node et la vue Qt exigent l’API 2.0. La vue Routage cible le PID du scsynth de SCMixer, sans attribuer à SCMixer les routes d’un autre scsynth. Les profils de canaux appartiennent à TimoxVasio et s’appliquent explicitement aux processus ; SCMixer ne modifie pas le défaut global.

## Vérifications locales

- Suite complète moteur/installateur : **487 réussis, 3 sautés**, aucun échec (490 tests).
- Après les derniers ajustements : **64 tests ciblés réussis**, puis revalidation du routage sans écriture de l’horloge.
- Lecture réelle de TimoxVasio : API 2.0, 48000 Hz / 512 échantillons, inventaire des applications et des paires physiques lu sans modification.
- Gardes statiques de l’interface : **22 réussies**.
- Test Qt `tst_timoxvasio` : réussi avec Qt 6.12 / MinGW, sur le code de cette branche.
- Prettier, ESLint, clang-format 18, routes Qt générées et syntaxe YAML/PowerShell du workflow : vérifiés.

Ces résultats ne remplacent pas un essai audio sur la SSL 12. Les trois tests sautés concernent une horloge audio régulière ou des effets VST3 de test non fournis. Le test d’une session demandant davantage de canaux que ceux annoncés à son processus reste à faire avec son profil TimoxVasio.

## Livrables et GitHub

Le workflow **Installeur Windows (manuel)** conserve le build Qt/MSYS2 et Qt Installer Framework. Il produit toujours le Setup et `SHA256SUMS.txt` dans **Summary > Artifacts**. La création d’une release en brouillon est facultative, sans publication automatique. Voir [le guide des workflows](workflows.md).

La PR de cette branche doit passer la CI et l’assemblage à blanc avant fusion. Une préversion et un installeur doivent ensuite être testés avant de qualifier la livraison.

## Copie locale historique

Le dossier principal local est encore sur `feat/vst3-modulaire`, avec des changements non committés et une base ancienne, à 228 commits derrière cette référence `main`. Ce travail n’est ni inclus ni poussé par la correction API 2.0. Ne pas l’utiliser comme référence de release et ne pas fusionner ses fichiers en bloc. La branche candidate est isolée dans `tmp/api2-release` pour préserver cette copie de travail.
