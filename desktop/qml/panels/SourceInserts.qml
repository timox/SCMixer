import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

ColumnLayout {
    id: panel
    required property var client
    required property var source
    property var dspEnvelope: null
    property var returnEnvelope: null
    required property bool running
    readonly property string sourceId: source?.id || ""
    readonly property string base: "/api/sources/" + encodeURIComponent(sourceId) + "/inserts/"
    readonly property var inserts: source?.inserts || []
    property string focusInstance: ""
    property bool expanded: false
    property var available: null
    property var pending: ({})
    property string errorText: ""
    property string createPath: ""
    readonly property var states: ({ opening: qsTr("Ouverture…"), active: qsTr("Actif"), failed: qsTr("En panne"),
                                     unresponsive: qsTr("Chaîne sans réponse"), missing: qsTr("Introuvable"), ejected: qsTr("Éjecté") })

    function open(instanceId) {
        expanded = true;
        focusInstance = instanceId || "";
    }
    function refreshAvailability() {
        available = null;
        if (expanded && running && client) client.getLatest("/api/plugins");
    }
    function begin(path) {
        pending = Object.assign({}, pending, { [path]: true });
        errorText = "";
    }
    function finish(path) {
        const next = Object.assign({}, pending);
        delete next[path];
        pending = next;
        if (createPath === path) createPath = "";
    }
    onSourceIdChanged: {
        errorText = "";
        focusInstance = "";
        if (pluginPath) pluginPath.clear();
        if (picker?.visible) picker.close();
    }
    onRunningChanged: refreshAvailability()
    onExpandedChanged: refreshAvailability()
    Connections {
        target: panel.client
        ignoreUnknownSignals: true
        function onResponseReceived(method, path, body) {
            if (method === "GET" && path === "/api/plugins") panel.available = body?.available === true;
            if (panel.pending[path]) panel.finish(path);
        }
        function onRequestFailed(method, path, code, message) {
            const own = !!panel.pending[path];
            if (own) panel.finish(path);
            if (own && path.startsWith(panel.base)) panel.errorText = message;
            if (method === "GET" && path === "/api/plugins") {
                panel.available = null;
                panel.errorText = message;
            }
        }
    }

    RowLayout {
        SectionButton {
            objectName: "source-inserts-toggle"
            title: qsTr("Inserts VST3") + (panel.inserts.length ? " (" + panel.inserts.length + ")" : "")
            expanded: panel.expanded
            onClicked: panel.expanded = !panel.expanded
        }
        DspImplementation {
            descriptors: panel.dspEnvelope || ({})
            visible: available
            context: ({width: panel.source?.width, targetLabel: panel.source?.name})
            dspTarget: ({scope: "insert", targetId: panel.sourceId})
            stage: "inserts"
            apiBase: panel.client?.baseUrl || ""
            client: panel.client
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.expanded
        RowLayout {
            visible: panel.returnEnvelope !== null
            Label {
                text: qsTr("Retour vers Mix")
                color: Theme.dim
            }
            DspImplementation {
                descriptors: panel.returnEnvelope || ({})
                context: ({width: panel.source?.width, targetLabel: panel.source?.name})
                dspTarget: ({scope: "insert", targetId: panel.sourceId})
                stage: "inserts/return"
                apiBase: panel.client?.baseUrl || ""
                client: panel.client
            }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: !panel.running ? qsTr("Démarrer le moteur pour insérer un effet.")
                : panel.source?.width !== 2 ? qsTr("L’insertion VST3 requiert une source stéréo.")
                : panel.available === false ? qsTr("Hôte VST3 indisponible.")
                : qsTr("Avant Mix · effet de cette session moteur")
            color: Theme.dim
        }
        RowLayout {
            Layout.fillWidth: true
            visible: panel.source?.width === 2
            enabled: panel.running && panel.available === true
            Styled.TextField {
                id: pluginPath
                objectName: "vst-plugin-path"
                Layout.fillWidth: true
                Layout.minimumWidth: 40
                Accessible.name: qsTr("Chemin du plug-in VST3")
                placeholderText: qsTr("Fichier ou dossier .vst3 dans Common Files/VST3")
                selectByMouse: true
            }
            ActionButton {
                label: qsTr("Parcourir…")
                onClicked: picker.open()
            }
            ActionButton {
                objectName: "vst-insert-add"
                label: qsTr("Insérer")
                enabled: pluginPath.text.trim() !== "" && !panel.createPath.startsWith(panel.base)
                onClicked: {
                    const path = panel.base + panel.client.newInsertId();
                    panel.createPath = path;
                    panel.begin(path);
                    panel.client.put(path, {pluginPath: pluginPath.text.trim(), beforeStage: "mix"});
                }
            }
        }
        FileDialog {
            id: picker
            title: qsTr("Choisir un effet VST3")
            nameFilters: [qsTr("Effets VST3 (*.vst3)")]
            onAccepted: pluginPath.text = panel.client.localPath(selectedFile)
        }
        Label {
            Layout.fillWidth: true
            visible: panel.errorText !== ""
            color: Theme.warn
            text: panel.errorText
            wrapMode: Text.Wrap
        }
        ScrollView {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(rows.implicitHeight, 135)
            visible: panel.inserts.length > 0
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                id: rows
                width: parent.width
                Repeater {
                    model: panel.inserts
                    delegate: ColumnLayout {
                        id: instance
                        required property var modelData
                        readonly property string path: panel.base + encodeURIComponent(modelData.instanceId)
                        Layout.fillWidth: true
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: instance.modelData.name + " · " + instance.modelData.instanceId.slice(0, 8)
                                    + " · " + (panel.states[instance.modelData.status] || instance.modelData.status)
                                objectName: "vst-status-" + instance.modelData.instanceId
                                color: panel.focusInstance === instance.modelData.instanceId ? Theme.accent : Theme.text
                                wrapMode: Text.WrapAnywhere
                                Accessible.name: text + ", " + instance.modelData.instanceId
                            }
                            ActionButton {
                                objectName: "vst-eject-" + instance.modelData.instanceId
                                label: qsTr("Éjecter")
                                enabled: panel.client?.connected === true && !panel.pending[instance.path + "/eject"]
                                    && instance.modelData.status !== "ejected"
                                onClicked: {
                                    const path = instance.path + "/eject";
                                    panel.begin(path);
                                    panel.client.post(path, {generation: instance.modelData.generation});
                                }
                            }
                            ConfirmButton {
                                objectName: "vst-remove-" + instance.modelData.instanceId
                                text: qsTr("Retirer")
                                enabled: panel.client?.connected === true && !panel.pending[instance.path]
                                onConfirmed: {
                                    panel.begin(instance.path);
                                    panel.client.del(instance.path);
                                }
                            }
                        }
                        Label {
                            visible: !!instance.modelData.reason || ["ejected", "failed"].includes(instance.modelData.status)
                            Layout.fillWidth: true
                            text: [instance.modelData.reason, ["ejected", "failed"].includes(instance.modelData.status)
                                ? (instance.modelData.directConfirmed === true ? qsTr("Chemin direct confirmé") : qsTr("Chemin direct à confirmer")) : ""]
                                .filter(Boolean).join(" · ")
                            color: instance.modelData.status === "ejected" ? Theme.dim : Theme.warn
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }
}
