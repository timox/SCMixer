# Écouter pendant la conception du circuit VST3

1. À l’accueil, ouvrez **Configuration audio**. Si vous avez déjà ouvert le circuit, utilisez **SCMixer ▾ → Configuration audio**. Choisissez le pilote si nécessaire et cliquez sur **Démarrer**. Revenez dans **Circuit** pour reprendre votre travail, ou dans **Couloirs → Circuits…** pour créer ou rouvrir un circuit VST3.
2. Dans **Écoute de test**, choisissez le fichier à traiter sous **Entrée hôte**. Vous pouvez aussi utiliser les entrées 1 ou 1–2 du moteur. Avec un micro, portez un casque.
3. Choisissez éventuellement un second fichier sous **Sidechain**, par exemple une grosse caisse pour commander la compression d’une basse. Pour entendre son effet, insérez un compresseur à sidechain ou affectez une enveloppe externe à un paramètre Faust.
4. Cliquez sur **Lecture**. Les deux fichiers démarrent ensemble et bouclent indépendamment. Le second pilote le détecteur et reste inaudible au Master. Décochez **Envoyer le sidechain** pour simuler sa déconnexion sans perdre la synchronisation.
5. Ajustez les paramètres et les [liaisons](liaisons.md) pendant la lecture. Après un changement de routage ou de traitement, relancez l’écoute. Arrêtez la lecture pour changer de fichier.

La barre de navigation reste disponible pendant la conception. Sur une fenêtre étroite, ouvrez la liste des espaces pour retrouver **Circuit**. Quitter la carte arrête l’écoute et efface les fichiers de test sélectionnés. Les réglages du circuit sont conservés.

SuperCollider lit les WAV, AIFF et FLAC et envoie le résultat au Master de SCMixer. Les réglages du Master et les autres sons de la session restent audibles. Les fichiers de test ne font partie ni du circuit enregistré ni du plugin. Les modules Faust du catalogue sont fournis avec SCMixer. Aucun outil de développement ni fichier de configuration n’est nécessaire pour écouter.

Une fois le son réglé, passez à l’atelier graphique pour dessiner les commandes. La compilation du VST3 intervient uniquement à la fabrication finale dans SCMixer-Builder. Vérifiez alors l’automation, le rappel d’état et le branchement du bus auxiliaire dans votre hôte.

## Couper le sidechain

Chaque circuit de l’atelier VST3 dispose d’une entrée auxiliaire stéréo, même si aucun effet ne l’utilise encore. Dans le séquenceur, choisissez la piste source et réglez son niveau d’envoi vers le bus **Sidechain** du plugin.

Dans l’atelier graphique, retrouvez **Sidechain → Actif** sur la tranche d’entrée. L’interrupteur est activé par défaut. Désactivez-le pour envoyer du silence aux détecteurs du circuit, sur les deux canaux. Le traitement de l’entrée principale continue. Réactivez-le pour retrouver l’envoi du séquenceur. Sans envoi, le bus reste silencieux. La case **Envoyer le sidechain** de l’écoute de test agit uniquement sur le second fichier.

## Doser un effet ou une chaîne avec Wet/Dry

Dans la bibliothèque du couloir, ouvrez **Routage → Wet/Dry**. Placez **Wet** après le dernier effet et **Dry** juste avant le premier, dans le même couloir. Pour doser uniquement une réverbération placée après un égaliseur, choisissez Dry après l’égaliseur et Wet après la réverbération. Si la réverbération possède déjà son propre dosage, réglez-la sur 100 % traité pour éviter de mélanger deux fois le son direct.

Pour vérifier le trajet, sélectionnez à nouveau **Wet/Dry** sur la carte. Dans l’inspecteur, **Dry · avant** indique le premier effet et **Wet · après** le dernier. Pour doser un seul effet, vérifiez que les deux listes affichent le même numéro et le même nom. Pour étendre la chaîne, déplacez d’abord la limite extérieure. Le dosage reste enregistré quand vous déplacez ces points ou remplacez un effet. Relancez l’écoute après une modification du routage.

Le composant démarre à 100 % Wet, ce qui conserve le son actuel. Pendant l’écoute, déplacez le curseur de l’inspecteur. À 0 % Wet, seul le son direct passe. À 50 %, chaque signal contribue pour moitié en amplitude. Contourner **Wet/Dry** laisse passer la chaîne traitée et conserve le dosage pour le retour.

L’atelier graphique propose **Wet/Dry** sur la tranche du traitement, avec un potentiomètre de dosage et un interrupteur **Actif**. Le plugin reprend le dosage enregistré dans le circuit et permet de le modifier et de l’automatiser. Les effets continuent à fonctionner à 0 % Wet. Les retards entre les deux signaux ne sont pas compensés et peuvent colorer le mélange.
