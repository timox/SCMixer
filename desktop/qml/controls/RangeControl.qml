import QtQuick
import SCMixer.Theme
import "Contract.js" as Contract

// Logique commune des contrôles continus (potentiomètre, fader).
// - La valeur affichée est `confirmedValue` (publiée par l'API), sauf pendant un glissement où elle suit
//   la souris ; au relâchement, l'affichage reprend `confirmedValue`.
// - `moved(value)` est émis pendant le glissement, à la molette et au double-clic (valeur par défaut).
// - Bornes, pas, unité, échelle et défaut viennent du descripteur du paramètre (GET /api/parameters).
// - Aperçu : `dragging` et `dragValue` exposent la position en cours de glissement, pour qu'un graphe
//   trace une courbe de prévisualisation sans modifier l'état confirmé.
// - `formatter(v)` donne le texte de la valeur : par défaut, la grandeur jouée publiée par le descripteur
//   (display), « −∞ dB » pour un gain nul ; `submit(texte)` lit une saisie dans la même grandeur.
// - `dragArea: false` laisse le glissement à un contrôle enfant (curseur d'une ligne de réglage).
Item {
    id: root

    property real confirmedValue: 0
    property real from: 0
    property real to: 1
    property real stepSize: 0
    property real defaultValue: from
    property string unit: ""
    property string label: ""
    property string scale: "linear"
    // Course de la souris (pixels) pour parcourir toute la plage.
    property real dragRange: 160
    property var descriptor: ({})
    property var stageValue: ({})
    property bool dragArea: true
    readonly property string editUnit: Contract.played(descriptor, stageValue, confirmedValue)?.unit ?? unit
    property var formatter: function (v) {
        if (descriptor.display && descriptor.display.format === "balance")
            return Theme.formatBalance(v);
        var played = Contract.played(descriptor, stageValue, v);
        if (played && played.value === -Infinity)
            return "−∞ " + played.unit;
        return played ? Theme.formatValue(played.value, played.unit, 0)
                      : Theme.formatValue(v, unit, stepSize);
    }
    // Saisie exacte : nombre (virgule ou point), unité facultative, kHz accepté pour les Hz, « −∞ » pour un gain en dB.
    function submit(text) {
        var match = text.trim().replace("−", "-").match(/^([+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+|∞))\s*(.*)$/);
        if (!match)
            return false;
        var suffix = match[2].toLowerCase();
        var khz = editUnit === "Hz" && suffix === "khz";
        if (suffix && suffix !== editUnit.toLowerCase() && !khz)
            return false;
        var number = match[1].replace("∞", "Infinity").replace(",", ".");
        var value = Contract.stored(descriptor, stageValue, Number(number) * (khz ? 1000 : 1));
        if (!isFinite(value) || value < Math.min(from, to) || value > Math.max(from, to))
            return false;
        moved(clampValue(value));
        return true;
    }
    // Texte de saisie : valeur exacte dans la grandeur jouée, sans unité.
    function exactText() {
        var played = Contract.played(descriptor, stageValue, confirmedValue);
        if (played && played.value === -Infinity)
            return "−∞";
        return String(played ? Number(played.value.toPrecision(14)) : confirmedValue);
    }

    property bool dragging: mouse.pressed && mouse.moved
    property real dragValue: confirmedValue
    readonly property real displayedValue: dragging ? dragValue : confirmedValue
    readonly property real position: valueToPosition(displayedValue)
    readonly property string valueText: formatter ? formatter(displayedValue) : Theme.formatValue(displayedValue, unit, stepSize)

    signal moved(real value)

    function clampValue(v) {
        var lo = Math.min(from, to), hi = Math.max(from, to);
        v = Math.max(lo, Math.min(hi, v));
        if (stepSize > 0)
            v = from + Math.round((v - from) / stepSize) * stepSize;
        return v;
    }
    function logScale() { return scale === "log" && from > 0 && to > 0; }
    property var customPosition: null
    property var customValue: null
    function valueToPosition(v) {
        if (customPosition) return customPosition(v);
        if (to === from)
            return 0;
        if (logScale())
            return Math.log(v / from) / Math.log(to / from);
        return (v - from) / (to - from);
    }
    function positionToValue(p) {
        p = Math.max(0, Math.min(1, p));
        if (customValue) return clampValue(customValue(p));
        return clampValue(logScale() ? from * Math.pow(to / from, p) : from + (to - from) * p);
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled && root.dragArea
        hoverEnabled: true
        preventStealing: true
        property real startY: 0
        property real startPosition: 0
        property bool moved: false
        onPressed: function (event) {
            startY = event.y;
            startPosition = root.valueToPosition(root.confirmedValue);
            root.dragValue = root.confirmedValue;
            moved = false;
        }
        onPositionChanged: function (event) {
            if (!pressed)
                return;
            const delta = (startY - event.y) / root.dragRange / (event.modifiers & Qt.ShiftModifier ? 10 : 1);
            startPosition = Math.max(0, Math.min(1, startPosition + delta));
            startY = event.y;
            var next = root.positionToValue(startPosition);
            moved = true;
            if (next !== root.dragValue) {
                root.dragValue = next;
                root.moved(next);
            }
        }
        onReleased: moved = false
        onDoubleClicked: root.moved(root.clampValue(root.defaultValue))
        onWheel: function (event) {
            if (!event.angleDelta.y || !(event.modifiers & Qt.ControlModifier)) {
                event.accepted = false;
                return;
            }
            var step = Math.sign(event.angleDelta.y) / (event.modifiers & Qt.ShiftModifier ? 10 : 1);
            root.moved(root.positionToValue(root.valueToPosition(root.confirmedValue) + step / 50));
        }
    }
}
