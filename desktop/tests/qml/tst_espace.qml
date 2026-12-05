import QtQuick
import QtTest
import QtQuick.Controls
import "../../qml"

TestCase {
    name: "EspaceMixer"
    QtObject {
        id: api
        property bool connected: true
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
        findChild(w, "button-add").toggled(true)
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
        compare(w.onglets.slice(0, 7), ["Mixage", "Traitements", "Dictionnaire DSP", "Mesures", "Session", "Diagnostic", "Effets VST3"])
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

    function test_bordInferieurOndeSansVoisin() {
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
        tryVerify(() => wave.height >= debut + 80)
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

    function test_changerLaDispositionConserveLeTraitement() {
        testBridge.reset()
        const window = createTemporaryObject(mixer, null)
        verify(window)
        const processing = findChild(window, "processing")
        const panel = window.panneaux.find(p => p.titre === "Chaîne de traitements")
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
