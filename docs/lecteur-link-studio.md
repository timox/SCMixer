# Lecteur Link Audio dans le Design Studio

Créez une source fichier mono ou stéréo et cochez son option Link avant de créer le modèle du Studio. Dans une page de la maquette, choisissez **+ Lecteur Link Audio** : la brique reprend le lecteur de cette source. Chaque source Link possède un seul lecteur, y compris si vous le déplacez dans une page. Le choix **Couloir** désigne une autre source Link déjà présente dans le modèle ; la topologie audio reste celle du modèle exporté.

Dans l’exécutable Windows exporté, choisissez le fichier WAV, AIFF ou FLAC sur le poste de lecture et démarrez l’audio. Le chemin du fichier de conception n’est pas livré avec le modèle. Le lecteur simple conserve son fonctionnement indépendant ; les lecteurs Link partagent une session et son transport. **Lecture/arrêt agit sur toute la session Link.**

Chaque lecteur Link démarre en Follower, sans publication audio. **Leader de la session** choisit le lecteur qui propose sa grille ; **Publier ce flux audio sur Link** est une action distincte. Les cases reflètent l’état appliqué, y compris avant le chargement d’un fichier. Un refus est affiché dans le lecteur.

Corrigez **BPM du fichier** et **Premier temps**, puis utilisez **Figer la grille** pour conserver ces valeurs dans le DSP FAUST. La publication de la grille corrigée est explicite. Le recalage du temps 1 est une autre commande. Il n’y a pas d’analyse automatique de grille ni d’asservissement continu de phase ; l’horodatage décrit le calcul hôte, sans calibration de la sortie physique.

Le composant de lecture commun est qualifié sous Windows et Linux ; ce parcours d’export fabrique un exécutable Windows. Les résultats des tests et leurs limites figurent dans la [fiche technique](audits/faust-file-link.md).
