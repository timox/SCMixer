# SCMixer 0.1.34 pour Windows

L’assistant graphique et la commande silencieuse reconnaissent une installation déjà à jour en vérifiant les versions de l’interface et du moteur. Relancer la commande silencieuse avec la même version renvoie un succès et laisse la session ouverte. Si l’un des composants a une autre version, le parcours de mise à jour habituel s’applique.

Le démarrage du moteur vérifie les ports OSC avant de solliciter TimoxVasio. Après une interruption du service, SCMixer contrôle le propriétaire et la commande des processus audio enregistrés avant de les récupérer. Le lanceur respecte un refus d’arrêt du moteur pendant une restauration.

Dans **Mesures**, les ondes avant et après effets peuvent être figées ensemble pendant que le son continue. La cadence est réglable. Les panneaux du thème Ardoise sont repliables et détachables. L’égaliseur propose des bandes supplémentaires nommables, en cloche ou en coupe-bande.

## Installation

Prérequis Windows, Node.js 22 ou ultérieur et pilote ASIO TimoxVasio. SuperCollider 3.14.1 est inclus.

- **Première installation** — ouvrir `SCMixer-0.1.34-Setup.exe`.
- **Mise à jour** — placer `SCMixer-0.1.34-UpdateRepo.zip` dans le même dossier que le setup, fermer SCMixer et ouvrir le setup. Choisir le dossier de l’installation existante et confirmer.
- **Installation silencieuse** — placer les trois fichiers dans le même dossier et lancer `SCMixer-0.1.34-Silent.cmd`.
