import QtQuick
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../controls/EngineStatus.js" as EngineStatus

// Barre d'état (lot 4) : compteurs de l'écran, légende des couleurs, charge CPU si le moteur la publie,
// pastilles d'état réel (API, scsynth, mode audio). Aucune valeur inventée : sans donnée, rien n'est affiché.
Rectangle {
    id: statusBar
    property var store: null
    property bool connected: false
    property bool connecting: false
    property string connectionError: ""
    signal reconnectRequested()
    property string counters: ""
    property var legend: []

    readonly property var engine: store ? store.engine : ({})
    readonly property var runtime: store ? store.runtime : ({})
    readonly property string status: engine.status || ""
    readonly property real sampleRate: runtime?.sampleRateActual || engine.audioClock?.sampleRate || 0
    readonly property var audio: EngineStatus.audio(connected, engine)

    implicitHeight: Theme.statusBarHeight
    color: Theme.bgPanel
    Rectangle { width: parent.width; height: 1; color: Theme.borderHairline }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.space4
        anchors.rightMargin: Theme.space4
        spacing: Theme.space4

        Text {
            objectName: "status-counters"
            Layout.minimumWidth: 0
            Layout.maximumWidth: implicitWidth
            Layout.fillWidth: true
            elide: Text.ElideRight
            visible: !!text
            text: statusBar.connectionError || statusBar.counters
            color: statusBar.connectionError ? Theme.stateDangerText : Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
        }
        Repeater {
            model: statusBar.legend
            delegate: Row {
                required property var modelData
                spacing: Theme.space1 + 2
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 7; height: 7; radius: width / 2; color: modelData.color }
                Text { text: modelData.label; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption }
            }
        }
        Item { Layout.fillWidth: true }
        Text {
            objectName: "status-cpu"
            visible: typeof statusBar.runtime?.cpuAvg === "number"
            text: visible ? qsTr("CPU %1 %").arg(Theme.decimal(statusBar.runtime.cpuAvg, 1)) : ""
            color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
        }
        Row {
            id: chips
            objectName: "engine-status"
            spacing: Theme.space2
            readonly property string text: qsTr("API : %1 · SuperCollider : %2")
                .arg(statusBar.connected ? qsTr("connectée") : statusBar.connecting ? qsTr("connexion") : qsTr("hors ligne"))
                .arg(EngineStatus.label(statusBar.status)) + (statusBar.connectionError ? " · " + statusBar.connectionError : "")
            HoverHandler { id: chipsHover }
            Styled.ToolTip.visible: chipsHover.hovered
            Styled.ToolTip.text: chips.text
            Badge {
                visible: statusBar.connecting
                tone: "neutral"
                text: qsTr("Connexion API…")
            }
            ActionButton {
                objectName: "reconnect-api"
                visible: !statusBar.connected && !statusBar.connecting
                size: "small"
                label: qsTr("Reconnecter l’API")
                Accessible.description: statusBar.connectionError
                onClicked: statusBar.reconnectRequested()
            }
            Badge {
                objectName: "status-scsynth"
                tone: statusBar.status === "running" ? "ok" : statusBar.status === "failed" ? "mute" : "bypass"
                text: "● scsynth " + (statusBar.status !== "running" ? EngineStatus.label(statusBar.status)
                    : [statusBar.sampleRate > 0 ? Number((statusBar.sampleRate / 1000).toPrecision(3)) + " kHz" : "",
                       statusBar.runtime?.blockSize ? qsTr("bloc %1").arg(statusBar.runtime.blockSize) : ""].filter(Boolean).join(" · "))
            }
            Badge {
                objectName: "status-audio"
                tone: statusBar.audio.tone
                text: "● " + statusBar.audio.text
            }
        }
    }
}
