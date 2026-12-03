import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

// Onglet Journal : sortie de sclang et de scsynth et repères du service, telle que publiée par l'API.
// À chaque connexion, GET /api/engine/log?after=<dernier numéro affiché> ; ensuite, événements engineLog.
// Une ligne déjà affichée (numéro inférieur ou égal) est ignorée. La vue suit la fin du journal tant que
// l'utilisateur n'est pas remonté.
Item {
    id: tab
    property var client: null
    property bool connected: false
    property int lastSeq: 0
    readonly property int capacity: 5000
    property alias lines: model
    readonly property string logPath: "/api/engine/log"
    property string pendingPath: ""
    property string loadError: ""
    property var liveDuringLoad: []

    function append(line) {
        if (line.seq <= lastSeq)
            return;
        lastSeq = line.seq;
        model.append({ seq: line.seq, time: line.time, stream: line.stream, message: line.text });
        if (model.count > capacity)
            model.remove(0, model.count - capacity);
    }
    function reload() {
        if (!client || !connected || pendingPath) return;
        pendingPath = logPath + "?after=" + lastSeq;
        loadError = "";
        client.get(pendingPath);
    }
    function finishLoad() {
        pendingPath = "";
        for (const line of liveDuringLoad) append(line);
        liveDuringLoad = [];
    }
    function colorOf(stream) {
        if (stream === "stderr" || stream === "error")
            return Theme.mute;
        if (stream === "service")
            return Theme.accent;
        return Theme.text;
    }

    onConnectedChanged: if (connected) reload(); else finishLoad()
    Component.onCompleted: if (connected) reload()

    Connections {
        target: tab.client
        ignoreUnknownSignals: true
        function onResponseReceived(method, path, body) {
            if (method !== "GET" || path !== tab.pendingPath) return;
            if (body.lastSeq < tab.lastSeq) {
                // Le processus Node a redémarré et numérote son nouveau journal depuis 1.
                tab.pendingPath = "";
                tab.lastSeq = 0;
                model.clear();
                tab.reload();
                return;
            }
            for (var i = 0; i < body.lines.length; ++i)
                tab.append(body.lines[i]);
            tab.finishLoad();
        }
        function onRequestFailed(method, path, code, message) {
            if (method === "GET" && path === tab.pendingPath) {
                tab.finishLoad();
                tab.loadError = message || qsTr("Erreur de lecture");
            }
        }
        function onEventReceived(type, data) {
            if (type !== "engineLog") return;
            if (tab.pendingPath) {
                tab.liveDuringLoad.push(data);
                if (tab.liveDuringLoad.length > tab.capacity) tab.liveDuringLoad.shift();
            } else {
                tab.append(data);
            }
        }
    }

    ListModel { id: model }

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
                text: qsTr("sclang et scsynth · %1").arg(model.count === 1 ? qsTr("1 ligne") : qsTr("%1 lignes").arg(model.count))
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
            visible: !tab.connected || tab.loadError !== "" || model.count === 0
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: !tab.connected ? qsTr("API hors connexion")
                    : tab.loadError ? qsTr("Journal indisponible · %1").arg(tab.loadError)
                    : tab.pendingPath ? qsTr("Chargement…") : qsTr("Aucun événement")
                color: tab.loadError ? Theme.warn : Theme.dim
            }
            ActionButton {
                objectName: "journal-retry"
                visible: tab.connected && tab.loadError !== ""
                label: qsTr("Réessayer")
                onClicked: tab.reload()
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
                model: model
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
