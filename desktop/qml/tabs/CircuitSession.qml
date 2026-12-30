pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

// L'identifiant de la carte de travail est distinct de la session sur disque.
Styled.Dialog {
    id: decision
    required property var resource
    required property var client
    required property string modelId
    required property string modelName
    property string savedId: ""
    property bool dirty: false
    property int generation: 0
    property int savingGeneration: 0
    function changed() {
        ++generation
        dirty = true
    }
    property string action: ""
    property string error: ""
    property string next: ""
    property bool editing: false
    readonly property bool offlineQuit: next === "quit" && client?.connected === false
    readonly property bool busy: !!action || editing
    readonly property string status: error || (action ? qsTr("Opération en cours…") :
        dirty ? qsTr("Modifications non enregistrées") : savedId ? qsTr("Session enregistrée") : "")
    signal saved(string id)
    signal finished(string next)
    function openedModel(id) {
        savedId = id
        dirty = !id
        error = ""
    }
    function ask(destination) {
        if (visible || action) return
        next = destination
        error = ""
        open()
    }
    function decide(choice) {
        if (busy || !modelId) return
        error = ""
        savingGeneration = generation
        action = choice
        resource.resolveCircuit(modelId, choice)
    }
    Connections {
        target: decision.client
        function onEventReceived(type, data) {
            if (type === "lanes.changed" && decision.modelId && data.modelId === decision.modelId)
                decision.changed()
        }
    }
    Connections {
        target: decision.resource
        ignoreUnknownSignals: true
        function onCircuitResolved(id, operation, stored, message) {
            if (id !== decision.modelId || operation !== decision.action) return
            decision.action = ""
            if (message) {
                decision.error = message
                return
            }
            if (operation !== "discard") decision.saved(stored)
            decision.savedId = stored
            decision.dirty = operation === "save" && decision.generation !== decision.savingGeneration
            if (operation === "save") return
            decision.close()
            decision.finished(decision.next)
        }
    }
    objectName: "circuit-save-before-close"
    title: qsTr("Enregistrer la session avant de fermer ?")
    anchors.centerIn: Overlay.overlay
    modal: true
    closePolicy: action ? Popup.NoAutoClose : Popup.CloseOnEscape
    onRejected: next = ""
    contentItem: ColumnLayout {
        Label {
            text: decision.modelName
            textFormat: Text.PlainText
            color: Theme.textStrong
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: decision.error ? Theme.warn : Theme.textSecondary
            text: decision.error || (decision.editing ? qsTr("Modification du circuit en cours…")
                : decision.savedId ? qsTr("Sans enregistrement, la dernière version sauvegardée sera conservée.")
                : qsTr("Sans enregistrement, ce nouveau circuit sera perdu."))
        }
        Label {
            visible: decision.offlineQuit
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.warn
            text: qsTr("Le moteur de SCMixer ne répond plus. Si vous quittez maintenant, les changements ne seront pas enregistrés. La suppression du brouillon reste à confirmer.")
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "discard-circuit"
                text: decision.offlineQuit ? qsTr("Quitter sans le moteur") : qsTr("Ne pas enregistrer")
                enabled: !decision.busy
                onClicked: {
                    if (!decision.offlineQuit) return decision.decide("discard")
                    decision.close()
                    decision.finished("quit")
                }
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                objectName: "cancel-circuit-close"
                text: qsTr("Annuler")
                enabled: !decision.action
                onClicked: decision.reject()
            }
            ActionButton {
                objectName: "save-close-circuit"
                text: qsTr("Enregistrer")
                variant: "primary"
                enabled: !decision.busy && !decision.offlineQuit
                onClicked: decision.decide("saveClose")
            }
        }
    }
}
