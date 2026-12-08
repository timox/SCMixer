import QtQml
import "clone-block.js" as Lib

// Cas minimal, sans code SCMixer, du plantage de tst_qml (voir docs/defaut-qt-v4-cloneblock.md).
// Lancé avec QV4_MM_AGGRESSIVE_GC=1, il plante sous Qt 6.12.0 dans
// QV4::MemoryManager::collectFromJSStack, appelé depuis Runtime::CloneBlockContext (code JIT).
QtObject {
    property int total: 0
    Component.onCompleted: {
        const others = [{first: 1, width: 2, name: "a"}, {first: 3, width: 2, name: "a"},
                        {first: 9, width: 2, name: "b"}, {first: 20, width: 1, name: "c"}]
        let sum = 0
        for (let k = 0; k < 40; ++k)
            sum += Lib.build(32, others).length
        total = sum
    }
}
