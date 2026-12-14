import QtQuick
import QtQuick.Layouts
import SCMixer.Theme

RowLayout {
    id: banner
    required property var failures
    property int index: 0
    readonly property var failure: failures[Math.min(index, failures.length - 1)]
    signal inspect(string sourceId, string instanceId)
    visible: !!failure
    Text {
        objectName: "vst-global-alert"
        Layout.fillWidth: true
        text: !banner.failure ? "" : (banner.failure.status === "unresponsive" ? qsTr("Chaîne sans réponse") : qsTr("Incident VST3"))
            + " · " + banner.failure.sourceName + " · " + banner.failure.name + " · " + banner.failure.instanceId.slice(0, 8)
            + (banner.failure.status === "failed"
                ? " · " + (banner.failure.directConfirmed === true ? qsTr("Chemin direct confirmé") : qsTr("Chemin direct à confirmer")) : "")
            + (banner.failure.status === "unresponsive" ? " · " + qsTr("Désactiver ou retirer l’insert si le blocage persiste") : "")
        color: Theme.warn
        wrapMode: Text.Wrap
        Accessible.name: text
    }
    ActionButton {
        visible: banner.failures.length > 1
        label: (Math.min(banner.index + 1, banner.failures.length)) + "/" + banner.failures.length
        Accessible.name: qsTr("Incident suivant")
        onClicked: banner.index = (banner.index + 1) % banner.failures.length
    }
    ActionButton {
        objectName: "vst-inspect-incident"
        label: qsTr("Voir l’insert")
        onClicked: banner.inspect(banner.failure.sourceId, banner.failure.instanceId)
    }
}
