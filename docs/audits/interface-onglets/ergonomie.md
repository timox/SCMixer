# Ergonomie des onglets et parcours de SCMixer

> **Référence de conception de décembre 2026.** Les constats et résultats de tests concernent la révision examinée. Pour utiliser la version publiée, consultez le [guide de démarrage](../../guide-demarrage.md).

## Trois corrections prioritaires

1. **Rendre l’arrêt du WAV immédiatement accessible.** Dans Session à 1280 × 800, un enregistrement Master confirmé est en cours. Le panneau mesure 355 px. Le bouton Arrêter commence à 427 px et finit à 559 px. Le texte d’état commence à 569 px. L’opérateur doit découvrir le défilement horizontal pendant une prise. Donner à l’état et à Arrêter la première rangée en cours de prise, puis placer le format et les commandes secondaires dessous. Dans les autres onglets, un témoin compact « REC Master » peut ramener à Session, uniquement pendant une prise ou une pause. [Capture en cours de prise](captures/session-enregistrement.png) · [Sonde de géométrie](tst_captures.qml)
2. **Garantir l’accès à Panic.** À la largeur minimale, la commande est tronquée. Dans la sonde Qt, le contrôle expose `activeFocusOnTab=false`, un rôle accessible égal à zéro et un nom vide. Le composant repose sur un Rectangle et une MouseArea. Réserver la place de Panic au redimensionnement, puis employer un bouton Qt avec nom, focus visible et activation clavier. Appliquer ce changement au composant partagé et vérifier que chaque activation envoie une seule commande. [Mixage compact](captures/mixage-compact.png) · [ActionButton.qml](../../../desktop/qml/controls/ActionButton.qml)
3. **Synchroniser onglet et contenu au clavier.** Depuis Mixage, donner le focus à l’onglet puis appuyer sur →. Dans la sonde, la TabBar passe à l’index 1 et Mixage perd sa coche, alors que le contenu reste à l’index 0. Le changement de famille est déclenché dans `onClicked`. Faire converger les chemins souris et clavier vers une sélection unique. Vérifier ← et → entre familles et espaces personnels, y compris au retour d’un panneau flottant. [OngletsEspaces.qml](../../../desktop/qml/espace/OngletsEspaces.qml)

## Parcours par espace

| Parcours | Constat et conséquence | Amélioration et preuve attendue |
|---|---|---|
| [Mixage](captures/mixage.png) → source → Traitements | La commande locale permet de rejoindre la source choisie. Les contrôles personnalisés de type bascule partagent une interaction par souris. Un utilisateur au clavier peut atteindre le champ numérique d’un knob puis rencontrer une bascule inaccessible. | Conserver la saisie numérique précise. Parcourir une tranche au clavier, identifier source, réglage, valeur et unité, puis manipuler la coupure et ouvrir la fiche. Vérifier le retour de focus sur l’élément d’origine. [Knob](../../../desktop/qml/controls/Knob.qml) · [Toggle](../../../desktop/qml/controls/Toggle.qml) |
| [Traitements](captures/traitements.png) → chaîne → étage | La chaîne horizontale dépasse le bord droit. Le choix de l’étage dépend d’une MouseArea, alors qu’une chaîne étendue contient des éléments hors champ. Le témoin d’activité audio et la sélection répondent à deux questions différentes. | Offrir la navigation d’étage au clavier et amener l’étage choisi dans le champ visible. Le lecteur d’écran doit annoncer, par exemple, « Égaliseur, actif, sélectionné ». Tester premier et dernier étage, étage contourné et changement de source. [ChainStrip](../../../desktop/qml/controls/ChainStrip.qml) |
| [Mesures](captures/mesures.png) → comparer une source | Dans la disposition initiale, le spectre Master arrêté occupe la plus grande zone. Les courbes de source disposent d’une colonne étroite. | Au repos, réduire la hauteur demandée par le spectre. Dans la zone récupérée, montrer quelle source est comparée et donner la place à ses mesures. Vérifier une source silencieuse, une mesure désactivée et une acquisition en cours séparément. |
| [Session](captures/session.png) → capturer ou rappeler | Le regroupement des presets et de la capture libère l’espace Mixage. Le transport coupe ses dernières commandes alors que le panneau voisin dispose de place. | Garder les réglages permanents dans Session. Vérifier que le rectangle entier des commandes primaires tient dans le panneau, avant et pendant une prise, y compris après détachement. |
| [Diagnostic](captures/diagnostic.png) → lire le Journal du moteur, puis consulter Routage dans Mixage | À la largeur de départ, le titre du journal empiète sur la commande de suivi. Un échec du GET initial du journal ne produit aucun message dans ce panneau, qui ne traite que les réponses et événements. Routage expose déjà une bannière pour l’erreur du pilote. | Raccourcir l’en-tête du journal en gardant visibles le compteur et le suivi. Distinguer « Chargement », « Aucun événement », « Journal indisponible » et « Dernières lignes reçues ». Garder les lignes sur un échec, permettre de réessayer et ne pas déplacer la lecture si l’utilisateur est remonté. [Journal](../../../desktop/qml/tabs/LogTab.qml) · [Routage](../../../desktop/qml/tabs/RoutingTab.qml) |

