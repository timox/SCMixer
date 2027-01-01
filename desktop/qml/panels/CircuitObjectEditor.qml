pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "CircuitObjects.js" as Objects

// Contract view: the only editable document is the response of the circuit API.
Item {
    id: editor
    required property string modelId
    required property var resources
    required property var client
    required property var parameters
    property var circuit: null
    property bool pending: false
    property string error: ""
    property bool stale: false
    property int eventSeen: -1
    property string selectedId: ""
    property var detail: null
    readonly property bool ready: !!circuit && !pending && !stale && client?.connected
    readonly property var selected: Objects.objects(circuit).find(o => o.id === selectedId)
    readonly property var instance: circuit?.processingGraph.components.find(o => o.id === selectedId)
    readonly property var definition: Objects.definition(circuit, instance)
    readonly property var anchors: Objects.anchors(circuit)
    readonly property var effects: Objects.effects(parameters)
    readonly property var hierarchy: Objects.rows(circuit)

    function accept(data, message) {
        pending = false
        if (message || !data || data.id !== modelId) {
            error = message || qsTr("Réponse de circuit absente ou incohérente.")
            stale = true
            return
        }
        circuit = data
        detail = null
        stale = Number(data.eventRevision) < eventSeen
        error = stale ? qsTr("Le circuit a changé pendant l’opération. Relire explicitement.") : ""
    }
    function read() {
        if (pending || !client?.connected) return
        pending = true
        error = ""
        resources.readCircuit(modelId, editor, accept)
    }
    function command(kind, body) {
        if (!ready) return
        pending = true
        error = ""
        const request = Object.assign({}, body, {revision:circuit.revision})
        if (kind === "insert") resources.insertCircuitComponent(modelId, request, editor, accept)
        else if (kind === "edit") resources.editCircuitComponent(modelId, instance.id, request, editor, accept)
        else if (kind === "remove") resources.removeCircuitComponent(modelId, instance.id, circuit.revision, editor, accept)
    }
    function pick(objectId, value) {
        selectedId = objectId || ""
        detail = value
    }
    function number(text) { return text.trim() ? Number(text.replace(",", ".")) : NaN }
    function editValue(key, text) {
        const value = number(text)
        if (!Number.isFinite(value)) { error = qsTr("Valeur numérique requise."); return }
        const values = {}; values[key] = value
        command("edit", {values})
    }
    Component.onCompleted: read()
    Connections {
        target: editor.client
        function onEventReceived(type, data) {
            if (type !== "models.changed" || data?.id !== editor.modelId) return
            editor.eventSeen = Math.max(editor.eventSeen, Number(data.revision))
            if (!editor.pending && editor.eventSeen > (editor.circuit?.eventRevision ?? -1)) {
                if (data.removed) {
                    editor.stale = true
                    editor.error = qsTr("Circuit supprimé.")
                } else editor.read()
            }
        }
        function onConnectedChanged() {
            if (!editor.client.connected) {
                editor.stale = true
                editor.error = qsTr("Connexion perdue. Relire le circuit après reconnexion.")
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space2
        spacing: Theme.space2
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: editor.circuit ? editor.circuit.name + " · " + editor.circuit.buildTarget.format : qsTr("Circuit")
                color: Theme.textStrong
                font.pixelSize: Theme.fontTitle
            }
            Label {
                text: editor.pending ? qsTr("Opération en cours…") : editor.circuit?.revision.slice(0,12) || ""
                font.family: Theme.fontMono
                color: Theme.textSecondary
            }
            ActionButton {
                text: qsTr("Relire")
                enabled: !editor.pending && editor.client?.connected
                onClicked: editor.read()
            }
        }
        Label {
            Layout.fillWidth: true
            visible: !!editor.error
            text: editor.error
            color: Theme.warn
            wrapMode: Text.Wrap
        }
        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Rectangle {
                SplitView.preferredWidth: Theme.dictionaryContextWidth
                SplitView.minimumWidth: Theme.laneMapPortalWidth
                color: Theme.bgPanel
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.space2
                    Label { text: qsTr("Modèle objet"); color: Theme.textStrong; font.weight: Font.DemiBold }
                    ListView {
                        id: tree
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: editor.hierarchy
                        currentIndex: -1
                        ScrollBar.vertical: ScrollBar {}
                        delegate: ActionButton {
                            required property var modelData
                            required property int index
                            width: ListView.view.width
                            text: modelData.label
                            leftPadding: Theme.space2 + modelData.depth * Theme.space2
                            highlighted: tree.currentIndex === index
                            variant: "subtle"
                            onClicked: {
                                tree.currentIndex = index
                                editor.pick(modelData.objectId, modelData.value)
                            }
                        }
                    }
                }
            }
            Rectangle {
                SplitView.fillWidth: true
                SplitView.minimumWidth: Theme.dictionaryContextWidth
                color: Theme.bgCanvas
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.space3
                    Label { text: qsTr("Connexions du circuit"); color: Theme.textStrong; font.weight: Font.DemiBold }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: Theme.space2
                        model: editor.circuit?.processingGraph.connections || []
                        ScrollBar.vertical: ScrollBar {}
                        delegate: Rectangle {
                            id: edge
                            required property var modelData
                            width: ListView.view.width
                            height: edgeRow.implicitHeight + Theme.space2
                            color: Theme.bgSurface
                            radius: Theme.radiusSmall
                            border.color: Theme.borderHairline
                            RowLayout {
                                id: edgeRow
                                anchors.fill: parent
                                anchors.margins: Theme.space1
                                ActionButton {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.minimumWidth: 0
                                    readonly property var end: Objects.endpoint(editor.circuit, edge.modelData.source)
                                    text: end.label
                                    highlighted: editor.selectedId === edge.modelData.source.objectId
                                    onClicked: editor.pick(end.object?.id, end.object)
                                }
                                Label {
                                    text: "→ " + edge.modelData.operation + " →"
                                    color: Theme.sigAudio
                                    font.pixelSize: Theme.fontCaption
                                }
                                ActionButton {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.minimumWidth: 0
                                    readonly property var end: Objects.endpoint(editor.circuit, edge.modelData.destination)
                                    text: end.label
                                    highlighted: editor.selectedId === edge.modelData.destination.objectId
                                    onClicked: editor.pick(end.object?.id, end.object)
                                }
                            }
                        }
                    }
                    Label { text: qsTr("Insérer un composant"); color: Theme.textStrong; font.weight: Font.DemiBold }
                    Styled.ComboBox {
                        id: anchor
                        objectName: "object-insertion-port"
                        Layout.fillWidth: true
                        model: editor.anchors
                        textRole: "label"
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Choisir un port de sortie") : currentText
                    }
                    Styled.ComboBox {
                        id: kind
                        Layout.fillWidth: true
                        model: [qsTr("Effet"), qsTr("Répartiteur de fréquences"), qsTr("Wet/Dry")]
                    }
                    Styled.ComboBox {
                        id: effect
                        Layout.fillWidth: true
                        visible: kind.currentIndex === 0
                        model: editor.effects
                        textRole: "label"
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Choisir dans le catalogue") : currentText
                    }
                    Styled.TextField {
                        id: cuts
                        Layout.fillWidth: true
                        visible: kind.currentIndex === 1
                        placeholderText: qsTr("Fréquences de coupure (Hz), séparées par ;")
                    }
                    Styled.ComboBox {
                        id: dry
                        Layout.fillWidth: true
                        visible: kind.currentIndex === 2
                        model: editor.anchors
                        textRole: "label"
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Choisir le port Dry") : currentText
                    }
                    ValueField {
                        id: wet
                        Layout.fillWidth: true
                        visible: kind.currentIndex === 2
                        placeholderText: qsTr("Wet")
                        unit: "%"
                    }
                    ActionButton {
                        objectName: "object-insert"
                        Layout.fillWidth: true
                        text: qsTr("Insérer")
                        variant: "primary"
                        enabled: editor.ready && anchor.currentIndex >= 0 &&
                            (kind.currentIndex === 0 ? effect.currentIndex >= 0 :
                             kind.currentIndex === 1 ? !!cuts.text.trim() : dry.currentIndex >= 0 && !!wet.text.trim())
                        onClicked: {
                            const after = editor.anchors[anchor.currentIndex].ref
                            if (kind.currentIndex === 0)
                                editor.command("insert", {type:"effect", after, selection:editor.effects[effect.currentIndex].selection})
                            else if (kind.currentIndex === 1) {
                                const frequencies = cuts.text.split(";").map(t => editor.number(t))
                                if (frequencies.some(x => !Number.isFinite(x))) { editor.error = qsTr("Fréquences numériques requises."); return }
                                editor.command("insert", {type:"splitter", after, mode:"bands", bands:frequencies.length+1, cuts:frequencies})
                            } else {
                                const wetPct = editor.number(wet.text)
                                if (!Number.isFinite(wetPct)) { editor.error = qsTr("Valeur numérique requise."); return }
                                editor.command("insert", {type:"wetDry", after, dry:editor.anchors[dry.currentIndex].ref, wetPct})
                            }
                        }
                    }
                }
            }
            Rectangle {
                SplitView.preferredWidth: Theme.dictionaryContextWidth
                SplitView.minimumWidth: Theme.laneMapPortalWidth
                color: Theme.bgPanel
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.space2
                    Label {
                        text: editor.selected ? Objects.name(editor.circuit, editor.selected) : qsTr("Inspecteur du contrat")
                        color: Theme.textStrong
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        visible: !!editor.instance && !editor.instance?.sum
                        ActionButton {
                            text: editor.instance?.bypass ? qsTr("Rétablir") : qsTr("Contourner")
                            enabled: editor.ready && !!editor.instance
                            onClicked: editor.command("edit", {bypass:!editor.instance.bypass})
                        }
                        ActionButton {
                            text: qsTr("Retirer")
                            variant: "danger"
                            enabled: editor.ready && !!editor.instance
                            onClicked: editor.command("remove", {})
                        }
                    }
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        ColumnLayout {
                            width: parent.width
                            Repeater {
                                model: editor.definition?.parameters.filter(p =>
                                    p.role !== "transport" && typeof editor.instance?.parameterValues[p.id] === "number" &&
                                    (editor.definition.implementation.kind === "faust" || editor.instance?.selector?.mode === "wetDry")) || []
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Label {
                                        Layout.fillWidth: true
                                        text: modelData.id
                                        color: Theme.textPrimary
                                    }
                                    ValueField {
                                        id: value
                                        Layout.preferredWidth: Theme.laneMapPillWidth
                                        unit: modelData.unit || ""
                                        text: String(editor.instance?.parameterValues[modelData.id] ?? "")
                                        enabled: editor.ready
                                        onAccepted: editor.editValue(modelData.id, text)
                                    }
                                    ActionButton {
                                        text: qsTr("Appliquer")
                                        enabled: editor.ready
                                        onClicked: editor.editValue(modelData.id, value.text)
                                    }
                                }
                            }
                            Label {
                                Layout.fillWidth: true
                                text: JSON.stringify(editor.selected || editor.detail || editor.circuit?.publicInterface || {}, null, 2)
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAnywhere
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.fontMonoNormal
                                color: Theme.textSecondary
                            }
                        }
                    }
                }
            }
        }
    }
}
