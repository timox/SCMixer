# Lecteur Link Audio dans le Design Studio

Créez une source fichier mono ou stéréo et cochez son option Link avant de créer le modèle du Studio. Dans une page de la maquette, choisissez **+ Lecteur Link Audio** : la brique reprend le lecteur de cette source. Chaque source Link possède un seul lecteur, y compris si vous le déplacez dans une page. Le choix **Couloir** désigne une autre source Link déjà présente dans le modèle ; la topologie audio reste celle du modèle exporté.

Dans l’exécutable Windows exporté, choisissez le fichier WAV, AIFF ou FLAC sur le poste de lecture et démarrez l’audio. Le chemin du fichier de conception n’est pas livré avec le modèle. Les lecteurs démarrent en **lecture indépendante** : le tempo et le transport Link ne commandent pas la lecture. La timeline reste la référence d’horodatage des blocs audio publiés.

**Ouvrir la forme d’onde et caler les beats…** ouvre la fenêtre dédiée commune. Choisissez le fichier, zoomez et placez le premier beat sur une attaque en cliquant ou en glissant. Ajustez le BPM pour aligner les autres lignes ; **Appliquer la grille au lecteur** transmet les deux paramètres à Faust. Aucun déplacement de la session Link ne résulte de cette édition. La grille verrouillée refuse les modifications. Le calage du dernier fichier est conservé avec les réglages de ce lecteur, sans créer de bibliothèque de grilles par morceau.

En pause, activez explicitement **Suivre le tempo et le transport Link** pour passer au suivi musical. Dans ce mode, **Lecture/arrêt agit sur le transport partagé**. **Leader de la session** choisit le lecteur qui propose sa grille ; **Publier ce flux audio sur Link** reste une action distincte, également disponible en lecture indépendante. Les cases reflètent l’état appliqué. Un refus reste explicite, sans changement silencieux de mode.

Depuis TimoxVasio, **Open shared player…** demande le `build.json` du paquet SCMixer qualifié. Son reçu identifie l’exécutable, sa révision et son SHA-256. Le même programme Qt est ouvert avec `--beat-grid` ; cette entrée exige un seul lecteur Link dans le modèle. Aucun autre décodeur ni moteur de lecture n’est ajouté dans Electron. Configurez et démarrez l’audio dans la console du lecteur ; l’ouverture de sa fenêtre ne change pas les câbles TimoxVasio.

Corrigez **BPM du fichier** et **Premier temps**, puis utilisez **Figer la grille** pour conserver ces valeurs dans le DSP FAUST. La publication de la grille corrigée est explicite. Le recalage du temps 1 est une autre commande. Il n’y a pas d’analyse automatique de grille ni d’asservissement continu de phase ; l’horodatage décrit le calcul hôte, sans calibration de la sortie physique.

Le composant de lecture commun est qualifié sous Windows et Linux ; ce parcours d’export fabrique un exécutable Windows. Les résultats des tests et leurs limites figurent dans la [fiche technique](audits/faust-file-link.md).
