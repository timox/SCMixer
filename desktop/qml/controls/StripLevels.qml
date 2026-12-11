import QtQuick
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Style as Styled

// Échelle, fader et vumètres, puis les champs « gain » (saisie en dB) et « crête » (lecture seule, « — » sans mesure).
ColumnLayout {
    id: levels
    required property var descriptor
    required property var value
    required property var channels
    required property var meterModel
    property var dspView: null
    required property string faderName
    // Crête publiée en dBFS (undefined tant qu'aucune mesure n'est reçue).
    property var peakDb: undefined
    signal moved(real volume)
    spacing: Theme.space2

    RowLayout {
        Layout.fillWidth: true; Layout.fillHeight: true
        Layout.minimumHeight: Theme.controlHeight * 2
        spacing: 3
        Item {
            Layout.preferredWidth: 22; Layout.fillHeight: true
            Repeater {
                model: fader.levelAxis.ticks
                delegate: Text {
                    required property real modelData
                    anchors.right: parent.right
                    y: fader.trackTop + fader.levelAxis.coordinate(modelData,0,fader.trackHeight) - height/2
                    text: modelData === -60 ? "−∞" : String(modelData).replace("-","−")
                    color: modelData === 0 ? Theme.textPrimary : Theme.textMuted
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall; font.weight: modelData === 0 ? Font.Medium : Font.Normal
                }
            }
        }
        Fader {
            id: fader
            objectName: levels.faderName
            Layout.fillHeight: true
            display: levels.descriptor.display || null
            label: levels.descriptor.label || ""
            enabled: levels.descriptor.key === "volume"
            from: levels.descriptor.min ?? 0; to: levels.descriptor.max ?? 1
            defaultValue: levels.descriptor["default"] ?? 0; unit: levels.descriptor.unit || ""
            confirmedValue: levels.value?.volume ?? 0
            onMoved: v => levels.moved(v)
            HoverHandler { onHoveredChanged: levels.dspView?.highlightControl("volume",hovered) }
            Rectangle {
                anchors.fill: parent; radius: Theme.radiusSmall; color: "transparent"
                visible: !!levels.dspView?.highlightedKeys.includes("volume"); border.color: Theme.dspHighlight
            }
        }
        ListView {
            Layout.fillHeight: true; Layout.fillWidth: true
            Layout.minimumWidth: 8; Layout.preferredWidth: contentWidth
            clip: true; orientation: ListView.Horizontal
            model: levels.channels; spacing: 3
            delegate: Item {
                required property var modelData
                width: 8; height: ListView.view.height
                Meter {
                    objectName: "meter-" + modelData.id
                    width: parent.width; height: fader.trackHeight; y: fader.trackTop
                    channel: modelData.id
                    meterModel: levels.meterModel
                    HoverHandler { id: hover }
                    Styled.ToolTip.visible: hover.hovered
                    Styled.ToolTip.text: modelData.displayName || modelData.id
                }
            }
        }
    }
    GridLayout {
        // Côte à côte quand la tranche est assez large pour les deux valeurs, sinon l'un sous l'autre.
        // Colonnes de même largeur : la plus longue des deux valeurs décide.
        columns: levels.width >= 2 * Math.max(field.leftPadding + gainText.advanceWidth + field.rightPadding,
                                              peak.leftPadding + peakText.advanceWidth + peak.rightPadding) + columnSpacing + Theme.space1 ? 2 : 1
        TextMetrics { id: gainText; font: field.font; text: field.text }
        TextMetrics { id: peakText; font: peak.font; text: peak.text }
        Layout.fillWidth: true
        columnSpacing: Theme.space2
        rowSpacing: Theme.space1
        ValueField {
            id: field
            objectName: "fader-readout"
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
            leftPadding: Theme.space2 + gainCaption.implicitWidth + Theme.space1
            enabled: fader.enabled
            Accessible.name: fader.label ? qsTr("Gain · %1").arg(fader.label) : qsTr("Gain en dB")
            selectByMouse: true
            property bool invalid: false
            color: invalid ? Theme.stateDangerText : Theme.textStrong
            Caption { id: gainCaption; text: qsTr("gain") }
            Binding on text {
                when: !field.activeFocus
                value: fader.valueText
                restoreMode: Binding.RestoreNone
            }
            onActiveFocusChanged: if (activeFocus) {
                text = fader.display?.kind === "db" ? (fader.confirmedValue === 0 ? "−∞" : String(fader.convertedValue)) : String(fader.confirmedValue)
                selectAll()
                invalid = false
            }
            onAccepted: {
                const raw = text.trim().replace(",",".").replace("−","-").replace(/\s*dB$/i,"")
                const n = raw === "-∞" ? -Infinity : Number(raw)
                const v = fader.display?.kind === "db" ? Math.pow(10,n/20) : n
                invalid = !raw || !Number.isFinite(v) || v < fader.from || v > fader.to
                if (!invalid) { fader.moved(v); focus = false }
            }
            onTextEdited: invalid = false
            Keys.onEscapePressed: { invalid = false; focus = false }
        }
        ValueField {
            id: peak
            readonly property bool known: Number.isFinite(levels.peakDb) && levels.peakDb >= -60
            objectName: "strip-peak"
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
            leftPadding: Theme.space2 + peakCaption.implicitWidth + Theme.space1
            readOnly: true
            activeFocusOnTab: false
            Accessible.name: qsTr("Crête en dB")
            text: known ? levels.peakDb.toLocaleString(Qt.locale(),"f",1) : "—"
            color: known && levels.peakDb > -1 ? Theme.stateDangerText : Theme.textStrong
            Caption { id: peakCaption; text: qsTr("crête") }
        }
    }
    component Caption: Text {
        anchors.left: parent.left
        anchors.leftMargin: Theme.space2
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.textMuted
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontMonoTiny
        Accessible.ignored: true
    }
}
