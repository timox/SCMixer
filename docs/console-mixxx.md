# Console Mixxx et spectrogrammes

Revue préalable sur main 18e0f60 et maquette validée avec le modèle Mixxx à quatre platines.
Conserver les couleurs du thème, les contrôles clavier et les mesures de la carte.
Les six points sont en lecture seule sur le signal. Aucun changement de synthèse
ni de cadence de mesure. Le travail de dessin reste dans Qt, hors du moteur audio.

## Dessin

Pour une sonde pleine, le canevas recalculait jusqu’à 96 × 31 cases à chaque trame.
Le composant Qt conserve 96 colonnes de 31 bandes dans une image, décale les pixels
et calcule seulement les 31 nouvelles couleurs. Qt redimensionne toujours l’image
pour la présenter. Le trait supérieur indique une saturation ou un dépassement.
La disparition des mesures efface l’historique affiché.

## Passer du modèle à la console

Appliquer le modèle dans Session, puis ouvrir **Couloirs → Console fixe**. Le modèle
reste éditable en revenant à la carte. La vue ne crée aucune source, ne remplace
aucun DSP et ne change aucun envoi à l’ouverture. Ses commandes règlent la session
courante par les mêmes opérations révisées que l’inspecteur. Le fichier du modèle
reste inchangé.

La reconnaissance se fait à chaque changement de structure, sans dépendance au nom
du modèle ou au numéro des pistes. Une tranche par source stéréo, avec gain, EQ DJ
à quatre bandes, VCF (fréquence et résonance), volume, coupure et envoi Cue.
Les autres réglages du filtre restent ceux du modèle. Chaque tranche dessert
Master et Cue stéréo, avec EQ de sortie et volume. Les modèles avec insert VST3,
même contourné, sont exclus. Un refus indique le problème et conserve la carte.
Les réglages externes et les autres onglets restent accessibles.

La vue décharge la carte et sa bibliothèque. Les sondes temporaires suivent
les entrées avant gain et les fins de sortie. Chacune affiche le spectrogramme
du signal médian, les deux niveaux RMS (dBFS) et le nombre de trames au plafond
numérique. En revenant à la carte, on retrouve les points précédents.
Le spectrogramme médian peut masquer deux signaux en opposition de phase.

## Comparer

Dans la carte, placer les sondes aux entrées et après le volume de sortie
(si aucun traitement ne le suit). Rejouer le même passage. Dans chaque vue,
choisir **Comparer** et lancer la mesure de 10 secondes. Le compteur du processus
Qt est lu au début et à la fin uniquement. Une valeur de 100 % représente un cœur.
La charge scsynth est la dernière moyenne du serveur, avec sa propre fenêtre.
Le nombre de sondes seul ne garantit pas des points identiques. Une comparaison
de charge ne prouve pas l’identité des sorties. Celle-ci demande deux captures
alignées avec la même source, les mêmes réglages et la même horloge.

## Rejouer l’essai sur un autre modèle

1. Travailler dans une copie, sans VST. Relever les ports réellement ouverts après
   le démarrage. Contrôler que chaque entrée G/D reçoit un signal distinct.
2. Conserver fréquence, taille de bloc, version de scsynth, source numérique,
   réglages et destinations. Pour vérifier une écoute normalement muette, faire
   un second essai explicite avec un envoi Cue ouvert dans les deux copies.
3. Vérifier la liste de points et l’absence de point non placé dans
   `GET /api/lanes/spectrum`. Vérifier les deux RMS de chaque point dans
   les événements `laneSpectrum`. Un signal absent ne valide pas le chemin.
4. Comparer les temps CPU des processus séparément. Alterner les passages
   carte/console, puis console/carte. Laisser l’affichage se remplir avant de
   commencer et répéter au moins une fois la même configuration comme témoin.
5. Capturer les sorties numériques en float32 avec la même origine temporelle.
   Vérifier la longueur, les canaux, les absences de blocs et les valeurs non
   finies. Soustraire sans normalisation ni recalage automatique. Relever le
   maximum absolu et les empreintes des données audio, hors métadonnées WAV.
   Des empreintes différentes interdisent de conclure à l’identité bit à bit.
   Répéter à l’identique pour distinguer la variabilité du banc de l’effet de la vue.

## Décisions de conception

- Conserver une seule chaîne de signal et un seul contrat de paramètres. La vue
  projette le graphe existant et ne génère ni nouveau SynthDef ni preset alternatif.
- Décharger les éléments graphiques coûteux et faire en C++ les calculs répétitifs
  mesurés. Conserver l’agencement, les commandes et l’accessibilité en QML.
