import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Item {
    id: tab
    required property var resource
    property bool connected: false
    readonly property string loadError: resource?.error || ""

    function colorOf(stream) {
        if (stream === "stderr" || stream === "error")
            return Theme.mute;
        if (stream === "service")
            return Theme.accent;
        return Theme.text;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 6
        RowLayout {
            Layout.fillWidth: true
            Text {
                objectName: "journal-count"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: qsTr("sclang et scsynth · %1").arg(view.count === 1 ? qsTr("1 ligne") : qsTr("%1 lignes").arg(view.count))
                color: Theme.dim
                font.pixelSize: Theme.fontSmall
            }
            ActionButton {
                objectName: "button-follow"
                label: view.atYEnd ? "Fin du journal" : "Aller à la fin"
                enabled: !view.atYEnd
                onClicked: { view.follow = true; view.positionViewAtEnd(); }
            }
        }
        RowLayout {
            visible: !tab.connected || tab.loadError !== "" || view.count === 0
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: !tab.connected ? qsTr("API hors connexion")
                    : tab.loadError ? qsTr("Journal indisponible · %1").arg(tab.loadError)
                    : tab.resource?.loading ? qsTr("Chargement…") : qsTr("Aucun événement")
                color: tab.loadError ? Theme.warn : Theme.dim
            }
            ActionButton {
                objectName: "journal-retry"
                visible: tab.connected && tab.loadError !== ""
                label: qsTr("Réessayer")
                onClicked: tab.resource.refresh()
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.panel
            radius: Theme.radiusXl
            border.color: Theme.line
            ListView {
                id: view
                objectName: "log-view"
                anchors.fill: parent
                anchors.margins: 8
                clip: true
                model: tab.resource
                property bool follow: true
                onMovementEnded: follow = atYEnd
                onCountChanged: if (follow) Qt.callLater(positionViewAtEnd)
                ScrollBar.vertical: Styled.ScrollBar { }
                delegate: Text {
                    required property int seq
                    required property string time
                    required property string stream
                    required property string message
                    width: ListView.view.width - 12
                    wrapMode: Text.WrapAnywhere
                    textFormat: Text.PlainText
                    font.family: "Consolas"
                    font.pixelSize: Theme.fontSmall
                    color: tab.colorOf(stream)
                    text: time.substring(11, 23) + "  " + message
                }
            }
        }
    }
}
