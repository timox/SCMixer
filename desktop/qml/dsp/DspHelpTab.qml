import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ColumnLayout {
    id: help
    required property var sheet
    property string selectedClass: ""
    readonly property url selectedUrl: sheet?.dspLibrary?.helpUrl?.(selectedClass) || ""
    function loadClass(name) {
        if (!name || !sheet.dspLibrary) return
        selectedClass = name
        article.active = false
        article.setSource("DspHelpArticle.qml", {sheet: sheet, className: name})
        article.active = true
    }
    function ensureClass() {
        const docs = sheet?.localDocs || []
        if (visible && docs.length && !docs.some(doc => doc.name === selectedClass)) loadClass(docs[0].name)
        if (!docs.length) { selectedClass = ""; article.active = false }
    }
    onVisibleChanged: if (article) ensureClass()
    Connections {
        target: help.sheet
        function onLocalDocsChanged() { help.ensureClass() }
    }
    Flow {
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        Repeater {
            model: help.sheet.localDocs
            delegate: ActionButton {
                required property var modelData
                objectName: "doc-" + modelData.name
                readonly property string url: String(help.sheet?.dspLibrary?.helpUrl?.(modelData.name) || "")
                label: modelData.name
                checked: help.selectedClass === modelData.name
                onClicked: help.loadClass(modelData.name)
            }
        }
        Label {
            visible: !!help.selectedClass
            text: qsTr("Aide locale SuperCollider · %1.schelp · en anglais").arg(help.selectedClass)
            width: Math.min(implicitWidth, parent.width)
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        ActionButton {
            visible: !!help.selectedClass
            enabled: String(help.selectedUrl).length > 0
            label: qsTr("Ouvrir dans l’aide SC ↗")
            onClicked: Qt.openUrlExternally(help.selectedUrl)
        }
    }
    Loader {
        id: article
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: false
    }
}
