# Plantage de tst_qml : ramasse-miettes QV4 et CloneBlockContext (Qt 6.12.0)

**État : défaut de Qt présumé, non corrigé dans Qt, contourné dans SCMixer** (voir « Contournement »). Cause localisée dans le moteur JavaScript de Qt (QV4), pas dans le code SCMixer. Le défaut n'est pas signalé à Qt pour l'instant.

## Symptôme

- `tst_qml` (ctest, `QT_QPA_PLATFORM=offscreen`) se termine en **SegFault** juste après `DialoguePaires::test_stalePreviewPreservesTyping`. Les fichiers de test suivants ne s'exécutent pas.
- C'est reproductible à chaque lancement avec les mêmes sources. Il apparaît depuis le lot 2 de la refonte graphique (polices), qui ne change que des tailles et familles de police dans le QML.
- Il dépend de l'ensemble des allocations : retirer ou ajouter des fichiers de test, ou annuler les changements d'un seul des fichiers `SourcePairMap.qml`, `SourcePairRow.qml` ou `SourceDialog.qml`, le fait disparaître ou le déplace.

## Pile (gdb, Qt 6.12.0 MinGW)

```
#0 QV4::MemoryManager::collectFromJSStack(QV4::MarkStack*) const      Qt6Qml.dll
#1 QV4::MemoryManager::collectFromJSStack(QV4::MarkStack*) const      Qt6Qml.dll
#2 QV4::GCStateMachine::transition()                                  Qt6Qml.dll
#3 QV4::MemoryManager::tryForceGCCompletion()                         Qt6Qml.dll
#4 QV4::MemoryManager::allocData(unsigned long long)                  Qt6Qml.dll
#5 QV4::ExecutionContext::cloneBlockContext(...)                      Qt6Qml.dll
#6 QV4::Runtime::CloneBlockContext::call(QV4::ExecutionEngine*)       Qt6Qml.dll
#7 ?? (code produit par le JIT)
```

## Ce qui le déclenche

Une fonction JavaScript compilée par le JIT de base de QV4 qui contient une boucle `for (let n …)` dont la variable est **capturée par une fermeture** dans le corps (par exemple `others.some(o => o.first === n)`). Le contexte de bloc est alors cloné à chaque itération (`CloneBlockContext`). Si un passage du ramasse-miettes se déclenche pendant ce clonage, le parcours de la pile JS plante.

Dans SCMixer, le motif était dans `qml/panels/SourceInputMap.js` (`build`, deux boucles) et `qml/panels/SourceDialog.qml` (`invalid`), tous deux utilisés par le dialogue des paires d'entrées. Ils sont maintenant contournés.

**Seule la boucle classique est concernée**, `for (let|const x = …; …; …)`, quand la variable `x` elle-même est reprise par une fermeture. C'est la seule forme où ECMAScript copie l'environnement à chaque itération (`CreatePerIterationEnvironment`, soit `CloneBlockContext` dans QV4).

Essais sur le cas minimal, avec GC agressif. Aucun de ces cas ne plante :
- `for…of` ou `for…in` dont la variable est capturée ;
- une constante du corps capturée (`const v = n` puis fermeture sur `v`) ;
- une boucle en `var`.

## Éléments de preuve

| Essai | Résultat |
|---|---|
| Suite complète, binaire du lot 2 | SegFault (4 lancements sur 4) |
| Suite complète, base `8c429e1` | pas de plantage, 281 réussis, 7 échecs connus |
| `QV4_MM_AGGRESSIVE_GC=1` (GC à chaque allocation), `tst_sourcepairs.qml` seul, **base et lot 2** | SegFault dans les deux, dès le premier test : le défaut est antérieur au lot 2 |
| Même essai avec `QV4_FORCE_INTERPRETER=1` (sans JIT) | pas de plantage |
| Suite complète avec `QV4_FORCE_INTERPRETER=1` | pas de plantage, 7 échecs connus |
| Fermeture de `build` réécrite sans capturer `n` (essai sur une copie) | pas de plantage sous GC agressif |
| Cas minimal ci-dessous, avec `qml.exe` et `QV4_MM_AGGRESSIVE_GC=1` | SegFault, même pile |
| Cas minimal, sans fermeture qui capture `n` | pas de plantage |
| Cas minimal, avec `QV4_FORCE_INTERPRETER=1` | pas de plantage |
| Après le contournement : `tst_sourcepairs.qml` avec `QV4_MM_AGGRESSIVE_GC=1`, JIT actif | pas de plantage, 9 réussis, 2 échecs connus (`test_map(32)`, `traktorMapNarrow`) |

