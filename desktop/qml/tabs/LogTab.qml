import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../controls/EngineStatus.js" as EngineStatus
import SCMixer.Theme
import SCMixer.Models

Item {
    id: tab
    required property var resource
    property bool connected: false
    readonly property string loadError: resource?.error || ""

    property string stream: ""
    JournalFilter { id: filtered; sourceModel: tab.resource; stream: tab.stream; query: search.text }
    JournalFilter { id: errors; sourceModel: tab.resource; stream: "errors" }
    function showMessage(message) {
        stream = ""
        search.clear()
        view.follow = false
        const index = filtered.lastMessageRow(message)
        if (index >= 0) {
            view.currentIndex = index
            view.positionViewAtIndex(index, ListView.Center)
        } else search.text = message
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space5
        spacing: Theme.graphSectionGap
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
            Toggle {
                objectName: "button-follow"
                checked: view.follow
                label: qsTr("Suivre la fin")
                onToggled: value => { view.follow = value; if (value) view.positionViewAtEnd() }
            }
            ActionButton {
                label: qsTr("Copier")
                enabled: filtered.count > 0
                onClicked: { clipboard.text = filtered.lines(); clipboard.selectAll(); clipboard.copy(); clipboard.text = "" }
            }
            TextEdit { id: clipboard; visible: false; readOnly: true }
        }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.graphControlGap
            Repeater {
                model: [[qsTr("Tout"), ""], [qsTr("Sortie SC"), "stdout"], [qsTr("Service"), "service"],
                        [qsTr("TimoxVasio"), "timoxVasio"], [qsTr("Erreurs · %1").arg(errors.count), "errors"]]
                delegate: Toggle {
                    required property var modelData
                    label: modelData[0]
                    checked: tab.stream === modelData[1]
                    onToggled: tab.stream = modelData[1]
                }
            }
        }
        Styled.TextField {
            id: search
            objectName: "journal-search"
            Layout.fillWidth: true
            placeholderText: qsTr("Rechercher dans les messages")
            Accessible.name: placeholderText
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
                model: filtered
                property bool follow: true
                onMovementEnded: if (!atYEnd) follow = false
                onCountChanged: if (follow) Qt.callLater(positionViewAtEnd)
                ScrollBar.vertical: Styled.ScrollBar { }
                delegate: MonoLine {
                    required property int index
                    required property int seq
                    required property string time
                    required property string stream
                    required property string message
                    width: ListView.view.width - 12
                    stamp: EngineStatus.timeLabel(time)
                    source: stream
                    color: index === view.currentIndex && !view.follow ? Theme.accent : Theme[EngineStatus.streamColor(stream)]
                    text: message
                }
            }
        }
    }
}
