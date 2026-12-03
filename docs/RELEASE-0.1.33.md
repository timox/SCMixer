# SCMixer 0.1.33 · préversion Windows

## Nouveautés

- Dans **Mesures**, comparez l’onde d’entrée en gris et l’onde traitée en couleur, avant le fader et la balance. Le tracé se renouvelle quatre fois par seconde par défaut. Choisissez une image par seconde pour ralentir la lecture ou **Figer l’image** pour examiner un passage pendant que le son continue. **Reprendre le direct** affiche la mesure actuelle.
- Les onglets **Mixage**, **Traitements**, **Mesures**, **Session** et **Diagnostic** organisent les panneaux du thème Ardoise. Les panneaux peuvent être repliés ou détachés.
- Dans **Traitements**, les bandes supplémentaires de l’égaliseur sont accessibles près du graphe. Elles peuvent être nommées et utiliser une courbe en cloche ou en coupe-bande.
- La fiche DSP regroupe les arguments, le code utilisé, l’aide SuperCollider et les notes personnelles dans une fenêtre redimensionnable. Les modèles éditables peuvent être dupliqués pour essayer une formule indépendante avec validation de syntaxe.

## Installer ou mettre à jour

Windows avec Node.js 22 ou ultérieur et le pilote ASIO TimoxVasio. SuperCollider 3.14.1 est inclus.

Pour une première installation, ouvrir `SCMixer-0.1.33-Setup.exe`. Pour mettre à jour, fermer SCMixer, placer `SCMixer-0.1.33-UpdateRepo.zip` à côté du setup, puis confirmer la mise à jour dans le dossier actuel. Les sessions restent dans le profil utilisateur. La commande `SCMixer-0.1.33-Silent.cmd` permet l’installation ou la mise à jour sans interface.

## Empreintes SHA-256

| Fichier | SHA-256 |
|---|---|
| SCMixer-0.1.33-Setup.exe | `3851b91efde4be8d2905583fd0f680a10a898bacc34ee2d235b542d523229735` |
| SCMixer-0.1.33-UpdateRepo.zip | `c226b03bc10ba3ac6c4338891904a6a67920cb945c8030705949e7395b95abfe` |
| SCMixer-0.1.33-Silent.cmd | `7b179dcf41b04faabfd5d75843b8b47f21a7da1992aa93672eda0f1eff65b0c2` |

## Qualification du 2 décembre 2026

Les sept suites Qt passent. Le moteur compte 328 tests réussis sur 332, dont les essais SuperCollider de visualisation, d’égalisation et d’enregistrement. Les quatre échecs Windows concernent le refus d’arrêt pendant une restauration, la récupération de processus orphelins au redémarrage, la protection des processus appartenant à un service actif et la détection d’un port OSC occupé avant le démarrage du pilote. La publication stable reste en attente de ces corrections et de leur validation.

Les trois composants du dépôt de mise à jour ont été relus et leurs empreintes internes vérifiées. La mise à jour de la version précédente vers cette alpha a été effectuée sur Windows.