- Pour chaque nouvelle famille de consoles, tester les capacités et les
  incompatibilités avant de construire les contrôles. Éviter les conditions
  fondées sur le nom de fichier ou un identifiant local.
- Ne pas supprimer un filtre neutre ou contourné sans étudier son état interne,
  la latence et la reprise. Un changement de DSP demande un essai séparé avec
  variation des réglages, transitoires et contrôle de la phase.

## Résultats locaux sur quatre platines

Essai Linux, Qt 6.8.2 hors écran en rendu logiciel, 1 800 × 900. Rejeu de six
flux synthétiques de 31 bandes dans la vue réelle. Après 96 colonnes de chauffe,
60 lots espacés de 66 ms. Médianes de trois passages alternés, en % d’un cœur
pour le processus de test Qt uniquement.

| Vue | CPU |
|---|---:|
| Carte initiale | 55,77 % |
| Carte avec historique C++ | 17,07 % |
| Console fixe | 7,31 % |

Mesures avant les ajustements clavier et fiches DSP. Elles ne prédisent ni la
charge de Windows ni celle de toute l’application.

Essai audio séparé sous PipeWire/JACK à 48 kHz, périodes de 1 024, huit entrées
distinctes, envoi Cue de la première platine ouvert pour le test. Comparaison
des placements de sondes carte et console sur les quatre sorties, six captures
de 196 608 échantillons par canal après autant de chauffe, par stimulus.

- Trois sinusoïdes par entrée, six captures identiques bit à bit.
- Deux sinusoïdes, écart maximal 3,55 × 10⁻¹⁵, également entre répétitions
  de la même configuration. Cue identique. Pas de garantie générale bit à bit.
- 6 674 UGens dans les deux cas. Médianes scsynth respectives de 27,20 et
  26,20 %, puis de 27,89 et 27,83 % sur l’autre stimulus. Aucun gain moteur établi.

## Compiler une console Windows depuis SCMixer

Voir le [parcours de préparation et d’association d’une maquette](preparer-une-maquette-portable.md) pour les étapes dans SCMixer.

L’aperçu et l’export local fonctionnent sans compte GitHub. Dans **Session**, choisir **Préparer la maquette…** sur la ligne d’un modèle sauvegardé avec ses sorties. Le moteur vérifie la copie enregistrée sans appliquer la session. Une incompatibilité est indiquée dans Session. La fenêtre Qt montre les mêmes six tranches que le portable pour un essai sans audio ni pilote. Les sondes restent au repos. La disposition des tranches reste fixe. **Modifier la maquette…** permet de choisir l’orientation de l’EQ, les libellés et une icône, avec les onglets **Notice** et **Info** dans la fenêtre. **Fiches DSP** ouvre le dictionnaire du moteur pour le gain, DJ EQ 4, DJ VCF, le mixage et les traitements de sortie.

**Exporter pour GitHub Actions…** enregistre un fichier local `Mixer.scmixer.json`. Le format `scmixer.mixer4.v1` fixe le graphe et les six sondes. `first` donne les premiers canaux des quatre paires puis de Master et Cue. Chaque ligne de `strips` contient gain, air, présence, corps, grave, fréquence, résonance, activation du VCF, volume, muet et envoi Cue. Pour les deux sorties, air, présence et grave pilotent les trois bandes. Le fichier contient les nombres à leur précision d’origine, ainsi que le nom affiché et les personnalisations choisies pour la maquette. Ce fichier dépend du générateur du dépôt. Garder le modèle SCMixer pour les modifications.

Pour envoyer le fichier plus tard, même après avoir fermé SCMixer, utiliser GitHub CLI dans son dossier. Le nom public est facultatif.

```sh
gh workflow run mixxx-portable.yml --repo timox/SCMixer --ref main -F model=@Mixer.scmixer.json -f "model_name=4x2 input from Mixxx - 2EQ - output Master and Cue"
```

