import QtQuick

// Qt 6.8 expose la description du bouton mais pas encore Accessible.expanded.
ActionButton {
    id: button
    required property bool panelOpen
    Component.onCompleted: {
        const state = button.Accessible
        if ("expanded" in state)
            state.expanded = Qt.binding(() => button.panelOpen)
        else
            state.description = Qt.binding(() => button.panelOpen ? qsTr("Déplié") : qsTr("Replié"))
    }
}
