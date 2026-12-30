# Écouter pendant la conception du circuit VST3

1. Démarrez le moteur audio de SCMixer. Ouvrez un circuit VST3 dans l’éditeur de circuits.
2. Dans **Écoute de test**, choisissez le fichier à traiter sous **Entrée hôte**. Vous pouvez aussi utiliser les entrées 1 ou 1–2 du moteur. Avec un micro, portez un casque.
3. Pour simuler le bus auxiliaire, insérez un compresseur à sidechain ou affectez une enveloppe externe à un paramètre Faust. Choisissez un second fichier sous **Sidechain**. Exemple possible avec une basse en entrée et une grosse caisse en commande.
4. Cliquez sur **Lecture**. Les deux fichiers démarrent ensemble et bouclent indépendamment. Le second pilote le détecteur et reste inaudible au Master. Décochez **Envoyer le sidechain** pour simuler sa déconnexion sans perdre la synchronisation.
5. Ajustez les paramètres et les [liaisons](liaisons.md) pendant la lecture. Après un changement de routage ou de traitement, relancez l’écoute. Arrêtez la lecture pour changer de fichier.

SuperCollider lit les WAV, AIFF et FLAC et envoie le résultat au Master de SCMixer. Les réglages du Master et les autres sons de la session restent audibles. Les fichiers de test ne font partie ni du circuit enregistré ni du plugin. Les modules Faust du catalogue sont fournis avec SCMixer. Aucun outil de développement ni fichier de configuration n’est nécessaire pour écouter.

Une fois le son réglé, passez à l’atelier graphique pour dessiner les commandes. La compilation du VST3 intervient uniquement à la fabrication finale dans SCMixer-Builder. Vérifiez alors l’automation, le rappel d’état et le branchement du bus auxiliaire dans votre hôte.
