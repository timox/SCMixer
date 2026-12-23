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

## Régler, enregistrer et exporter la maquette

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
répétitions. La première occurrence réglable d’une famille EQ ou VCF fournit
les commandes à l’écran. Les réglages des suivantes restent dans le modèle.
Pour une source séparée, les réglages partagés d’entrée et de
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

## Dessiner la maquette dans TouchOSC

Dans **Préparer la maquette**, ouvre **TouchOSC → Importer une maquette .tosc**.
SCMixer valide le document pour la révision du modèle ouverte et affiche le
résultat. Enregistre la maquette après vérification, puis exporte le JSON
habituel pour la compilation Windows. Après une retouche dans TouchOSC,
réimporte le fichier puis enregistre la nouvelle disposition.

La disposition utilise les positions et dimensions de la page TouchOSC, en
pixels logiques. Les groupes imbriqués servent à placer les éléments. Les
textes et les fonds unis sont repris. Pour lier une commande, renseigne son
**nom** dans TouchOSC avec l’identifiant SCMixer. Les tranches sont numérotées
à partir de zéro par ordre du graphe, puis viennent Master et Cue. Pour un
modèle à quatre tranches, `s4` désigne Master et `s5` désigne Cue.

| Nom dans TouchOSC | Type TouchOSC | Commande SCMixer |
| --- | --- | --- |
| `s0.level` | Fader | Fader de la première tranche |
| `s0.gain`, `s0.air`, `s0.presence`, `s0.body`, `s0.bass` | Fader ou Radial | Gain et bandes d’EQ présentes dans la tranche |
| `s0.cue`, `s0.mute`, `s0.reset` | Button | Départ Cue, coupure ou réinitialisation |
| `s0.c0.enabled`, `s0.c0.low.thresholdDb` | Button, Fader ou Radial selon le paramètre | Compresseur multibande de la première tranche |
| `s0.probe`, `s4.probe` | Box | Sonde stéréo de la première tranche ou de Master |
| `s0.meters` | Box | Niveaux gauche et droit |

Une Box portant le nom d’une sonde lui réserve un emplacement d’au moins
136 × 60 pixels. Les autres commandes prennent au moins 32 × 30 pixels.
Le sens de déplacement des faders est repris. Toutes les
commandes absentes de la maquette se retrouvent dans **Autres commandes**.
SCMixer conserve les réglages, entrées et sorties du modèle sonore. Le
générateur Windows produit une structure C++ pour la maquette et réutilise
les mêmes contrôles natifs et les mêmes sondes que le portable SCMixer.

L’import couvre les documents `.tosc` modernes à une page, jusqu’à 64 Kio
compressés. Les scripts Lua et les types de contrôle inconnus sont signalés
avec leur nom. Les éventuels messages MIDI et OSC de TouchOSC sont remplacés
par les liaisons locales du modèle. La maquette et les contrôles sont
embarqués dans le portable Windows.
