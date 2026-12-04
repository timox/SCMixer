import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ColumnLayout {
    id: help
    required property var sheet
    property string selectedClass: ""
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
                readonly property string url: help.sheet.dspLibrary ? String(help.sheet.dspLibrary.helpUrl(modelData.name)) : ""
                label: modelData.name
                checked: help.selectedClass === modelData.name
                onClicked: help.loadClass(modelData.name)
            }
        }
    }
    Loader {
        id: article
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: false
    }
}
