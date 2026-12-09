import SCMixer.Style as Styled
import QtQuick
import QtQuick.Layouts
import SCMixer.Theme

// Ligne de réglage de la page d'étape (direction cible, lot 5) : libellé, champ de valeur mono, bouton
// rétablir, puis curseur avec ses bornes en mono. Même logique que le potentiomètre (RangeControl) :
// la valeur affichée est celle confirmée par l'API, sauf pendant le glissement du curseur.
// Un gain publié en dB (display.kind "db") suit l'échelle des faders de la console (LevelAxis).
RangeControl {
    id: row
    property string hint: ""
    property bool dspHighlighted: false
    readonly property bool hovered: hover.hovered
    readonly property bool db: descriptor.display?.kind === "db"
    readonly property real keyStep: 1 / 50
    dragArea: false
    dragging: slider.pressed
    customPosition: db ? (v => 1 - axis.position(v > 0 ? 20 * Math.log10(v) : -Infinity)) : null
    customValue: db ? (p => axis.amplitudeAt(1 - p)) : null

    implicitWidth: Theme.fieldWidth
    implicitHeight: column.implicitHeight + 2 * Theme.space2

    LevelAxis { id: axis }
    HoverHandler { id: hover }

    ColumnLayout {
        id: column
        x: 0
        y: Theme.space2
        width: row.width
        spacing: Theme.space1
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space2
            Text {
                Layout.fillWidth: true
                text: row.label
                elide: Text.ElideRight
                color: row.enabled ? Theme.textPrimary : Theme.textSecondary
                font.pixelSize: Theme.fontNormal
                font.weight: Font.Medium
            }
            ValueField {
                id: field
                objectName: "knob-value"
                Layout.preferredWidth: Theme.cellWidthDense
                enabled: row.enabled
                inputMethodHints: Qt.ImhFormattedNumbersOnly
                Accessible.name: row.editUnit ? qsTr("%1 (%2)").arg(row.label).arg(row.editUnit) : row.label
                property bool invalid: false
                color: invalid ? Theme.stateDangerText : (activeFocus || row.dragging ? Theme.accent : Theme.textPrimary)
                Binding on text {
                    when: !field.activeFocus
                    value: row.valueText
                    restoreMode: Binding.RestoreNone
                }
                onActiveFocusChanged: {
                    invalid = false;
                    if (activeFocus) {
                        text = row.exactText();
                        selectAll();
                    }
                }
                onTextEdited: invalid = false
                onAccepted: {
                    if (row.submit(text))
                        focus = false;
                    else
                        invalid = true;
                }
                Keys.onEscapePressed: focus = false
            }
            Styled.Button {
                objectName: "button-default"
                text: "↺"
                enabled: row.enabled && row.confirmedValue !== row.clampValue(row.defaultValue)
                Accessible.name: qsTr("Rétablir %1").arg(row.label)
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: qsTr("Rétablir la valeur par défaut (%1)").arg(row.formatter(row.clampValue(row.defaultValue)))
                onClicked: row.moved(row.clampValue(row.defaultValue))
            }
        }
        Styled.Slider {
            id: slider
            Layout.fillWidth: true
            enabled: row.enabled
            // Course 0..1 (bornes par défaut du curseur) ; flèches du clavier : 1/50, comme la molette du potentiomètre.
            stepSize: row.keyStep
            value: row.position
            Accessible.name: row.label
            onPressedChanged: if (pressed) row.dragValue = row.positionToValue(value)
            onMoved: {
                row.dragValue = row.positionToValue(value);
                row.moved(row.dragValue);
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                text: row.formatter(row.from)
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoTiny
            }
            Item { Layout.fillWidth: true }
            Text {
                text: row.formatter(row.to)
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoTiny
            }
        }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.borderHairline }
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        radius: Theme.radiusSmall
        border.color: Theme.dspHighlight
        border.width: Theme.focusRingWidth
        visible: row.dspHighlighted
    }
    Styled.ToolTip.visible: row.hint !== "" && hover.hovered && !row.dragging && !field.activeFocus
    Styled.ToolTip.text: row.hint
    Styled.ToolTip.delay: 600
}
