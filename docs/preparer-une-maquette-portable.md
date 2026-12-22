# Du modèle sonore à l’exécutable Windows

## Parcours dans SCMixer

1. **Tester le modèle sonore.** Dans SCMixer, construire et écouter le traitement avec ses entrées, ses DSP, son routage et ses sorties. Enregistrer le modèle avec ses sorties et valider la révision testée. Cette révision reste utilisable directement dans SCMixer.
2. **Ouvrir « Préparer la maquette… » depuis Session.** L’écran identifie le modèle et sa révision. Lire les restrictions du gabarit Mixer v1, avec quatre entrées stéréo, Master, Cue et six sondes.
3. **Vérifier la correspondance des contrôles.** Pour chaque paramètre réglable du modèle SuperCollider, afficher le couloir, le traitement, le paramètre, son unité et la commande correspondante dans la maquette. Le gabarit expose 54 commandes de jeu. Le panneau **Constantes du modèle** liste les réglages avancés fixés par le gabarit pour chaque traitement. Un écart à ces valeurs bloque l’export et désigne le paramètre concerné.
4. **Prévisualiser puis associer.** L’aperçu affiche la fenêtre du futur exécutable avec les valeurs sauvegardées et les sondes au repos. « Associer la maquette » enregistre localement l’association entre la révision du modèle et Mixer v1. Le gabarit fixe la correspondance des commandes. Une modification du modèle demande de vérifier la nouvelle révision avant de lui associer une maquette.
5. **Exporter le fichier de génération depuis l’écran de préparation.** Le fichier local doit suffire pour compiler avec le générateur du dépôt. Le format `scmixer.mixer4.v1` identifie le gabarit. Le JSON contient les paires et les réglages de jeu. Pour un gabarit fixe, la version du gabarit détermine la disposition et les liaisons fixes. L’export est local. Le fichier est ensuite transmis à GitHub Actions par une action distincte. La compilation Windows produit un exécutable versionné et ses dépendances dans un ZIP.

## Vérifications avant l’association et l’export

| Règle | Affichage et correction |
|---|---|
| Le modèle sonore est validé | Indiquer la révision testée. Si les réglages ou le graphe changent, afficher la révision à vérifier. |
| Le modèle portable ne contient aucun VST | Signaler chaque insertion, même contournée, avec son couloir et son emplacement. Créer une révision compatible dans SCMixer, puis la tester. Aucun retrait automatique. |
| Les contrôles de jeu sont exposés | Le composant partagé vérifie chaque commande par tranche. Les réglages avancés figurent dans les constantes fixées par la version de gabarit. |
| L’interface de commande tient dans une seule fenêtre | Le préparateur compare la taille minimale de la surface au bureau disponible. La console portable regroupe toutes les commandes dans cette surface Qt et permet de replier la configuration audio. |
| La chaîne correspond au gabarit | Indiquer le premier écart de routage ou de traitement et permettre de revenir au modèle. Un égaliseur supplémentaire sur la platine 2, par exemple, dépasse le gabarit Mixer actuel. |

Une erreur bloque l’association ou l’export de la révision concernée. L’utilisateur peut continuer à utiliser son modèle sonore dans SCMixer. Pour déclarer la correspondance vérifiée, contrôler aussi le sens des commandes, leurs plages, leurs valeurs initiales et la prise d’effet dans le moteur. Par exemple, la variante EQ doit afficher et appliquer −9 dB dans le grave et −3 dB en présence sur la platine 2, ainsi que −3 dB dans l’aigu du Master.

## Modifier la maquette

Pour changer les valeurs, modifier le modèle sonore, sauvegarder la nouvelle révision puis associer Mixer v1. La disposition des commandes fait partie du gabarit. Pour la changer, adapter le composant Qt partagé et publier une nouvelle version de gabarit comprise par SCMixer et par le générateur. Chaque export existant garde sa référence de version.

Consulter la [commande de compilation et le format du profil Mixer](console-mixxx.md#compiler-une-console-windows-depuis-scmixer).
