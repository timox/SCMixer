import QtQuick
import "ResponseScale.js" as ResponseScale
import SCMixer.Theme

// Réponse en fréquence : abscisse logarithmique 20 Hz – 20 kHz, ordonnée en dB de topDb à bottomDb.
// series : [{ points: [{hz, …}], key: "db", color, width, dashed }] tracées dans l'ordre ;
// markers : [{ hz, label, color }] (fréquences de coupure, de bande). active = false : tracé grisé.
ThemeCanvas {
    id: graph
    property var series: []
    property var markers: []
    property real topDb: 12
    property real bottomDb: -48
    property real gridDb: 12
    property bool active: true
    property string emptyText: ""

    readonly property real padLeft: 40
    readonly property real padBottom: 20
    readonly property real plotW: width - padLeft - 8
    readonly property real plotH: height - padBottom - 8

    implicitWidth: 600
    implicitHeight: 300
    onSeriesChanged: requestPaint()
    onMarkersChanged: requestPaint()
    onActiveChanged: requestPaint()
    onTopDbChanged: requestPaint()
    onBottomDbChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    FrequencyAxis { id: axis; onCanvasFontChanged: graph.requestPaint(); left: graph.padLeft; right: graph.padLeft + graph.plotW }
    function frequencyAt(x) { return axis.frequencyAt(x) }
    function dbAt(y) { return topDb - (topDb-bottomDb)*Math.max(0,Math.min(1,(y-8)/plotH)) }
    function xOf(hz) { return axis.position(hz); }
    function yOf(db) { return 8 + plotH * (topDb - Math.max(bottomDb, Math.min(topDb, db))) / (topDb - bottomDb); }

    onPaint: {
        var ctx = getContext("2d");
        ctx.reset();
        ctx.fillStyle = Theme.bgInset;
        ctx.fillRect(padLeft, 8, plotW, plotH);
        ctx.font = axis.canvasFont;
        ctx.lineWidth = 1;
        axis.ticks.forEach(function (hz) {
            var x = xOf(hz);
            ctx.strokeStyle = Theme.borderStrong;
            ctx.beginPath(); ctx.moveTo(x, 8); ctx.lineTo(x, 8 + plotH); ctx.stroke();
        });
        ctx.fillStyle = Theme.textSecondary;
        ctx.textAlign = "left";
        axis.labels.forEach(label => ctx.fillText(label.text, label.start, height - 5));
        for (const db of ResponseScale.ticks(topDb, bottomDb, gridDb)) {
            var y = yOf(db);
            ctx.strokeStyle = db === 0 ? Theme.controlBorder : Theme.borderStrong;
            ctx.lineWidth = db === 0 ? 1.5 : 1;
            ctx.beginPath(); ctx.moveTo(padLeft, y); ctx.lineTo(padLeft + plotW, y); ctx.stroke();
            ctx.fillStyle = Theme.textSecondary;
            ctx.textAlign = "right";
            ctx.fillText((db > 0 ? "+" : "") + db, padLeft - 4, y + 3);
        }
        ctx.globalAlpha = active ? 1 : 0.4;
        for (var s = 0; s < series.length; ++s) {
            var serie = series[s];
            var pts = serie.points || [];
            if (pts.length < 2)
                continue;
            ctx.strokeStyle = serie.color || Theme.accent;
            ctx.lineWidth = serie.width || 2;
            ctx.setLineDash(serie.dashed ? [6, 4] : []);
            ctx.beginPath();
            let connected = false;
            for (var i = 0; i < pts.length; ++i) {
                const db = pts[i][serie.key || "db"];
                if (!Number.isFinite(db)) { connected = false; continue; }
                var px = xOf(pts[i].hz), py = yOf(db);
                if (connected) ctx.lineTo(px, py); else ctx.moveTo(px, py);
                connected = true;
            }
            ctx.stroke();
        }
        ctx.setLineDash([]);
        const labelRows = [];
        for (var m = 0; m < markers.length; ++m) {
            var mk = markers[m];
            if (!(mk.hz >= 20 && mk.hz <= 20000))
                continue;
            var mx = xOf(mk.hz);
            if (Number.isFinite(mk.db)) {
                ctx.fillStyle = mk.color || Theme.textPrimary;
                ctx.beginPath(); ctx.arc(mx, yOf(mk.db), 4, 0, 2 * Math.PI); ctx.fill();
            } else {
                ctx.strokeStyle = mk.color || Theme.textPrimary;
                ctx.lineWidth = 1;
                ctx.setLineDash([2, 3]);
                ctx.beginPath(); ctx.moveTo(mx, 8); ctx.lineTo(mx, 8 + plotH); ctx.stroke();
                ctx.setLineDash([]);
            }
            ctx.fillStyle = mk.color || Theme.textPrimary;
            if (Number.isFinite(mk.db)) ctx.font = Theme.fontMonoNormal + "px '" + Theme.fontMono + "'";
            const label = axis.elidedText(mk.label || "", Qt.ElideRight, Math.max(0, plotW));
            const width = Number.isFinite(mk.db) ? ctx.measureText(label).width : axis.advanceWidth(label);
            const left = Math.max(padLeft, Math.min(mx + 4, padLeft + plotW - width));
            let lane = labelRows.findIndex(row => row.every(r => r.end + 4 <= left || left + width + 4 <= r.left));
            if (lane < 0) { lane = labelRows.length; labelRows.push([]); }
            labelRows[lane].push({left, end: left + width});
            ctx.textAlign = "left";
            const baseline = Number.isFinite(mk.db) ? Math.min(8 + plotH - 2, Math.max(19, yOf(mk.db) - 6 - lane * (axis.height + 2)))
                                                     : 20 + (axis.height + 2) * lane;
            ctx.fillText(label, left, baseline);
            ctx.font = axis.canvasFont;
        }
        ctx.globalAlpha = 1;
    }

    Text {
        anchors.centerIn: parent
        visible: graph.emptyText !== ""
        text: graph.emptyText
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
    }
}
