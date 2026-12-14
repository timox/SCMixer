import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ScrollView {
    id: definitions
    required property var sheet
    function accessLabel(access, keys) {
        return ({
            direct: qsTr("Réglable"), derived: keys.length ? qsTr("Calculé via une commande") : qsTr("Calculé, sans commande"),
            action: qsTr("Action"), api: qsTr("API"), fixed: qsTr("Fixe"), signal: qsTr("Signal du graphe")
        })[access] || "";
    }
    function field(key) {
        const c = sheet.appliedVariant?.controls?.find(item => item.name === key);
        return c ? Object.assign({}, c, {label:c.name}) : (sheet.descriptors.fields || []).find(entry => entry.key === key);
    }
    function fieldLink(key) {
        const f = field(key)
        if (!f) return key
        const base = f.label === key ? key : f.label + " · " + key
        return f.default === undefined ? base : base + " · " + qsTr("défaut %1").arg(String(f.default) + (f.unit ? " " + f.unit : ""))
    }
    function fieldDetails(f) {
        const details = [f.description || f.label]
        if (f.min !== undefined && f.max !== undefined)
            details.push(qsTr("Plage %1 à %2").arg(f.min).arg(f.max) + (f.unit ? " " + f.unit : ""))
        if (f.options) details.push(f.options.join(" / "))
        if (f.scale) details.push(qsTr("Échelle %1").arg(f.scale))
        if (f.display) details.push(qsTr("Affichage %1").arg([f.display.kind, f.display.unit, f.display.rangeField].filter(Boolean).join(" · ")))
        if (f.appliesTo?.model) details.push(qsTr("Modèles : %1").arg(f.appliesTo.model.join(", ")))
        if (f.appliesTo?.enabledBy) details.push(qsTr("Si %1 est activé").arg(f.appliesTo.enabledBy))
        if (f.appliesTo?.width?.min !== undefined) details.push(qsTr("Au moins %1 canaux").arg(f.appliesTo.width.min))
        if (f.appliesTo?.width?.max !== undefined) details.push(qsTr("Au plus %1 canaux").arg(f.appliesTo.width.max))
        return details.join(" · ")
    }
    component TableCell: Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.alignment: Qt.AlignTop
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.textPrimary
        font.pixelSize: Theme.fontNormal
    }
    component ParameterRow: Rectangle {
        id: row
        property string argumentName: ""
        property string access: ""
        property string impact: ""
        property var keys: []
        property var constraint: ({})
        property bool heading: false
        readonly property bool emphasized: !heading && (hover.hovered || keys.includes(definitions.sheet.hoveredControl) && definitions.sheet.hoveredControl !== "")
        Layout.fillWidth: true
        implicitHeight: copy.implicitHeight + 2 * Theme.graphControlGap
        color: emphasized ? Theme.dspHighlightBg : heading ? Theme.bgRaised : Theme.bgSurface
        border.color: emphasized ? Theme.dspHighlight : Theme.borderStrong
        GridLayout {
            id: copy
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.graphControlGap
            columns: width < Theme.cellWidth * 5 ? 1 : 4
            columnSpacing: Theme.graphSectionGap
            rowSpacing: Theme.graphControlGap
            TableCell {
                Layout.preferredWidth: copy.columns === 1 ? copy.width : copy.width * 0.19
                text: row.argumentName
                font.family: row.heading ? Theme.fontSans : Theme.fontMono
                font.weight: row.heading ? Font.DemiBold : Font.Medium; font.pixelSize: row.heading ? Theme.fontNormal : Theme.fontMonoNormal
            }
            TableCell {
                Layout.preferredWidth: copy.width * 0.36
                text: [row.impact, row.constraint.project ? qsTr("Choix SCMixer · %1").arg(row.constraint.project) : "",
                       row.constraint.supercollider ? qsTr("Contrainte SuperCollider · %1").arg(row.constraint.supercollider) : ""]
                    .filter(Boolean).join("\n")
            }
            TableCell {
                Layout.preferredWidth: copy.width * 0.19
                text: row.heading ? qsTr("Origine") : definitions.accessLabel(row.access, row.keys)
                color: row.access === "direct" ? Theme.ok : Theme.textSecondary
            }
            TableCell {
                Layout.preferredWidth: copy.width * 0.28
                text: row.heading ? qsTr("Réglage lié") : row.keys.map(definitions.fieldLink).join("\n")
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
        spacing: Theme.graphSectionGap
        Text {
            Layout.fillWidth: true
            visible: definitions.sheet.signatures.length > 0
            text: qsTr("Fonctions et arguments")
            color: Theme.textPrimary
            font.weight: Font.DemiBold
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
                font.pixelSize: Theme.fontMonoNormal
            }
        }
        Text {
            Layout.fillWidth: true
            color: Theme.textSecondary
            wrapMode: Text.Wrap
            text: (definitions.sheet.implementation || {}).summary || ""
            visible: text !== ""
        }
        Repeater {
            model: definitions.sheet.appliedVariant?.controls || []
            delegate: ParameterRow {
                required property var modelData
                objectName: "dsp-variable-" + modelData.name
                argumentName: modelData.name
                access: "direct"
                keys: [modelData.name]
                impact: qsTr("Variable de la formule appliquée · valeur %1 · plage %2 à %3")
                    .arg(definitions.sheet.appliedVariant?.values?.[modelData.name] ?? modelData["default"])
                    .arg(modelData.min).arg(modelData.max)
            }
        }
        Repeater {
            model: Object.keys((definitions.sheet.implementation || {}).controls || {})
            delegate: ParameterRow {
                required property string modelData
                objectName: "dsp-control-" + modelData
                argumentName: definitions.field(modelData)?.label || modelData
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
                property bool open: !/^Lag\./.test(modelData.name)
                spacing: 0
                SectionButton {
                    visible: /^Lag\./.test(functionGroup.modelData.name)
                    Layout.fillWidth: true
                    title: functionGroup.modelData.name
                    expanded: functionGroup.open
                    onClicked: functionGroup.open = !functionGroup.open
                }
                Text {
                    visible: !/^Lag\./.test(functionGroup.modelData.name)
                    Layout.topMargin: Theme.graphSectionGap
                    Layout.fillWidth: true
                    text: functionGroup.modelData.name
                    color: Theme.accent
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                }
                ParameterRow { visible: functionGroup.open && definitions.availableWidth >= Theme.cellWidth * 5; heading: true; argumentName: qsTr("Argument"); impact: qsTr("Rôle") }
                Repeater {
                    model: functionGroup.open ? functionGroup.modelData.parameters : []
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
        Label {
            visible: !definitions.sheet.functions.length && !!definitions.sheet.descriptors.extraBands?.length
            text: qsTr("Bandes supplémentaires · %1").arg((definitions.sheet.descriptors.extraBands || []).join(", "))
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        Repeater {
            model: definitions.sheet.functions.length ? [] : definitions.sheet.descriptors.fields || []
            delegate: ParameterRow {
                required property var modelData
                argumentName: modelData.label
                keys: [modelData.key]
                access: "direct"
                impact: definitions.fieldDetails(modelData)
            }
        }
    }
}
