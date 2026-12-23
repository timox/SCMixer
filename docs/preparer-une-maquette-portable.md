# Du modèle sonore à l’exécutable Windows

## Vue d’ensemble

```mermaid
flowchart TD
    subgraph Studio["SCMixer · Construire et essayer"]
        Circuit["Construire le circuit dans Couloirs<br/>Entrées → tranches et DSP → somme → Master / Cue"]
        Modele["Écouter puis enregistrer comme modèle<br/>Graphe, ordre des DSP, réglages et sorties · révision audio"]
        Designer["Préparer la maquette (étape 1)<br/>Briques, onglets et constantes par traitement · une tranche par entrée"]
        Circuit --> Modele --> Designer
    end

    subgraph Api["API du moteur · Valider et exporter"]
        Maquette["Enregistrer la maquette du modèle<br/>Catalogue des traitements, briques et constantes · révision graphique"]
        Validation{"Profil portable compatible<br/>et deux révisions à jour ?"}
        Json["JSON validé<br/>Profil audio ordonné, disposition et référence du modèle"]
        Diagnostic["Diagnostic dans SCMixer<br/>Corriger le circuit ou la maquette"]
        Maquette --> Validation
        Validation -->|Oui| Json
        Validation -->|Refus| Diagnostic
    end

    subgraph Actions["GitHub Actions · Compiler"]
        Build["Lancer le workflow Windows manuellement<br/>Coller le JSON dans model · contrôle avant compilation"]
        Zip["ZIP du portable Windows<br/>EXE versionné, dépendances et build.json"]
        Build --> Zip
    end

    Designer --> Maquette
    Diagnostic -.-> Designer
    Diagnostic -.-> Circuit
    Json --> Build
    Zip --> Association["Associer build.json dans SCMixer<br/>L’objet modèle indique l’exécutable et sa version pour ces révisions"]
```

## Préparer le modèle dans SCMixer

Construisez le circuit dans **Couloirs** et écoutez-le dans SCMixer. Une tranche
portable part d’une paire stéréo et suit les effets de la branche dans l’ordre
du graphe. Une source à quatre paires séparées produit quatre tranches, comme
quatre sources stéréo indépendantes. Le gabarit accepte une tranche ou plus,
avec deux sorties stéréo, Master et Cue. Le diagnostic de l’inspecteur se met
à jour sur les modifications confirmées du graphe.

Dans **Session**, choisissez **Enregistrer comme modèle** pour conserver le
circuit et les sorties. **Créer le modèle de départ Mixxx** fournit quatre
tranches neutres à appliquer puis à modifier.

## Régler, enregistrer et exporter la maquette

1. Sur le modèle sauvegardé, ouvrez **Préparer la maquette…**. L’aperçu montre
   l’application portable : une tranche par trajet stéréo, Master et Cue. Si un
   traitement ne peut pas être compilé, vérifiez l’étape et la paire indiquées
   dans le diagnostic. Le circuit reste utilisable dans SCMixer.
2. Ouvrez **Modifier la maquette…**. C’est l’étape 1 : la liste des traitements
   et de leurs réglages vient du moteur (`GET /api/models/{id}`, champ `bricks`).
   - **Briques** : choisissez le potentiomètre (classique, valeur à glisser,
     valeur avec − et +, grand arc), le fader (classique, large gradué, barre
     horizontale) et la sonde (spectrographe ou spectre instantané).
   - **Onglets** : ajoutez jusqu’à six onglets après **Mixeur**. Chaque
     traitement des tranches (entrée, DJ EQ 4, DJ VCF, compresseur multibande)
     peut être placé dans un onglet. Les tranches s’y répètent pour chaque entrée.
   - **Par traitement** : changez la variante de potentiomètre ou de fader et
     décochez les réglages à figer. Un réglage décoché garde la valeur du modèle,
     n’a plus de commande et figure dans la **Notice**.
   - **Libellés**, ordre et nom des colonnes, icône : comme auparavant.
   L’aperçu se met à jour à chaque changement.