## Espaces, détachement et fiches DSP

**Création et récupération d’un espace.** Saisir « Session » puis cocher Console. La sonde observe une sélection d’un panneau et un bouton Créer désactivé. L’éditeur ne donne aucune explication au nom déjà pris. Afficher « Ce nom est déjà utilisé » près du champ et indiquer le minimum de sélection. Lorsque tous les panneaux ont été repliés, la sonde compte deux panneaux membres et zéro visible dans Session. La barre du haut permet toujours de les récupérer. Un message « Tous les panneaux sont repliés » et une commande de réouverture expliciteraient cet état. [Nom déjà utilisé](captures/espace-nom-reserve.png) · [Session repliée](captures/session-repliee.png)

**Déplacement.** Le code rattache le panneau lorsque sa fenêtre satellite est fermée. Les boutons de repli et détachement disposent d’un nom accessible. Conserver ces conventions. Compléter le nom de détachement avec le titre du panneau. Proposer dans son menu « Échanger la place avec… » pour obtenir au clavier le résultat du glisser-déposer. Tester le focus après fermeture de la fenêtre satellite et la récupération d’un panneau détaché après changement de famille. [Panneau](../../../desktop/qml/espace/Panneau.qml) · [Échange entre zones](../../../desktop/qml/espace/FenetrePanneaux.qml)

