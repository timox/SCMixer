import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import SCMixer.Theme

// Potentiomètre : glissement vertical, molette, double-clic pour la valeur par défaut.
// La cellule réserve deux lignes de légende et s'allonge pour les libellés du catalogue.
RangeControl {
    id: knob
    property color arcColor: Theme.accent
    property string hint: ""
    property bool dspHighlighted: false
    readonly property bool hovered: hover.hovered
    readonly property real dial: Theme.density === "compact" ? Theme.dialSizeDense : Theme.dialSize

    implicitWidth: Theme.density === "compact" ? Theme.cellWidthDense : Theme.cellWidth
    implicitHeight: dial + 8 + valueLabel.implicitHeight + caption.height

    ThemeCanvas {
        id: canvas
        width: knob.dial
        height: knob.dial
        anchors.horizontalCenter: parent.horizontalCenter
        property real position: knob.position
        property bool active: knob.enabled
        onPositionChanged: requestPaint()
        property color tint: knob.arcColor
        onTintChanged: requestPaint()
        onActiveChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var c = width / 2, r = width / 2 - 5;
            var a0 = Math.PI * 0.75, a1 = Math.PI * 2.25, a = a0 + (a1 - a0) * Math.max(0, Math.min(1, position));
            ctx.lineWidth = 4;
            ctx.lineCap = "round";
            ctx.strokeStyle = Theme.borderStrong;
            ctx.beginPath(); ctx.arc(c, c, r, a0, a1); ctx.stroke();
            ctx.strokeStyle = active ? knob.arcColor : Theme.textSecondary;
            ctx.beginPath(); ctx.arc(c, c, r, a0, a); ctx.stroke();
            ctx.strokeStyle = Theme.textPrimary;
            ctx.lineWidth = 2;
            ctx.beginPath();
            ctx.moveTo(c + Math.cos(a) * r * 0.4, c + Math.sin(a) * r * 0.4);
            ctx.lineTo(c + Math.cos(a) * r * 0.85, c + Math.sin(a) * r * 0.85);
            ctx.stroke();
        }
    }
    TextInput {
        id: valueLabel
        objectName: "knob-value"
        anchors.top: canvas.bottom
        anchors.topMargin: 2
        anchors.horizontalCenter: parent.horizontalCenter
        width: knob.width
        height: implicitHeight
        z: 1
        horizontalAlignment: TextInput.AlignHCenter
        selectByMouse: true
        activeFocusOnTab: true
        inputMethodHints: Qt.ImhFormattedNumbersOnly
        Accessible.name: knob.editUnit ? qsTr("%1 (%2)").arg(knob.label).arg(knob.editUnit) : knob.label
        property bool invalid: false
        color: invalid ? Theme.stateDangerText : (activeFocus || knob.dragging ? Theme.accent : Theme.textPrimary)
        selectionColor: Theme.accent
        selectedTextColor: Theme.bgPanel
        font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        Binding on text {
            when: !valueLabel.activeFocus
            value: knob.valueText
            restoreMode: Binding.RestoreNone
        }
        onActiveFocusChanged: {
            invalid = false;
            if (activeFocus) {
                text = knob.exactText();
                selectAll();
            }
        }
        onTextEdited: invalid = false
        onAccepted: {
            if (knob.submit(text))
                focus = false;
            else
                invalid = true;
        }
        Keys.onEscapePressed: focus = false
    }
    Text {
        id: caption
        objectName: "knob-caption"
        anchors.top: valueLabel.bottom
        anchors.topMargin: 2
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        height: Math.max(Theme.fontSmall * 2.8, implicitHeight)
        wrapMode: Text.Wrap
        verticalAlignment: Text.AlignTop
        text: knob.label
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
    }
    Rectangle {
        anchors.fill: canvas
        radius: width / 2
        color: "transparent"
        border.color: Theme.dspHighlight
        border.width: 2
        visible: knob.dspHighlighted
    }
    HoverHandler { id: hover }
    Styled.ToolTip.visible: knob.hint !== "" && hover.hovered && !knob.dragging && !valueLabel.activeFocus
    Styled.ToolTip.text: knob.hint
    Styled.ToolTip.delay: 600
}
