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

    signal laneRequested(string lane)
    function routingLane(message) {
        if (!/\b(routage|routing|destination|envoi)\b/i.test(message)) return ""
        return /\b(?:laneId|couloir|lane)["']?\s*[:=]\s*["']?([a-z0-9_-]+)(?=["',;\s)]|\.$|$)/i.exec(message)?.[1] ?? ""
    }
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
        Text {
            objectName: "journal-count"
            Layout.fillWidth: true; elide: Text.ElideRight
            text: qsTr("sclang et scsynth · %1").arg(view.count === 1 ? qsTr("1 ligne") : qsTr("%1 lignes").arg(view.count))
            color: Theme.textSecondary
            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        }
        GridLayout {
            id: tools
            Layout.fillWidth: true
            columns: width >= Theme.graphCompactWidth ? 3 : 1
            rowSpacing: Theme.graphControlGap
            columnSpacing: Theme.graphSectionGap
            Flow {
                id: filterRow
                Layout.fillWidth: tools.columns === 1
                Layout.preferredWidth: tools.columns === 1 ? 0 : naturalWidth
                readonly property real naturalWidth: {
                    let total = 0
                    for (const button of children) {
                        if (button.implicitWidth) total += button.implicitWidth + spacing
                    }
                    return total
                }
                spacing: Theme.graphFrameStroke
                Repeater {
                    model: [[qsTr("Tout"), ""], [qsTr("Sortie SC"), "stdout"], [qsTr("Service"), "service"],
                            [qsTr("TimoxVasio"), "timoxVasio"], [qsTr("Erreurs · %1").arg(errors.count), "errors"]]
                    delegate: Toggle {
                        required property var modelData
                        label: modelData[0]
                        checked: tab.stream === modelData[1]
                        onColor: modelData[1] === "errors" && errors.count ? Theme.stateDangerText : Theme.accent
                        border.color: activeFocus ? Theme.accent : modelData[1] === "errors" && errors.count ? Theme.stateDangerText : Theme.borderStrong
                        onToggled: tab.stream = modelData[1]
                    }
                }
            }
            Styled.TextField {
                id: search
                objectName: "journal-search"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                placeholderText: qsTr("Rechercher dans le journal")
                Accessible.name: placeholderText
            }
            RowLayout {
                ToggleSwitch {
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
                color: tab.loadError ? Theme.warn : Theme.textSecondary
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
            color: Theme.bgPanel
            radius: Theme.radiusCard
            border.color: Theme.borderStrong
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
                delegate: Column {
                    required property int index
                    required property int seq
                    required property string time
                    required property string stream
                    required property string message
                    width: ListView.view.width - 12
                    id: entry
                    readonly property string lane: tab.routingLane(message)
                    MonoLine {
                        objectName: "journal-line"
                        width: parent.width
                        stamp: EngineStatus.timeLabel(entry.time)
                        fullStamp: entry.time
                        source: entry.stream
                        marked: entry.index === view.currentIndex && !view.follow
                        errorLine: entry.stream === "error" || entry.stream === "stderr"
                        color: Theme[EngineStatus.streamColor(entry.stream)]
                        text: entry.message
                    }
                    ActionButton {
                        visible: !!entry.lane
                        enabled: tab.connected
                        text: qsTr("Ouvrir le couloir %1").arg(entry.lane)
                        onClicked: tab.laneRequested(entry.lane)
                    }
                }
            }
        }
    }
}
