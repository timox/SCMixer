import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme
import "Contract.js" as Contract

// Potentiomètre : glissement vertical, molette, double-clic pour la valeur par défaut.
// Disque, valeur dessous, puis libellé dans une hauteur de deux lignes, jamais tronqué : si la police ne
// le permet pas, la taille des caractères est réduite (jusqu'à 8 px). L'info-bulle donne
// la description du catalogue.
RangeControl {
    id: knob
    property bool dense: false
    property string hint: ""
    property var descriptor: ({})
    property var stageValue: ({})
    property bool dspHighlighted: false
    readonly property bool hovered: hover.hovered
    readonly property string editUnit: descriptor.display ? descriptor.display.unit : unit
    readonly property real dial: dense ? Theme.dialSizeDense : Theme.dialSize
    formatter: function (v) {
        if (descriptor.display && descriptor.display.format === "balance")
            return Theme.formatBalance(v);
        var played = Contract.played(descriptor, stageValue, v);
        return played ? Theme.formatValue(played.value, played.unit, 0)
                      : Theme.formatValue(v, unit, stepSize);
    }

    function submit(text) {
        var match = text.trim().match(/^([+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+))\s*(.*)$/);
        if (!match)
            return false;
        var suffix = match[2].toLowerCase();
        var khz = editUnit === "Hz" && suffix === "khz";
        if (suffix && suffix !== editUnit.toLowerCase() && !khz)
            return false;
        var value = Contract.stored(descriptor, stageValue, Number(match[1].replace(",", ".")) * (khz ? 1000 : 1));
        if (!isFinite(value) || value < Math.min(from, to) || value > Math.max(from, to))
            return false;
        moved(clampValue(value));
        return true;
    }

    implicitWidth: dense ? Theme.cellWidthDense : Theme.cellWidth
    implicitHeight: dial + 8 + valueLabel.implicitHeight + caption.height

    Canvas {
        id: canvas
        width: knob.dial
        height: knob.dial
        anchors.horizontalCenter: parent.horizontalCenter
        property real position: knob.position
        property bool active: knob.enabled
        onPositionChanged: requestPaint()
        onActiveChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var c = width / 2, r = width / 2 - 5;
            var a0 = Math.PI * 0.75, a1 = Math.PI * 2.25, a = a0 + (a1 - a0) * Math.max(0, Math.min(1, position));
            ctx.lineWidth = 4;
            ctx.lineCap = "round";
            ctx.strokeStyle = Theme.line;
            ctx.beginPath(); ctx.arc(c, c, r, a0, a1); ctx.stroke();
            ctx.strokeStyle = active ? Theme.accent : Theme.dim;
            ctx.beginPath(); ctx.arc(c, c, r, a0, a); ctx.stroke();
            ctx.strokeStyle = Theme.text;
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
        color: invalid ? Theme.mute : (activeFocus || knob.dragging ? Theme.accent : Theme.text)
        selectionColor: Theme.accent
        selectedTextColor: Theme.bg
        font.pixelSize: Theme.fontNormal
        Binding on text {
            when: !valueLabel.activeFocus
            value: knob.valueText
            restoreMode: Binding.RestoreNone
        }
        onActiveFocusChanged: {
            invalid = false;
            if (activeFocus) {
                var played = Contract.played(knob.descriptor, knob.stageValue, knob.confirmedValue);
                text = String(played ? Number(played.value.toPrecision(14)) : knob.confirmedValue);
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
        height: Theme.fontSmall * 2.8
        wrapMode: Text.WordWrap
        fontSizeMode: Text.Fit
        minimumPixelSize: 8
        verticalAlignment: Text.AlignTop
        text: knob.label
        color: Theme.dim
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
    ToolTip.visible: knob.hint !== "" && hover.hovered && !knob.dragging && !valueLabel.activeFocus
    ToolTip.text: knob.hint
    ToolTip.delay: 600
}
