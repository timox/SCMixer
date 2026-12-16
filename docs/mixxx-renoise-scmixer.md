# Réunir Mixxx et Renoise dans une console

L’objectif est de régler séparément la musique DJ et une production Renoise, puis de choisir leur présence dans le mix et la préécoute. Les deux applications sont tierces et s’installent séparément.

Le trajet Renoise → SCMixer → carte SSL a été observé en fonctionnement. Le montage simultané avec Mixxx et la préécoute indépendante restent à tester ; ce schéma décrit la configuration à construire.

```mermaid
flowchart LR
    R[Renoise] -->|TimoxVasio · paire A| S1[Source Renoise]
    D[Mixxx] -->|TimoxVasio · paire B| S2[Source Mixxx]
    S1 --> E1[Traitements SC / VST3]
    S2 --> E2[Traitements SC / VST3]
    E1 --> M[Master]
    E2 --> M
    E1 --> Q[Cue]
    E2 --> Q
    M --> O[Sortie principale]
    Q --> H[Sortie casque indépendante]
```

1. Préparez chaque application seule avec les guides [Renoise](renoise-timoxvasio-scmixer.md) et [Mixxx](mixxx-timoxvasio-scmixer.md).
2. Réservez des entrées SCMixer distinctes. Les mêmes numéros de sortie dans deux applications représentent des clients différents dans TimoxVasio ; ce sont les connexions vers les entrées qui doivent rester distinctes.
3. Nommez les deux sources et vérifiez leurs vumètres séparément. Arrêtez temporairement une lecture seulement si la session le permet.
4. Dans **Traitements → Couloirs → Cartes**, [affichez Renoise et Mixxx sur la même carte](guide-couloirs.md#cadrer-plusieurs-couloirs). Si les deux passent par un couloir de transit, vérifiez qu’un envoi direct vers Master ne double pas le signal.
5. Affectez Master et Cue à des sorties physiques indépendantes. Testez le casque avant toute diffusion publique.
6. Comparez les traitements dans Mesures. Le spectre Master contient l’ensemble des sources envoyées au mix ; utilisez l’onde par cible et les sondes du couloir pour examiner une seule source.

Si le niveau d’une application change aussi l’autre, vérifiez que les sources ne lisent pas les mêmes entrées. Un nombre élevé de canaux virtuels n’ajoute pas de prises au matériel. Sans deux destinations physiques indépendantes, une préécoute séparée ne peut pas être démontrée.

[Galerie et limites des essais](captures.md)
