# Finaliser les validations et la livraison SCMixer

> Exécution inline avec superpowers:executing-plans ; une revue finale indépendante. Pas de prise en main de l’interface de l’utilisateur, pas de modification de sa session audio.

**Objectif :** fermer les travaux réels identifiés par l’audit des PR et rendre le suivi cohérent avec les preuves.

**Architecture :** réutiliser les constructeurs DSP et les bancs existants ; extension VSTPlugin privée, versionnée et vérifiée avant packaging ; qualifications sur serveurs et installations isolés. Aucune nouvelle limite ni valeur de traitement audio.

**Outils :** Node.js, SuperCollider 3.14.1, Qt 6.12, PowerShell, Qt Installer Framework, GitHub Actions Windows.

## Livrables et contrôles

- [x] Introspection du Spectre : extraire le constructeur pur de SynthDef, le charger dans controls.scd et vérifier contrôles/31 bandes/62 BPF/cadence. Test rouge puis vert.
- [x] Packaging VST3 : acquisition officielle VSTPlugin 0.6.2 avec SHA-256 connu, validations des fichiers, intégration au workflow et au build local, vérification du paquet.
- [x] Mesurer CPU 0/1/6/12 spectres sur un serveur dédié ; consigner configuration, résultats et limites, sans seuil audio arbitraire.
- [x] Qualification VST3 privée : état/contrôles/bypass/retrait, huit canaux et confinement selon les bancs existants, sans ouvrir l’éditeur sur le bureau utilisateur.
- [x] Capture Spectre dans les nouveaux couloirs et comparaison aux critères de la maquette ; conserver les adaptations approuvées de la carte.
- [x] Réparation de l’installateur à version identique : scénario réellement isolé, sans installation active ni session utilisateur ; automatiser sur runner si l’essai nécessite une interface.
- [x] Archiver les quatre anciens plans comme historiques ; créer un suivi actuel, relier chaque clôture à sa preuve sans cocher rétrospectivement des essais non prouvés.
- [x] Style, tests, revue finale, commits et PR ; construire un installeur de contrôle contenant #45/#46/#47 et ces corrections.

## Ledger

- Base : main 326f18b. Aucune PR ouverte au début du travail.
- Décision : la qualification isolée ne prétend pas mesurer les xruns d’une session ASIO de l’utilisateur. Les résultats préciseront le pilote, la fréquence et les blocs réellement employés.
- Décision : aucune source ou sauvegarde active ne sera modifiée pour ces validations.

- Preuves locales : 80 tests parameters, 501 tests moteur (499 réussis et 2 spécialisés ignorés), 312 Qt Quick, 30 gardes/installeur ; les 6 tests VST réels passent séparément avec leurs dépendances explicites et le rappel huit canaux passe.
- Ruling : le test visuel a révélé une connexion de sortie tronquée par la colonne Spectre ; corrigé dans le calque existant, test rouge/vert.
- Ruling : les abonnements analysaient les couloirs hors écran malgré la règle existante ; corrigé sans changer cadence ni quotas, test rouge/vert lors du défilement.

- Clôture : PR #48 fusionnée (0d2559d), CI et installeur Windows réussis ; rapport réel de réparation récupéré depuis le run 48795394528. Réserves interactives conservées dans `docs/etat-travaux.md`.