3. Cliquez sur **Appliquer**, vérifiez les **Constantes du modèle**, puis
   **Enregistrer la maquette**. SCMixer enregistre la disposition dans le
   moteur, avec la révision du modèle. La maquette se recharge à la prochaine
   ouverture. L’événement `models.changed` met à jour les autres fenêtres.
   Si l’une contient des modifications locales, elle les conserve et indique le
   conflit de révision. Après une coupure, la fenêtre relit le modèle une fois à la reconnexion.
4. Cliquez sur **Exporter le JSON…** ou **GitHub Actions → Copier le JSON pour
   le workflow**. SCMixer vérifie que les traitements peuvent être compilés et
   que le circuit et la maquette correspondent aux versions enregistrées.
   En cas de refus, le diagnostic indique le traitement et la tranche à
   vérifier, ou la maquette à rouvrir si elle a changé ailleurs.

**Ouvrir la compilation Windows** mène au workflow. Collez le JSON exporté dans
`model`, puis lancez **Run workflow**. Après compilation, choisissez **GitHub
Actions → Associer un build…** et ouvrez le `build.json` du ZIP. SCMixer vérifie
ses révisions et affiche le nom et la version de l’exécutable sur le modèle.
Les anciennes recettes doivent être réexportées pour porter ces deux révisions.

Le contrat complet s’affiche dans **Diagnostic → API → Modèles**. Il décrit
les propriétés JSON du modèle, la chaîne de traitements dans l’ordre d’origine,
la disposition et les métadonnées de l’exécutable. Dans `graph.lanes[].steps`,
chaque instance DSP conserve son identifiant, son modèle, son état de
contournement et ses réglages. Le profil de compilation dérive de ce graphe.
Les diagnostics indiquent les instances incompatibles avec le portable.

## Capacités du moteur actuel

Une tranche portable peut utiliser le DJ EQ 4, le DJ VCF et le compresseur
multibande. Les DSP restent dans l’ordre du circuit, y compris les
répétitions. **Chaque occurrence** a ses propres commandes et son interrupteur
Actif/Contourné, sauf si le réglage est figé à l’étape 1. Pour une source
séparée, les réglages partagés d’entrée et de mixage donnent leurs valeurs
initiales aux tranches, où ils deviennent réglables indépendamment.

Le multibande expose les commandes de ses trois bandes. Les fréquences de
répartition et les réglages avancés restent ceux du modèle et figurent dans
ses constantes. Les trois bandes contournées restituent le signal direct.
À 48 kHz, le détecteur stéréo suit le niveau crête maximal. Le gain varie par
échantillon dans le portable. SuperCollider calcule une rampe de gain par bloc,
ce qui peut produire des écarts sur les transitoires.

Master et Cue utilisent l’égaliseur de SCMixer : le code `~mxEqChain` de
`engine/sc/source-defs.scd` est traduit par FaustCollision, comme les DSP DJ.
L’export transporte tous ses réglages (`outputEq`) : fréquences, pentes,
coupure et solo par bande, jusqu’à huit points. Dans le portable, l’onglet
**Égaliseur Master et Cue** reprend la page EQ de SCMixer : courbe, poignées
G, M et A, double-clic pour poser un point, molette pour sa largeur ou son Q,
clic droit ou touche Menu pour sa forme, Suppr pour le retirer. Les bornes et
les libellés viennent du contrat publié par l’API
(`engine/src/contract/portable-eq.json`, `node engine/tools/export-portable-eq.mjs`).

Les VST, les DSP sans équivalent C++ et les routages de transit sont signalés
avec leur emplacement. Ils empêchent l’export. Le préparateur
vérifie aussi que la surface de commandes tient dans une seule fenêtre. Le
portable a une sonde stéréo par entrée et par sortie.

Les briques se règlent à la souris (glisser, Maj pour un réglage fin, molette,
double-clic pour revenir à la valeur du modèle) et au clavier (flèches,
Page haut et bas, saisie d’une valeur). **Notice** décrit les traitements
présents et liste les constantes. **Info** affiche le nom du modèle, la
version de SCMixer utilisée pour l’export et le lien vers timox.github.io.
Le JSON inclut l’icône personnalisée lorsqu’elle est fournie (.ico, 40 Kio
maximum).

Voir la [commande de compilation et le format du profil Mixer](console-mixxx.md#compiler-une-console-windows-depuis-scmixer).
