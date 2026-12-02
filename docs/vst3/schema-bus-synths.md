# SCMixer 0.1.34 · Bus audio et ordre des Synths

## Principe de la chaîne modulaire proposée

![Ordre des Synths sur un bus privé et dérivation parallèle sur deux bus](principe-ordre-bus.svg)

Les deux premières lignes représentent deux configurations possibles de la même source. Le troisième cas montre une compression parallèle avec dosage du signal direct et du signal traité. Pour un effet qui introduit une latence, leur alignement doit être vérifié avant sommation.

## Lecture par bus

![Trajet de Mixxx sur des bus horizontaux, avec les SynthDefs dans leur ordre d’exécution](bus-horizontaux.svg)

**Règle de conception.** Plusieurs Synths indépendants peuvent lire et réécrire le même bus en série. Un chemin parallèle dont il faut conserver le signal, une somme commune ou un changement de largeur peuvent justifier un autre bus. Une sonde de mesure peut lire un bus existant. Les blocs à la frontière des lignes lisent un bus et écrivent dans un autre ; les lettres indiquent leur destination.

## Lecture par nœuds

Lecture des schémas suivants de haut en bas. Un rectangle représente un Synth. Les cylindres représentent des bus. Les flèches en pointillé indiquent des lectures pour mesure. Dans une source, les effets successifs lisent et réécrivent **la même plage de bus privés**, à la largeur de la source. Une flèche entre effets indique leur ordre d’exécution.

## 1. Une source, de l’entrée ASIO aux deux sommes stéréo

```mermaid
flowchart TD
  I[("Entrées matérielles<br/>w canaux")] --> A
  I -.-> PRE["Sonde pré · facultative"]
  subgraph S["Groupe de la source · exécution dans cet ordre"]
    A["mx_in_w<br/>SoundIn avec mul/add → lissage → compresseur lié<br/>→ gain d’entrée → vumètre → écriture du bus privé"]
    A --> E["mx_eq_w ou mx_eqdirect_w"]
    E --> H["Passe-haut · si inséré"]
    H --> L["Passe-bas · si inséré"]
    L --> P["mx_pitch_w · transposition"]
    P --> D["mx_dyn_w · compresseur multibande"]
    D --> B[("Bus privé de la source<br/>dernier signal traité, avant fader")]
    B --> M["mx_mix_w<br/>volume, mute, fondu et spatialisation → stéréo"]
  end
  B -.-> POST["Sonde post · facultative<br/>exécutée après le groupe"]
  M --> SM[("Somme Master · stéréo")]
  M -->|"stéréo × niveau Cue"| SC[("Somme Cue · stéréo")]
```

`w` vaut le nombre de canaux. Un filtre retiré disparaît de l’arbre. Une variante peut remplacer la SynthDef à sa position. Le bus privé existe dès l’entrée ; son symbole est placé à la dernière écriture pour montrer exactement ce qu’entend la sonde post. Le Synth Mix lit ce bus et écrit sur deux autres bus. Les départs de toutes les sources s’y additionnent.

## 2. Master et Cue

```mermaid
flowchart TD
  SM[("Somme Master · 264–265")] --> MB["mx_output_base · Master"]
  MB --> MP[("Traitement Master · 268–269")]
  MP --> MC["Compresseur · si inséré"] --> ML["Limiteur · si inséré"] --> MW["mx_output_writer · vumètres G/D"]
  MW --> MO[("Paire matérielle Master<br/>1–2 dans la session observée")]
  SC[("Somme Cue · 266–267")] --> CB["mx_output_base · Cue"]
  CB --> CP[("Traitement Cue · 270–271")]
  CP --> CC["Compresseur · si inséré"] --> CL["Limiteur · si inséré"] --> CW["mx_output_writer · vumètres G/D"]
  CW --> CO[("Paire matérielle Cue<br/>3–4 dans la session observée")]
  MO -.-> OBS["Sur la paire matérielle 1–2 :<br/>enregistreur et analyseur facultatifs"]
```

Dans **chaque** rectangle `mx_output_base`, l’ordre interne est **filtre infragrave → filtre de la composante latérale → EQ → volume → clipper**. Le compresseur et le limiteur relisent et réécrivent le bus de traitement de leur sortie. Le writer lit le résultat puis écrit sur la paire matérielle configurée.

Les bus de scsynth sont numérotés à partir de zéro : sorties matérielles **0–7**, entrées **8–263**, puis bus privés. Les canaux utilisateur commencent à 1. Ainsi, les entrées 1–8 de Mixxx correspondent aux bus scsynth 8–15. Les bus de travail des sources sont alloués dynamiquement. Au niveau supérieur, scsynth exécute **groupe Sources → groupe Bancs → groupe Sorties** ; les groupes de capture sont placés après les sorties.

**Point à vérifier en cas de reroutage.** L’enregistreur et l’analyseur lisent les bus matériels 0–1 en dur. Si Master est réaffecté aux sorties utilisateur 5–6, son writer suit cette affectation ; les deux captures continuent d’écouter 1–2.

## 3. Exemple contrôlé sur le moteur en marche

Relevé en lecture seule le 2 décembre 2026 via `GET /api/state` et `GET /api/engine/node-tree`. Mixxx était la seule source à huit canaux. L’arbre donne l’ordre physique suivant :

| Chaîne | Synths réellement présents, dans l’ordre |
|---|---|
| Mixxx · 8 canaux | `mx_in_8 → mx_eq_8 → mx_hpBHiPass4_8 → mx_lpBLowPass_8 → mx_pitch_8 → mx_dyn_8 → mx_mix_8` |
| Master · sorties 1–2 | `mx_output_base → mx_output_limiter → mx_output_writer` |
| Cue · sorties 3–4 | `mx_output_base → mx_output_writer` |

L’arbre confirme la présence et l’ordre des nœuds. Les connexions de bus et l’ordre interne des calculs proviennent du code des SynthDefs.

## 4. Proposition VST3 · détail du début de chaîne

![Comparaison horizontale de trois Synths indépendants sur un bus partagé ou trois bus distincts](bus-entree-comparaison.svg)

Les deux organisations permettent un insert entre lissage et compression. Avec un bus partagé, le VST lit puis remplace P avant le compresseur. Avec des bus distincts, il lit B et écrit sur un nouveau bus que le compresseur prend en entrée. Dans le premier cas, une sonde ordonnée juste après le lissage peut aussi capturer son résultat. Dans le second, une sonde en fin de chaîne peut encore lire B. Dans les deux cas, scsynth doit exécuter chaque producteur avant son lecteur et respecter la largeur des canaux.

```mermaid
flowchart TD
  I[("Entrée matérielle")] --> A["Synth acquisition · mul/add"]
  A --> X["Emplacement VST3 facultatif"]
  X --> S["Synth lissage"]
  S --> Y["Emplacement VST3 facultatif"]
  Y --> C["Synth compresseur d’entrée<br/>puis gain et vumètre au point actuel"]
  C --> E["EQ puis suite de la chaîne"]
```

Ce dernier schéma décrit la séparation proposée. Les emplacements vides indiquent une possibilité d’insertion. Le premier essai VST prévu juste avant Mix est déjà une frontière entre deux Synths dans le graphe actuel.

[Construction et ordre des groupes](../../engine/sc/graph.scd) · [Calcul des SynthDefs de source](../../engine/sc/source-defs.scd) · [Numérotation des bus](../../engine/src/runtime/server-options.js) · [Sondes pré/post](../../engine/sc/viz.scd) · [Enregistrement](../../engine/sc/recording.scd) · [Analyseur](../../engine/sc/analyzer.scd)
