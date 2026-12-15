import QtQuick
import QtQuick.Layouts
import SCMixer.Theme
import "../graphs"
import "../graphs/ResponseScale.js" as ResponseScale
import "../controls"

Item {
    id: view
    property var target: null
    property bool running: false
    property string targetLabel: ""
    property bool trackContext: false
    property bool disclosure: true
    property bool expanded: true
    property bool isSource: true
    property var previewOverrides: ({})
    property var confirmed: ({})
    property var preview: ({})
    property string error: ""
    property string previewError: ""
    property int epoch: 0
    property int previewEpoch: 0
    property double revision: -1
    readonly property bool available: ((visible && expanded) || trackContext) && running && !!target?.connected
    readonly property var points: confirmed.points || []
    readonly property bool hasPreview: !!preview.points?.length
    readonly property bool neutral: confirmed.neutral === true && !hasPreview
    readonly property string scaleDescription: points.length ? qsTr("chaîne confirmée · échelle %1 / %2 dB%3")
        .arg(graph.topDb > 0 ? "+" + graph.topDb : graph.topDb).arg(graph.bottomDb)
        .arg(scale.index === 0 ? qsTr(", ajustée à la courbe") : "") : ""
    readonly property var excluded: confirmed.excluded || []
    readonly property var stageSummary: {
        const stages = confirmed.stages || []
        const active = stages.filter(s => !s.neutral).map(s => [s.label, s.summary].filter(Boolean).join(" "))
        const count = stages.length - active.length
        if (count) active.push(count === 1 ? qsTr("1 étage neutre") : qsTr("%1 étages neutres").arg(count))
        return active.join(" · ")
    }
    implicitHeight: expanded ? Theme.responseHeight : toolbar.implicitHeight
    function invalidate(clear) {
        ++epoch
        if (clear) { confirmed = ({}); revision = -1 }
        error = ""
        resetPreview()
        Qt.callLater(fetch)
    }
    function fetch() {
        if (!available) return
        const ticket = epoch
        target.readResponse(160, {}, view, function(result, message) {
            if (ticket !== epoch || !available) return
            if (message) { error = message; return }
            if (result.revision < revision) return
            confirmed = result
            revision = result.revision
        })
    }
    function resetPreview() {
        ++previewEpoch
        preview = ({})
        previewError = ""
        debounce.stop()
        if (available && Object.keys(previewOverrides || {}).length) debounce.restart()
    }
    Timer {
        id: debounce
        interval: 150
        onTriggered: {
            const ticket = view.previewEpoch
            view.target.readResponse(160, view.previewOverrides, view, function(result, message) {
                if (ticket !== view.previewEpoch || !view.available) return
                if (message) view.previewError = message
                else if (result.revision >= view.revision) view.preview = result
            })
        }
    }
    onTargetChanged: invalidate(true)
    onAvailableChanged: invalidate(true)
    onPreviewOverridesChanged: resetPreview()
    Connections {
        target: view.target || null
        ignoreUnknownSignals: true
        function onResponseChanged(next) {
            if (next > view.revision) {
                view.invalidate(false)
                view.revision = next
            }
        }
    }
    function db(value) { return Number.isFinite(value) ? (value > 0 ? "+" : "") + Theme.decimal(value, 1) + " dB" : "—" }
    function hz(value) { return value >= 1000 ? Theme.decimal(value / 1000, 2) + " kHz" : Math.round(value) + " Hz" }
    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.graphControlGap
        GridLayout {
            id: toolbar
            Layout.fillWidth: true
            columns: width < Theme.sidePanelWidth ? 1 : 2
            columnSpacing: Theme.graphControlGap
            SectionButton {
                objectName: "button-chain-response"
                visible: view.disclosure
                title: qsTr("Réponse en fréquence")
                expanded: view.expanded
                onClicked: view.expanded = !view.expanded
            }
            Flow {
                visible: view.expanded
                Layout.fillWidth: true
                spacing: Theme.graphControlGap
                Text { visible: view.points.length && !view.neutral; text: view.isSource ? qsTr("━ Chaîne") : qsTr("━ Centre (M)"); color: Theme.accent; font.pixelSize: Theme.fontSmall }
                Text { visible: view.points.length && !view.neutral && !view.isSource; text: qsTr("━ Côtés (S)"); color: Theme.bandHigh; font.pixelSize: Theme.fontSmall }
                Text { visible: view.points.length && !view.neutral; text: qsTr("─ 0 dB"); color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
                Text { visible: view.hasPreview; text: qsTr("┄ Aperçu pendant un réglage"); color: Theme.warn; font.pixelSize: Theme.fontSmall }
            }
            Row {
                id: scale
                objectName: "response-scale"
                property int index: 0
                Layout.alignment: Qt.AlignRight
                visible: view.expanded
                Repeater {
                    model: [qsTr("Ajustée"), "±12 dB", "±24 dB", "+6 / −60"]
                    ActionButton {
                        required property int index
                        required property string modelData
                        label: modelData
                        checked: scale.index === index
                        onClicked: scale.index = index
                    }
                }
            }
        }
        FrequencyGraph {
            id: graph
            objectName: "graph-chain-response"
            visible: view.expanded
            Layout.fillWidth: true
            Layout.fillHeight: !view.neutral
            Layout.preferredHeight: view.neutral ? Theme.measuresNeutralHeight : Theme.responseHeight
            readonly property var limits: ResponseScale.bounds(series.filter(line => !line.dashed), ["auto", "12", "24", "wide"][scale.index])
            topDb: limits.top
            bottomDb: limits.bottom
            gridDb: topDb - bottomDb <= 48 ? 6 : 12
            emptyText: !view.running ? qsTr("Disponible quand le moteur tourne") : view.error || (view.neutral
                       ? qsTr("Chaîne neutre : aucun étage ne modifie la réponse de %1").arg(view.targetLabel)
                       : view.points.length ? "" : qsTr("En attente de la mesure…"))
            markers: (view.confirmed.marks || []).map(m => ({hz: m.hz, db: m.db, label: view.db(m.db) + " · " + view.hz(m.hz) + (!view.isSource && m.channel ? (m.channel === "side" ? " · S" : " · M") : ""), color: m.channel === "side" ? Theme.bandHigh : Theme.accent}))
            series: {
                const lines = []
                for (const [data, draft] of [[view.confirmed, false], [view.preview, true]]) {
                    if (!data.points?.length) continue
                    for (const key of (view.isSource ? ["mid"] : ["mid", "side"])) {
                        lines.push({points: data.points, key, color: draft ? Theme.warn : key === "mid" ? Theme.accent : Theme.bandHigh, dashed: draft, width: Theme.responseChainStroke})
                    }
                }
                return lines
            }
            readonly property var clipped: {
                const flags = []
                for (const line of series) {
                    const measured = line.points.filter(p => Number.isFinite(p[line.key]))
                    const values = measured.map(p => p[line.key])
                    const high = Math.max(...values), low = Math.min(...values)
                    if (high > topDb) flags.push({hz: measured[values.indexOf(high)].hz, db: high, above: true})
                    if (low < bottomDb) flags.push({hz: measured[values.indexOf(low)].hz, db: low, above: false})
                }
                return flags
            }
            Repeater {
                model: graph.clipped
                Text {
                    required property var modelData
                    x: Math.max(graph.padLeft, Math.min(graph.width - width, graph.xOf(modelData.hz)))
                    y: modelData.above ? 8 : graph.height - graph.padBottom - height
                    text: (modelData.above ? "▲ " : "▼ ") + view.db(modelData.db)
                    color: Theme.warn
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                }
            }
            HoverHandler { id: pointer }
            readonly property var nearest: {
                if (!pointer.hovered || pointer.point.position.x < padLeft || pointer.point.position.x > padLeft + plotW) return null
                let best = null, distance = Infinity
                for (const p of view.points) {
                    const d = Math.abs(xOf(p.hz) - pointer.point.position.x)
                    if (d < distance) { distance = d; best = p }
                }
                return best
            }
            Rectangle {
                visible: !!graph.nearest
                x: graph.nearest ? graph.xOf(graph.nearest.hz) : 0
                y: 8; width: 1; height: graph.plotH; color: Theme.borderStrong
            }
            Text {
                visible: !!graph.nearest
                anchors.right: parent.right
                color: Theme.textPrimary
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                text: graph.nearest ? view.hz(graph.nearest.hz) + " · " + view.db(graph.nearest.mid)
                      + (view.isSource ? "" : " / " + view.db(graph.nearest.side)) : ""
            }
        }
        Item { Layout.fillHeight: true; visible: view.neutral }
        Text {
            Layout.fillWidth: true
            visible: view.expanded && !!text
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            text: view.previewError || view.excluded.map(s => {
                const stage = view.confirmed.stages?.find(item => item.stage === s.stage)
                const reason = ({testSignal: qsTr("la courbe utilise une impulsion, le signal de test reste audible"), filePlayer: qsTr("la courbe utilise une impulsion, le fichier en lecture reste audible"), nonLinear: qsTr("traitement non linéaire"), timeVarying: qsTr("traitement variable dans le temps")})[s.reason] || s.reason
                return qsTr("%1 hors mesure (%2)").arg(stage?.label || s.stage).arg(reason)
            }).join("   ")
        }
    }
}
