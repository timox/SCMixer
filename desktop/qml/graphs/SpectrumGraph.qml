import QtQuick
import SCMixer.Theme

ThemeCanvas {
    id: graph
    property var ticksHz: [20, 100, 1000, 10000, 20000]
    property var bandsHz: []
    property var series: []
    property real markerHz: 0
    property string markerLabel: ""
    property real bottomDb: -96
    property real topDb: 0
    property var ticksDb: [0, -24, -48, -72, -96]
    property string emptyText: ""
    onSeriesChanged: requestPaint()
    onBandsHzChanged: requestPaint()
    onTicksDbChanged: requestPaint()
    onBottomDbChanged: requestPaint()
    onTopDbChanged: requestPaint()
    onEmptyTextChanged: requestPaint()
    onMarkerHzChanged: requestPaint()
    onMarkerLabelChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    FrequencyAxis { id: axis; onCanvasFontChanged: graph.requestPaint(); left: 42; right: graph.width - 12; ticks: graph.ticksHz }
    function xOf(hz) { return axis.position(hz); }
    function yOf(db) { return 8 + (height - 34) * (topDb - Math.max(bottomDb, Math.min(topDb, db))) / (topDb - bottomDb); }
    onPaint: {
        var ctx = getContext("2d"); ctx.reset();
        var right = width - 12, bottom = height - 26;
        ctx.fillStyle = Theme.bgSurface; ctx.fillRect(0, 0, width, height);
        ctx.fillStyle = Theme.bgCanvas; ctx.fillRect(42, 8, Math.max(0, right - 42), Math.max(0, bottom - 8));
        ctx.font = axis.canvasFont; ctx.textBaseline = "middle";
        ctx.strokeStyle = Theme.borderStrong; ctx.fillStyle = Theme.textSecondary; ctx.lineWidth = 1;
        axis.ticks.forEach(function (hz) {
            var x = graph.xOf(hz); ctx.beginPath(); ctx.moveTo(x, 8); ctx.lineTo(x, bottom); ctx.stroke();
        });
        ctx.textAlign = "left";
        axis.labels.forEach(label => ctx.fillText(label.text, label.start, height - 12));
        ticksDb.forEach(function (db) {
            var y = graph.yOf(db); ctx.beginPath(); ctx.moveTo(42, y); ctx.lineTo(right, y); ctx.stroke();
            ctx.textAlign = "right"; ctx.fillText(db, 36, y);
        });
        ctx.fillStyle = Theme.textSecondary; ctx.textAlign = "right"; ctx.fillText("dBFS", right, 8);
        if (graph.markerHz >= 20 && graph.markerHz <= 20000) {
            var markerX = graph.xOf(graph.markerHz);
            ctx.globalAlpha = 0.8; ctx.strokeStyle = Theme.bandLow; ctx.lineWidth = 1.5;
            ctx.beginPath(); ctx.moveTo(markerX, 8); ctx.lineTo(markerX, bottom); ctx.stroke();
            ctx.globalAlpha = 1; ctx.fillStyle = Theme.bandLow;
            ctx.textAlign = markerX > right - 92 ? "right" : "left";
            ctx.fillText(graph.markerLabel, markerX + (ctx.textAlign === "left" ? 4 : -4), 16);
        }
        graph.series.forEach(function (line) {
            if (!line.values || line.values.length !== graph.bandsHz.length) return;
            if (line.bars) {
                const spacing = graph.bandsHz.length > 1 ? graph.xOf(graph.bandsHz[1]) - graph.xOf(graph.bandsHz[0]) : 6
                const w = Math.max(1, spacing * 0.79)
                line.values.forEach(function (db, i) {
                    const x = graph.xOf(graph.bandsHz[i]) - w / 2
                    const y = graph.yOf(db)
                    ctx.fillStyle = line.color; ctx.globalAlpha = 0.5
                    ctx.fillRect(x, y, w, bottom - y)
                    ctx.globalAlpha = 1
                    if (Number.isFinite(line.peaks?.[i])) {
                        ctx.fillStyle = Theme.textPrimary
                        ctx.fillRect(x, graph.yOf(line.peaks[i]), w, 1.5)
                    }
                })
                return
            }
            ctx.setLineDash(line.dashed ? [4, 3] : []);
            ctx.beginPath(); ctx.strokeStyle = line.color; ctx.lineWidth = line.width ?? 2;
            line.values.forEach(function (db, i) {
                var x = graph.xOf(graph.bandsHz[i]), y = graph.yOf(db);
                if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
            });
            ctx.stroke();
        });
        if (graph.emptyText) {
            ctx.fillStyle = Theme.textSecondary; ctx.textAlign = "center"; ctx.fillText(graph.emptyText, width / 2, height / 2);
        }
    }
}
