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
    property var dspLibrary: null
    property var circuit: null
    property bool pending: false
    property string error: ""
    property bool stale: false
    property int eventSeen: -1
    property string selectedId: ""
    property var detail: null
    property string publication: ""
    FaustCompositionEditor {
        id: composer
        resources: editor.resources
        connected: editor.client?.connected
        onPublished: definition => editor.publication = definition.name + " · " + definition.id
    }
    readonly property bool ready: !!circuit && !pending && !stale && client?.connected
    readonly property var selected: Objects.objects(circuit).find(o => o.id === selectedId)
    readonly property var instance: circuit?.processingGraph.components.find(o => o.id === selectedId)
    readonly property var definition: Objects.definition(circuit, instance)
    readonly property var insertionPorts: Objects.anchors(circuit)
    readonly property var effects: Objects.effects(parameters)
    readonly property var linkLanes: Objects.linkLanes(circuit)
    readonly property var hierarchy: Objects.rows(circuit)

    function accept(data, message) {
        pending = false
        if (message || !data || data.id !== modelId) {
            error = message || qsTr("Réponse de circuit absente ou incohérente.")
            stale = true
            return
        }
        circuit = data
        anchor.currentIndex = -1
        dry.currentIndex = -1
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
    function editCut(remove) {
        const hz = number(cutHz.text)
        if (!Number.isFinite(hz)) { error = qsTr("Fréquence numérique requise."); return }
        command("edit", {cut:{hz,remove}})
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
                } else {
                    editor.stale = true
                    editor.error = qsTr("Circuit modifié par un autre client. Relire explicitement.")
                }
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
                text: qsTr("Composer…")
                enabled: editor.ready
                onClicked: composer.begin(null)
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
        Label {
            Layout.fillWidth: true
            visible: !!editor.publication
            text: qsTr("Définition publiée : ") + editor.publication
            color: Theme.textSecondary
            elide: Text.ElideRight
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
                    CircuitGraph {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        circuit: editor.circuit
                        selectedId: editor.selectedId
                        selectedAnchor: anchor.currentIndex >= 0 ? editor.insertionPorts[anchor.currentIndex]?.ref : null
                        editable: editor.ready
                        onPicked: id => editor.pick(id, null)
                        onInsertionRequested: ref => anchor.currentIndex = Objects.insertionAnchor(editor.circuit,ref)
                    }
                    Label { text: qsTr("Insérer un composant"); color: Theme.textStrong; font.weight: Font.DemiBold }
                    Styled.ComboBox {
                        id: anchor
                        objectName: "object-insertion-port"
                        Layout.fillWidth: true
                        model: editor.insertionPorts
                        textRole: "label"
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Choisir un port de sortie") : currentText
                    }
                    Styled.ComboBox {
                        id: kind
                        Layout.fillWidth: true
                        model: [qsTr("Effet"), qsTr("Répartiteur de fréquences"), qsTr("Wet/Dry"), qsTr("Branches parallèles")]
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
                    ValueField {
                        id: copies
                        Layout.fillWidth: true
                        visible: kind.currentIndex === 3
                        placeholderText: qsTr("Nombre de branches")
                    }
                    Styled.ComboBox {
                        id: dry
                        Layout.fillWidth: true
                        visible: kind.currentIndex === 2
                        model: editor.insertionPorts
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
                             kind.currentIndex === 1 ? !!cuts.text.trim() : kind.currentIndex === 3 ? !!copies.text.trim() : dry.currentIndex >= 0 && !!wet.text.trim())
                        onClicked: {
                            const after = editor.insertionPorts[anchor.currentIndex].ref
                            if (kind.currentIndex === 0)
                                editor.command("insert", {type:"effect", after, selection:editor.effects[effect.currentIndex].selection})
                            else if (kind.currentIndex === 1) {
                                const frequencies = cuts.text.split(";").map(t => editor.number(t))
                                if (frequencies.some(x => !Number.isFinite(x))) { editor.error = qsTr("Fréquences numériques requises."); return }
                                editor.command("insert", {type:"splitter", after, mode:"bands", bands:frequencies.length+1, cuts:frequencies})
                            } else if (kind.currentIndex === 3) {
                                const bands = editor.number(copies.text)
                                if (!Number.isInteger(bands)) { editor.error = qsTr("Nombre entier de branches requis."); return }
                                editor.command("insert", {type:"splitter",after,mode:"copy",bands})
                            } else {
                                const wetPct = editor.number(wet.text)
                                if (!Number.isFinite(wetPct)) { editor.error = qsTr("Valeur numérique requise."); return }
                                editor.command("insert", {type:"wetDry", after, dry:editor.insertionPorts[dry.currentIndex].ref, wetPct})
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
                    ActionButton {
                        Layout.fillWidth: true
                        visible: !!editor.definition?.composition
                        text: qsTr("Ouvrir la composition…")
                        enabled: editor.ready
                        onClicked: composer.begin(editor.definition.composition)
                    }
                    ActionButton {
                        Layout.fillWidth: true
                        visible: !!editor.instance && !editor.instance?.sum
                        text: qsTr("Déplacer après le port sélectionné")
                        enabled: editor.ready && anchor.currentIndex >= 0
                        onClicked: editor.command("edit", {after:editor.insertionPorts[anchor.currentIndex].ref})
                    }
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        ColumnLayout {
                            width: parent.width
                            RowLayout {
                                visible: editor.instance?.splitter?.mode === "bands"
                                Layout.fillWidth: true
                                ValueField {
                                    id: cutHz
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Coupure")
                                    unit: "Hz"
                                }
                                ActionButton {
                                    text: "+"
                                    enabled: editor.ready && !!cutHz.text
                                    onClicked: editor.editCut(false)
                                }
                                ActionButton {
                                    text: "−"
                                    enabled: editor.ready && !!cutHz.text
                                    onClicked: editor.editCut(true)
                                }
                            }
                            ParameterLinks {
                                Layout.fillWidth: true
                                visible: editor.circuit?.buildTarget.format === "vst3" && ["faust","processing"].includes(editor.definition?.implementation.kind)
                                enabled: editor.ready
                                lanes: editor.linkLanes
                                target: editor.linkLanes[0]?.steps.find(s=>s.id===editor.selectedId)
                                onEdited: links => editor.command("edit", {parameterBindings:Objects.publicBindings(editor.selectedId,links)})
                            }
                            NativeModulationEditor {
                                Layout.fillWidth: true
                                visible: editor.definition?.implementation.kind === "faust"
                                enabled: editor.ready
                                effect: editor.parameters?.source?.lp?.scDsp?.[editor.instance?.definition.id]
                                ownerKey: editor.modelId + "/" + (editor.instance?.id || "")
                                modulations: editor.instance?.modulations || []
                                allowEnvelope: editor.circuit?.buildTarget.format === "vst3"
                                dspLibrary: editor.dspLibrary
                                onEdited: values => editor.command("edit", {modulation:values.length ? values : null})
                            }
                            Repeater {
                                model: editor.definition?.parameters.filter(p =>
                                    p.role !== "transport" && typeof editor.instance?.parameterValues[p.id] === "number" &&
                                    (editor.definition.implementation.kind === "faust" || !!editor.instance?.wetDry || editor.definition.implementation.kind === "processing")) || []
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