Pour lancer la compilation, installer [GitHub CLI](https://cli.github.com/) sur le poste qui exécute SCMixer, puis se connecter une fois avec `gh auth login` à github.com. Le compte doit pouvoir lancer les workflows de timox/SCMixer (Actions en écriture). Le poste de lecture du ZIP n’a besoin ni de GitHub CLI ni de SuperCollider.

1. Dans **Session**, enregistrer un modèle DJ avec sorties, puis ouvrir **Préparer la maquette…**. Vérifier les quatre paires ASIO, Master et Cue dans l’aperçu.
2. Examiner **Constantes du modèle** et cliquer sur **Associer la maquette**. Exporter le seul fichier `Mixer.scmixer.json` avec **Exporter pour GitHub Actions…**.
3. Envoyer le fichier à l’aide de la commande ci-dessus. GitHub reçoit les indices de canaux et les valeurs de réglage, ainsi que l’éventuel nom public fourni à la commande. Vérifier que les tâches portable, verify-zip et draft ont réussi, puis extraire tout le ZIP du brouillon et lancer l’exécutable versionné.

Le générateur accepte quatre tranches stéréo avec le gain, DJ EQ 4, DJ VCF passe-bas (actif ou contourné), volume, muet et envoi Cue post-fader à 0 dB. Master et Cue ont leur EQ trois bandes et leur niveau. Conserver les fréquences et les autres traitements du modèle Mixxx d’origine. Les paires peuvent être réordonnées. Les états Muet sont conservés sur les tranches et les sorties. Les solos, les effets actifs limités à un côté de la paire, les VST même contournés, les bus supplémentaires et les formules modifiées sont refusés. Six sondes fixes remplacent la disposition des mesures. Les libellés de tranches sont génériques. La console fonctionne à 48 kHz avec taille du tampon et paires ASIO réglables avant démarrage. Les réglages de jeu sont temporaires. Voir le [guide du ZIP](../experiments/qt-faust/portable/README.md).

### Versions portables Windows

Le champ `version` de `experiments/qt-faust/portable/model.json` versionne le modèle DJ indépendamment de SCMixer. Chaque profil compilé est identifié par le SHA-256 de son fichier `model.json`. Le fichier `build.json` conserve cette empreinte, le commit, le numéro d’exécution et la tentative.

Exemple de nom dans l’archive `SCMixer-4x2-input-from-Mixxx-2EQ-output-Master-and-Cue-1.0.0-build.42-Windows-x64.zip` : `SCMixer-4x2-input-from-Mixxx-2EQ-output-Master-and-Cue-1.0.0-build.42.exe`. Le numéro provient du workflow **Compilation modèle portable**. Dans GitHub Actions, le paramètre facultatif `model_name` nomme la compilation, le programme et le brouillon. Utiliser des lettres ASCII, chiffres, espaces et tirets en commençant par une lettre ou un chiffre. Le nom est visible dans l’historique. Il ne change aucun traitement. Sans ce paramètre, le modèle intégré conserve son nom complet et un profil numérique envoyé par SCMixer garde le nom générique SCMixer DJ afin de ne pas transmettre de nom privé. Une recompilation de cette même exécution ajoute `-r2`, puis `-r3`, etc. La version numérique Windows reste 1.0.0.42 pour ces tentatives. Ses quatre champs sont limités à 65535 par Windows.

Une exécution manuelle sur main, dépose le ZIP contrôlé dans une nouvelle release **draft**. Elle reste privée aux collaborateurs disposant des droits nécessaires. Les PR produisent uniquement un artefact de test. L’EXE a besoin des DLL de son dossier.

### Socle des exécutables portables

Réutiliser `PortableWindow.h` pour le cycle de vie audio, `DevicePanel.h` et `Routing.h` pour la sélection des ports, `Driver.h` pour ASIO, `Timox.h` pour le transport et la vérification, `Journal.h` pour les traces. Le modèle fournit ses nombres de paires, les affectations de départ, ses noms de tranches, sa description des routes et ses traitements. Aucune copie du pilote par modèle. Les sondes lisent des fenêtres complètes de 64 échantillons, indépendamment du tampon choisi.

Le test Windows utilise des ports locaux éphémères. Il doit recevoir une publication sans id puis une lecture de l’état sans envoyer de réponse WebSocket. Il contrôle aussi les affectations et les sorties partielles. Les traces synthétiques restent dans test.log. Un refus est visible et l’utilisateur peut relancer explicitement la publication.

### WASAPI sous Windows

Dans la console portable, ouvrir **Configuration audio**, choisir **WASAPI**, puis sélectionner une sortie et une entrée de la même interface Windows. Choisir **Partagé** ou **Exclusif**. En partagé, Windows peut mélanger le flux avec d’autres applications. En exclusif, fermer les applications qui utilisent le périphérique et vérifier que Windows autorise le contrôle exclusif. Le portable ouvre à 48 kHz. Un format refusé ou un nombre de canaux insuffisant est signalé dans la fenêtre et le journal.

Adapter les paires à la capacité annoncée par Windows. Sur une seule paire de sortie, régler Master ou Cue sur 1–2 et déclarer l’autre sortie **Non utilisée**. Procéder de même pour les platines qui dépassent les entrées disponibles. Le choix du pilote et ses paires se font à l’ouverture du portable. Le fichier du modèle reste utilisable avec ASIO et TimoxVasio.
