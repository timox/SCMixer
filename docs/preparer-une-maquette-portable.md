# Du modèle sonore à l’exécutable Windows

## Parcours dans SCMixer

1. **Tester le modèle sonore.** Dans SCMixer, construire et écouter le traitement avec ses entrées, ses DSP, son routage et ses sorties. Enregistrer le modèle avec ses sorties et valider la révision testée. Cette révision reste utilisable directement dans SCMixer.
2. **Ouvrir « Préparer la maquette… » depuis Session.** L’écran identifie le modèle et sa révision. Lire les restrictions du gabarit Mixer v1, avec quatre entrées stéréo, Master, Cue et six sondes.
3. **Vérifier la correspondance des contrôles.** Pour chaque paramètre réglable du modèle SuperCollider, afficher le couloir, le traitement, le paramètre, son unité et la commande correspondante dans la maquette. Le gabarit expose 54 commandes de jeu. Le panneau **Constantes du modèle** liste les réglages avancés fixés par le gabarit pour chaque traitement. Un écart à ces valeurs bloque l’export et désigne le paramètre concerné.
4. **Prévisualiser puis associer.** L’aperçu affiche la fenêtre du futur exécutable avec les valeurs sauvegardées et les sondes au repos. « Associer la maquette » enregistre localement l’association entre la révision du modèle et Mixer v1. Le gabarit fixe la correspondance des commandes. Une modification du modèle demande de vérifier la nouvelle révision avant de lui associer une maquette.
5. **Exporter le fichier de génération depuis l’écran de préparation.** Le fichier local doit suffire pour compiler avec le générateur du dépôt. Le format `scmixer.mixer4.v1` identifie le gabarit. Le JSON contient les paires et les réglages de jeu. Le gabarit fixe le placement des tranches et les liaisons. Le fichier contient aussi les personnalisations de la maquette. L’export est local. Le fichier est ensuite transmis à GitHub Actions par une action distincte. La compilation Windows produit un exécutable versionné et ses dépendances dans un ZIP.

**Créer le modèle de départ Mixxx** fournit quatre tranches neutres à appliquer puis à modifier. **Séparer en tranches DJ** crée ce point de départ à partir des paires d’une source. Un point de départ déjà enregistré avec le même nom et le même contenu est réutilisé. Pour garder vos traitements, choisissez **Enregistrer comme modèle** dans la session où vous les avez réglés.

## Vérifications avant l’association et l’export

| Règle | Affichage et correction |
|---|---|
| Le modèle sonore est validé | Indiquer la révision testée. Si les réglages ou le graphe changent, afficher la révision à vérifier. |
| Le modèle portable ne contient aucun VST | Signaler chaque insertion, même contournée, avec son couloir et son emplacement. Créer une révision compatible dans SCMixer, puis la tester. Aucun retrait automatique. |
| Les contrôles de jeu sont exposés | Le composant partagé vérifie chaque commande par tranche. Les réglages avancés figurent dans les constantes fixées par la version de gabarit. |
| L’interface de commande tient dans une seule fenêtre | Le préparateur compare la taille minimale de la surface au bureau disponible. La console portable regroupe toutes les commandes dans cette surface Qt et permet de replier la configuration audio. |
| La chaîne correspond au gabarit | Indiquer le premier écart de routage ou de traitement et permettre de revenir au modèle. Un compresseur multibande ajouté sur une platine reste utilisable dans le modèle SCMixer. La maquette du portable Mixer est bloquée et affiche le nom de la tranche et du traitement concerné. |

Une erreur bloque l’association ou l’export de la révision concernée. L’utilisateur peut continuer à utiliser son modèle sonore dans SCMixer. Pour déclarer la correspondance vérifiée, contrôler aussi le sens des commandes, leurs plages, leurs valeurs initiales et la prise d’effet dans le moteur. Par exemple, la variante EQ doit afficher et appliquer −9 dB dans le grave et −3 dB en présence sur la platine 2, ainsi que −3 dB dans l’aigu du Master.

## Modifier la maquette

**Modifier la maquette…** permet de choisir des faders verticaux pour les bandes d’égaliseur et de modifier les libellés, sur 12 caractères maximum. Les libellés sont communs aux tranches du même type. **Abréger les libellés** complète les champs encore vides. **Réinitialiser la maquette** remet l’orientation et les libellés d’origine et retire l’icône personnalisée. Le choix reste associé localement à la révision du modèle.

La prévisualisation permet d’essayer les commandes à blanc. Le bouton **Réinitialiser** de chaque tranche rétablit les valeurs enregistrées dans le modèle, y compris les boutons activés. Les mouvements effectués dans l’aperçu restent des essais. Pour changer les valeurs initiales, modifier et sauvegarder le modèle sonore.

**Notice** décrit les traitements et les six sondes. **Info** affiche le nom du modèle, la version de SCMixer utilisée pour l’export et le lien vers timox.github.io. **Choisir une icône .ico…** ajoute une icône Windows de 40 Kio maximum. Le JSON contient le nom affiché et, si elle est renseignée, l’icône elle-même. La compilation intègre cette icône à l’exécutable. Le nom public du fichier livré se règle toujours dans le champ `model_name` de GitHub Actions.

Les exports Mixer v1 existants restent compilables. Ils utilisent les libellés et la disposition d’origine quand le champ facultatif `layout` est absent.

Consulter la [commande de compilation et le format du profil Mixer](console-mixxx.md#compiler-une-console-windows-depuis-scmixer).
