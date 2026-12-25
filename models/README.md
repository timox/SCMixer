# Modèles autonomes publiés

Ce dossier contient uniquement les définitions que vous choisissez de publier. Les configurations de référence du générateur et du banc de mesure restent dans les sources du projet.

## Essayer un modèle

Dans SCMixer, enregistrez la maquette puis choisissez **Exporter → Lancer la compilation Windows**. Le workflow du dépôt choisi, [SCMixer-Builder](https://github.com/timox/SCMixer-Builder/actions/workflows/portable.yml) par défaut, reçoit l’export directement. Il ne modifie aucun fichier Git.

**Un essai sur un dépôt public reste accessible aux utilisateurs connectés.** Le ZIP contient le graphe, la maquette et les sources. Pour un essai confidentiel, utilisez un dépôt privé avec le même workflow.

## Publier une définition

1. Dans **Exporter → Exporter le JSON…**, enregistrez l’export complet au format `scmixer.mixer.v3`. Vérifiez notamment les libellés, les formules et l’icône avant de les rendre publics. Le fichier `model.json` généré dans un ZIP a un autre format.
2. Choisissez un nom de fichier stable de 1 à 60 caractères avant `.json`, avec des lettres minuscules ASCII, des chiffres et des tirets simples entre les mots. Le nom `all` est réservé.
3. [Déposez le fichier dans models/](https://github.com/timox/SCMixer/upload/main/models) et validez le commit. Pour actualiser un modèle, remplacez le même fichier. Git conserve les révisions précédentes.

L’ajout à Git publie immédiatement la définition sur la branche publique. La compilation reste manuelle.

## Compiler les modèles publiés

Ouvrez [SCMixer · Modèles publiés](https://github.com/timox/SCMixer/actions/workflows/portable-library.yml), cliquez sur **Run workflow** et choisissez la branche. Dans `selection`, saisissez un nom de fichier, plusieurs noms séparés par des virgules ou `all`. L’extension `.json` est facultative. Seuls les JSON à la racine de ce dossier sont sélectionnés.

Chaque modèle est compilé et testé séparément. Un échec laisse les autres compilations se poursuivre. Après réussite, téléchargez le ZIP correspondant dans **Artifacts** et extrayez-le en entier. Le manifeste `build.json` indique le commit et les révisions du modèle. Les ZIP expirent selon la rétention Actions. Aucune release ni aucun brouillon ne sont créés.
