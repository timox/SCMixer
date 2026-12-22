# Du modèle sonore à l’exécutable Windows

## Vue d’ensemble

```mermaid
flowchart TD
    subgraph Studio["SCMixer · Construire et essayer"]
        Circuit["Construire le circuit dans Couloirs<br/>Entrées → tranches et DSP → somme → Master / Cue"]
        Modele["Écouter puis enregistrer comme modèle<br/>Graphe, ordre des DSP, réglages et sorties · révision audio"]
        Designer["Préparer la maquette dans le designer Qt<br/>Une tranche par entrée · position et aspect des commandes"]
        Circuit --> Modele --> Designer
    end

    subgraph Api["API du moteur · Valider et exporter"]
        Maquette["Enregistrer la maquette du modèle<br/>Contrôles disponibles, positions et propriétés · révision graphique"]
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

## Vérifier et associer la maquette

1. Sur le modèle sauvegardé, ouvrez **Préparer la maquette…**. La maquette
   montre une colonne par trajet stéréo et les sorties. Si un traitement ne
   peut pas être compilé, vérifiez l’étape et la paire indiquées dans le
   diagnostic. Le circuit reste utilisable dans SCMixer.
2. Ouvrez **Modifier la maquette…** et activez **Agencer**. Glissez la poignée
   vers une case libre ou une autre commande de la même tranche. Les deux
   commandes échangent leur position si la case est occupée. Le menu de la
   poignée règle la forme. **Propriétés…** règle le libellé, la couleur, la
   taille de la commande et la taille de police. Le filtre et la compression
   se déplient sur chaque tranche. Le choix **Disposition** ouvre les sections utiles
   au mixage, à l’égalisation ou à la compression.
3. Cliquez sur **Appliquer**, vérifiez les **Constantes du modèle**, puis
   **Enregistrer la maquette**. SCMixer enregistre la disposition dans le
   moteur, avec la révision du modèle. La maquette se recharge à la prochaine
   ouverture. L’événement `models.changed` met à jour les autres fenêtres.
   Si l’une contient des modifications locales, elle les conserve et indique le
   conflit de révision. Après une coupure, la fenêtre relit le modèle une fois à la reconnexion.
4. Cliquez sur **Exporter le JSON…** ou **GitHub Actions → Copier le JSON pour
   le workflow**. Dans les deux cas, le moteur vérifie les révisions audio et
   graphique et produit le JSON validé. Le message d’erreur et le journal
   indiquent les refus. Si une autre fenêtre a changé la maquette, rouvrez le modèle.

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

Le badge **Portable** indique un traitement pris en charge à son emplacement.
Le moteur couvre le gain avec coupe-DC, le DJ EQ 4, le DJ VCF avec modulation,
le compresseur multibande par tranche et le mixage stéréo vers Master et Cue. Il applique les effets dans leur ordre d’origine, y compris les
répétitions. La première occurrence réglable de chaque effet fournit les
commandes de jeu. Les paramètres des occurrences suivantes figurent dans les
constantes. Pour une source séparée, les réglages partagés d’entrée et de
mixage donnent leurs valeurs initiales aux tranches, où ils deviennent
réglables indépendamment.

Le réglage du multibande s’ouvre dans **Compression** sur chaque tranche.
Chaque occurrence expose les commandes de ses trois bandes. Les fréquences de
répartition et les réglages avancés restent ceux du modèle et figurent dans
ses constantes. Les trois bandes contournées restituent le signal direct.
À 48 kHz, le détecteur stéréo suit le niveau crête maximal. Le gain varie par
échantillon dans le portable. SuperCollider calcule une rampe de gain par bloc,
ce qui peut produire des écarts sur les transitoires.

Les VST, les DSP sans équivalent C++ et les routages de transit sont signalés
avec leur emplacement. Ils empêchent l’export. Le préparateur
vérifie aussi que la surface de commandes tient dans une seule fenêtre. Le
portable a une sonde stéréo par entrée et par sortie.

**Notice** décrit les traitements. **Info** affiche le nom du modèle, la
version de SCMixer utilisée pour l’export et le lien vers timox.github.io.
Le JSON inclut l’icône personnalisée lorsqu’elle est fournie (.ico, 40 Kio
maximum).

Voir la [commande de compilation et le format du profil Mixer](console-mixxx.md#compiler-une-console-windows-depuis-scmixer).
