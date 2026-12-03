import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic

import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

ColumnLayout {
    id: panel
    property var dspLibrary: null
    required property var resource
    required property var client
    required property var source
    property var dspEnvelope: null
    property var returnEnvelope: null
    required property bool running
    readonly property string sourceId: source?.id || ""
    readonly property var inserts: source?.inserts || []
    property string focusInstance: ""
    property string pluginChoice: ""
    property bool expanded: true
    readonly property var effects: resource?.catalog?.document?.effects || []
    readonly property var selected: inserts.find(i => i.instanceId === focusInstance) || null
    readonly property var available: running && expanded && !resource?.loading ? resource?.document?.available : null
    property int revision: 0
    property var pending: ({})
    property string errorText: ""
    readonly property var states: ({ opening: qsTr("Ouverture…"), active: qsTr("Actif"), failed: qsTr("En panne"),
                                     unresponsive: qsTr("Chaîne sans réponse"), missing: qsTr("Introuvable"), ejected: qsTr("Éjecté") })

    function open(instanceId) {
        expanded = true;
        focusInstance = instanceId || "";
    }
    function refreshAvailability() {
        if (visible && expanded && running) resource?.refresh();
        if (visible && expanded && client?.connected && !resource?.catalog?.loading) resource?.catalog?.refresh();
    }
    function begin(key) {
        const requestRevision = revision;
        pending = Object.assign({}, pending, {[key]: true});
        errorText = "";
        return (ok, message) => {
            if (revision !== requestRevision) return;
            const next = Object.assign({}, pending);
            delete next[key];
            pending = next;
            if (!ok) errorText = message;
        };
    }
    onSourceIdChanged: {
        ++revision;
        pending = ({});
        errorText = "";
        focusInstance = "";

    }
    onRunningChanged: refreshAvailability()
    Component.onCompleted: Qt.callLater(refreshAvailability)
    onVisibleChanged: Qt.callLater(refreshAvailability)
    onExpandedChanged: refreshAvailability()
    RowLayout {
        SectionButton {
            objectName: "source-inserts-toggle"
            title: qsTr("Inserts VST3") + (panel.inserts.length ? " (" + panel.inserts.length + ")" : "")
            expanded: panel.expanded
            onClicked: panel.expanded = !panel.expanded
        }
        DspImplementation {
            dspLibrary: panel.dspLibrary
            descriptors: panel.dspEnvelope || ({})
            visible: available
            context: ({width: panel.source?.width, targetLabel: panel.source?.name})
            dspTarget: ({scope: "insert", targetId: panel.sourceId})
            stage: "inserts"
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
                dspLibrary: panel.dspLibrary
                descriptors: panel.returnEnvelope || ({})
                context: ({width: panel.source?.width, targetLabel: panel.source?.name})
                dspTarget: ({scope: "insert", targetId: panel.sourceId})
                stage: "inserts/return"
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
            Styled.ComboBox {
                id: choice
                objectName: "vst-plugin-choice"
                Layout.fillWidth: true
                Layout.minimumWidth: 40
                model: panel.effects
                textRole: "name"
                valueRole: "path"
                currentIndex: panel.pluginChoice ? panel.effects.findIndex(e => e.path === panel.pluginChoice) : -1
                displayText: currentIndex < 0 ? qsTr("Choisir un effet du catalogue…") : currentText
                Accessible.name: qsTr("Effet VST3 à insérer")
                onActivated: index => panel.pluginChoice = panel.effects[index].path
            }
            ActionButton {
                objectName: "vst-insert-add"
                label: qsTr("Insérer")
                enabled: choice.currentIndex >= 0 && !panel.pending.add
                onClicked: {
                    panel.resource.add(panel.sourceId, panel.effects[choice.currentIndex].path, panel, panel.begin("add"));
                }
            }
        }
        Label {
            Layout.fillWidth: true
            visible: text !== ""
            color: Theme.warn
            text: panel.errorText || panel.resource?.error || ""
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
                        readonly property string insertId: modelData.instanceId
                        Layout.fillWidth: true
                        RowLayout {
                            Layout.fillWidth: true
                            ActionButton {
                                Layout.fillWidth: true
                                checked: panel.focusInstance === instance.insertId
                                objectName: "vst-status-" + instance.insertId
                                label: instance.modelData.name + " · " + (panel.states[instance.modelData.status] || instance.modelData.status)
                                Accessible.name: label + " · " + instance.insertId
                                onClicked: panel.focusInstance = instance.insertId
                            }
                            ActionButton {
                                objectName: "vst-eject-" + instance.modelData.instanceId
                                label: qsTr("Éjecter")
                                enabled: panel.client?.connected === true && !panel.pending["eject:" + instance.insertId]
                                    && instance.modelData.status !== "ejected"
                                onClicked: {
                                    panel.resource.eject(panel.sourceId, instance.insertId, instance.modelData.generation,
                                                         panel, panel.begin("eject:" + instance.insertId));
                                }
                            }
                            ConfirmButton {
                                objectName: "vst-remove-" + instance.modelData.instanceId
                                text: qsTr("Retirer")
                                enabled: panel.client?.connected === true && !panel.pending["remove:" + instance.insertId]
                                onConfirmed: {
                                    panel.resource.remove(panel.sourceId, instance.insertId, panel, panel.begin("remove:" + instance.insertId));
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
        VstControls {
            Layout.fillWidth: true
            resource: panel.resource
            sourceId: panel.sourceId
            instance: panel.selected
            visible: panel.running && panel.selected?.status === "active"
        }
    }
}
