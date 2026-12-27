# Console Mix et spectrogrammes

Revue préalable sur main 18e0f60 et maquette validée avec le modèle Mix à quatre platines.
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
| Carte initiale | 55.77 % |
| Carte avec historique C++ | 17.07 % |
| Console fixe | 7.31 % |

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
  26.20 %, puis de 27,89 et 27.83 % sur l’autre stimulus. Aucun gain moteur établi.

## Compiler une console Windows depuis SCMixer

Voir le [parcours de préparation et d’association d’une maquette](preparer-une-maquette-portable.md) pour les étapes dans SCMixer.

Dans **Session**, ouvrez **Préparer la maquette…** sur un modèle enregistré.
Vérifiez les entrées, Master et Cue, puis cliquez sur **Enregistrer la
maquette**. **Exporter le JSON…** produit `Mixer.scmixer.json` après validation
par le moteur SCMixer.

**Exporter → Lancer la compilation Windows** demande le build au moteur
(`POST /api/models/{id}/build`). Le moteur valide l’export, le minifie, le
compresse (gzip, base64, préfixe `scmixer.gz64:`) et appelle l’API GitHub : le
formulaire **Run workflow** accepte au plus 65 535 caractères, moins qu’un export
indenté, et ne sert donc pas à coller le JSON. Le jeton, le dépôt et la
branche se renseignent dans **Exporter → Réglages GitHub…**
([marche à suivre](preparer-une-maquette-portable.md#renseigner-le-jeton-github)). L’option **Qualifier l’audio pendant
la compilation** active `verify_audio`. Le message d’état donne l’identifiant de
suivi, visible dans le nom de l’exécution ; **Ouvrir la compilation Windows**
affiche les exécutions.

Sans réglage, la compilation part vers `timox/SCMixer-Builder`, dépôt public. Pour un modèle confidentiel, choisissez votre copie
privée. Les portables publiés se téléchargent dans [ses releases](https://github.com/timox/SCMixer-Builder/releases).

Chaque essai produit le portable demandé, sans écrire dans Git. Pour publier une définition, suivez le [guide de la bibliothèque](../models/README.md).
Sans SCMixer, GitHub CLI peut envoyer un fichier exporté s’il tient dans la limite
de 65 535 caractères une fois minifié ; sinon, compressez-le au même format
que le moteur. L’option `verify_audio` qualifie les sondes et le fader d’une
source routée avec un signal de test. Le compte GitHub doit pouvoir lancer les workflows
du dépôt. L’envoi transmet le nom du modèle, ses réglages et sa disposition.

```sh
model=$(python -c "import base64,gzip,json,sys; d=json.load(open(sys.argv[1],encoding='utf-8')); print('scmixer.gz64:'+base64.b64encode(gzip.compress(json.dumps(d,separators=(',',':')).encode())).decode())" Mixer.scmixer.json)
gh workflow run portable.yml --repo timox/SCMixer-Builder --ref main -f "model=$model" -f "model_name=4 platines"
```

Après compilation, extrayez le ZIP complet. Pour afficher l’exécutable et sa
version sur le modèle d’origine, importez le `build.json` via **Exporter →
Associer un build…** dans SCMixer.

Le JSON au format `scmixer.mixer.v3` contient `graph` (`scmixer.graph.v1`) :
les couloirs, le programme complet de chacun dans l’ordre d’exécution avec ses
arguments, ses destinations et la liste des SynthDefs à construire. Il contient
aussi `layout` pour la présentation (`layout.interface` : briques, onglets,
constantes, ordre des réglages dans `dsp[id].order`, grandes commandes dans `large`, autres tailles dans `sizes`, valeurs des constantes dans `values`, échelle, police et place des libellés dans `scale`, `labelSize` et `labelPlace`, colonnes, cases et tailles des lignes dans `dsp[id].columns`, `cells`, `rowHeights` et `columnWidths`, tableaux des onglets dans `pages`, titres et couleurs des bandes et des sorties et onglet des couloirs dans `blocks`, étiquettes dans `elements`, forme d’un seul réglage dans `shapes`, moments de mesure dans `probes`) et `model` pour l’identifiant et les deux révisions. Le workflow
revalide le graphe et la maquette (`profile_data.py`), puis :

1. le moteur écrit le script sclang des SynthDefs (`engine/tools/portable-sc.mjs`) ;
   une variante est recompilée depuis sa formule, jamais depuis du code reçu ;
2. sclang construit chaque SynthDef avec la métadonnée `mxPortable`
   (`portable_defs.py`, surcharge `sc/SystemOverwrites/PortableTrigger.sc`) ;
3. FaustCollision les traduit et Faust produit une classe par SynthDef (`Dsps.h`) ;
4. `graph_data.py` écrit les tables de l’exécuteur (`GraphData.h`).

En CI, `test_graph.py` vérifie une seule fois le routage de l’exécuteur sur un graphe de référence, indépendamment des modèles compilés.

Sans JSON, le workflow compile le modèle Mix quatre platines de
`experiments/qt-faust/portable/default-model.json`, régénéré par
`node engine/tools/export-portable-default.mjs` et vérifié par les tests du moteur.

### Versions portables Windows

Le champ `version` du `model.json` produit par `profile_data.py` versionne le format du portable indépendamment de SCMixer (2.0.0 pour le graphe généralisé). Chaque modèle compilé est identifié par le SHA-256 de son fichier `model.json`, qui contient le graphe et la maquette. Le fichier `build.json` conserve cette empreinte, le commit, le numéro d’exécution et la tentative.

Exemple de nom dans l’archive `SCMixer-4x2-input-from-Mix-2EQ-output-Master-and-Cue-2.0.0-build.42-Windows-x64.zip` : `SCMixer-4x2-input-from-Mix-2EQ-output-Master-and-Cue-2.0.0-build.42.exe`. Le numéro provient du workflow **SCMixer · Essai ponctuel**. Dans GitHub Actions, le paramètre facultatif `model_name` nomme la compilation, le programme et le ZIP. Utiliser des lettres ASCII, chiffres, espaces et tirets en commençant par une lettre ou un chiffre. Le nom est visible dans l’historique. Il ne change aucun traitement. Sans ce paramètre, le modèle intégré conserve son nom complet et un profil numérique envoyé par SCMixer garde le nom générique SCMixer DJ pour le nom du fichier et de la release. Une recompilation de cette même exécution ajoute `-r2`, puis `-r3`, etc. La version numérique Windows reste 2.0.0.42 pour ces tentatives. Ses quatre champs sont limités à 65535 par Windows.

Chaque [compilation manuelle](workflows.md#modèle-maquette-et-exécutable) produit un ZIP dans **Actions → Artifacts**, sans créer de release ni de brouillon. Attendez la réussite du test de l’archive, puis extrayez le dossier entier. L’EXE a besoin des DLL de son dossier.

### Socle des exécutables portables

Réutiliser `PortableWindow.h` pour le cycle de vie audio, `DevicePanel.h` et `Routing.h` pour la sélection des ports, `Driver.h` pour ASIO, `Timox.h` pour le transport et la vérification, `Journal.h` pour les traces. Le graphe fournit ses ports physiques (largeur et premier canal), ses couloirs, ses routes et ses traitements. Aucune copie du pilote par modèle. Les sondes lisent des fenêtres complètes de 64 échantillons, indépendamment du tampon choisi.

Le test Windows utilise des ports locaux éphémères. Il doit recevoir une publication sans id puis une lecture de l’état sans envoyer de réponse WebSocket. Il contrôle aussi les affectations et les sorties partielles. Les traces synthétiques restent dans test.log. Un refus est visible et l’utilisateur peut relancer explicitement la publication.

### WASAPI sous Windows

Dans la console portable, ouvrir l’onglet **Configuration**, choisir **WASAPI**, puis sélectionner une sortie et une entrée de la même interface Windows. Choisir **Partagé** ou **Exclusif**. En partagé, Windows peut mélanger le flux avec d’autres applications. En exclusif, fermer les applications qui utilisent le périphérique et vérifier que Windows autorise le contrôle exclusif. Le portable ouvre à 48 kHz. Un format refusé ou un nombre de canaux insuffisant est signalé dans la fenêtre et le journal.

Adapter les ports à la capacité annoncée par Windows. Sur une seule paire de sortie, régler Master ou Cue sur 1–2 et déclarer l’autre sortie **Non utilisée**. Procéder de même pour les sources qui dépassent les entrées disponibles. Le choix du pilote et des ports se fait à l’ouverture du portable. Le fichier du modèle reste utilisable avec ASIO et TimoxVasio.
