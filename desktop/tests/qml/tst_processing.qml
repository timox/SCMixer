import QtQuick
import QtTest
import "../../qml/tabs"
import "../../qml/graphs/ChainResponse.js" as ChainResponse

Item {
    id: root
    width: 1800
    height: 900

    // Faux client : enregistre les appels ; GET processing-graph répond avec les chaînes produites par l'API.
    QtObject {
        id: fakeApi
        property string baseUrl: "http://127.0.0.1:3100"
        property var calls: []
        property var overview: ({})
        property bool connected: true
        signal requestFailed(string method, string path, string code, string message)
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        function newInsertId() { return "2d0b7087-a5e2-4934-9485-176d894f341c"; }
        function put(path, body) { calls.push({ method: "PUT", path: path, body: body }); }
        function patchStage(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function post(path, body) { calls.push({ method: "POST", path: path, body: body }); }
        function patch(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function del(path) { calls.push({ method: "DELETE", path: path }); }
        function getLatest(path) { get(path); }
        function get(path) {
            calls.push({ method: "GET", path: path });
            if (path === "/api/processing/overview") {
                responseReceived("GET", path, overview);
                return;
            }
            var m = path.match(/^\/api\/(sources|outputs)\/([^/]+)\/processing-graph$/);
            if (m) {
                var chain = graphsFixture[m[1]][m[2]];
                if (chain)
                    responseReceived("GET", path, chain);
            }
        }
    }

    QtObject {
        id: nodes
        property var snapshot: ({})
        property string error: ""
        property int reads: 0
        function refresh() { ++reads }
    }

    QtObject {
        id: routes
        property var snapshot: ({})
        property string error: ""
        property int reads: 0
        function refresh() { ++reads }
        function confirm(body) { snapshot = body; error = "" }
    }

    Component {
        id: targetFactory
        QtObject {
            readonly property bool connected: fakeApi.connected
            required property string scope
            required property string targetId
            readonly property string base: scope === "source" ? "/api/sources/" + targetId + "/processing/" : "/api/outputs/" + targetId + "/"
            signal failed(string stage, string message)
            property var graph: []
            function refresh() {
                const group = scope === "source" ? "sources" : "outputs";
                graph = graphsFixture[group][targetId] || [];
                fakeApi.calls.push({method:"GET", path:"/api/" + group + "/" + targetId + "/processing-graph"});
            }
            // Le transport de test fournit les points confirmés, indépendamment de l’aperçu Qt.
            function readCurve(stage, count, owner, done) {
                if (!stage) {
                    const ws = tab.workspace
                    done(testCurves.evaluate("chainResponse", [ws.parameters[scope], ws.processing,
                            ws.variants, ws.isSource, ws.sampleRate, count]), "")
                    return
                }
                if (stage === "filters") {
                    const ws = tab.workspace
                    done(ChainResponse.sourceFilters(ws.parameters, ws.processing.hp, ws.processing.lp,
                            testCurves, ws.sampleRate, count, ws.variants).rows, "")
                    return
                }
                done([{hz: 20, db: 0, inDb: -60, outDb: -60}, {hz: 20000, db: 0, inDb: 0, outDb: 0}], "")
            }
            function reset() { fakeApi.post(base + "reset", {}) }
            function setVizEnabled(enabled) { fakeApi.put("/api/sources/" + targetId + "/viz", {enabled}) }
            function copyMasterToCue() { fakeApi.post("/api/outputs/cue/copy-master", {}) }
            function setEnabled(stage, on) { setFields(stage, {enabled:on}) }
            function setFields(stage, fields) { fakeApi.patchStage(base + stage, fields) }
            function resetStage(stage) { fakeApi.post(base + stage + "/reset", {}) }
            function resetLowPassState() { fakeApi.post(base + "lp/reset-state", {}) }
        }
    }
    QtObject {
        id: targets
        property var cache: new Map()
        function get(scope, id) {
            if (!cache.has(id)) cache.set(id, targetFactory.createObject(root, {scope:scope, targetId:id}))
            return cache.get(id)
        }
        function source(id) { return get("source", id) }
        function output(id) { return get("output", id) }
    }
    QtObject {
        id: overviewDoc
        property var document: ({})
        property string error: ""
        property bool loading: false
        function refresh() { document = JSON.parse(JSON.stringify(fakeApi.overview)) }
    }
    QtObject {
        id: vst
        property int reads: 0
        property var document: ({})
        property string error: ""
        property bool loading: false
        property var acknowledgements: ({})
        function refresh() { ++reads; loading = true }
        function add(source, plugin, owner, done) { fakeApi.calls.push({action:"add", source, plugin}); acknowledgements.add = done }
        function eject(source, id, generation, owner, done) { fakeApi.calls.push({action:"eject", id, generation}); acknowledgements.eject = done }
        function remove(source, id, owner, done) { fakeApi.calls.push({action:"remove", id}); acknowledgements.remove = done }
    }
    QtObject {
        id: compiled
        function variants(scope, stage, target, owner) { return testBridge.variants(scope, stage, target, owner) }
        function helpUrl(name) { return fakeApi.baseUrl + "/api/supercollider/help/" + name }
        function readHelp(name, owner, done) { done(true, "<p>" + name + "</p>") }
        property var document: ({})
        property string error: ""
        property bool loading: false
        property string requested: ""
        function graph(name, owner) { requested = name; return compiled }
        function refresh() { fakeApi.get("/api/synthdefs/" + requested + "/graph") }
    }
    ProcessingTab {
        dspLibrary: compiled
        vstInserts: vst
        overviewResource: overviewDoc
        processingResources: targets
        signalRouting: routes
        nodeTree: nodes
        id: tab
        anchors.fill: parent
        client: fakeApi
        store: testStore
        curves: testCurves
    }

    function clone(v) { return JSON.parse(JSON.stringify(v)); }
    function child(item, name) {
        if (!item)
            return null;
        if (item.objectName === name)
            return item;
        for (var i = 0; i < item.children.length; ++i) {
            var found = child(item.children[i], name);
            if (found)
                return found;
        }
        return null;
    }
    function page() { return child(tab.workspace, "page-loader").item; }
    function patches() { return fakeApi.calls.filter(function (c) { return c.method === "PATCH"; }); }
    function puts() { return fakeApi.calls.filter(function (c) { return c.method === "PUT"; }); }

    TestCase {
        name: "Traitements"
        when: windowShown

        function init() {
            testBridge.reset();
            tab.show(stateFixture.sources[0].id);
            fakeApi.calls = [];
            tab.notice = "";
            tryVerify(function () { return tab.workspace.chain.length > 0; });
        }

        function cleanup() { tab.workspace.page = "input"; }

        function test_vstInsertionAndEjectionWhileOpening() {
            const state = clone(stateFixture);
            const source = state.sources.find(s => s.width === 2);
            tab.show(source.id);
            tab.workspace.showInserts("");
            const toggle = child(tab, "source-inserts-toggle");
            tryVerify(() => vst.reads > 0);
            const field = child(tab, "vst-plugin-path");
            const add = child(tab, "vst-insert-add");
            field.text = "C:/Program Files/Common Files/VST3/Test.vst3";
            verify(!add.enabled);
            vst.document = {available:true}; vst.loading = false;
            tryCompare(add, "enabled", true);
            mouseClick(add);
            const id = fakeApi.newInsertId();
            tryVerify(() => fakeApi.calls.some(c => c.action === "add" && c.source === source.id && c.plugin === field.text));
            verify(!child(tab, "vst-status-" + id));
            source.inserts = [{instanceId: id, name: "Test", generation: 7, status: "opening"}];
            testBridge.applyState(state);
            tryVerify(() => child(tab, "vst-status-" + id)?.text.includes("Ouverture"));
            waitForRendering(tab);
            mouseClick(child(tab, "vst-eject-" + id));
            verify(fakeApi.calls.some(c => c.action === "eject" && c.id === id && c.generation === 7));
            verify(child(tab, "vst-status-" + id).text.includes("Ouverture"));
            vst.acknowledgements.add(true, "");
            vst.acknowledgements.eject(true, "");
            source.inserts[0].status = "ejected";
            testBridge.applyState(state);
            tryVerify(() => child(tab, "vst-status-" + id)?.text.includes("Éjecté"));
            const remove = child(tab, "vst-remove-" + id);
            mouseClick(remove);
            verify(!fakeApi.calls.some(c => c.action === "remove"));
            mouseClick(remove);
            verify(fakeApi.calls.some(c => c.action === "remove" && c.id === id));
            vst.acknowledgements.remove(true, "");
            source.inserts = [];
            testBridge.applyState(state);
            tryVerify(() => !child(tab, "vst-status-" + id));
            mouseClick(toggle);
        }

        function test_serverTreePreservesParentAndOrder() {
            mouseClick(child(tab, "pick-signal-graph"));
            tryVerify(() => nodes.reads > 0);
            nodes.snapshot = { rootId: 0, nodes: [
                { nodeId: 8, parentId: 0, kind: "group" },
                { nodeId: 5, parentId: 8, kind: "synth", synthDef: "mx_in_2" },
                { nodeId: 3, parentId: 8, kind: "synth", synthDef: "mx_dyn_2" }
            ] };
            const source = stateFixture.sources.find(s => s.width === 2);
            routes.confirm({ status: "running",
                groups: [{id: source.id, label:source.name, groupId:8, lanes:[{id:"272", label:"Bus 272–273", width:2, nodes:[
                    {id:"5",label:"Entrée",stage:"input",kind:"native",synthDef:"mx_in_2"},
                    {id:"3",label:"Multibande",stage:"dyn",kind:"native",synthDef:"mx_dyn_2"}
                ]}]}], connections: [{from:"5",to:"3",busId:"272"}] });
            const split = child(tab, "signal-graph-split"), tree = child(tab, "graph-tree-pane");
            const map = child(tab, "graph-map-pane"), inspector = child(tab, "graph-inspector-pane");
            tryVerify(() => !!child(tab, "sc-tree-node-8"));
            compare(split.orientation, Qt.Horizontal);
            const left = tree.width, middle = map.width, right = inspector.width;
            mouseDrag(split, left + split.epaisseur/2, split.height/2, 45, 0);
            tryVerify(() => tree.width > left + 20 && map.width < middle - 20);
            mouseDrag(split, inspector.x - split.epaisseur/2, split.height/2, -40, 0);
            tryVerify(() => inspector.width > right + 20);
            if (!child(tab, "sc-tree-node-5"))
                mouseClick(child(tab, "fold-node-8"));
            tryVerify(() => !!child(tab, "sc-tree-node-5"));
            verify(child(tab, "sc-tree-node-5").y < child(tab, "sc-tree-node-3").y);
            mouseClick(child(tab, "sc-tree-node-5"));
            tryCompare(inspector,"selectionId","5");
            tryVerify(() => !!child(inspector, "graph-sheet-input") && !!child(inspector, "graph-sheet-smoothing")
                       && !!child(inspector, "graph-sheet-inputCompressor"));
            const graphPath = "/api/synthdefs/mx_in_2/graph";
            verify(!fakeApi.calls.some(call => call.path === graphPath));
            const sheetLink=child(inspector,"graph-sheet-input");
            waitForRendering(tab);
            mouseClick(sheetLink);
            tryVerify(() => fakeApi.calls.some(call => call.method === "GET" && call.path === graphPath));
            compiled.document = {synthDef:"mx_in_2",nodes:[
                {id:0,name:"In",rate:"audio",inputs:[{value:272}]},
                {id:1,name:"Out",rate:"audio",inputs:[{value:272},{node:0,output:0}]}
            ]};
            const sheet = child(inspector,"toggle-dsp-implementation");
            tryVerify(() => sheet.popup && sheet.popup.visible);
            const picker = findChild(sheet.popup.contentItem, "ugen-picker");
            tryCompare(picker,"count",2);
            sheet.popup.close();
            mouseClick(child(tab,"sc-tree-node-8"));
            tryCompare(inspector,"selectionKind","group");
            verify(!!child(tab,"sc-tree-node-5"));
            mouseClick(child(tab,"fold-node-8"));
            tryVerify(() => !child(tab,"sc-tree-node-5"));
            mouseClick(child(tab, "signal-graph-back"));
        }

        function test_signalGraphReadOnlyAndFailure() {
            const previousReads = routes.reads;
            const body = { status: "running", groups: [{ id: "s", label: "Sources", lanes: [
                { id: "p", label: "Mixxx", width: 8, nodes: [
                    { id: "1", label: "Entrée", synthDef: "mx_in_8", kind: "native" },
                    { id: "2", label: "Filtre", synthDef: "mx_vst_8", kind: "vst3" },
                    { id: "3", label: "Mix", synthDef: "mx_mix_8", kind: "native" }
                ] }
            ] }, { id: "master", label: "Master", lanes: [
                { id: "m0", label: "Somme Master", width: 2, nodes: [
                    { id: "4", label: "Sortie", synthDef: "mx_output_base", kind: "native" }
                ] }
            ] }], connections: [
                { from: "1", to: "2", busId: "p" }, { from: "1", to: "3", busId: "p" },
                { from: "3", to: "4", busId: "m0" }
            ] };
            const source = tab.sourceId;
            const previousPage = tab.workspace.page;
            mouseClick(child(tab, "pick-signal-graph"));
            tryCompare(tab, "showSignalGraph", true);
            tryVerify(() => !!child(tab, "signal-graph-back"));
            compare(testStore.engine.status, "running");
            tryVerify(() => routes.reads > previousReads);
            routes.confirm(body);
            tryVerify(() => !!child(tab, "route-s-master"));
            const cable = child(tab, "route-s-master");
            tryVerify(() => cable.visible && cable.x2 > cable.x1);
            waitForRendering(tab);
            const tile = child(tab, "route-port-s"), other = child(tab, "route-port-master");
            const original = Qt.point(tile.x, tile.y), endpoint = cable.y1;
            const start = tile.mapToItem(root, tile.width/2, tile.height/2);
            const end = other.mapToItem(root, other.width/2, other.height/2);
            mousePress(root, start.x, start.y);
            mouseMove(root, start.x + 16, start.y + 2, 20);
            mouseMove(root, end.x, end.y, 20);
            mouseRelease(root, end.x, end.y);
            tryVerify(() => tile.x !== original.x || tile.y !== original.y);
            verify(tile.x + tile.width <= other.x || other.x + other.width <= tile.x ||
                   tile.y + tile.height <= other.y || other.y + other.height <= tile.y);
            compare(cable.y1 - endpoint, tile.y - original.y);
            const arrange = child(tab, "route-arrange");
            waitForRendering(tab);
            mouseClick(arrange);
            tryCompare(tile, "x", original.x);
            compare(tile.y, original.y);
            mouseClick(child(tab, "route-port-s"));
            tryCompare(cable, "highlighted", true);
            mouseClick(child(tab, "zoom-bus-p"));
            tryVerify(() => !!child(tab, "route-1-2") && !!child(tab, "route-1-3"));
            verify(!child(tab, "route-2-3"));
            verify(!child(tab, "route-3-4"));
            verify(child(tab, "route-port-2").text.includes("mx_vst_8"));
            root.width = 355;
            try {
                const edge = child(tab, "route-1-2");
                tryVerify(() => edge.x2 > edge.x1 && edge.x2 <= tab.width);
                waitForRendering(tab);
                mouseClick(child(tab, "route-port-2"));
                tryCompare(edge, "highlighted", true);
            } finally { root.width = 1400; }
            mouseClick(child(tab, "route-overview"));
            tryVerify(() => !!child(tab, "route-s-master"));
            mouseClick(child(tab, "route-port-master"));
            mouseClick(child(tab, "zoom-bus-m0"));
            tryVerify(() => !!child(tab, "route-3-4"));
            mouseClick(child(tab, "signal-graph-refresh"));
            routes.confirm({ status: "running", groups: body.groups, connections: [] });
            tryVerify(() => !child(tab, "route-3-4"));
            routes.snapshot = {};
            routes.error = "Hôte indisponible";
            tryCompare(child(tab, "graph-inspector-pane"), "selectionKind", "root");
            verify(!child(tab, "route-port-master"));
            mouseClick(child(tab, "signal-graph-refresh"));
            routes.confirm(body);
            tryVerify(() => !!child(tab, "route-port-s"));
            fakeApi.connected = false;
            tryVerify(() => !child(tab, "route-port-s"));
            fakeApi.connected = true;
            mouseClick(child(tab, "signal-graph-back"));
            tryCompare(tab, "showSignalGraph", false);
            compare(tab.sourceId, source);
            compare(tab.workspace.page, previousPage);
            verify(fakeApi.calls.every(call => call.method === "GET"));
        }

        function test_overviewShowsConfirmedFilterStateAndOpensMaster() {
            var state = clone(stateFixture);
            state.outputs.master.sideHpf.enabled = true;
            state.outputs.cue.sideHpf.enabled = false;
            testBridge.applyState(state);
            var master = clone(graphsFixture.outputs.master);
            var cue = clone(graphsFixture.outputs.cue);
            master.find(function (stage) { return stage.stage === "sideHpf"; }).enabled = true;
            cue.find(function (stage) { return stage.stage === "sideHpf"; }).enabled = false;
            fakeApi.overview = { engineStatus: "running", targets: [
                { scope: "output", id: "master", label: "Master", firstChannel: 1, width: 2, stages: master },
                { scope: "output", id: "cue", label: "Cue", firstChannel: 3, width: 2, stages: cue }
            ] };
            mouseClick(child(tab, "pick-overview"));
            tryVerify(function () { return child(tab, "overview-master-sideHpf") !== null; });
            verify(child(tab, "overview-master-sideHpf").text.indexOf("Actif") >= 0);
            verify(child(tab, "overview-cue-sideHpf").text.indexOf("Inactif") >= 0);
            master.find(function (stage) { return stage.stage === "sideHpf"; }).enabled = false;
            state.outputs.master.sideHpf.enabled = false;
            testBridge.applyState(state);
            fakeApi.eventReceived("stateChanged", state);
            tryVerify(function () { return child(tab, "overview-master-sideHpf").text.indexOf("Inactif") >= 0; });
            mouseClick(child(tab, "overview-master-sideHpf"));
            compare(tab.output, "master");
            compare(tab.workspace.page, "sideHpf");
            var toggle = child(page(), "param-enabled").editor;
            compare(toggle.checked, false);
            compare(toggle.label, "Inactif");
            state.outputs.master.sideHpf.enabled = true;
            testBridge.applyState(state);
            compare(toggle.checked, true);
            compare(toggle.label, "Actif");
        }

        function test_firstSourceShownByDefault() {
            compare(tab.sourceId, stateFixture.sources[0].id);
            compare(tab.source.id, stateFixture.sources[0].id);
        }

        function test_chainFromApiInSignalOrder() {
            var chain = graphsFixture.sources[tab.sourceId];
            compare(tab.workspace.chain.length, chain.length);
            for (var i = 0; i < chain.length; ++i)
                verify(child(tab.workspace, "block-" + chain[i].stage) !== null, chain[i].stage);
            compare(tab.workspace.page, "input", "première page = premier étage");
        }

        function test_hpAndLpBlocksOpenFiltersPage() {
            mouseClick(child(tab.workspace, "block-lp"));
            compare(tab.workspace.page, "filters");
            mouseClick(child(tab.workspace, "block-hp"));
            compare(tab.workspace.page, "filters");
            verify(child(page(), "graph-filters") !== null, "graphe à côté des réglages");
            verify(child(page(), "panel-hp") !== null);
            verify(child(page(), "panel-lp") !== null);
        }

        function test_everyPageHasItsGraph() {
            var expected = { inputCompressor: "graph-transfer", eq: "graph-eq", filters: "graph-filters",
                             bandCompressor: "graph-crossover" };
            for (var p in expected) {
                tab.workspace.page = p;
                verify(child(page(), expected[p]) !== null, p);
            }
            tab.workspace.page = "mix";
            verify(child(page(), "indicator-stereo").visible);
            tab.workspace.page = "pitch";
            verify(child(page(), "indicator-pitch").visible);
        }

        function test_smoothingShowsActualCodeAndControlMapping() {
            tab.workspace.page = "smoothing";
            var panel = child(page(), "stage-controls");
            var disclosure = child(panel, "toggle-dsp-implementation");
            disclosure.notesLocation = testDspNotesLocation;
            verify(disclosure.visible);
            verify(!disclosure.popup || !disclosure.popup.visible);
            waitForPolish(disclosure.parent);
            mouseClick(disclosure);
            tryVerify(function () { return disclosure.popup.visible; });
            var popupContent = disclosure.popup.contentItem;
            const notesTab = child(popupContent, "dsp-notes-tab");
            const helpTab = child(popupContent, "dsp-help-tab");
            verify(!child(popupContent, "dsp-variants-tab").visible);
            tryVerify(() => Math.abs(notesTab.x + notesTab.width - helpTab.x) <= 1);
            var doc = child(popupContent, "doc-SOS");
            mouseClick(child(popupContent, "dsp-help-tab"));
            verify(doc.visible && doc.enabled);
            mouseClick(child(popupContent, "dsp-parameters-tab"));
            compare(doc.url, fakeApi.baseUrl + "/api/supercollider/help/SOS");
            var signature = child(popupContent, "dsp-signature-SOS.ar");
            verify(signature.visible);
            compare(signature.text, "SOS.ar(in, a0, a1, a2, b1, b2, mul, add)");
            var amount = panel.control("amount").editor;
            var amountRow = child(popupContent, "dsp-control-amount");
            var windowRow = child(popupContent, "dsp-argument-Fenêtre");
            compare(windowRow.access, "fixed");
            verify(windowRow.constraint.project.includes("5 échantillons"));
            compare(child(popupContent, "dsp-argument-Retard").access, "derived");
            mouseMove(amountRow, 20, 20);
            tryCompare(amount, "dspHighlighted", true);
            mouseMove(amount, amount.width / 2, amount.height / 2);
            tryCompare(disclosure, "hoveredControl", "amount");
            verify(amountRow.emphasized);
            var codeTab = child(popupContent, "dsp-code-tab");
            verify(codeTab.visible && codeTab.enabled);
            waitForPolish(codeTab.parent);
            waitForRendering(popupContent);
            mouseClick(codeTab);
            tryCompare(codeTab, "checked", true);
            var code = child(popupContent, "dsp-source-code");
            tryCompare(code, "visible", true);
            verify(code.readOnly);
            verify(code.text.includes("~mxSmoothWave"));
            verify(code.text.includes("<span"));
            mouseClick(child(popupContent, "dsp-notes-tab"));
            var editor = child(popupContent, "dsp-note-editor");
            verify(editor.visible);
            editor.text = "Comparer plusieurs fenêtres";
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);

            mouseClick(disclosure);
            tryVerify(function () { return disclosure.popup.visible; });
            mouseClick(child(popupContent, "dsp-notes-tab"));
            compare(child(popupContent, "dsp-note-editor").text, "Comparer plusieurs fenêtres");
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);
            compare(puts().length, 0);
        }

        function test_filterSettingsFoldIndependently() {
            tab.workspace.page = "filters";
            var hp = child(page(), "panel-hp");
            var lp = child(page(), "panel-lp");
            var toggle = child(hp, "toggle-stage-controls");
            var freq = hp.control("freq");
            verify(freq.visible);
            waitForPolish(toggle.parent);
            mouseClick(toggle);
            verify(!freq.visible);
            verify(lp.control("freq").visible);
            verify(child(page(), "graph-filters").visible);
            compare(puts().length, 0);
            waitForPolish(toggle.parent);
            mouseClick(toggle);
            verify(freq.visible);
        }

        function test_duplicateSymbolCopiesCurrentStage() {
            tab.workspace.page = "filters";
            var panel = child(page(), "panel-hp");
            var button = child(panel, "duplicate-synthdef");
            verify(button.visible);
            waitForPolish(button.parent.parent);
            mouseClick(button);
            var path = "/api/processing-variants?scope=source&stage=hp";
            tryVerify(() => testBridge.lastCall().path === path);
            testBridge.reply(200, []);
            var call = testBridge.lastCall();
            compare(call.method, "POST");
            compare(call.body.stage, "hp");
            compare(call.path, "/api/processing-variants");
            child(panel, "toggle-dsp-implementation").popup.close();
        }

        function test_dspVariantsFollowConfirmedReplies() {
            tab.workspace.page = "filters";
            var parameters = clone(parametersFixture);
            parameters.source.hp.variants = true;
            testBridge.applyParameters(parameters);
            var panel = child(page(), "panel-hp");
            var disclosure = child(panel, "toggle-dsp-implementation");
            disclosure.notesLocation = testDspNotesLocation;
            waitForPolish(disclosure.parent);
            mouseClick(disclosure);
            tryCompare(disclosure.popup, "visible", true);
            var content = disclosure.popup.contentItem;
            var tabButton = child(content, "dsp-variants-tab");
            verify(disclosure.popup.transientParent !== null);
            disclosure.popup.width = 750;
            tryCompare(disclosure.popup.contentItem, "width", 750);
            verify(tabButton !== null);
            mouseClick(tabButton);
            var collection = "/api/processing-variants";
            var listPath = collection + "?scope=source&stage=hp";
            tryVerify(() => testBridge.lastCall().method === "GET" && testBridge.lastCall().path === listPath);
            var original = { id: "original", scope: "source", stage: "hp", name: "Original", note: "", formula: "in", native: true, model: "BHiPass4" };
            testBridge.reply(200, [original]);
            var picker = child(content, "dsp-variant-picker");
            compare(child(content, "dsp-variant-apply").text, "Appliquer à " + stateFixture.sources[0].name);
            compare(picker.count, 1);
            verify(!child(content, "dsp-variant-delete").enabled);
            verify(!child(content, "dsp-variant-save").enabled);
            child(content, "dsp-variant-copy-native").clicked();
            var call = testBridge.lastCall();
            compare(call.method, "POST");
            compare(call.path, collection);
            compare(call.body.variantId, original.id);
            compare(picker.count, 1);

            var copy = { id: "variant-test", scope: "source", stage: "hp", name: "Copie", note: "", formula: "in", native: false, model: "BHiPass4" };
            testBridge.reply(200, copy);
            compare(picker.count, 2);
            compare(picker.currentValue, copy.id);
            child(content, "dsp-variant-note").text = "Note qui accompagne la copie";
            var formula = child(content, "dsp-variant-formula");
            compare(formula.text, original.formula);
            formula.text = "in * 0.5";
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);
            tryVerify(() => !child(content, "dsp-variants-tab"));
            disclosure.openSheet();
            tryCompare(disclosure.popup, "visible", true);
            const reopenedTab = child(content, "dsp-variants-tab");
            waitForPolish(reopenedTab);
            tryVerify(() => reopenedTab.mapToItem(content, 0, 0).x >= 2 * reopenedTab.width);
            mouseClick(reopenedTab);
            tryVerify(() => !!child(content, "dsp-variant-picker"));
            testBridge.reply(200, [original, copy]);
            picker = child(content, "dsp-variant-picker");
            picker.activated(1);
            formula = child(content, "dsp-variant-formula");
            compare(formula.text, "in * 0.5");
            picker.activated(0);
            compare(formula.text, original.formula);
            picker.activated(1);
            compare(formula.text, "in * 0.5");
            compare(child(content, "dsp-variant-note").text, "Note qui accompagne la copie");
            verify(!child(content, "dsp-variant-apply").enabled);
            child(content, "dsp-variant-validate").clicked();
            call = testBridge.lastCall();
            compare(call.path, collection + "/" + copy.id + "/validate");
            compare(call.body.formula, "in * 0.5");
            testBridge.reply(200, { valid: true });
            compare(formula.text, "in * 0.5");
            child(content, "dsp-variant-save").clicked();
            call = testBridge.lastCall();
            compare(call.method, "PATCH");
            compare(call.path, collection + "/" + copy.id);
            compare(call.body.note, "Note qui accompagne la copie");
            compare(call.body.formula, "in * 0.5");
            testBridge.reply(400, {error:{code:"REFUSED", message:"Formule refusée"}});
            compare(formula.text, "in * 0.5");
            compare(child(content, "dsp-variant-error").text, "Formule refusée");
            child(content, "dsp-variant-save").clicked();
            copy = Object.assign({}, copy, { note: call.body.note, formula: call.body.formula });
            testBridge.reply(200, copy);
            child(content, "dsp-variant-reset-formula").clicked();
            call = testBridge.lastCall();
            compare(call.body.formula, original.formula);
            verify(call.body.note === undefined);
            compare(formula.text, copy.formula);
            copy = Object.assign({}, copy, { formula: original.formula });
            testBridge.reply(200, copy);
            compare(formula.text, original.formula);
            compare(child(content, "dsp-variant-note").text, copy.note);

            var checkedFrequency = panel.value.freq;
            child(content, "dsp-variant-apply").clicked();
            call = testBridge.lastCall();
            compare(call.path, collection + "/" + copy.id + "/apply");
            compare(call.body.target, stateFixture.sources[0].id);
            compare(panel.value.freq, checkedFrequency);
            testBridge.reply(400, {error:{code:"REFUSED", message:"Application refusée"}});
            compare(child(content, "dsp-variant-error").text, "Application refusée");

            var deleteButton = child(content, "dsp-variant-delete");
            verify(deleteButton.enabled);
            deleteButton.toggled(true);
            deleteButton.toggled(true);
            call = testBridge.lastCall();
            compare(call.method, "DELETE");
            compare(call.path, collection + "/" + copy.id);
            compare(picker.count, 2);
            testBridge.reply(200, null);
            compare(picker.count, 1);
            child(content, "dsp-variant-copy-current").clicked();
            call = testBridge.lastCall();
            compare(call.path, collection);
            compare(call.body.scope, "source");
            compare(call.body.stage, "hp");
            compare(call.body.target, stateFixture.sources[0].id);
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);
        }

        function test_appliedFilterVariantSuppressesNativeCurves() {
            tab.workspace.page = "filters";
            var state = clone(stateFixture);
            state.sources[0].processing.hp.enabled = true;
            state.sources[0].processing.hp.inserted = true;
            testBridge.applyState(state);
            var filters = child(page(), "graph-filters");
            tryVerify(() => filters.series.some(function (line) { return line.key === "hpDb"; }));
            state.sources[0].variants = { hp: { id: "variant-test", name: "Filtre personnel",
                                               formula: "in * 0.5", formulaModified: true } };
            testBridge.applyState(state);
            tryVerify(() => filters.series.length > 0 && !filters.series.some(function (line) { return line.key === "hpDb" || line.key === "db"; }));
            verify(child(page(), "filters-response-notice").text.includes("Filtre personnel"));
            compare(child(tab.workspace, "panel-chain-response").confirmed.mid.length, 0);
            verify(child(child(page(), "panel-hp"), "active-dsp-variant").text.includes("Filtre personnel"));
        }

        function test_appliedOutputVariantSuppressesNativeTransferCurve() {
            tab.showOutput("master");
            tab.workspace.page = "limiter";
            var graph = child(page(), "graph-limiter");
            verify(graph.series.length > 0);
            var state = clone(stateFixture);
            state.outputs.master.variants = { limiter: { id: "variant-limiter", name: "Limiteur personnel" } };
            testBridge.applyState(state);
            compare(graph.series.length, 0);
            verify(graph.emptyText.includes("Limiteur personnel"));
            verify(child(child(page(), "stage-controls"), "active-dsp-variant").visible);
        }

        function test_chainCurveFoldsFromItsOwnHeader() {
            var panel = child(tab.workspace, "panel-chain-response");
            var toggle = child(panel, "button-chain-response");
            verify(toggle !== null);
            verify(toggle.text.indexOf("Courbe des filtres") >= 0);
            verify(child(panel, "graph-chain-response").visible);
            mouseClick(toggle);
            verify(!child(panel, "graph-chain-response").visible);
            verify(toggle.visible);
            mouseClick(toggle);
            verify(child(panel, "graph-chain-response").visible);
        }

        function test_multibandExpandsWithoutOverlappingAndFoldsIndependently() {
            tab.workspace.page = "bandCompressor";
            var view = page();
            var crossover = child(view, "panel-crossover");
            var section = child(view, "crossover-section");
            var bands = child(view, "compressor-sections");
            var low = child(view, "band-low");
            var mid = child(view, "band-mid");
            crossover.advancedOpen = true;
            tryVerify(function () { return crossover.height > 260; });
            tryVerify(function () {
                return bands.mapToItem(view, 0, 0).y >= crossover.mapToItem(view, 0, crossover.height).y;
            });
            mouseClick(child(view, "toggle-crossover"));
            tryCompare(section, "visible", false);
            var bandButton = child(view, "toggle-band-low");
            tryVerify(function () { return bandButton.mapToItem(root, 0, bandButton.height).y < root.height; });
            mouseClick(bandButton);
            tryCompare(low, "visible", false);
            verify(mid.visible);
            mouseClick(child(view, "toggle-crossover"));
            tryCompare(section, "visible", true);
            verify(crossover.advancedOpen);
        }

        function test_waveformWaitsForConfirmationAndUnloadsWhenHidden() {
            var button = child(tab.workspace, "button-waveform");
            var loader = child(tab.workspace, "waveform-loader");
            waitForPolish(button.parent);
            verify(button.visible && button.enabled && button.width > 0 && button.height > 0);
            verify(!button.checked);
            compare(loader.item, null);
            mouseClick(button);
            compare(puts().length, 1);
            compare(puts()[0].path, "/api/sources/" + stateFixture.sources[0].id + "/viz");
            compare(puts()[0].body.enabled, true);
            verify(!button.checked);
            compare(loader.item, null);

            var state = clone(stateFixture);
            state.sources[0].vizEnabled = true;
            state.sources[0].vizIndex = 0;
            testBridge.applyState(state);
            tryCompare(button, "checked", true);
            tryVerify(function () { return loader.item !== null; });
            const freeze = child(loader.item, "wave-freeze");
            verify(!freeze.enabled, "Attendre les premières trames avant de figer");
            const rate = child(loader.item, "wave-display-rate");
            compare(rate.currentIndex, 1);
            const count = fakeApi.calls.length;
            rate.currentIndex = 0;
            compare(fakeApi.calls.length, count, "La cadence de lecture reste locale");

            tab.showOverview = true;
            tryCompare(loader, "item", null);
            tab.show(state.sources[0].id);
            tryVerify(function () { return loader.item !== null; });
            state.sources[0].vizEnabled = false;
            state.sources[0].vizIndex = null;
            testBridge.applyState(state);
            tryCompare(button, "checked", false);
            tryCompare(loader, "item", null);
        }

        function test_eqAddsEditsAndRemovesExtraNotch() {
            tab.workspace.page = "eq";
            var state = clone(stateFixture);
            var eq = state.sources[0].processing.eq;
            child(page(), "eq-add-band").clicked();
            compare(patches()[0].body.band1Enabled, true);
            eq.band1Enabled = true;
            testBridge.applyState(state);

            var panel = child(page(), "eq-extra-band");
            verify(panel.visible);
            compare(child(panel, "eq-band-shape").currentText, "Cloche (bell)");
            child(panel, "eq-band-shape").activated(1);
            compare(patches()[1].body.band1Notch, true);
            eq.band1Notch = true;
            testBridge.applyState(state);
            compare(panel.control("band1Gain"), null);
            verify(panel.control("band1Freq") !== null);
            const name = panel.control("band1Name").editor;
            name.forceActiveFocus();
            keyClick(Qt.Key_R);
            keyClick(Qt.Key_Return);
            compare(patches()[2].body.band1Name.toLowerCase(), "r");
            eq.band1Name = "Résonance";
            testBridge.applyState(state);
            compare(panel.title, "Résonance");
            child(panel, "eq-remove-band").clicked();
            compare(patches()[3].body.band1Enabled, false);
        }

        function test_eqBandPassShapeWaitsForConfirmation() {
            tab.workspace.page = "eq";
            const state = clone(stateFixture);
            const eq = state.sources[0].processing.eq;
            eq.band1Enabled = true;
            eq.band1Notch = true;
            eq.band1BandPass = false;
            testBridge.applyState(state);
            const panel = child(page(), "eq-extra-band");
            const picker = child(panel, "eq-band-shape");
            compare(picker.count, 3);
            picker.activated(2);
            compare(patches().length, 1);
            compare(patches()[0].body, {band1Notch: false, band1BandPass: true});
            compare(picker.currentIndex, 1);
            eq.band1Notch = false;
            eq.band1BandPass = true;
            testBridge.applyState(state);
            compare(picker.currentText, "Passe-bande (BPF)");
            verify(!!panel.control("band1Freq") && !!panel.control("band1Bandwidth"));
            compare(panel.control("band1Gain"), null);
            verify(child(page(), "eq-bandpass-description").visible);
            picker.activated(0);
            compare(patches()[1].body, {band1Notch: false, band1BandPass: false});
        }

        function test_balanceDirectionAndSpreadAreIndependent() {
            var state = clone(stateFixture);
            var source = state.sources[0];
            source.width = 8;
            source.processing.mix.balance = 0;
            source.processing.mix.center = 0.5;
            source.processing.mix.spread = 1;
            testBridge.applyState(state);
            tab.workspace.page = "mix";
            var graph = child(page(), "indicator-stereo");
            tryVerify(function () { return graph.width > 0; });
            var marker = child(graph, "stereo-marker");
            var spread = child(graph, "stereo-spread");
            var knob = child(page(), "param-balance").editor;
            compare(knob.valueText, "Gauche 100 %");
            compare(marker.x, 0);
            verify(spread !== null);
            compare(spread.x, graph.width / 4);
            compare(spread.x + spread.width, graph.width);

            source.processing.mix.balance = 1;
            testBridge.applyState(state);
            compare(knob.valueText, "Droite 100 %");
            compare(marker.x + marker.width, graph.width);
            compare(spread.x, graph.width / 4);
            compare(spread.x + spread.width, graph.width);
        }

        function test_dragShowsPreviewThenConfirmedOnly() {
            tab.show("src-2");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "filters";
            var lp = child(page(), "panel-lp");
            var graph = child(page(), "graph-filters");
            tryVerify(() => graph.series.length > 0);
            var before = graph.series.length;
            lp.control("freq").previewChanged("freq", true, 0.3);
            compare(graph.series.length, before + 1, "courbe d\x27aperçu ajoutée");
            verify(graph.series[graph.series.length - 1].dashed);
            compare(patches().length, 0, "l\x27aperçu n\x27envoie rien");
            lp.control("freq").edited(0.3);
            compare(patches().length, 1);
            compare(patches()[0].path, "/api/sources/src-2/processing/lp");
            compare(patches()[0].body.freq, 0.3);
            compare(lp.value.freq, stateFixture.sources[1].processing.lp.freq, "affichage = état confirmé");
            lp.control("freq").previewChanged("freq", false, 0.3);
            compare(graph.series.length, before);
        }

        function test_filterResponseUsesPublishedMetadataAndDisclosesUnknownModel() {
            var state = clone(stateFixture);
            var parameters = clone(parametersFixture);
            var model = parameters.source.hp.synthDefs.find(function (entry) { return entry.id === "BHiPass4"; });
            verify(model && model.response);
            model.id = "Renamed";
            var source = state.sources[1];
            source.processing.hp.model = model.id;
            source.processing.hp.inserted = true;
            source.processing.hp.enabled = true;
            testBridge.applyParameters(parameters);
            testBridge.applyState(state);
            tab.show(source.id);
            tab.workspace.page = "filters";
            var filters = child(page(), "graph-filters");
            var chain = child(tab.workspace, "graph-chain-response");
            tryVerify(() => filters.series.length === 3);
            tryVerify(() => chain.series.length > 0);

            source.processing.hp.model = "Unknown4";
            testBridge.applyState(state);
            tryVerify(() => filters.series.length === 1);
            compare(filters.series[0].key, "lpDb");
            verify(child(page(), "filters-response-notice").text.indexOf("Unknown4") >= 0);
            compare(chain.series.length, 0);
            tryVerify(() => chain.emptyText.indexOf("Unknown4") >= 0);

            source.processing.hp.inserted = false;
            testBridge.applyState(state);
            tryVerify(() => filters.series.length === 3);
            tryVerify(() => chain.series.length > 0);
        }

        function test_nativePassModelsUseCatalogKnobsAndSignatures() {
            const state = clone(stateFixture);
            const source = state.sources[1];
            source.processing.hp.model = "HPF";
            source.processing.lp.model = "LPF";
            testBridge.applyState(state);
            tab.show(source.id);
            tab.workspace.page = "filters";
            for (const stage of ["hp", "lp"]) {
                const controls = child(page(), "panel-" + stage);
                verify(!!controls.control("freq"));
                compare(controls.control("q"), null);
                compare(controls.control("gain"), null);
                const sheet = controls.dspView;
                compare(sheet.implementationKey, source.processing[stage].model);
                verify(sheet.signatures.some(call => call.name === sheet.implementationKey + ".ar"
                    && call.arguments.length === 4));
            }
            tryVerify(() => child(page(), "graph-filters").series.length === 3);
        }

        function test_moogShowsGainNotQ() {
            var state = clone(stateFixture);
            state.sources[1].processing.lp.model = "MoogFF";
            testBridge.applyState(state);
            tab.show("src-2");
            tab.workspace.page = "filters";
            var lp = child(page(), "panel-lp");
            tryVerify(function () { return lp.control("gain") !== null; });
            compare(lp.control("q"), null);
        }

        function test_mixFieldsFollowSourceWidth() {
            tab.workspace.page = "mix";
            var controls = child(page(), "stage-controls");
            verify(controls.control("panLevel") !== null, "largeur 1 : panLevel");
            compare(controls.control("spread"), null);
            tab.show("src-3");
            tab.workspace.page = "mix";
            controls = child(page(), "stage-controls");
            verify(controls.control("spread") !== null, "largeur 5 : spread");
            compare(controls.control("panLevel"), null);
        }

        function test_settingsChangeRefreshesChain() {
            var state = clone(stateFixture);
            state.sources[0].processing.hp.enabled = !state.sources[0].processing.hp.enabled;
            testBridge.applyState(state);
            tryVerify(function () {
                return fakeApi.calls.some(function (c) { return c.method === "GET" && c.path === "/api/sources/" + tab.sourceId + "/processing-graph"; });
            });
        }

        function test_meterDoesNotReplaceSource() {
            var before = tab.source;
            testBridge.applyEvent("sourceMeter", { sourceId: tab.sourceId, peakDb: -6, rmsDb: -12 });
            verify(tab.source === before, "un vumètre ne doit pas réaffecter la source affichée");
            compare(child(tab.workspace, "meter-source").rmsDb, -12);
        }

        function test_removedSourceFallsBackWithNotice() {
            tab.show("src-2");
            var state = clone(stateFixture);
            state.sources.splice(1, 1);
            testBridge.applyState(state);
            compare(tab.sourceId, state.sources[0].id);
            verify(tab.notice.indexOf("src-2") >= 0, tab.notice);
        }

        function test_outputWorkspace() {
            tab.showOutput("master");
            tryVerify(function () { return tab.workspace.chain.length === graphsFixture.outputs.master.length; });
            compare(tab.workspace.page, "infraHpf");
            verify(child(page(), "graph-highpass") !== null);
            var expected = { eq: "graph-eq", clipper: "graph-clipper", limiter: "graph-limiter", compressor: "graph-transfer" };
            for (var p in expected) {
                tab.workspace.page = p;
                verify(child(page(), expected[p]) !== null, p);
            }
        }

        function test_cueLimiterEnable() {
            tab.showOutput("cue");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "limiter";
            child(page(), "stage-controls").control("enabled").edited(true);
            compare(patches().length, 1);
            compare(patches()[0].path, "/api/outputs/cue/limiter");
            var expected = { enabled: true, inserted: true };
            compare(JSON.stringify(patches()[0].body), JSON.stringify(expected));
        }

        function test_compressorActivationUsesTheSameButton() {
            var state = clone(stateFixture);
            state.outputs.cue.compressor.inserted = false;
            state.outputs.cue.compressor.bypass = true;
            testBridge.applyState(state);
            tab.showOutput("cue");
            tab.workspace.page = "compressor";
            var editor = child(page(), "param-bypass").editor;
            tryVerify(function () { return editor.width > 0; });
            compare(child(page(), "param-inserted"), null);
            compare(editor.label, "Inactif");
            mouseClick(editor);
            compare(patches().length, 1);
            compare(patches()[0].body.bypass, false);
            compare(patches()[0].body.inserted, true);
            compare(editor.label, "Inactif", "état affiché avant confirmation");
            Object.assign(state.outputs.cue.compressor, patches()[0].body);
            testBridge.applyState(state);
            compare(editor.label, "Actif");
            mouseClick(editor);
            compare(patches().length, 2);
            compare(patches()[1].body.bypass, true);
            compare(patches()[1].body.inserted, undefined);
        }

        function test_unavailableModelIsHidden() {
            const state = clone(stateFixture);
            state.engine.models.FaustRMS = false;
            testBridge.applyState(state);
            tab.showOutput("master");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "compressor";
            var option = child(page(), "option-FaustRMS");
            verify(!option, "FaustRMS absent du sélecteur");
            verify(child(page(), "option-Compander").enabled);
        }

        function test_outputMetersInGutter() {
            tab.showOutput("cue");
            testBridge.applyEvent("outputMeter", { output: "cue", channel: "right", peakDb: -3, rmsDb: -9 });
            compare(child(tab.workspace, "meter-right").rmsDb, -9);
            compare(child(tab.workspace, "meter-left").rmsDb, -120);
        }

        function test_everyStageHasItsReset() {
            tab.workspace.page = "eq";
            compare(child(page(), "eq-low").resettable, false, "colonne d'une bande : pas de RAZ partielle");
            child(child(page(), "eq-common"), "button-reset").clicked();
            tab.workspace.page = "bandCompressor";
            child(child(page(), "panel-crossover"), "button-reset").clicked();
            tab.workspace.page = "filters";
            child(child(page(), "panel-lp"), "button-reset").clicked();
            tab.showOutput("master");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "limiter";
            child(child(page(), "stage-controls"), "button-reset").clicked();
            var base = "/api/sources/" + stateFixture.sources[0].id + "/processing/";
            compare(JSON.stringify(fakeApi.calls.filter(function (c) { return c.method === "POST"; }).map(function (c) { return c.path; })),
                    JSON.stringify([base + "eq/reset", base + "bandCompressor/crossover/reset", base + "lp/reset", "/api/outputs/master/limiter/reset"]));
        }

        function test_waitingForGraphKeepsTheSharedStage() {
            tab.workspace.page = "mix";
            const target = tab.workspace.dspTarget;
            const saved = target.graph;
            target.graph = [];
            compare(page(), null);
            target.graph = saved;
            compare(tab.workspace.page, "mix");
            verify(page());
        }

        function test_catalogPage_data() {
            return [{ tag: "compacte", type: "compact" }, { tag: "type inconnu", type: "futurePage" }];
        }

        function test_catalogPage(data) {
            const id = "nouvelEtage";
            const catalog = clone(parametersFixture);
            catalog.source[id] = Object.assign({}, catalog.source.input, {label: "Étage de test", ui: {page: data.type}});
            const state = clone(stateFixture);
            state.sources[0].processing[id] = {gain: 0.8};
            testBridge.applyParameters(catalog);
            testBridge.applyState(state);
            const resource = tab.workspace.dspTarget;
            const original = resource.graph;
            try {
                resource.graph = original.concat([{stage: id, label: "Étage de test", enabled: true}]);
                tab.workspace.pick(id);
                const controls = child(page(), "stage-controls");
                compare(controls.title, "Étage de test");
                const knob = controls.control("gain");
                verify(knob !== null);
                knob.edited(0.5);
                compare(fakeApi.calls[fakeApi.calls.length - 1].path, resource.base + id);
                compare(fakeApi.calls[fakeApi.calls.length - 1].body.gain, 0.5);
                compare(controls.value.gain, 0.8);
            } finally {
                resource.graph = original;
                testBridge.reset();
            }
        }

        function test_chainBypassUsesConfirmedStage() {
            const filter = child(tab, "block-hp");
            const input = child(tab, "block-input");
            verify(filter.bypassable);
            verify(!input.bypassable);
            input.bypassToggled(true);
            compare(patches().length, 0);
            const before = filter.stage.enabled;
            filter.bypassToggled(before);
            compare(patches().length, 1);
            compare(patches()[0].body.enabled, !before);
            compare(filter.stage.enabled, before);
        }

        function test_targetResetNeedsConfirmation() {
            var reset = child(tab.workspace, "button-reset-target");
            reset.toggled(true);
            compare(fakeApi.calls.filter(function (c) { return c.method === "POST"; }).length, 0);
            reset.toggled(true);
            compare(fakeApi.calls[fakeApi.calls.length - 1].path, "/api/sources/" + stateFixture.sources[0].id + "/processing/reset");
            tab.showOutput("cue");
            reset.toggled(true);
            reset.toggled(true);
            compare(fakeApi.calls[fakeApi.calls.length - 1].path, "/api/outputs/cue/reset");
        }
    }
}
