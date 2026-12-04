import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ScrollView {
    id: definitions
    required property var sheet
    function fieldLabel(key) {
        var field = (sheet.descriptors.fields || []).find(function (entry) { return entry.key === key; });
        return field ? field.label : key;
    }
    function accessLabel(access, keys) {
        return ({
            direct: qsTr("Réglable"), derived: keys.length ? qsTr("Calculé via une commande") : qsTr("Calculé, sans commande"),
            action: qsTr("Action"), api: qsTr("API"), fixed: qsTr("Fixe"), signal: qsTr("Signal du graphe")
        })[access] || "";
    }
    component ParameterRow: Rectangle {
        id: row
        property string argumentName: ""
        property string access: ""
        property string impact: ""
        property var keys: []
        property var constraint: ({})
        readonly property bool emphasized: hover.hovered || keys.includes(definitions.sheet.hoveredControl) && definitions.sheet.hoveredControl !== ""
        Layout.fillWidth: true
        implicitHeight: copy.implicitHeight + 20
        radius: Theme.radiusLg
        color: emphasized ? Theme.dspHighlightBg : Theme.panel
        border.color: emphasized ? Theme.dspHighlight : Theme.line
        ColumnLayout {
            id: copy
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 5
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: row.argumentName
                    color: Theme.text
                    font.bold: true
                    font.family: Theme.fontMono
                    wrapMode: Text.Wrap
                }
                Text {
                    text: definitions.accessLabel(row.access, row.keys)
                    color: row.keys.length ? Theme.accent : Theme.dim
                    font.pixelSize: Theme.fontSmall
                }
            }
            Text {
                Layout.fillWidth: true
                text: row.impact
                color: Theme.text
                font.pixelSize: Theme.fontNormal
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: row.keys.length > 0
                text: qsTr("Réglages liés · %1").arg(row.keys.map(definitions.fieldLabel).join(" · "))
                color: Theme.accent
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: !!row.constraint.project
                text: qsTr("Choix SCMixer · %1").arg(row.constraint.project || "")
                color: Theme.warn
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: !!row.constraint.supercollider
                text: qsTr("Contrainte SuperCollider · %1").arg(row.constraint.supercollider || "")
                color: Theme.dim
                wrapMode: Text.Wrap
            }
        }
        HoverHandler {
            id: hover
            onHoveredChanged: {
                if (hovered)
                    definitions.sheet.hoveredRow = row;
                else if (definitions.sheet.hoveredRow === row)
                    definitions.sheet.hoveredRow = null;
            }
        }
    }
    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    ColumnLayout {
        width: definitions.availableWidth
        spacing: 8
        Text {
            Layout.fillWidth: true
            visible: definitions.sheet.signatures.length > 0
            text: qsTr("Fonctions et arguments")
            color: Theme.text
            font.bold: true
        }
        Repeater {
            model: definitions.sheet.signatures
            delegate: Text {
                required property var modelData
                objectName: "dsp-signature-" + modelData.name
                Layout.fillWidth: true
                text: modelData.name + "(" + modelData.arguments.join(", ") + ")"
                wrapMode: Text.Wrap
                color: Theme.accent
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontNormal
            }
        }
        Text {
            Layout.fillWidth: true
            color: Theme.dim
            wrapMode: Text.Wrap
            text: (definitions.sheet.implementation || {}).summary || ""
            visible: text !== ""
        }
        Repeater {
            model: Object.keys((definitions.sheet.implementation || {}).controls || {})
            delegate: ParameterRow {
                required property string modelData
                objectName: "dsp-control-" + modelData
                argumentName: definitions.fieldLabel(modelData)
                access: "direct"
                keys: [modelData]
                impact: definitions.sheet.implementation.controls[modelData]
            }
        }
        Repeater {
            model: definitions.sheet.functions
            delegate: ColumnLayout {
                id: functionGroup
                required property var modelData
                Layout.fillWidth: true
                spacing: 5
                Text {
                    Layout.topMargin: 8
                    Layout.fillWidth: true
                    text: functionGroup.modelData.name
                    color: Theme.accent
                    font.bold: true
                    wrapMode: Text.Wrap
                }
                Repeater {
                    model: functionGroup.modelData.parameters
                    delegate: ParameterRow {
                        required property var modelData
                        objectName: "dsp-argument-" + modelData.name
                        argumentName: modelData.name
                        access: modelData.access
                        keys: modelData.controls
                        impact: modelData.impact
                        constraint: modelData.constraint || ({})
                    }
                }
            }
        }
    }
}
