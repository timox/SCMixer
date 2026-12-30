# Écouter pendant la conception du circuit VST3

1. À l’accueil, ouvrez **Configuration audio**. Si vous avez déjà ouvert le circuit, utilisez **SCMixer ▾ → Configuration audio**. Choisissez le pilote si nécessaire et cliquez sur **Démarrer**. Revenez dans **Circuit** pour reprendre votre travail, ou dans **Couloirs → Circuits…** pour créer ou rouvrir un circuit VST3.
2. Dans **Écoute de test**, choisissez le fichier à traiter sous **Entrée hôte**. Vous pouvez aussi utiliser les entrées 1 ou 1–2 du moteur. Avec un micro, portez un casque.
3. Pour simuler le bus auxiliaire, insérez un compresseur à sidechain ou affectez une enveloppe externe à un paramètre Faust. Choisissez un second fichier sous **Sidechain**. Exemple possible avec une basse en entrée et une grosse caisse en commande.
4. Cliquez sur **Lecture**. Les deux fichiers démarrent ensemble et bouclent indépendamment. Le second pilote le détecteur et reste inaudible au Master. Décochez **Envoyer le sidechain** pour simuler sa déconnexion sans perdre la synchronisation.
5. Ajustez les paramètres et les [liaisons](liaisons.md) pendant la lecture. Après un changement de routage ou de traitement, relancez l’écoute. Arrêtez la lecture pour changer de fichier.

La barre de navigation reste disponible pendant la conception. Sur une fenêtre étroite, ouvrez la liste des espaces pour retrouver **Circuit**. Quitter la carte arrête l’écoute et efface les fichiers de test sélectionnés. Les réglages du circuit sont conservés.

SuperCollider lit les WAV, AIFF et FLAC et envoie le résultat au Master de SCMixer. Les réglages du Master et les autres sons de la session restent audibles. Les fichiers de test ne font partie ni du circuit enregistré ni du plugin. Les modules Faust du catalogue sont fournis avec SCMixer. Aucun outil de développement ni fichier de configuration n’est nécessaire pour écouter.

Une fois le son réglé, passez à l’atelier graphique pour dessiner les commandes. La compilation du VST3 intervient uniquement à la fabrication finale dans SCMixer-Builder. Vérifiez alors l’automation, le rappel d’état et le branchement du bus auxiliaire dans votre hôte.

## Doser un effet ou une chaîne avec Wet/Dry

Dans la bibliothèque du couloir, ouvrez **Routage → Wet/Dry**. Placez **Wet** après le dernier effet et **Dry** juste avant le premier, dans le même couloir. Pour doser uniquement une réverbération placée après un égaliseur, choisissez Dry après l’égaliseur et Wet après la réverbération. Si la réverbération possède déjà son propre dosage, réglez-la sur 100 % traité pour éviter de mélanger deux fois le son direct.

Le composant démarre à 100 % Wet, ce qui conserve le son actuel. Pendant l’écoute, déplacez le curseur de l’inspecteur. À 0 % Wet, seul le son direct passe. À 50 %, chaque signal contribue pour moitié en amplitude. Contourner **Wet/Dry** laisse passer la chaîne traitée et conserve le dosage pour le retour.

Le réglage est enregistré dans le circuit et transmis au graphe exporté. Il reste fixe dans le plugin fabriqué. Les effets continuent à fonctionner à 0 % Wet. Les retards entre les deux signaux ne sont pas compensés et peuvent colorer le mélange.
