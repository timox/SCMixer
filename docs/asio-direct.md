# Choisir le pilote audio sous Windows

Dans **Diagnostic → Moteur et journal**, arrêtez le moteur avant tout changement. Trois commandes sont disponibles dans le panneau Moteur.

- **Utiliser TimoxVasio** relie les applications entre elles. Il doit être installé pour utiliser ce mode.
- **Choisir ASIO direct…** relie scsynth aux entrées et sorties de l’interface. Les ports virtuels de Mixxx ou Renoise ne sont plus disponibles sur ce trajet. Si le pilote est exclusif, libérez-le d’abord dans les autres applications, y compris TimoxVasio. SCMixer ne les arrête pas.
- **Choisir WASAPI direct…** ouvre l’entrée et la sortie Windows de la même interface. Le mode **Partagé** ou **Exclusif** se choisit avant d’enregistrer. TimoxVasio est facultatif pour les deux modes directs.

Choisissez votre interface. Vérifiez le nombre d’entrées et sorties, la fréquence et le tampon préféré. **Panneau ASIO…** ouvre les réglages du fabricant. Relisez les capacités après un changement. Avec deux sorties, choisissez **Master seul** ou **Cue seul** sur 1–2. La session conserve son câblage. Les destinations supplémentaires sont incompatibles avec ce mode.

Si une inspection reste sans réponse pendant dix secondes, SCMixer arrête uniquement la sonde isolée, signale l’erreur et libère la commande. Le moteur et TimoxVasio restent intacts. Une réponse tardive ne change pas le pilote sélectionné. Le panneau constructeur reste interactif jusqu’à sa fermeture.

Cliquez sur **Enregistrer ASIO**, puis **Démarrer**. Le choix reste local dans le fichier audio.json du dossier de données. Le moteur vérifie à nouveau le pilote au démarrage. Il signale les canaux absents et ne bascule pas sur un autre pilote.

Dans **Mixage**, choisissez les entrées de l’interface. Dans **Routage**, corrigez si nécessaire la paire principale de chaque sortie, même moteur arrêté. À partir de quatre sorties, les destinations physiques dans **Couloirs** suivent les numéros ASIO de la session. SCMixer gère jusqu’à 256 entrées et les quatre premières paires de sortie. Par exemple, avec huit sorties, vérifiez dans le panneau constructeur quelles paires parmi 1–2, 3–4, 5–6 et 7–8 alimentent les casques.

## Vérification

À niveau réduit, testez séparément une source sur Master puis sur Cue. Vérifiez la paire réellement audible. Répétez après fermeture et réouverture, puis arrêtez le moteur et revenez au mode TimoxVasio. Un pilote occupé ou absent doit produire une erreur visible.

En développement, définissez SCMIXER_ASIO_PROBE avec le chemin absolu du binaire scmixer-asio.exe compilé avec le bureau. L’installeur le place à côté de scmixer.exe. L’API locale expose GET, POST et PUT sur /api/engine/audio. La sonde ponctuelle utilise l’interface COM ASIO x64 sans lancer de flux audio.
