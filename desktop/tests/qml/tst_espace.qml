import QtQuick
import QtTest
import QtQuick.Controls
import "../../qml"

TestCase {
    name: "EspaceMixer"
    QtObject {
        id: api
        property bool connected: true
        property bool connecting: false
        property string connectionError: ""
        function start() {}
        property string baseUrl: "http://127.0.0.1:3100"
        property var mutations: []
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        signal requestFailed(string method, string path, string code, string message)
        function get(path) {}
        function put(path, body) { mutations.push(path) }
        function patchStage(path, body) { mutations.push(path) }
        function post(path, body) { mutations.push(path) }
        function del(path) { mutations.push(path) }
        function patch(path, body) { mutations.push(path) }
    }
    Component {
        id: mixer
        MixerWindow { fichierEspaces: testDspNotesLocation; client: api; store: testStore; curves: testCurves; vasio: null; waveformStream: null }
    }

    function test_contrasteDesChamps() {
        const w = createTemporaryObject(mixer, null)
        function luminance(c) {
            const rgb = [c.r, c.g, c.b].map(v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4))
            return rgb[0] * 0.2126 + rgb[1] * 0.7152 + rgb[2] * 0.0722
        }
        function contrast(a, b) {
            const l = [luminance(a), luminance(b)].sort((x, y) => x - y)
            return (l[1] + 0.05) / (l[0] + 0.05)
        }
        findChild(w, "button-add").clicked()
        for (const name of ["field-preset-name", "api-search", "field-name"]) {
            const field = findChild(w, name)
            verify(field)
            const background = field.background.color
            verify(contrast(field.color, background) >= 4.5, name + " · saisie")
            const hint = field.placeholderTextColor
            const composite = Qt.rgba(hint.a * hint.r + (1 - hint.a) * background.r,
                                      hint.a * hint.g + (1 - hint.a) * background.g,
                                      hint.a * hint.b + (1 - hint.a) * background.b, 1)
            verify(contrast(composite, background) >= 4.5, name + " · indication")
            verify(contrast(field.selectedTextColor, field.selectionColor) >= 4.5, name + " · sélection")
        }
    }

    function test_ancienEspaceCouloirs() {
        const options = {fichierEspaces: String(testDspNotesLocation) + ".couloirs.ini"}
        const ancien = createTemporaryObject(mixer, null, options)
        verify(ancien.enregistrerEspaces([
            {nom: "Couloirs", panneaux: ["wave", "outputs"], disposition: {replies: ["wave"]}},
            {nom: "Couloirs (personnel)", panneaux: ["console"]}
        ]))
        const w = createTemporaryObject(mixer, null, options)
        const nom = "Couloirs (personnel 2)"
        verify(w.onglets.includes(nom))
        w.choisir(w.onglets.indexOf(nom))
        verify(w.personnel)
        verify(w.membres.includes(findChild(w, "wave")))
        verify(!findChild(w, "wave").ouvert)
        w.choisir(w.onglets.indexOf("Couloirs"))
        verify(!w.personnel)
        compare(w.erreurEspaces, "")
        const relu = createTemporaryObject(mixer, null, options)
        compare(relu.personnalisations.length, 2)
        verify(relu.onglets.includes("Couloirs (personnel)"))
        relu.choisir(relu.onglets.indexOf(nom))
        verify(relu.personnel)
        verify(!findChild(relu, "wave").ouvert)
        verify(!relu.configurer("COULOIRS", ["wave"], false))
    }

    function test_circuitOpensDedicatedMap() {
        const w = createTemporaryObject(mixer, null, {fichierEspaces: String(testDspNotesLocation) + ".circuit.ini"})
        verify(w.configurer("Mon VST", ["stage-editor","routing","outputs"], false))
        verify(w.personnel)
        w.editCircuit("preset-8", "vst3", "Essai")
        compare(w.familleCourante, "Couloirs")
        compare(w.membres.length, 1)
        compare(w.membres[0].objectName, "stage-editor")
        verify(w.membres[0].ouvert)
        verify(w.onglets.includes("Mon VST"))
    }

    QtObject {
        id: audioCommands
        signal panicFailed(string message)
        property int starts: 0
        function start(owner, done) { ++starts; done(true, "") }
    }
    function test_circuitAudioSettings_data() {
        return [{tag:"VST3", target:"vst3"}, {tag:"Standalone", target:"standalone"}]
    }
    function test_circuitAudioSettings(data) {
        testBridge.reset()
        const state = JSON.parse(JSON.stringify(stateFixture))
        state.engine.status = "stopped"
        state.engine.scsynthPid = null
        testBridge.applyState(state)
        audioCommands.starts = 0
        const w = createTemporaryObject(mixer, null, {
            engineCommands: audioCommands
        })
        w.editCircuit("preset-8", data.target, "Essai")
        const tabs = findChild(w, "workspace-tabs")
        const compact = findChild(w, "workspace-compact")
        verify(findChild(w, "workspace-selector").visible)
        compare(tabs.model, ["Mixage", "Circuit", "Dictionnaire DSP", "Mesures", "Session", "Diagnostic", "Effets VST3"])
        compare(compact.model, tabs.model)
        w.diagnosticApi = true
        findChild(w, "engine").ouvert = false
        const app = findChild(w, "app-menu-button")
        tryVerify(() => app.visible && app.width > 0)
        mouseClick(app)
        const settings = findChild(w, "app-audio-settings")
        tryVerify(() => settings.visible && settings.width > 0)
        mouseClick(settings)
        tryCompare(w, "familleCourante", "Diagnostic")
        const start = findChild(w, "button-start")
        tryVerify(() => !settings.visible && start.visible && start.enabled && start.width > 0)
        waitForRendering(start)
        compare(audioCommands.starts, 0)
        mouseClick(start)
        compare(audioCommands.starts, 1)
        compact.activated(compact.model.indexOf("Session"))
        tryVerify(() => findChild(w, "recording").dansOnglet)
        tabs.activated(tabs.model.indexOf("Circuit"))
        tryVerify(() => findChild(w, "processing").visible)
        compare(findChild(w, "processing").circuitId, "preset-8")
        compare(audioCommands.starts, 1)
    }

    function test_audioFromHomeAndCustomWorkspace() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null, {
            showCircuitHome:true, fichierEspaces:String(testDspNotesLocation) + ".audio.ini"
        })
        const home = findChild(w, "create-circuit-dialog")
        tryCompare(home, "opened", true)
        mouseClick(findChild(home.footer, "home-audio-settings"))
        tryCompare(home, "visible", false)
        const engine = findChild(w, "engine")
        tryVerify(() => engine.visible)
        verify(w.configurer("Studio audio", ["engine","stage-editor"], false))
        w.editCircuit("preset-9", "vst3", "Reprise", "preset-3")
        w.choisir(w.onglets.indexOf("Studio audio"))
        engine.ouvert = false
        const action = findChild(w, "app-audio-settings")
        action.triggered()
        tryVerify(() => w.personnel && engine.visible)
        const tabs = findChild(w, "workspace-tabs")
        tabs.activated(tabs.model.indexOf("Circuit"))
        tryVerify(() => !w.personnel && findChild(w, "processing").visible)
        for (let i = 0; i < w.familles.length; ++i) {
            tabs.activated(i)
            tryCompare(w, "onglet", i)
            verify(findChild(w, "app-menu-button").visible)
            verify(findChild(w, "workspace-selector").visible)
            verify(findChild(w, "bar-settings").visible)
            compare(findChild(w, "processing").circuitId, "preset-9")
        }
        engine.flottant = true
        w.choisir(w.onglets.indexOf("Session"))
        engine.ouvert = false
        action.triggered()
        tryVerify(() => engine.fenetreFlottante.visible)
        engine.flottant = false
        compare(findChild(w, "processing").circuitId, "preset-9")
    }

    function test_audioFromNarrowWorkspace_data() {
        return [{tag:"Mesures", family:"Mesures", width:320}, {tag:"VST", family:"Effets VST3", width:355}]
    }
    function test_audioFromNarrowWorkspace(data) {
        testBridge.reset()
        const state = JSON.parse(JSON.stringify(stateFixture))
        state.recording = {state:"recording", recordedSeconds:65, sampleFormat:"int24"}
        testBridge.applyState(state)
        const w = createTemporaryObject(mixer, null)
        w.editCircuit("preset-8", "vst3", "Essai", "preset-1")
        w.choisir(w.onglets.indexOf(data.family))
        w.width = data.width
        tryCompare(w, "width", data.width)
        waitForRendering(w.header)
        for (const name of ["app-menu-button", "workspace-selector", "workspace-compact",
                            "bar-recording-stop", "bar-panic", "bar-settings"]) {
            const button = findChild(w, name)
            tryVerify(() => button.visible && button.width > 0
                      && button.mapToItem(w.header, 0, 0).x >= 0
                      && button.mapToItem(w.header, button.width, 0).x <= w.width, 1000, name)
        }
        mouseClick(findChild(w, "app-menu-button"))
        tryCompare(findChild(w, "app-menu"), "opened", true)
        mouseClick(findChild(w, "app-audio-settings"))
        tryVerify(() => findChild(w, "button-stop").visible)
        compare(findChild(w, "processing").circuitId, "preset-8")
    }

    function test_dispositionDesPanneauxVst() {
        const w = createTemporaryObject(mixer, null)
        w.choisir(w.onglets.indexOf("Effets VST3"))
        w.width = 1280
        w.height = 800
        const catalog = findChild(w, "vst-catalog")
        const source = findChild(w, "vst-source")
        const origin = item => item.mapToItem(w.contentItem, 0, 0)
        tryVerify(() => origin(source).x >= origin(catalog).x + catalog.width && source.width >= 400)
        w.width = 355
        tryVerify(() => origin(source).y >= origin(catalog).y + catalog.height
                  && source.width >= 320 && catalog.width >= 320)
    }

    QtObject { id: library; signal sheetRequested(var payload) }

    function test_contextualSheetOpensDictionaryWithConfirmedTarget() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null, {dspLibrary: library})
        library.sheetRequested({
            stageRef: {scope:"source",target:"src-1",stage:"smoothing",model:"",def:""},
            descriptors: testStore.parameters.source.smoothing,
            dspTarget: {scope:"source",targetId:"src-1"}, context: {width:2}, value:{}
        })
        tryCompare(w, "onglet", w.onglets.indexOf("Dictionnaire DSP"))
        const workspace = findChild(w, "dictionary-workspace")
        compare(workspace.selectedKey, "source.smoothing")
        tryVerify(() => !!findChild(workspace, "dictionary-sheet"))
        const sheet = findChild(workspace, "dictionary-sheet").sheet
        compare(sheet.stageRef.target, "src-1")
        compare(sheet.stageRef.scope, "source")
        compare(sheet.stageRef.stage, "smoothing")
    }

    function test_diagnosticSubviews() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null)
        w.choisir(w.onglets.indexOf("Diagnostic"))
        const journal = findChild(w, "log")
        const moteur = findChild(w, "engine")
        const api = findChild(w, "api")
        tryVerify(() => journal.visible && moteur.visible && !api.visible)
        findChild(w, "diagnostic-api-view").clicked()
        tryVerify(() => api.visible && !journal.visible && !moteur.visible)
        verify(w.configurer("Tech", ["api", "log"], false))
        tryVerify(() => api.visible && journal.visible)
    }

    function test_navigationParFamille() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null)
        compare(w.onglets.slice(0, 7), ["Mixage", "Couloirs", "Dictionnaire DSP", "Mesures", "Session", "Diagnostic", "Effets VST3"])
        const sorties = findChild(w, "outputs")
        const wave = findChild(w, "wave")
        verify(sorties.visible && !wave.visible)
        sorties.flottant = true
        w.choisir(w.onglets.indexOf("Mesures"))
        tryVerify(() => wave.visible && sorties.fenetreFlottante.visible)
        const spectrumPane = findChild(w, "spectrum")
        tryVerify(() => wave.width > spectrumPane.width && findChild(w, "response").width > spectrumPane.width)
        sorties.flottant = false
        verify(!sorties.visible)
        verify(w.configurer("Studio", ["wave", "outputs"], false))
        tryVerify(() => sorties.visible && wave.visible)
        verify(!findChild(w, "console").visible)
        wave.ouvert = false
        w.choisir(w.onglets.indexOf("Mesures"))
        verify(wave.ouvert)
        w.choisir(w.onglets.indexOf("Studio"))
        verify(!wave.ouvert)
        verify(w.configurer("Mon studio", ["wave", "console", "spectrum"], true))
        verify(!sorties.visible && findChild(w, "console").visible)
        const consolePanel = findChild(w, "console")
        const spectrum = findChild(w, "spectrum")
        verify(consolePanel.SplitView.view !== spectrum.SplitView.view)
        w.echanger(consolePanel, spectrum)
        consolePanel.SplitView.preferredHeight = 310
        const cote = consolePanel.SplitView.view
        w.choisir(0)
        verify(consolePanel.SplitView.view !== cote)
        const reopened = createTemporaryObject(mixer, null)
        verify(reopened.onglets.includes("Mon studio"))
        reopened.choisir(reopened.onglets.indexOf("Mon studio"))
        const restored = findChild(reopened, "console")
        compare(restored.SplitView.preferredHeight, 310)
        compare(restored.SplitView.view, findChild(reopened, "outputs").SplitView.view)
        verify(!findChild(reopened, "wave").ouvert)
        compare(api.mutations.length, 0)
    }

    function test_hauteurOndeDansMesures() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null)
        w.afficherTraitements(stateFixture.sources[0].id, false)
        w.choisir(w.onglets.indexOf("Mesures"))
        findChild(w, "response").ouvert = false
        const wave = findChild(w, "wave")
        const bord = findChild(wave, "panel-bottom-resize")
        const bouton = findChild(wave, "button-waveform")
        tryVerify(() => bord.visible && bouton.visible && wave.height > 0)
        const debut = wave.height
        tryVerify(() => bouton.mapToItem(wave, 0, bouton.height).y <= wave.height - 4)
        const point = bord.mapToItem(w.contentItem, bord.width / 2, bord.height / 2)
        mouseDrag(w.contentItem, point.x, point.y, 0, 100)
        compare(debut, 250)
        compare(wave.height, debut)
        compare(api.mutations.length, 0)
    }

    function test_fenetrageDeChaquePanneau_data() {
        return [{tag: "compact", width: 900, height: 620}, {tag: "grand", width: 1920, height: 1000}]
    }

    function test_fenetrageDeChaquePanneau(data) {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null)
        w.width = data.width
        w.height = data.height
        const count = api.mutations.length
        for (const p of w.panneaux) {
            w.ouvrir(p)
            for (const neighbour of w.membres) neighbour.ouvert = neighbour === p
            const edge = findChild(p, "panel-bottom-resize")
            tryVerify(() => p.visible && edge.visible && p.height >= p.SplitView.minimumHeight, 3000, p.objectName)
            waitForPolish(w.contentItem)
            const before = p.height
            const dy = before > p.SplitView.minimumHeight + 70 ? -60 : 60
            const point = edge.mapToItem(w.contentItem, edge.width / 2, edge.height / 2)
            mouseDrag(w.contentItem, point.x, point.y, 0, dy)
            if (p.objectName === "wave" && w.espaceMesures)
                compare(p.height, 250)
            else
                tryVerify(() => (p.height - before) * Math.sign(dy) > 30, 3000, "Bord inférieur · " + p.objectName)
            findChild(p, "detachButton").clicked()
            tryVerify(() => p.fenetreFlottante.visible, 3000, "Détachement · " + p.objectName)
            p.fenetreFlottante.close()
            tryVerify(() => p.visible && !p.flottant, 3000, "Rattachement · " + p.objectName)
        }
        compare(api.mutations.length, count)
    }

    function test_repliEtLimitesDesSorties() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null)
        const response = w.panneaux.find(p => p.titre.startsWith("Réponse"))
        const graph = findChild(response, "measures-response")
        const outputs = w.panneaux.find(p => p.titre.startsWith("Sorties"))
        verify(w.configurer("Sorties et filtres", ["console", "outputs", "response"], false))
        w.ouvrir(response)
        wait(80)
        const neighbour = findChild(w, "console")
        const initial = neighbour.height
        graph.expanded = false
        tryVerify(() => response.height <= response.hauteurRepliee + 1)
        tryVerify(() => neighbour.height > initial + 50)
        const button = findChild(graph, "button-chain-response")
        verify(button.mapToItem(graph, 0, 0).y < 3)
        const separator = outputs.mapToItem(w.contentItem, -4, 20)
        mouseDrag(w.contentItem, separator.x, separator.y, 650, 0)
        wait(60)
        const master = findChild(outputs, "output-strip-master")
        const cue = findChild(outputs, "output-strip-cue")
        verify(master.mapToItem(outputs, 0, 0).x >= 0)
        verify(cue.mapToItem(outputs, cue.width, 0).x <= outputs.width)
        graph.expanded = true
        tryVerify(() => response.height > response.hauteurRepliee + 50)
        const detach = findChild(outputs, "detachButton")
        compare(detach.text, "↗")
        detach.clicked()
        compare(detach.text, "↙")
        verify(outputs.fenetreFlottante.minimumWidth >= outputs.SplitView.minimumWidth)
    }

    function test_ciblesMesuresIndependantes() {
        testBridge.reset()
        const w = createTemporaryObject(mixer, null)
        const processing = findChild(w, "processing")
        const selector = findChild(w, "measures-target")
        const response = findChild(w, "measures-response")
        verify(findChild(w,"spectrum").titre.includes("Master fixe"))
        verify(findChild(w,"response").titre.includes("Suit la cible"))
        const follow = findChild(w, "measures-follow")
        const master = selector.model.findIndex(entry => entry.id === "master")
        verify(master >= 0)
        verify(!follow.checked)
        selector.activated(master)
        processing.showOutput("cue")
        tryCompare(selector, "currentText", "Master")
        verify(!response.isSource)
        follow.toggled(true)
        tryCompare(selector, "currentText", "Cue")
        follow.toggled(false)
        tryCompare(selector, "currentText", "Master")
        compare(api.mutations.length, 0)
    }

    QtObject {
        id: measureTarget
        readonly property bool connected: true
        property int revision: 1
        property bool neutral: false
        property bool measured: true
        property var graph: []
        signal failed(string stage, string message)
        signal responseChanged(int revision)
        function refresh() {}
        function readCurve(stage, count, owner, done) {
            const descriptor = parametersFixture.output[stage]
            const kind = descriptor?.ui?.graph
            const value = testStore.master?.[stage]
            if (!["compressorCurve","limiterCurve","clipperCurve"].includes(kind) || !value) { done([], ""); return }
            const field = key => descriptor.fields.find(f => f.key === key)
            let args = [value,48000,count]
            if (kind === "compressorCurve") args = [value,field("thresholdDb").min,field("thresholdDb").max,count]
            if (kind === "limiterCurve") args = [value,field("ceilingDb").min,field("ceilingDb").max + 12,count]
            if (kind === "clipperCurve") args = [value,field("lo").min,field("hi").max,count]
            done(testCurves.evaluate(kind,args),"")
        }
        function readResponse(count, overrides, owner, done) {
            if (measured) { done(measuredBHiPassFixture, ""); return }
            const draft = Object.keys(overrides).length > 0
            const points = [{hz:20,mid:-23},{hz:40,mid:-11},{hz:80,mid:-3},{hz:160,mid:-0.4},
                            {hz:500,mid:null},{hz:1500,mid:1},{hz:3000,mid:draft ? 14 : 4},{hz:6000,mid:0.4},{hz:20000,mid:0}]
            done({revision, neutral, points: neutral ? points.map(p => ({hz:p.hz,mid:0})) : points,
                stages:[{stage:"hp",label:"Passe-haut",summary:"80 Hz",neutral},{stage:"eq",label:"Égaliseur",summary:"3 bandes",neutral},{stage:"limiter",label:"Limiteur",summary:"",neutral:true}],
                marks:neutral ? [] : [{hz:80,db:-3,kind:"cutoff"},{hz:3000,db:4,kind:"peak"}],
                excluded:[{stage:"limiter",reason:"nonLinear"}]}, "")
        }
        function source(id) { return this }
        function output(id) { return this }
    }
    QtObject {
        id: measureAnalyzer
        property var state: ({state:"stopped",bandsHz:[],rateHz:15})
        property var spectrum: ({})
        property bool pending: false
        property string error: ""
        signal started()
    }
    QtObject {
        id: masterRecorder
        property var state: ({state:"recording",file:"master.wav",recordedSeconds:61,sampleFormat:"int24"})
        property string error: ""
    }
    function test_vueMaster() {
        testBridge.reset()
        measureTarget.graph = graphsFixture.outputs.master
        const bands = stateFixture.analyzer.bandsHz
        measureAnalyzer.state = {state:"running",bandsHz:bands,rateHz:15}
        measureAnalyzer.spectrum = {mid:bands.map((hz,i) => -20 - 10*Math.abs(Math.sin(i/3)) - i)}
        for (const output of ["master","cue"])
            for (const channel of ["left","right"])
                testBridge.applyEvent("outputMeter", {output,channel,peakDb:output === "master" ? -1.8 : -8.3,rmsDb:-17})
        const w = createTemporaryObject(mixer, null, {width:1280,height:800,processingResources:measureTarget,
            analyzerResource:measureAnalyzer,recordingResource:masterRecorder})
        try {
            w.captureMeasures()
            findChild(w,"show-master-overview").clicked()
            const pane = findChild(w,"master-overview")
            tryVerify(() => pane.visible && !findChild(w,"wave").visible)
            tryVerify(() => findChild(pane,"master-limiter-transfer")?.series[0].points.length > 0)
            verify(findChild(pane,"master-limiter-transfer").series[1].points.length > 0)
            for (const stage of graphsFixture.outputs.master)
                verify(!!findChild(pane,"block-" + stage.stage),stage.stage)
            compare(findChild(pane,"block-mix").gain, stateFixture.outputs.master.mix.volume)
            verify(findChild(pane,"block-limiter").Accessible.name.includes("Non inséré"))
            for (const width of [1280,1440,355]) {
                w.width = width
                tryCompare(w,"width",width)
                waitForPolish(w.contentItem)
                const stop = findChild(pane,"master-stop-recording")
                tryVerify(() => {
                    const p = stop.mapToItem(w.contentItem,0,0)
                    return stop.visible && p.x >= 0 && p.x + stop.width <= w.width
                           && p.y >= 0 && p.y + stop.height <= w.height
                }, 3000, "Arrêt de la prise à " + width + " px")
                waitForRendering(stop)
                verify(testBridge.captureMeasures(w,"master-3-" + width))
            }
            w.width=1280
            findChild(pane,"block-limiter").picked()
            compare(w.onglets[w.onglet],"Couloirs")
            compare(findChild(w,"processing").workspace.page,"limiter")
        } finally {
            measureTarget.graph = []
            measureAnalyzer.state = {state:"stopped",bandsHz:[],rateHz:15}
            measureAnalyzer.spectrum = ({})
        }
    }
    function test_mesuresOndeSpectreEtReponse() {
        testBridge.reset()
        const state = JSON.parse(JSON.stringify(stateFixture))
        state.sources[0].name = "vlc"
        state.sources[0].displayName = "vlc"
        state.engine.status = "stopped"
        state.engine.scsynthPid = null
        testBridge.applyState(state)
        measureTarget.measured = true
        measureTarget.revision = measuredBHiPassFixture.revision
        measureTarget.neutral = false
        measureAnalyzer.state = {state:"stopped",bandsHz:[],rateHz:15}
        const w = createTemporaryObject(mixer, null, {width:1280,height:800,fichierEspaces:testDspNotesLocation + ".mesures.ini",processingResources:measureTarget,
                    analyzerResource:measureAnalyzer,waveformStream:testBridge.openTestWave()})
        w.captureMeasures()
        const wave = findChild(w, "wave"), response = findChild(w, "measures-response")
        const graph = findChild(response, "graph-chain-response"), spectrum = findChild(w, "spectrum")
        tryCompare(wave, "height", 250)
        compare(Math.round(spectrum.width), 420)
        compare(response.points.length, 0)
        compare(findChild(wave, "button-waveform").visible, false)
        wait(80)
        verify(testBridge.captureMeasures(w, "mesures-9-arret"))
        state.engine.status = "running"
        state.engine.scsynthPid = stateFixture.engine.scsynthPid
        testBridge.applyState(state)
        tryVerify(() => graph.series.length > 0)
        compare(response.points.length, 256)
        compare(graph.markers.length, 1)
        mouseMove(graph, graph.xOf(80), graph.height / 2)
        tryVerify(() => graph.nearest && Math.abs(graph.nearest.hz - 80) < 3)
        mouseMove(graph, 0, 0)
        verify(response.stageSummary.includes("80 Hz"))
        verify(findChild(wave, "button-waveform").visible)
        state.sources[0].vizEnabled = true
        state.sources[0].vizIndex = 0
        testBridge.applyState(state)
        tryVerify(() => findChild(wave, "waveform-loader").item !== null, 3000, "Le flux de la source est chargé")
        const freeze = findChild(wave, "wave-freeze")
        let sent = false
        tryVerify(() => { sent = sent || testBridge.sendTestWave(0); return sent }, 3000, "Le serveur de test reçoit la souscription")
        tryCompare(freeze, "enabled", true)
        freeze.clicked()
        tryVerify(() => freeze.label.includes("Reprendre"))
        freeze.clicked()
        const bands = Array.from({length:31}, (_, i) => 20 * Math.pow(2, i / 3))
        measureAnalyzer.state = {state:"running",bandsHz:bands,rateHz:15}
        const values = bands.map((hz,i) => -18 - 14*Math.abs(Math.sin(i * 0.3)) - i)
        measureAnalyzer.spectrum = {mid:values,side:values.map(v=>v-9)}
        const analyzer = findChild(spectrum, "analyzer-panel")
        tryVerify(() => analyzer.held.mid?.length === 31)
        measureAnalyzer.spectrum = {mid:values.map(v=>v-4),side:values.map(v=>v-10)}
        compare(analyzer.held.mid[0], values[0])
        for (const output of ["master","cue"]) {
            for (const channel of ["left","right"])
                testBridge.applyEvent("outputMeter", {output,channel,peakDb:output === "master" ? -3.1 : -9.8,rmsDb:-18})
        }
        wait(100)
        verify(testBridge.captureMeasures(w, "mesures-9-direct"))
        measureTarget.measured = false
        measureTarget.neutral = true
        measureTarget.responseChanged(++measureTarget.revision)
        tryVerify(() => response.neutral)
        tryCompare(graph, "height", 140)
        verify(graph.emptyText.includes("Chaîne neutre"))
        measureTarget.neutral = false
        measureTarget.responseChanged(++measureTarget.revision)
        response.previewOverrides = {eq:{gain:4}}
        tryVerify(() => response.hasPreview && graph.series.some(s => s.dashed))
        compare(graph.topDb, 12)
        verify(graph.series[0].points.some(p => p.hz === 500 && p.mid === null))
        compare(response.db(null), "—")
        findChild(response, "response-scale").index = 1
        tryVerify(() => graph.clipped.some(p => p.db === 14))
        response.previewOverrides = ({})
        tryVerify(() => !response.hasPreview)
        w.width = 355
        tryCompare(w, "width", 355)
        const scroll = findChild(w, "measures-scroll")
        tryVerify(() => scroll.visible && scroll.contentHeight > scroll.height && scroll.contentWidth === scroll.width)
        const origin = item => item.mapToItem(scroll.contentItem, 0, 0)
        tryVerify(() => origin(spectrum).y >= origin(wave).y + wave.height
                  && spectrum.width <= 355 && wave.width <= 355 && spectrum.width >= 320)
        tryCompare(findChild(wave, "wave-freeze"), "enabled", true)
        wait(80)
        verify(testBridge.captureMeasures(w, "mesures-9-355"))
        scroll.contentY = scroll.contentHeight - scroll.height
        wait(80)
        verify(testBridge.captureMeasures(w, "mesures-9-355-spectre"))
    }

    function test_changerLaDispositionConserveLeTraitement() {
        testBridge.reset()
        const window = createTemporaryObject(mixer, null)
        verify(window)
        const processing = findChild(window, "processing")
        const panel = window.panneaux.find(p => p.titre === "Couloirs")
        const outputs = window.panneaux.find(p => p.titre.startsWith("Sorties"))
        const source = stateFixture.sources[0].id
        verify(window.configurer("Mix et traitements", ["outputs", "stage-editor", "wave"], false))
        window.afficherTraitements(source, false)
        processing.workspace.pick("eq")
        wait(80)
        window.echanger(panel, outputs)
        panel.flottant = true
        tryCompare(panel.fenetreFlottante, "visible", true)
        panel.fenetreFlottante.close()
        tryCompare(panel, "visible", true)
        panel.ouvert = false
        window.ouvrir(panel)
        compare(processing.sourceId, source)
        compare(processing.workspace.page, "eq")
        compare(processing.workspace.target, source)
        compare(findChild(window, "processing"), processing)
        const wave = window.panneaux.find(p => p.titre.startsWith("Onde avant / après"))
        const loader = findChild(wave, "waveform-loader")
        const state = JSON.parse(JSON.stringify(stateFixture))
        state.sources[0].vizEnabled = true
        state.sources[0].vizIndex = 0
        testBridge.applyState(state)
        window.ouvrir(wave)
        panel.ouvert = false
        tryVerify(() => loader.item !== null)
        wave.ouvert = false
        tryCompare(loader, "item", null)
        compare(processing.source.vizEnabled, true)
        for (const p of window.panneaux) {
            window.ouvrir(p)
            p.ouvert = false
        }
        compare(api.mutations.length, 0)
    }
}
