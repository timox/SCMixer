pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "CircuitObjects.js" as Objects

Styled.Dialog {
    id: editor
    objectName: "faust-composition-editor"
    required property var resources
    required property bool connected
    property var primitives: []
    property var draft: null
    property string error: ""
    property bool pending: false
    property string selectedId: ""
    readonly property var node: draft?.nodes.find(n=>selectedId==="node:"+n.id)
    readonly property var parameter: draft?.parameters.find(p=>selectedId==="parameter:"+p.id)
    readonly property var signature: primitives.find(p=>p.symbol===node?.primitive)
    readonly property var projected: Objects.compositionGraph(draft,primitives)
    signal published(var definition)
    title: qsTr("Composition Faust")
    modal: true
    anchors.centerIn: Overlay.overlay
    width: Math.min((Overlay.overlay?.width ?? Theme.dialogWidth) - Theme.space4, Theme.dialogWidth * 2)
    height: Math.min((Overlay.overlay?.height ?? Theme.dialogWidth) - Theme.space4, Theme.dialogWidth * 2)
    closePolicy: pending ? Popup.NoAutoClose : Popup.CloseOnEscape
    function begin(source) {
        draft = source ? JSON.parse(JSON.stringify(source)) : {name:"",description:"",inputs:2,parameters:[],nodes:[],outputs:[null,null]}
        selectedId = ""
        primitives = []
        error = ""
        open()
        pending = true
        resources.readFaustPrimitives(editor,(data,message)=>{
            pending = false
            if (message || !data) { error = message || qsTr("Catalogue absent."); return }
            const list = JSON.parse(JSON.stringify(data))
            if (!Array.isArray(list)) { error = qsTr("Catalogue incohérent."); return }
            primitives = list
        })
    }
    function mutate(fn) {
        const next = JSON.parse(JSON.stringify(draft))
        fn(next)
        draft = next
    }
    function refChanged(index, port, reference) {
        mutate(d => port === null ? d.outputs[index]=reference : d.nodes[index].inputs[port]=reference)
    }
    function publish() {
        pending = true
        error = ""
        resources.publishFaustComposition(draft,editor,(data,message)=>{
            pending = false
            if (message || !data?.id) { error = message || qsTr("Définition absente."); return }
            published(data)
            close()
        })
    }
    contentItem: ColumnLayout {
        enabled: !editor.pending
        RowLayout {
            Layout.fillWidth: true
            Styled.TextField {
                Layout.fillWidth: true
                placeholderText: qsTr("Identifiant de la définition")
                text: editor.draft?.name || ""
                onEditingFinished: editor.mutate(d=>d.name=text)
            }
            Styled.ComboBox {
                model: [1,2]
                Accessible.name: qsTr("Canaux audio")
                currentIndex: (editor.draft?.inputs || 2)-1
                onActivated: editor.mutate(d=>{
                    d.inputs=currentIndex+1
                    d.outputs=Array.from({length:d.inputs},(_,i)=>d.outputs[i] || null)
                })
            }
        }
        Styled.TextField {
            Layout.fillWidth: true
            placeholderText: qsTr("Description de la transformation")
            text: editor.draft?.description || ""
            onEditingFinished: editor.mutate(d=>d.description=text)
        }
        RowLayout {
            Layout.fillWidth: true
            Styled.CheckBox {
                text: qsTr("Modulation autorisée")
                checked: !!editor.draft?.allowModulation
                onClicked: editor.mutate(d=>{ if (checked) d.allowModulation=true; else delete d.allowModulation })
            }
            Styled.ComboBox {
                Accessible.name: qsTr("Options de compilation Faust")
                model: [qsTr("Options du compilateur"), qsTr("Double précision"), qsTr("FTZ explicite")]
                currentIndex: editor.draft?.compilerOptions?.[0] === "-double" ? 1 : editor.draft?.compilerOptions?.[0] === "-ftz" ? 2 : 0
                onActivated: editor.mutate(d=>{
                    if (currentIndex===0) delete d.compilerOptions
                    else d.compilerOptions=currentIndex===1 ? ["-double"] : ["-ftz","2"]
                })
            }
        }
        Label {
            visible: !!editor.error
            Layout.fillWidth: true
            text: editor.error
            color: Theme.warn
            wrapMode: Text.Wrap
        }
        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            ColumnLayout {
                SplitView.preferredWidth: Theme.dictionaryContextWidth
                SplitView.minimumWidth: Theme.laneMapPortalWidth
                Label { text: qsTr("Primitives Faust"); color: Theme.textStrong }
                ListView {
                    id: library
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: editor.primitives
                    currentIndex: -1
                    ScrollBar.vertical: ScrollBar {}
                    delegate: ActionButton {
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        text: modelData.symbol + " · " + modelData.kind
                        highlighted: library.currentIndex === index
                        onClicked: library.currentIndex=index
                    }
                }
                Styled.TextField { id: nodeId; Layout.fillWidth: true; placeholderText: qsTr("Identifiant du nœud") }
                ActionButton {
                    text: qsTr("Ajouter la primitive")
                    enabled: !editor.pending && library.currentIndex >= 0 && !!nodeId.text
                    Layout.fillWidth: true
                    onClicked: {
                        const id=nodeId.text, primitive=editor.primitives[library.currentIndex].symbol
                        editor.mutate(d=>d.nodes.push({id,primitive,inputs:{}}))
                        editor.selectedId="node:"+id
                        nodeId.clear()
                    }
                }
                ActionButton {
                    Layout.fillWidth: true
                    text: qsTr("Nouveau paramètre…")
                    onClicked: { parameterDialog.original=null; parameterDialog.open() }
                }
            }
            Rectangle {
                SplitView.fillWidth: true
                SplitView.minimumWidth: Theme.dictionaryContextWidth
                color: Theme.bgCanvas
                CircuitGraph {
                    anchors.fill: parent
                    anchors.margins: Theme.space2
                    circuit: editor.projected
                    selectedId: editor.selectedId
                    onPicked: id=>editor.selectedId=id
                }
            }
            ScrollView {
                SplitView.preferredWidth: Theme.dictionaryContextWidth
                SplitView.minimumWidth: Theme.laneMapPortalWidth
                clip: true
                ColumnLayout {
                    width: parent.width
                    Label {
                        Layout.fillWidth: true
                        text: editor.node ? editor.node.id+" · "+editor.node.primitive : editor.parameter ? editor.parameter.id : qsTr("Sorties et références")
                        wrapMode: Text.Wrap
                        color: Theme.textStrong
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: !!editor.signature
                        text: (editor.signature?.implementation.library || "")+" / "+(editor.signature?.implementation.symbol || "")
                        color: Theme.textSecondary
                        wrapMode: Text.Wrap
                    }
                    Repeater {
                        model: Object.entries(editor.signature?.inputs || {})
                        delegate: FaustReferenceEditor {
                            required property var modelData
                            Layout.fillWidth: true
                            port: modelData[0]+" · "+modelData[1]
                            reference: editor.node?.inputs[modelData[0]]
                            choices: Objects.referenceChoices(editor.draft,editor.node?.id)
                            onEdited: ref=>editor.refChanged(editor.draft.nodes.findIndex(n=>n.id===editor.node.id),modelData[0],ref)
                            onInvalid: message=>editor.error=message
                        }
                    }
                    ActionButton {
                        visible: !!editor.parameter
                        text: qsTr("Modifier le paramètre…")
                        onClicked: { parameterDialog.original=editor.parameter; parameterDialog.open() }
                    }
                    ActionButton {
                        visible: !!editor.node || !!editor.parameter
                        text: qsTr("Retirer la sélection")
                        variant: "danger"
                        onClicked: {
                            const id=editor.selectedId
                            editor.mutate(d=>{
                                d.nodes=d.nodes.filter(n=>"node:"+n.id!==id)
                                d.parameters=d.parameters.filter(p=>"parameter:"+p.id!==id)
                            })
                            editor.selectedId=""
                        }
                    }
                    Label { text: qsTr("Sorties audio"); color: Theme.textStrong }
                    Repeater {
                        model: editor.draft?.outputs || []
                        delegate: FaustReferenceEditor {
                            required property int index
                            required property var modelData
                            Layout.fillWidth: true
                            port: qsTr("Sortie %1").arg(index+1)
                            reference: modelData
                            choices: Objects.referenceChoices(editor.draft,"")
                            onEdited: ref=>editor.refChanged(index,null,ref)
                            onInvalid: message=>editor.error=message
                        }
                    }
                    Label {
                        text: qsTr("Les références restantes sont validées par le moteur à la publication. Aucune valeur ou liaison n’est substituée.")
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Theme.textSecondary
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                text: qsTr("Fermer")
                enabled: !editor.pending
                onClicked: editor.close()
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                objectName: "publish-faust-composition"
                text: qsTr("Publier une définition")
                variant: "primary"
                enabled: editor.connected && !editor.pending && !!editor.draft?.name
                onClicked: editor.publish()
            }
        }
    }
    Styled.Dialog {
        id: parameterDialog
        title: qsTr("Paramètre Faust")
        modal: true
        anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Ok | Dialog.Cancel
        property var original: null
        onAboutToShow: {
            parameterName.text=original?.id || ""
            parameterUnit.text=original?.unit || ""
            minimum.text=original ? String(original.min) : ""
            maximum.text=original ? String(original.max) : ""
            initial.text=original ? String(original.default) : ""
            increment.text=original ? String(original.step) : ""
        }
        onAccepted: {
            const values=[minimum,maximum,initial,increment].map(f=>f.text.trim()?Number(f.text.replace(",",".")):NaN)
            if (values.some(v=>!Number.isFinite(v))) { editor.error=qsTr("Quatre valeurs numériques sont requises."); return }
            const p={id:parameterName.text,unit:parameterUnit.text,min:values[0],max:values[1],default:values[2],step:values[3]}
            if (original?.role) p.role=original.role
            editor.mutate(d=>{
                if (original) d.parameters[d.parameters.findIndex(v=>v.id===original.id)]=p
                else d.parameters.push(p)
            })
            editor.selectedId="parameter:"+p.id
        }
        contentItem: ColumnLayout {
            Styled.TextField { id: parameterName; placeholderText: qsTr("Identifiant"); Layout.fillWidth: true }
            Styled.TextField { id: parameterUnit; placeholderText: qsTr("Unité"); Layout.fillWidth: true }
            ValueField { id: minimum; placeholderText: qsTr("Minimum"); Layout.fillWidth: true }
            ValueField { id: maximum; placeholderText: qsTr("Maximum"); Layout.fillWidth: true }
            ValueField { id: initial; placeholderText: qsTr("Valeur initiale"); Layout.fillWidth: true }
            ValueField { id: increment; placeholderText: qsTr("Pas"); Layout.fillWidth: true }
        }
    }
}