**Fiche et variante.** La fiche regroupe l’aide, les relations entre paramètres et les notes. L’éditeur signale les refus du moteur et empêche la double soumission pendant une requête. En revanche, la sélection d’une autre variante remplace immédiatement les trois champs du brouillon, même si sa formule a changé. Préserver le brouillon par variante ou proposer « Conserver / Abandonner / Revenir » au changement de sélection et à la fermeture. Étendre le surlignage au focus clavier. Tester une erreur de syntaxe, un refus d’application et le retour à l’original en conservant la cible affichée et les notes personnelles. [Fiche](captures/fiche.png) · [Sélection et erreurs de variante](https://github.com/timox/SCMixer/blob/ace7c377b6a964860cae191a70f532f6a8052ce2/desktop/qml/controls/DspVariants.qml) · [Fiche commune](https://github.com/timox/SCMixer/blob/ace7c377b6a964860cae191a70f532f6a8052ce2/desktop/qml/controls/DspImplementation.qml)

## Règles à transmettre aux prochains agents

- Toute commande d’urgence ou de fin d’une opération en cours doit rester entièrement visible à la largeur minimale de son panneau. Le test doit comparer ses limites à la zone visible et l’actionner dans la fenêtre complète. Les tests existants du transport vérifient déjà les commandes et les valeurs publiées. [Tests du transport](../../../desktop/tests/qml/tst_recording.qml)
- Chaque geste principal possède un équivalent clavier et un nom accessible. Tester le trajet aller et retour avec Tab, Maj+Tab, flèches, Entrée ou Espace selon le contrôle. Identifier séparément focus, sélection et activité audio.
- Toute commande désactivée par un choix utilisateur indique le prérequis près de l’endroit à corriger. Une panne de lecture indique la dernière information confirmée et l’action de reprise. La navigation, le repli et le détachement restent des opérations d’affichage.
- Vérifier les cinq familles à la largeur minimale et à 1280 × 800, avec libellé de source long, capture active, clavier et panneau détaché. Ajouter à la recette Windows un écran à 150 %, deux écrans à échelles différentes et un passage Narrateur. Les tests de disposition existants constituent le point de départ. [Tests des espaces](../../../desktop/tests/qml/tst_espace.qml)

**Portée des vérifications.** Inspection du QML courant, captures Qt sur fixtures et sonde clavier, géométrie et visibilité avec un client API simulé. Le changement d’onglet pendant la prise simulée ne déclenche aucune mutation dans cette sonde. Les comportements de brouillon et d’erreur du journal ont été identifiés par lecture du code. Restent à valider sur poste réel le lecteur d’écran Windows, les changements de DPI, le suivi d’une prise audio et la récupération après coupure effective du moteur.

## Rejouer les cinq critères automatisés

Depuis la racine du dépôt avec le binaire de tests desktop construit, lancer la [suite de parcours](tst_parcours.qml) dans PowerShell. Le fichier de sortie permet de consulter les résultats même lorsque le binaire Windows ne les écrit pas dans la console.

```powershell
$env:PATH = 'C:\Qt\6.12.0\mingw_64\bin;C:\Qt\Tools\mingw1310_64\bin;' + $env:PATH
$env:QT_QPA_PLATFORM = 'offscreen'
$env:QT_QPA_FONTDIR = 'C:\Windows\Fonts'
$env:QT_QUICK_CONTROLS_STYLE = 'Basic'
.\build_sc_catalogue\tst_qml.exe -input docs/audits/interface-onglets/tst_parcours.qml -o tmp/ergonomie-verdict.txt,txt
Get-Content tmp/ergonomie-verdict.txt
```

Le 2 décembre 2026, Qt 6.12.0 sous Windows 11 a confirmé **un parcours réussi et quatre échecs**. Le changement de famille pendant la prise n’émet aucune mutation. Les quatre échecs reproduisent le bouton Arrêter hors champ, l’absence d’explication du doublon, le contenu immobile à la flèche droite et Panic hors du parcours Tab. QtTest ajoute deux succès techniques d’initialisation et de clôture à son total. Chaque échec correspond à un critère d’acceptation pour la correction.

## Vérification après correction

Les quatre défauts reproduits ci-dessus ont été corrigés. Le transport WAV se réorganise selon la largeur et l’état de la prise. Pendant une prise ou une pause, une commande d’arrêt reste visible dans chaque famille jusqu’à confirmation du moteur. Panic et les boutons d’action acceptent le clavier, les flèches changent la famille active et un nom d’espace déjà utilisé reçoit une explication près du champ.

La [suite intégrée](../../../desktop/tests/qml/tst_parcours.qml) ajoute aux quatre régressions la vérification des commandes à largeur minimale, le maintien de la prise pendant la navigation et la restauration des espaces. Deux fenêtres peuvent sauver des espaces distincts. Une seconde modification du même espace est refusée avec un message lorsque la première est déjà sur disque. Un espace dont la disposition est incomplète récupère des coordonnées valides. Résultat sur fixtures Qt sous Windows 11 : neuf scénarios réussis, auxquels QtTest ajoute l’initialisation et la clôture. Les captures ci-dessus documentent la situation avant correction.
