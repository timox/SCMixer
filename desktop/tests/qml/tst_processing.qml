import QtQuick
import QtTest
import "../../qml/tabs"

Item {
    id: root
    width: 1800
    height: 900

    // Faux client : enregistre les appels ; GET processing-graph répond avec les chaînes produites par l'API.
    QtObject {
        id: fakeApi
        property var calls: []
        property var overview: ({})
        signal requestFailed(string method, string path, string code, string message)
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        function put(path, body) { calls.push({ method: "PUT", path: path, body: body }); }
        function post(path, body) { calls.push({ method: "POST", path: path, body: body }); }
        function patch(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function del(path) { calls.push({ method: "DELETE", path: path }); }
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

    ProcessingTab {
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
            verify(!button.checked);
            compare(loader.item, null);
            mouseClick(button);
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
            compare(puts()[0].body.band1Enabled, true);
            eq.band1Enabled = true;
            testBridge.applyState(state);

            var panel = child(page(), "eq-extra-band");
            verify(panel.visible);
            panel.control("band1Notch").edited(true);
            compare(puts()[1].body.band1Notch, true);
            eq.band1Notch = true;
            testBridge.applyState(state);
            compare(panel.control("band1Gain"), null);
            verify(panel.control("band1Freq") !== null);
            child(panel, "eq-remove-band").clicked();
            compare(puts()[2].body.band1Enabled, false);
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
            var before = graph.series.length;
            lp.control("freq").previewChanged("freq", true, 0.3);
            compare(graph.series.length, before + 1, "courbe d\x27aperçu ajoutée");
            verify(graph.series[graph.series.length - 1].dashed);
            compare(puts().length, 0, "l\x27aperçu n\x27envoie rien");
            lp.control("freq").edited(0.3);
            compare(puts().length, 1);
            compare(puts()[0].path, "/api/sources/src-2/processing/lp");
            compare(puts()[0].body.freq, 0.3);
            compare(lp.value.freq, stateFixture.sources[1].processing.lp.freq, "affichage = état confirmé");
            lp.control("freq").previewChanged("freq", false, 0.3);
            compare(graph.series.length, before);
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
            compare(puts().length, 1);
            compare(puts()[0].path, "/api/outputs/cue/limiter");
            var expected = clone(stateFixture.outputs.cue.limiter);
            expected.enabled = true;
            expected.inserted = true;
            compare(JSON.stringify(puts()[0].body), JSON.stringify(expected));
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
            compare(puts().length, 1);
            compare(puts()[0].body.bypass, false);
            compare(puts()[0].body.inserted, true);
            compare(editor.label, "Inactif", "état affiché avant confirmation");
            state.outputs.cue.compressor = puts()[0].body;
            testBridge.applyState(state);
            compare(editor.label, "Actif");
            mouseClick(editor);
            compare(puts().length, 2);
            compare(puts()[1].body.bypass, true);
            compare(puts()[1].body.inserted, true);
        }

        function test_unavailableModelIsDisabled() {
            verify(stateFixture.engine.models.FaustRMS === false, "la fixture publie FaustRMS indisponible");
            tab.showOutput("master");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "compressor";
            var option = child(page(), "option-FaustRMS");
            verify(option !== null);
            verify(!option.enabled, "FaustRMS désactivé");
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
