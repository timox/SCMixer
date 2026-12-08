# Plantage de tst_qml : ramasse-miettes QV4 et CloneBlockContext (Qt 6.12.0)

**État : défaut de Qt présumé, non corrigé.** Cause localisée dans le moteur JavaScript de Qt (QV4), pas dans le code SCMixer. Aucun contournement n'est appliqué. Le défaut n'est pas signalé à Qt pour l'instant.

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

Dans SCMixer, le motif est dans `qml/panels/SourceInputMap.js` (`build`, boucle `for (let n = 1; n <= capacity; ++n)`), appelé par le dialogue des paires d'entrées.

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

## Portée et questions ouvertes

- **Application** : elle utilise le même moteur, le même JIT et le même GC incrémental. Le dialogue des paires peut donc, en principe, planter de la même façon. Aucun plantage n'y a été observé ; non vérifié.
- **Version de Qt** : seul Qt 6.12.0 est installé. Les autres versions n'ont pas été essayées.
- **Possibilités** :
  - (a) attendre un correctif de Qt ;
  - (b) réécrire les boucles concernées sans capture de la variable de boucle. Ce contournement serait à décider et à documenter, car d'autres boucles du même type existent dans le QML.
