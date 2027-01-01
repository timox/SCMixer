import QtQuick
import QtCore
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import "../panels"
import SCMixer.Theme

// La carte reste active pendant le réglage de l’étape dans son inspecteur.
Item {
    id: tab

    // La carte est déchargée quand on ouvre Session. Les préférences doivent lui survivre.
    Settings {
        id: probes
        category: "LaneMap"
        property string spectrumPoints: "{}"
        property string spectrumChannels: "{}"
        property string spectrumFields: "{}"
    }
    function modelProbes() {
        const points = JSON.parse(probes.spectrumPoints)
        const channels = JSON.parse(probes.spectrumChannels)
        const fields = JSON.parse(probes.spectrumFields)
        return Object.keys(points).filter(p => points[p]).map(p => {
            const row = {point:p, mode:["history", "meter"].includes(points[p]) ? points[p] : "spectrum"}
            if (channels[p]) row.channels = channels[p]
            if (Array.isArray(fields[p])) row.fields = fields[p]
            return row
        })
    }
    function restoreProbes(rows) {
        const points = {}, channels = {}, fields = {}
        for (const row of rows) {
            points[row.point] = ["history", "meter"].includes(row.mode) ? row.mode : true
            if (row.channels) channels[row.point] = row.channels
            if (row.fields) fields[row.point] = row.fields
        }
        probes.spectrumChannels = JSON.stringify(channels)
        probes.spectrumFields = JSON.stringify(fields)
        probes.spectrumPoints = JSON.stringify(points)
        if (laneLoader.item && !tab.circuitId) laneLoader.item.resetModelProbes()
    }
    property var vstCatalog: null
    property var vstInserts: null
    property var dspLibrary: null
    property var sourceCommands: null
    property var processingResources: null
    property var presetsResource: null
    property var client: null
    // Each LaneView instance owns exactly one context, including its in-flight API requests.
    property bool objectEditor: true
    property string circuitId: ""
    property string circuitTarget: ""
    property string circuitName: ""
    property bool mapClosed: false
    property var circuitSession: null
    readonly property bool editing: !!objectLoader.item?.pending || !!laneLoader.item?.pending || Object.keys(laneLoader.item?.editQueue ?? {}).length > 0
    signal circuitHomeRequested()
    // Les identifiants de travail sont temporaires. Ne publier la disposition
    // locale (notamment les axes X/Y) qu'après confirmation de la sauvegarde.
    Settings { id: layoutSource }
    Settings { id: layoutTarget }
    function copyLayout(from, to, current) {
        layoutSource.category = from ? "LaneMap/" + from : "LaneMap"
        layoutTarget.category = "LaneMap/" + to
        const defaults = {compactCards:false, hideBypassed:true, hidden:"{}", shown:"{}",
            placements:"{}", currentLane:"", sessionFrames:"{}", circuitNotes:"{}", padPoints:"{}"}
        for (const key of Object.keys(defaults)) {
            const value = current ? current.mapPreference(key)
                : from ? layoutSource.value(key, defaults[key]) : defaults[key]
            layoutTarget.setValue(key, value)
        }
        layoutTarget.sync()
    }
    function saveLayout(id) {
        if (id && circuitId) copyLayout(circuitId, id, laneLoader.item)
    }
    function openCircuit(id, target, name) {
        if (!id || !["vst3", "standalone"].includes(target)) return
        if (circuitId) return
        closeMap()
        copyLayout(circuitSession?.savedId, id, null)
        objectEditor = true
        circuitId = id
        circuitTarget = target
        circuitName = name
        mapClosed = false
    }
    function closeMap() {
        closeInspector()
        mapClosed = true
        mapRequest = null
        pendingFocus = false
        pendingStage = ""
        circuitId = ""
        circuitTarget = ""
        circuitName = ""
    }
    function showSession() {
        if (circuitId) {
            circuitSession?.ask("mixer")
            return false
        }
        mapClosed = false
        return true
    }
    property var store: null
    property var curves: null
    property var waveformStream: null
    property alias inlineMeasures: workspace.inlineMeasures
    property string scope: "source"
    property string sourceId: ""
    property string output: "master"
    property string notice: ""
    readonly property bool settingsVisible: workspace.visible
    property string pendingStage: ""
    property bool pendingFocus: false
    property var source: null
    property alias workspace: workspace

    readonly property var sources: store ? store.sources : null

    function settings(s) { return JSON.stringify([s.id, s.name, s.displayName, s.inputs, s.width, s.processing, s.variants, s.vizEnabled, s.vizIndex]); }
    function show(id) { notice = ""; scope = "source"; sourceId = id; refresh() }
    function showOutput(name) { notice = ""; scope = "output"; output = name }
    function followLane(lane) {
        if (circuitId) return
        pendingFocus = false
        if (lane.kind === "source" && lane.sourceId) show(lane.sourceId)
        else if (lane.kind === "output" && lane.outputId) showOutput(lane.outputId)
    }
    function focusTarget(id, isOutput, stage) {
        if (!showSession()) return
        if (isOutput) showOutput(id)
        else show(id)
        pendingStage = stage || ""
        if (pendingStage) workspace.pick(pendingStage)
        pendingFocus = true
        applyFocus()
    }
    property var mapRequest: null
    function requestMap(action, lane) {
        if (!showSession()) return
        pendingFocus = false
        mapRequest = {action, lane}
        Qt.callLater(applyFocus)
    }
    function applyFocus() {
        const request = mapRequest
        if (request && laneLoader.item) {
            const map = laneLoader.item
            if (request.action === "lane" && !map.loaded && !map.readError) return
            mapRequest = null
            if (request.action === "render") map.openRender()
            else if (map.lanes.some(l => l.id === request.lane)) {
                closeInspector()
                map.openLane(request.lane)
            } else map.message = qsTr("Couloir introuvable · %1").arg(request.lane)
            return
        }
        if (!pendingFocus || !laneLoader.item) return
        const lane = laneLoader.item.lanes.find(l => scope === "source" ? l.sourceId === sourceId : l.outputId === output)
        if (!lane) return
        pendingFocus = false
        const view = laneLoader.item
        view.openLane(lane.id)
        const row = view.rowOf(lane.id)
        const step = pendingStage && row?.steps.find(s => !s.custom && s.stage === pendingStage)
        if (step) view.openSheet(row, step)
        else closeInspector()
    }
    function closeInspector() {
        workspace.closeSheet()
        if (laneLoader.item) laneLoader.item.inspectorOpen = false
        laneLoader.item?.forceActiveFocus()
    }
    function refresh() {
        if (!sources || sources.count === 0) {
            if (sourceId !== "")
                notice = "La source " + sourceId + " a été supprimée.";
            sourceId = "";
            source = null;
            return;
        }
        if (sourceId !== "" && sources.indexOf(sourceId) < 0)
            notice = "La source " + sourceId + " a été supprimée.";
        if (sourceId === "" || sources.indexOf(sourceId) < 0)
            sourceId = sources.get(0).id;
        // Les vumètres modifient le modèle en continu : la source n'est réaffectée que si ses réglages
        // changent ; les mesures sont lues à part.
        var next = sources.get(sources.indexOf(sourceId));
        if (!source || settings(next) !== settings(source))
            source = next;
    }

    onSourcesChanged: refresh()
    Component.onCompleted: refresh()
    Connections {
        target: tab.sources
        // Configuration seulement : les mesures (peakDb, rmsDb) ne relancent pas la vue (V10).
        function onConfigurationChanged() { tab.refresh() }
        function onModelReset() { tab.refresh() }
    }

    Rectangle {
        anchors.fill: circuitHeader
        visible: circuitHeader.visible && !!tab.circuitId
        color: Theme.bgRaised
        border.color: Theme.accent
        radius: Theme.radiusSmall
    }
    ColumnLayout {
        id: circuitHeader
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: !!tab.presetsResource
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "circuit-home"
                text: tab.circuitId ? qsTr("Fermer le circuit…") : qsTr("Circuits…")
                enabled: !tab.editing
                onClicked: tab.circuitId ? tab.circuitSession.ask("home") : tab.circuitHomeRequested()
            }
            ActionButton {
                objectName: "save-circuit-session"
                visible: !!tab.circuitId
                variant: "primary"
                text: qsTr("Enregistrer la session")
                enabled: !!tab.circuitSession && !tab.circuitSession.busy
                onClicked: tab.circuitSession.decide("save")
            }
            ActionButton {
                visible: !!tab.circuitId
                text: qsTr("Studio graphique…")
                enabled: !!tab.circuitSession?.savedId && !tab.circuitSession.dirty && !tab.circuitSession.busy
                    && (tab.presetsResource?.list || []).some(row => row.id === tab.circuitSession.savedId)
                onClicked: tab.presetsResource.preparePortable(tab.circuitSession.savedId)
            }
            ActionButton {
                objectName: "circuit-view-toggle"
                visible: !!tab.circuitId
                text: tab.objectEditor ? qsTr("Carte des couloirs") : qsTr("Modèle objet")
                enabled: !tab.editing
                onClicked: tab.objectEditor = !tab.objectEditor
            }
            Label {
                Layout.fillWidth: true
                color: Theme.textStrong
                elide: Text.ElideRight
                font.weight: Font.DemiBold
                text: tab.mapClosed ? qsTr("Aucune carte ouverte") : !tab.circuitId ? qsTr("Couloirs du mixeur")
                    : (tab.circuitTarget === "vst3" ? "VST3" : "Standalone") + " · " + tab.circuitName + (tab.circuitSession?.status ? " · " + tab.circuitSession.status : "")
            }
        }
    }

    VstAudition {
        id: audition
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: tab.circuitTarget === "vst3" && !!tab.presetsResource
        modelId: tab.circuitId
        resource: tab.presetsResource
        ready: tab.objectEditor ? !!objectLoader.item?.ready : !!laneLoader.item?.loaded && !tab.editing && !laneLoader.item?.readError
    }

    Loader {
        id: objectLoader
        anchors.fill: laneLoader
        active: tab.visible && !tab.mapClosed && !!tab.circuitId && tab.objectEditor
        sourceComponent: CircuitObjectEditor {
            modelId: tab.circuitId
            resources: tab.processingResources
            client: tab.client
            parameters: tab.store?.parameters || ({})
            dspLibrary: tab.dspLibrary
        }
    }

    Loader {
        id: laneLoader
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: audition.visible ? audition.top : parent.bottom
        anchors.top: circuitHeader.visible ? circuitHeader.bottom : parent.top
        active: tab.visible && !tab.mapClosed && (!tab.circuitId || !tab.objectEditor)
        onActiveChanged: if (!active) tab.mapRequest = null
        onLoaded: Qt.callLater(tab.applyFocus)
        sourceComponent: LaneView {
            modelId: tab.circuitId
            onLocalEdit: if (tab.circuitId && tab.circuitSession) tab.circuitSession.changed()
            deliveryTarget: tab.circuitTarget
            runtime: tab.circuitId ? null : tab.store?.runtime ?? null
            mixerCheck: tab.circuitId ? null : tab.store?.engine?.mixerCheck ?? null
            probeSettings: tab.circuitId ? circuitProbes : probes
            QtObject {
                id: circuitProbes
                property string spectrumPoints: "{}"
                property string spectrumChannels: "{}"
                property string spectrumFields: "{}"
            }
            renderRate: tab.store?.engine?.audioClock?.sampleRate ?? 0
            stageDsp: workspace.stageDsp
            sourceModel: tab.circuitId ? null : tab.sources
            sourceCommands: tab.sourceCommands
            curves: tab.curves
            vstCatalog: tab.vstCatalog
            vstInserts: tab.vstInserts
            dspLibrary: tab.dspLibrary
            resources: tab.processingResources
            client: tab.client
            running: !tab.circuitId && tab.store?.engine.status === "running"
            parameters: tab.store?.parameters || ({})
            onLoadedChanged: if (tab.mapRequest) Qt.callLater(tab.applyFocus)
            onLanesChanged: if (tab.pendingFocus) Qt.callLater(tab.applyFocus)
            onRootSelected: lane => tab.followLane(lane)
            onSettingsStageChanged: {
                if (settingsStage) workspace.pick(settingsStage)
                else workspace.closeSheet()
            }
            onInspectorOpenChanged: if (!inspectorOpen) workspace.closeSheet()
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: tab.visible && !!laneLoader.item?.inspectorOpen && !workspace.sheetRequest
        onActivated: tab.closeInspector()
    }
    ProcessingWorkspace {
        dspLibrary: tab.dspLibrary
        waveformStream: tab.waveformStream
        id: workspace
        dspTarget: tab.mapClosed || tab.circuitId ? null : tab.scope === "source" ? (tab.source ? tab.processingResources?.source(tab.sourceId) : null)
                                            : tab.processingResources?.output(tab.output)
        parent: laneLoader.item?.settingsHost ?? null
        anchors.fill: parent
        visible: !tab.mapClosed && !tab.circuitId && !!parent && (tab.scope === "output" || tab.source !== null)
        client: tab.client
        store: tab.store
        curves: tab.curves
        scope: tab.scope
        target: tab.scope === "source" ? tab.sourceId : tab.output
        source: tab.source
    }
}