Le harnais `tst_qml.cpp` expose plusieurs objets C++. Le dialogue des paires n'en utilise aucun : seulement le singleton QML `Theme` et des modules QML. Le cas minimal n'en contient aucun.

Les variables `QV4_*` ont servi au diagnostic seulement. Elles ne sont pas employées pour faire passer `tst_qml`.

## Cas minimal

`tests/qt-defaut/clone-block.qml` et `tests/qt-defaut/clone-block.js`, sans aucun code SCMixer :

```
set QV4_MM_AGGRESSIVE_GC=1
set QT_QPA_PLATFORM=offscreen
qml.exe tests\qt-defaut\clone-block.qml
```

Le test ctest `tst_qv4_cloneblock` (étiquette `defaut-qt-v4-cloneblock`) charge ce cas avec le GC agressif. **Il échoue tant que le défaut existe.** Il passera, et devra alors être retiré, quand une version de Qt corrigera le défaut.

## Contournement

**Motif évité** : dans le code exécuté par QV4 (`qml/`, `tests/qml/`), aucune boucle `for (let|const x = …; …; …)` dont la variable `x` est reprise par une fermeture.

Réécriture appliquée, sans changement de comportement : la fermeture reçoit une constante du corps qui vaut `x` pour l'itération, au lieu de `x` lui-même.

**Marqueur**, toujours identique, sur la ligne au-dessus de chaque boucle contournée :

```
// Contournement défaut Qt 6.12 QV4-CLONEBLOCK : voir desktop/docs/defaut-qt-v4-cloneblock.md
```

**Boucles contournées** :

| Fichier | Fonction | Boucle | Constante introduite |
|---|---|---|---|
| `qml/panels/SourceDialog.qml` | propriété `invalid` | `for (let i …)` | `input` (= `inputs[i]`) |
| `qml/panels/SourceInputMap.js` | `build` | `for (let n = 1; n <= capacity; ++n)` | `number` |
| `qml/panels/SourceInputMap.js` | `build` | `for (let first = bar.first; first < end;)` | `start` |

**Recensement.** Toutes les boucles `for` de `desktop/` (hors builds) ont été parcourues par un scanner qui tient compte de la portée réelle des fermetures et des paramètres qui masquent un nom. Les 45 boucles classiques `let`/`const` de `qml/` et `tests/qml/` ont aussi été relues. Seules les trois boucles ci-dessus avaient le motif. Les 20 boucles `for…of` ou `for…in` dont la variable est capturée (15 dans `qml/`, 5 dans `tests/qml/`) ne sont pas réécrites : elles ne clonent pas de contexte (voir « Ce qui le déclenche »). Les scripts Node (`tools/`, `tests/*.mjs`) ne passent pas par QV4.

**Garde.** Le test ctest `qv4_cloneblock_guard` (`tests/qv4-cloneblock.test.mjs`) échoue si le motif réapparaît dans `qml/` ou `tests/qml/` sans le marqueur juste au-dessus. Le cas minimal (`tests/qt-defaut/`) est hors de son champ : il doit garder le motif.

**Retrait, quand Qt sera corrigé** (`tst_qv4_cloneblock` passe) :
1. Chercher le marqueur (`QV4-CLONEBLOCK`) et supprimer ces lignes. Les réécritures peuvent rester, ou revenir à la forme d'origine.
2. Retirer `tests/qv4-cloneblock.test.mjs` et sa déclaration `qv4_cloneblock_guard` dans `CMakeLists.txt`.
3. Retirer `tst_qv4_cloneblock`, `tests/qt-defaut/` et ce document.

## Portée et questions ouvertes

- **Application** : elle utilise le même moteur, le même JIT et le même GC incrémental. Avant le contournement, le dialogue des paires pouvait donc, en principe, planter de la même façon. Aucun plantage n'y a été observé ; non vérifié.
- **Version de Qt** : seul Qt 6.12.0 est installé. Les autres versions n'ont pas été essayées.
- **Autres formes** : rien ne prouve qu'aucune autre forme de code ne passe par le même chemin fautif. Le recensement ne couvre que la forme reproduite.
