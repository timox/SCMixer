import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: panel
    required property var resource
    required property string sourceId
    required property var instance
    property int revision: 0
    property var document: ({})
    property string errorText: ""
    property bool busy: false
    readonly property string activeKey: visible && instance?.status === "active"
        ? JSON.stringify([sourceId, instance.instanceId, instance.generation]) : ""
    function response() {
        const serial = ++revision
        busy = true
        errorText = ""
        return (doc, message) => {
            if (serial !== revision) return
            busy = false
            if (message) errorText = message
            else if (doc?.generation === instance?.generation) document = doc
        }
    }
    function fetch() {
        ++revision
        busy = false
        document = ({})
        errorText = ""
        if (activeKey && resource) resource.controls(sourceId, instance.instanceId, instance.generation, panel, response())
    }
    function setValue(index, value) {
        if (!busy && activeKey && Number.isFinite(value) && value >= 0 && value <= 1)
            resource.setControl(sourceId, instance.instanceId, instance.generation, index, value, panel, response())
    }
    function editor(open) {
        const serial = ++revision
        busy = true
        errorText = ""
        resource.editor(sourceId, instance.instanceId, instance.generation, open, panel, (ok, message) => {
            if (serial !== revision) return
            busy = false
            if (!ok) errorText = message
        })
    }
    onActiveKeyChanged: { if (search) search.clear(); fetch() }
    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            color: Theme.textPrimary
            wrapMode: Text.Wrap
            text: panel.instance?.name || ""
        }
        ActionButton { label: qsTr("Actualiser"); enabled: !panel.busy && !!panel.activeKey; onClicked: panel.fetch() }
    }
    Flow {
        visible: panel.document.hasEditor === true
        enabled: !panel.busy
        spacing: 4
        Layout.fillWidth: true
        Layout.preferredHeight: childrenRect.height
        ActionButton { label: qsTr("Ouvrir l’éditeur du plug-in"); onClicked: panel.editor(true) }
        ActionButton { label: qsTr("Fermer l’éditeur"); onClicked: panel.editor(false) }
    }
    Label {
        color: Theme.warn
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        visible: !!text
        text: panel.errorText
    }
    Label {
        color: Theme.textSecondary
        visible: !panel.busy && !!panel.document.parameters && !panel.document.parameters.length
        text: qsTr("Ce plug-in n’expose aucun paramètre.")
    }
    Styled.TextField {
        id: search
        objectName: "vst-parameter-filter"
        Layout.fillWidth: true
        visible: (panel.document.parameters?.length || 0) > 0
        placeholderText: qsTr("Rechercher un paramètre")
        Accessible.name: placeholderText
    }
    Label {
        Layout.fillWidth: true
        color: Theme.textSecondary
        wrapMode: Text.Wrap
        visible: (panel.document.parameters?.length || 0) > 0
        text: qsTr("Valeur du plug-in dans le libellé · saisie normalisée de 0 à 1")
    }
    ListView {
        id: list
        objectName: "vst-parameter-list"
        model: {
            const query = search.text.trim().toLocaleLowerCase()
            const params = panel.document.parameters || []
            return query ? params.filter(param => param.name.toLocaleLowerCase().includes(query)) : params
        }
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, 360)
        clip: true
        spacing: 8
        ScrollBar.vertical: ScrollBar {}
        delegate: ColumnLayout {
            id: row
            width: list.width - 14
            required property var modelData
            enabled: !panel.busy
            Label {
                Layout.fillWidth: true
                color: Theme.textPrimary
                text: row.modelData.name + " · " + [row.modelData.display, row.modelData.unit].filter(Boolean).join(" ")
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                Slider {
                    id: slider
                    Layout.fillWidth: true
                    Accessible.name: row.modelData.name
                    // La plage normalisée VST3 correspond à la plage native du Slider.
                    value: row.modelData.value
                    live: false
                    onMoved: panel.setValue(row.modelData.index, value)
                }
                Styled.TextField {
                    id: exact
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                    objectName: "vst-value-" + row.modelData.index
                    Layout.preferredWidth: 96
                    Accessible.name: qsTr("%1, valeur normalisée de 0 à 1").arg(row.modelData.name)
                    text: String(row.modelData.value)
                    selectByMouse: true
                    validator: RegularExpressionValidator { regularExpression: /(?:0(?:[.,][0-9]*)?|1(?:[.,]0*)?|[.,][0-9]+)/ }
                    onEditingFinished: {
                        const value = Number(text.replace(",", "."))
                        if (acceptableInput && value !== row.modelData.value) panel.setValue(row.modelData.index, value)
                        text = Qt.binding(() => String(row.modelData.value))
                    }
                }
            }
        }
    }
}
